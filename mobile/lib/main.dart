import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'app_update_page.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'motion.dart';
import 'payment_history_page.dart';
import 'session_cache.dart';
import 'update_service.dart';
import 'widgets.dart';

void main() {
  runApp(const RentManageApp());
}

class RentManageApp extends StatefulWidget {
  const RentManageApp({super.key});

  @override
  State<RentManageApp> createState() => _RentManageAppState();
}

class _RentManageAppState extends State<RentManageApp>
    with WidgetsBindingObserver {
  final ApiClient _api = ApiClient(apiBaseUrl);
  Map<String, dynamic>? _user;
  List<Room>? _initialRooms;

  /// True until the cached session has been read.
  bool _restoring = true;

  /// The splash is guaranteed to stay up for two seconds. After that an
  /// authenticated launch swaps to the dashboard, while an unauthenticated
  /// one glides on into the sign-in sheet.
  static const _minimumSplash = Duration(seconds: 2);
  Timer? _splashTimer;
  bool _splashTimerDone = false;

  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();
  bool _updateChecked = false;
  bool _updateScheduled = false;

  Timer? _tokenExpiryTimer;
  Timer? _periodicExpiryTimer;
  bool _isHandlingAuthExpired = false;
  Timer? _connectivityProbeTimer;
  bool _isOffline = false;
  bool _connectivityProbeInProgress = false;
  DateTime? _connectivityRetryDeadline;
  bool _appIsForeground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Any 401 from any screen signs out centrally (expired/revoked token),
    // passing along the server's reason so the toast can explain it.
    _api.onAuthExpired = (message) => _handleAuthExpired(message);
    _api.onConnectionLost = _handleConnectionLost;
    _api.onConnectionRestored = _handleConnectionRestored;
    _splashTimer = Timer(_minimumSplash, () {
      if (!mounted) return;
      setState(() => _splashTimerDone = true);
      if (_user != null) _scheduleUpdateCheck();
    });
    _restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopExpiryTimers();
    _connectivityProbeTimer?.cancel();
    _splashTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appIsForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      _checkTokenExpiration();
      if (_isOffline) _restartConnectivityRetryWindow();
    } else {
      _connectivityProbeTimer?.cancel();
    }
  }

  void _handleConnectionLost() {
    if (!_isOffline) {
      _isOffline = true;
      showGlobalOfflineStatus();
      _restartConnectivityRetryWindow();
    }
  }

  void _handleConnectionRestored() {
    if (!_isOffline) return;
    _isOffline = false;
    _connectivityRetryDeadline = null;
    _connectivityProbeTimer?.cancel();
    clearGlobalOfflineStatus();
    notifyGlobalConnectionRestored();
    showGlobalToast('Internet connected.', successBackground: true);
  }

  void _restartConnectivityRetryWindow() {
    if (!_isOffline || !_appIsForeground) return;
    _connectivityRetryDeadline = DateTime.now().add(
      const Duration(seconds: 20),
    );
    _scheduleConnectivityProbe(Duration.zero);
  }

  void _scheduleConnectivityProbe(Duration delay) {
    if (!_isOffline ||
        !_appIsForeground ||
        _connectivityProbeInProgress ||
        _connectivityRetryDeadline == null ||
        !DateTime.now().isBefore(_connectivityRetryDeadline!)) {
      return;
    }
    _connectivityProbeTimer?.cancel();
    _connectivityProbeTimer = Timer(delay, _probeConnectivity);
  }

  Future<void> _probeConnectivity() async {
    if (!_isOffline ||
        !_appIsForeground ||
        _connectivityProbeInProgress ||
        _connectivityRetryDeadline == null ||
        !DateTime.now().isBefore(_connectivityRetryDeadline!)) {
      return;
    }
    final probeStartedAt = DateTime.now();
    _connectivityProbeInProgress = true;
    try {
      await _api.checkConnection();
    } on ApiException {
      // The offline banner remains visible while the next probe is scheduled.
    } finally {
      _connectivityProbeInProgress = false;
    }

    if (_isOffline &&
        _appIsForeground &&
        _connectivityRetryDeadline != null &&
        DateTime.now().isBefore(_connectivityRetryDeadline!)) {
      final elapsed = DateTime.now().difference(probeStartedAt);
      final nextDelay = const Duration(seconds: 1) - elapsed;
      _scheduleConnectivityProbe(
        nextDelay.isNegative ? Duration.zero : nextDelay,
      );
    }
  }

  void _checkTokenExpiration() {
    final token = _api.token;
    if (token != null && SessionCache.isTokenExpired(token)) {
      _handleAuthExpired();
    }
  }

  void _scheduleTokenExpiry(String? token) {
    _tokenExpiryTimer?.cancel();
    _tokenExpiryTimer = null;
    if (token == null) return;

    final expiry = SessionCache.getTokenExpiry(token);
    if (expiry == null) return;

    final remaining = expiry.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _handleAuthExpired();
      return;
    }

    _tokenExpiryTimer = Timer(remaining, () {
      _handleAuthExpired();
    });
  }

  void _startPeriodicExpiryCheck() {
    _periodicExpiryTimer?.cancel();
    _periodicExpiryTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _checkTokenExpiration();
    });
  }

  void _stopExpiryTimers() {
    _tokenExpiryTimer?.cancel();
    _tokenExpiryTimer = null;
    _periodicExpiryTimer?.cancel();
    _periodicExpiryTimer = null;
  }

  /// Restore cached token/user/rooms so sign-in and data survive restarts.
  Future<void> _restore() async {
    final session = await SessionCache.loadSession();
    List<Room>? cachedRooms;
    if (session.token != null) {
      _api.token = session.token;
      _scheduleTokenExpiry(session.token);
      _startPeriodicExpiryCheck();
      cachedRooms = await SessionCache.loadRooms();
    }
    if (mounted) {
      setState(() {
        _user = session.user;
        _initialRooms = cachedRooms;
        _restoring = false;
      });
      if (_user != null && _splashTimerDone) _scheduleUpdateCheck();
    }
  }

  /// The update prompt waits for the fade into the dashboard so it never
  /// interrupts the splash transition. At most once per launch.
  void _scheduleUpdateCheck() {
    if (_updateScheduled) return;
    _updateScheduled = true;
    Future.delayed(MotionDuration.slow, _maybeOfferUpdate);
  }

  void _onAuthIntroComplete() {
    _maybeOfferUpdate();
  }

  /// Once per launch, quietly ask whether a newer build exists and offer it
  /// before the user starts working. Failures stay silent: a slow network must
  /// never get in the way of opening the app.
  Future<void> _maybeOfferUpdate() async {
    if (_updateChecked) return;
    _updateChecked = true;
    AppUpdateStatus status;
    try {
      status = await AppUpdateService().checkStatus();
    } catch (_) {
      return;
    }
    if (!mounted || !status.updateAvailable) return;
    final navContext = _navKey.currentContext;
    if (navContext == null || !navContext.mounted) return;
    final go = await showDialog<bool>(
      context: navContext,
      builder: (context) => _UpdateAvailableDialog(status: status),
    );
    if (go == true && mounted) {
      _navKey.currentState?.push(smoothRoute(const AppUpdatePage()));
    }
  }

  Future<void> _handleSignedIn(Map<String, dynamic> user) async {
    final token = _api.token;
    if (token != null) {
      _scheduleTokenExpiry(token);
      _startPeriodicExpiryCheck();
      try {
        await SessionCache.saveSession(token, user);
      } catch (_) {
        // Sign-in still succeeds; caching is best-effort.
      }
    }
    if (mounted) {
      setState(() {
        _user = user;
        _initialRooms = null;
      });
      _scheduleUpdateCheck();
    }
  }

  void _onPageChanged() {
    if (_isOffline) _restartConnectivityRetryWindow();
  }

  Future<void> _handleSignOut() async {
    _stopExpiryTimers();
    _navKey.currentState?.popUntil((route) => route.isFirst);
    _api.token = null;
    try {
      await SessionCache.clearSession();
    } catch (_) {
      // ignore
    }
    PaymentHistoryListState.clearCache();
    if (mounted) {
      setState(() {
        _user = null;
        _initialRooms = null;
      });
    }
  }

  Future<void> _handleAuthExpired([String? message]) async {
    if (_isHandlingAuthExpired) return;
    if (_user == null && _api.token == null) return;
    _isHandlingAuthExpired = true;

    try {
      _stopExpiryTimers();
      _api.token = null;

      // Pop all open dialogs, bottom sheets, or pushed routes back to root
      _navKey.currentState?.popUntil((route) => route.isFirst);
      PaymentHistoryListState.clearCache();
      if (mounted) {
        setState(() {
          _user = null;
          _initialRooms = null;
        });
      }

      try {
        await SessionCache.clearSession();
      } catch (_) {
        // ignore
      }

      final reason = (message ?? '').trim();
      showGlobalToast(
        reason.isEmpty ? 'Session expired. Please sign in again.' : reason,
        error: true,
      );
    } finally {
      _isHandlingAuthExpired = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // The splash owns the first two seconds. It is the auth entry shell itself,
    // so an unauthenticated launch can glide straight from the splash into the
    // sign-in sheet without swapping widgets; an authenticated launch fades the
    // same shell into the dashboard once the hold is over.
    final bool showHome = _user != null && _splashTimerDone;
    final Widget page;
    if (showHome) {
      page = HomePage(
        api: _api,
        user: _user!,
        initialRooms: _initialRooms,
        onSignOut: _handleSignOut,
        onPageChanged: _onPageChanged,
      );
    } else {
      page = AuthEntryShell(
        api: _api,
        onSignedIn: _handleSignedIn,
        // Hold the splash while the session is still being restored, and for
        // an authenticated launch that is waiting out the two-second minimum.
        ready: !_restoring && _user == null,
        // Coming back from sign out or an expired session should land on the
        // form, not replay the splash.
        playIntro: !_splashTimerDone,
        onIntroComplete: _onAuthIntroComplete,
      );
    }

    // Sign-in and sign-out swap the root screen. Keyed by auth state, the
    // switcher fades the old screen out while the new one rises into place, so
    // the same motion language carries the user across the auth boundary.
    final Widget shell = AnimatedSwitcher(
      duration: MotionDuration.slow,
      switchInCurve: MotionCurve.smoothOut,
      switchOutCurve: MotionCurve.easeInOut,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        fit: StackFit.expand,
        children: [...previousChildren, ?currentChild],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, MotionDistance.small / 100),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey(showHome ? 'home' : 'auth'),
        child: page,
      ),
    );

    return MaterialApp(
      title: 'Rent Manager',
      navigatorKey: _navKey,
      debugShowCheckedModeBanner: false,
      theme: buildLightTheme(),
      // The reference design is light-only.
      themeMode: ThemeMode.light,
      // The toast host lives above the navigator, so toasts show on every
      // screen (including dialogs and the sign-in page).
      builder: (context, child) =>
          TopToastHost(child: child ?? const SizedBox.shrink()),
      navigatorObservers: [_ConnectivityNavigatorObserver(_onPageChanged)],
      home: shell,
    );
  }
}

/// Launch-time prompt: a compact card that names the new build, shows the
/// first few release notes, and hands off to the full update page.
class _UpdateAvailableDialog extends StatelessWidget {
  const _UpdateAvailableDialog({required this.status});

  final AppUpdateStatus status;

  List<String> get _lines {
    final raw = status.update?.message.trim() ?? '';
    if (raw.isEmpty) return const [];
    return raw
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.replaceFirst(RegExp(r'^\s*[-*•]\s*'), '').trim())
        .where((l) => l.isNotEmpty)
        .take(4)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final version = status.latestVersion;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.rocket_launch_outlined,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  'Update available',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  'A newer Rent Manager build is ready to install.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.secondaryText,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'v${status.currentVersion}  →  v$version',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (_lines.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  "WHAT'S NEW",
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.secondaryText,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                for (final line in _lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Container(
                            height: 5,
                            width: 5,
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            line,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.mainText.withValues(alpha: 0.82),
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Later'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        minimumSize: const Size.fromHeight(46),
                      ),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('Update now'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectivityNavigatorObserver extends NavigatorObserver {
  _ConnectivityNavigatorObserver(this.onNavigation);

  final VoidCallback onNavigation;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    onNavigation();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    onNavigation();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    onNavigation();
  }
}
