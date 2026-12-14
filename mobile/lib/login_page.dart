import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'api.dart';
import 'app_theme.dart';
import 'motion.dart';
import 'session_cache.dart';
import 'widgets.dart';

/// The transparent 3D glass logo is 1020x816, so width / aspect is the exact
/// height it occupies. The splash -> header glide needs that box to line up.
const double _logoAspect = 1020 / 816;

const double _splashLogoWidth = 220;
const double _loginLogoWidth = 180;
const double _splashLogoAlignmentY = -0.08;
const String _logoAsset = 'assets/illustrations/login_page_logo.png';
const String _silkWavesAsset = 'assets/illustrations/login_silk_waves_bg.svg';

/// Splash, sign-in and register in one continuous surface.
///
/// Phase 1 holds the glass logo in the middle of the screen ([_hold]) while
/// the splash tagline pill and progress pill settle in. Phase 2 - only when
/// [ready] and the session is unauthenticated - glides the logo up into the
/// sign-in header while the form sheet rises from the bottom on the same
/// clock. The logo and the silk backdrop are the only things shared between
/// the two phases; everything else cross-fades. Authenticated launches skip
/// phase 2 and the shell is faded into the dashboard by the app root instead.
class AuthEntryShell extends StatefulWidget {
  const AuthEntryShell({
    super.key,
    required this.api,
    required this.onSignedIn,
    this.ready = true,
    this.playIntro = true,
    this.onIntroComplete,
  });

  final ApiClient api;
  final void Function(Map<String, dynamic> user) onSignedIn;

  /// When false the splash keeps holding past the two-second minimum because
  /// the cached session has not been read yet (or the dashboard is about to
  /// take over for an authenticated launch).
  final bool ready;

  /// Replays the splash + glide. Off when the shell returns after sign out or
  /// an expired session, where the sign-in sheet should be there immediately.
  final bool playIntro;

  /// Fired once the logo has reached its sign-in header position.
  final VoidCallback? onIntroComplete;

  @override
  State<AuthEntryShell> createState() => _AuthEntryShellState();
}

class _AuthEntryShellState extends State<AuthEntryShell>
    with TickerProviderStateMixin {
  static const _hold = Duration(seconds: 2);

  late final AnimationController _entrance;
  late final AnimationController _shimmer;
  late final AnimationController _intro;

  late final CurvedAnimation _entranceFade;
  late final CurvedAnimation _entrancePop;
  late final CurvedAnimation _morph;
  late final CurvedAnimation _progressCurve;
  late final CurvedAnimation _taglineCurve;

  late final Animation<double> _logoScale;
  late final Animation<double> _progressOpacity;
  late final Animation<double> _taglineOpacity;
  late final Animation<Offset> _sheetSlide;

  Timer? _holdTimer;
  bool _started = false;
  bool _reduceMotion = false;
  bool _holdDone = false;
  bool _morphStarted = false;
  bool _introNotified = false;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    );
    _shimmer = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _intro = AnimationController(
      vsync: this,
      duration: MotionDuration.authMorph,
    );

    _entranceFade = CurvedAnimation(
      parent: _entrance,
      curve: MotionCurve.easeOut,
    );
    _entrancePop = CurvedAnimation(
      parent: _entrance,
      curve: Curves.easeOutBack,
    );
    _logoScale = Tween<double>(begin: 0.5, end: 1).animate(_entrancePop);
    _morph = CurvedAnimation(parent: _intro, curve: MotionCurve.smoothOut);
    _sheetSlide = Tween<Offset>(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(_morph);
    _progressCurve = CurvedAnimation(
      parent: _intro,
      // The splash-only pills are gone 200ms into the 550ms glide.
      curve: const Interval(0, 200 / 550),
    );
    _progressOpacity = Tween<double>(begin: 1, end: 0).animate(_progressCurve);
    _taglineCurve = CurvedAnimation(
      parent: _intro,
      // The sign-in tagline arrives with the second half of the glide.
      curve: const Interval(0.45, 1, curve: MotionCurve.easeOut),
    );
    _taglineOpacity = _taglineCurve;

    _intro.addStatusListener((status) {
      if (status == AnimationStatus.completed) _notifyIntroComplete();
    });

    if (widget.playIntro) {
      _holdTimer = Timer(_hold, () {
        _holdDone = true;
        _maybeStartMorph();
      });
    } else {
      _holdDone = true;
      _morphStarted = true;
      _introNotified = true;
      _intro.value = 1;
      _entrance.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // MediaQuery must be read after initState, and only once: later dependency
    // changes must not restart an animation that is already in flight.
    _reduceMotion = reduceMotionOf(context);
    if (!widget.playIntro) return;
    if (_reduceMotion) {
      // No spring, no shimmer: the logo is simply there.
      _entrance.value = 1;
    } else {
      _entrance.forward();
      _shimmer.repeat();
    }
    _maybeStartMorph();
  }

  @override
  void didUpdateWidget(covariant AuthEntryShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The session finished restoring: the two-second hold may already be over,
    // in which case the glide starts right now.
    if (widget.ready && !oldWidget.ready) _maybeStartMorph();
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _entranceFade.dispose();
    _entrancePop.dispose();
    _morph.dispose();
    _progressCurve.dispose();
    _taglineCurve.dispose();
    _entrance.dispose();
    _shimmer.dispose();
    _intro.dispose();
    super.dispose();
  }

  void _maybeStartMorph() {
    if (_morphStarted || !_holdDone || !widget.ready || !_started) return;
    _morphStarted = true;
    _shimmer.stop();
    if (_reduceMotion) {
      // Reduced motion: skip the glide and snap to the finished login state.
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  void _notifyIntroComplete() {
    if (_introNotified) return;
    _introNotified = true;
    widget.onIntroComplete?.call();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenHeight = media.size.height;
    final splashLogoHeight = _splashLogoWidth / _logoAspect;
    // Align(Alignment(0, -0.08)) in screen coordinates.
    final splashCenterY =
        screenHeight / 2 +
        _splashLogoAlignmentY * (screenHeight - splashLogoHeight) / 2;
    final splashTop = splashCenterY - splashLogoHeight / 2;
    final loginLogoHeight = _loginLogoWidth / _logoAspect;
    final loginCenterY = media.padding.top + 16 + loginLogoHeight / 2;
    final logoGlide = splashCenterY - loginCenterY;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // One backdrop for both phases, so the transition has nothing to
              // swap behind the logo.
              SvgPicture.asset(_silkWavesAsset, fit: BoxFit.fill),
              SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: AnimatedBuilder(
                        animation: _morph,
                        builder: (context, _) =>
                            _buildLogo(_morph.value, logoGlide),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FadeTransition(
                      opacity: _taglineOpacity,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(
                          'Manage your rooms, collect rent, stay organized.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: AppColors.secondaryText),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Expanded(
                      child: SlideTransition(
                        position: _sheetSlide,
                        child: AnimatedBuilder(
                          animation: _intro,
                          child: _buildSheet(),
                          builder: (context, child) {
                            // The sheet is only real once it has arrived: no
                            // taps or semantics land on an off-screen form.
                            final interactive = _intro.value >= 1;
                            return IgnorePointer(
                              ignoring: !interactive,
                              child: ExcludeSemantics(
                                excluding: !interactive,
                                child: child,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Splash-only content: the tagline pill sits under the centered
              // logo and fades out as the glide starts. Both pills stay
              // behind an IgnorePointer: at opacity 0 they still sit on top of
              // the sheet and would otherwise swallow taps (Remember me).
              Positioned(
                left: 0,
                right: 0,
                top: splashTop + splashLogoHeight + 20,
                child: IgnorePointer(
                  child: Center(
                    child: FadeTransition(
                      opacity: _progressOpacity,
                      child: const _TaglinePill(),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 36,
                child: IgnorePointer(
                  child: Center(
                    child: FadeTransition(
                      opacity: _progressOpacity,
                      child: const _ProgressPill(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLogo(double t, double glide) {
    final width =
        _splashLogoWidth + (_loginLogoWidth - _splashLogoWidth) * t;
    return SizedBox(
      // The layout always reserves the sign-in header's logo box; the splash
      // logo is free to be larger and paints outside it.
      height: _loginLogoWidth / _logoAspect,
      child: OverflowBox(
        maxWidth: double.infinity,
        maxHeight: double.infinity,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * glide),
          child: ScaleTransition(
            scale: _logoScale,
            child: FadeTransition(
              opacity: _entranceFade,
              child: SizedBox(
                key: const ValueKey('auth-logo'),
                width: width,
                child: AspectRatio(
                  aspectRatio: _logoAspect,
                  child: _GlassShimmer(
                    animation: _shimmer,
                    strength: _progressOpacity.value,
                    enabled: !_reduceMotion && widget.playIntro,
                    child: Image.asset(
                      _logoAsset,
                      fit: BoxFit.contain,
                      semanticLabel: 'Rent Manager',
                      errorBuilder: (context, error, stackTrace) => Container(
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: const Icon(
                          Icons.home_work_outlined,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSheet() {
    return Container(
      key: const ValueKey('auth-sheet'),
      // The sign-in sheet keeps its original glass fill: only the logo and the
      // backdrop are shared with the splash.
      decoration: BoxDecoration(
        color: AppColors.card.withValues(alpha: 0.35),
        border: const Border(top: BorderSide(color: AppColors.border)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(36)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.16),
            blurRadius: 28,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: LoginPage(api: widget.api, onSignedIn: widget.onSignedIn),
    );
  }
}

/// Frosted glass pill under the splash logo. It fades away as the logo
/// starts gliding up, so the sign-in header keeps its original plain tagline.
class _TaglinePill extends StatelessWidget {
  const _TaglinePill();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.80),
              ),
            ),
            child: Text(
              'Manage your rooms, collect rent, stay organized.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.secondaryText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Violet-to-cyan loading bar pinned under the splash content.
class _ProgressPill extends StatelessWidget {
  const _ProgressPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 124,
      height: 4.5,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.sky],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
    );
  }
}

/// Diagonal white glass shimmer swept across the logo. [strength] fades the
/// highlight out with the progress pill when the glide begins.
class _GlassShimmer extends StatelessWidget {
  const _GlassShimmer({
    required this.child,
    required this.animation,
    required this.strength,
    required this.enabled,
  });

  final Widget child;
  final Animation<double> animation;
  final double strength;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.55 * strength),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0.32, 0.5, 0.68],
          transform: _ShimmerTransform(animation.value),
        ).createShader(bounds),
        child: child,
      ),
    );
  }
}

class _ShimmerTransform extends GradientTransform {
  const _ShimmerTransform(this.progress);

  final double progress;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (progress * 3 - 1.6), 0, 0);
}

/// Sign-in / register form. It is the content of the white sheet owned by
/// [AuthEntryShell]; the header and the sheet motion live in the shell.
class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.api,
    required this.onSignedIn,
  });

  final ApiClient api;
  final void Function(Map<String, dynamic> user) onSignedIn;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _mobile = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _registerMode = false;
  bool _busy = false;
  bool _rememberMe = false;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _loadRememberedCredentials();
  }

  @override
  void dispose() {
    _mobile.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  String _digits(String v) => v.replaceAll(RegExp(r'[\s-]'), '');

  Future<void> _loadRememberedCredentials() async {
    try {
      final credentials = await SessionCache.loadRememberedCredentials();
      if (!mounted || credentials == null) return;
      setState(() {
        _mobile.text = credentials.mobile;
        _password.text = credentials.password;
        _rememberMe = true;
      });
    } catch (e) {
      if (mounted) {
        toastError(context, 'Could not load remembered sign-in details.');
      }
    }
  }

  Future<void> _setRememberMe(bool value) async {
    setState(() => _rememberMe = value);
    if (value) return;
    try {
      await SessionCache.clearRememberedCredentials();
    } catch (e) {
      if (!mounted) return;
      setState(() => _rememberMe = true);
      toastError(context, 'Could not remove saved sign-in details.');
    }
  }

  Future<void> _submit() async {
    final mobile = _digits(_mobile.text.trim());
    if (!RegExp(r'^[0-9]{10}$').hasMatch(mobile)) {
      toastError(context, 'Enter your 10 digit mobile number.');
      return;
    }
    if (_password.text.isEmpty) {
      toastError(context, 'Enter your password.');
      return;
    }
    setState(() {
      _busy = true;
    });
    try {
      final user = _registerMode
          ? await widget.api.register(
              mobile: mobile,
              password: _password.text,
              name: _name.text.trim().isEmpty ? null : _name.text.trim(),
            )
          : await widget.api.login(mobile, _password.text);
      if (!_registerMode) {
        try {
          if (_rememberMe) {
            await SessionCache.saveRememberedCredentials(
              mobile: mobile,
              password: _password.text,
            );
          } else {
            await SessionCache.clearRememberedCredentials();
          }
        } catch (e) {
          if (mounted) {
            setState(() => _rememberMe = false);
            toastError(
              context,
              'Signed in, but could not save sign-in details securely.',
            );
          }
        }
      }
      widget.onSignedIn(user);
    } on ApiException catch (e) {
      if (mounted) toastError(context, e.message);
    } catch (_) {
      if (mounted) {
        toastError(context, 'Could not reach the server. Check the API URL.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(
                      _registerMode ? 'Create account' : 'Sign in',
                      key: ValueKey(_registerMode),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_registerMode) ...[
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: 'Name (optional)',
                      ),
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.name],
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: _mobile,
                    decoration: const InputDecoration(
                      labelText: 'Mobile number',
                      hintText: 'Enter mobile number',
                      prefixText: '+91 ',
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(10),
                    ],
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.telephoneNumber],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _password,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      helperText: _registerMode
                          ? '8+ characters with upper, lower case and a number'
                          : null,
                      suffixIcon: IconButton(
                        tooltip: _showPassword
                            ? 'Hide password'
                            : 'Show password',
                        onPressed: () => setState(
                          () => _showPassword = !_showPassword,
                        ),
                        icon: Icon(
                          _showPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                    obscureText: !_showPassword,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => _submit(),
                  ),
                  if (!_registerMode) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Checkbox(
                          value: _rememberMe,
                          onChanged: _busy
                              ? null
                              : (value) => _setRememberMe(value ?? false),
                        ),
                        const Text('Remember me'),
                      ],
                    ),
                  ],
                  const SizedBox(height: 36),
                  PressScale(
                    enabled: !_busy,
                    child: FilledButton(
                      // 20% taller than the theme's default 14px vertical pad.
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: 17,
                          horizontal: 20,
                        ),
                      ),
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : AnimatedSwitcher(
                              duration: const Duration(milliseconds: 250),
                              child: Text(
                                _registerMode ? 'Register' : 'Sign in',
                                key: ValueKey(_registerMode),
                              ),
                            ),
                    ),
                  ),
                  PressScale(
                    enabled: !_busy,
                    child: Container(
                      // 20% more breathing room above the secondary button.
                      margin: const EdgeInsets.only(top: 12),
                      decoration: BoxDecoration(
                        color: AppColors.card,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.mainText.withValues(alpha: 0.14),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _registerMode = !_registerMode;
                              }),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: 17,
                            horizontal: 20,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          _registerMode
                              ? 'Already have an account? Sign in'
                              : 'New landlord? Create an account',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
