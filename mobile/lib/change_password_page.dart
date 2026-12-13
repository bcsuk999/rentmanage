import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'api.dart';
import 'app_theme.dart';
import 'motion.dart';
import 'widgets.dart';

/// Change the signed-in account password (backend enforces strength rules).
class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key, required this.api});

  final ApiClient api;

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  bool _showCurrent = false;
  bool _showNext = false;
  bool _showConfirm = false;
  bool _busy = false;

  /// Server-side failure, shown as one compact banner under the fields.
  String? _error;

  /// Per-field messages, only set after a submit attempt.
  String? _currentError;
  String? _nextError;
  String? _confirmError;

  /// Bumped on every failed submit so [ShakeOnError] replays for that field.
  int _currentShake = 0;
  int _nextShake = 0;
  int _confirmShake = 0;

  @override
  void initState() {
    super.initState();
    _current.addListener(_onFieldChanged);
    _next.addListener(_onFieldChanged);
    _confirm.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// Live rebuild for the strength dots and the confirm match tick. Editing a
  /// field also clears its stale message.
  void _onFieldChanged() {
    setState(() {
      if (_currentError != null && _current.text.isNotEmpty) {
        _currentError = null;
      }
      if (_nextError != null && _next.text.isNotEmpty) _nextError = null;
      if (_confirmError != null && _confirm.text.isNotEmpty) {
        _confirmError = null;
      }
      _error = null;
    });
  }

  /// One point each for length, upper case, lower case and a number.
  int get _strengthScore {
    final value = _next.text;
    var score = 0;
    if (value.length >= 8) score++;
    if (value.contains(RegExp(r'[A-Z]'))) score++;
    if (value.contains(RegExp(r'[a-z]'))) score++;
    if (value.contains(RegExp(r'[0-9]'))) score++;
    return score;
  }

  String get _strengthLabel {
    switch (_strengthScore) {
      case >= 4:
        return 'Strong';
      case 3:
        return 'Good';
      case 2:
        return 'Fair';
      default:
        return 'Weak';
    }
  }

  Color get _strengthColor {
    switch (_strengthScore) {
      case >= 4:
        return AppColors.success;
      case 3:
        return AppColors.sky;
      case 2:
        return AppColors.warning;
      default:
        return AppColors.danger;
    }
  }

  bool get _confirmMatches =>
      _next.text.isNotEmpty && _confirm.text == _next.text;

  Future<void> _submit() async {
    if (_busy) return;

    final currentEmpty = _current.text.isEmpty;
    final nextEmpty = _next.text.isEmpty;
    final nextWeak = _strengthScore < 4;
    final confirmBad = _confirm.text.isEmpty || _confirm.text != _next.text;

    if (currentEmpty || nextEmpty || nextWeak || confirmBad) {
      setState(() {
        if (currentEmpty) {
          _currentError = 'Enter your current password.';
          _currentShake++;
        }
        if (nextEmpty || nextWeak) {
          _nextError = nextEmpty
              ? 'Enter a new password.'
              : 'Needs 8+ characters, mixed case and a number.';
          _nextShake++;
        }
        if (confirmBad) {
          _confirmError = _confirm.text.isEmpty
              ? 'Confirm your new password.'
              : 'Passwords do not match.';
          _confirmShake++;
        }
        _error = null;
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.changePassword(
        currentPassword: _current.text,
        newPassword: _next.text,
        confirmPassword: _confirm.text,
      );
      if (!mounted) return;
      toastOk(context, 'Password updated.');
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not reach the server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        leading: const PressScale(child: BackButton()),
        centerTitle: true,
        title: const Text(
          'Change Password',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: AppColors.mainText,
          ),
        ),
      ),
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Reveal(duration: MotionDuration.slow, child: _hero()),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Reveal(
                    delay: MotionDuration.stagger,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _passwordField(
                          controller: _current,
                          label: 'Current password',
                          leadingIcon: Icons.lock_outline_rounded,
                          visible: _showCurrent,
                          onToggle: () =>
                              setState(() => _showCurrent = !_showCurrent),
                          shakeTrigger: _currentShake,
                          errorText: _currentError,
                        ),
                        const SizedBox(height: 12),
                        _passwordField(
                          controller: _next,
                          label: 'New password',
                          leadingIcon: Icons.key_outlined,
                          visible: _showNext,
                          onToggle: () =>
                              setState(() => _showNext = !_showNext),
                          shakeTrigger: _nextShake,
                          errorText: _nextError,
                        ),
                        _strengthIndicator(),
                        const SizedBox(height: 12),
                        _passwordField(
                          controller: _confirm,
                          label: 'Confirm new password',
                          leadingIcon: Icons.verified_user_outlined,
                          visible: _showConfirm,
                          onToggle: () =>
                              setState(() => _showConfirm = !_showConfirm),
                          shakeTrigger: _confirmShake,
                          errorText: _confirmError,
                          badge: _matchBadge(),
                          textInputAction: TextInputAction.done,
                          onSubmitted: _submit,
                        ),
                        if (_error != null) _errorBanner(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _bottomBar(),
    );
  }

  /// Edge-to-edge hero: the illustration sits directly under the app bar and
  /// the subtitle is laid over its bottom fade.
  Widget _hero() {
    // Track the SVG's 3:2 ratio so the art is never cropped on phones, with a
    // floor and ceiling so it stays a header rather than a whole screen.
    final height = (MediaQuery.sizeOf(context).width * 2 / 3)
        .clamp(220.0, 300.0)
        .toDouble();
    return ClipRect(
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            SvgPicture.asset(
              'assets/illustrations/hero_change_password.svg',
              fit: BoxFit.cover,
              excludeFromSemantics: true,
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 88,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.background.withValues(alpha: 0),
                        AppColors.background.withValues(alpha: 0.92),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const Positioned(
              left: 20,
              right: 20,
              bottom: 14,
              child: Text(
                'Choose a secure password for your account',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondaryText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One white field from the shared input theme: leading line icon, eye
  /// toggle with press feedback, and an optional trailing badge.
  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required IconData leadingIcon,
    required bool visible,
    required VoidCallback onToggle,
    required int shakeTrigger,
    String? errorText,
    Widget? badge,
    TextInputAction textInputAction = TextInputAction.next,
    VoidCallback? onSubmitted,
  }) {
    return ShakeOnError(
      trigger: shakeTrigger,
      child: TextField(
        controller: controller,
        obscureText: !visible,
        textInputAction: textInputAction,
        onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
        style: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: AppColors.mainText,
        ),
        decoration: InputDecoration(
          labelText: label,
          errorText: errorText,
          errorMaxLines: 2,
          errorStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
          prefixIcon: Icon(
            leadingIcon,
            size: 20,
            color: AppColors.secondaryText,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 44,
            minHeight: 44,
          ),
          suffixIconConstraints: const BoxConstraints(minWidth: 48),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?badge,
              PressScale(
                child: IconButton(
                  tooltip: visible ? 'Hide password' : 'Show password',
                  onPressed: onToggle,
                  icon: Icon(
                    visible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                    color: AppColors.secondaryText,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Four 6px dots plus a one-word label, both driven by the live score.
  Widget _strengthIndicator() {
    final score = _strengthScore;
    final color = _strengthColor;
    final labelColor = _next.text.isEmpty ? AppColors.secondaryText : color;
    return Padding(
      padding: const EdgeInsets.only(top: 8, left: 2),
      child: Row(
        children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            AnimatedContainer(
              duration: MotionDuration.quick,
              curve: MotionCurve.easeOut,
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < score ? color : AppColors.border,
              ),
            ),
          ],
          const SizedBox(width: 8),
          SwapText(
            _strengthLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: labelColor,
            ),
          ),
        ],
      ),
    );
  }

  /// The compact green tick that appears beside the eye once confirm matches.
  Widget _matchBadge() {
    final matches = _confirmMatches;
    return AnimatedOpacity(
      opacity: matches ? 1 : 0,
      duration: MotionDuration.quick,
      child: AnimatedScale(
        scale: matches ? 1 : 0.6,
        duration: MotionDuration.quick,
        curve: MotionCurve.bounce,
        child: const Padding(
          padding: EdgeInsets.only(left: 2),
          child: Icon(
            Icons.check_circle_rounded,
            size: 18,
            color: AppColors.success,
          ),
        ),
      ),
    );
  }

  Widget _errorBanner() {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: AppColors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _error!,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        border: const Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
            color: AppColors.mainText.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: SizedBox(
            height: 48,
            child: PressScale(
              enabled: !_busy,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.primary.withValues(
                    alpha: 0.55,
                  ),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _busy ? null : _submit,
                child: AnimatedSwitcher(
                  duration: MotionDuration.quick,
                  switchInCurve: MotionCurve.smoothOut,
                  switchOutCurve: MotionCurve.easeOut,
                  child: _busy
                      ? const SizedBox(
                          key: ValueKey('busy'),
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Row(
                          key: ValueKey('idle'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.lock_outline_rounded, size: 18),
                            SizedBox(width: 8),
                            Text(
                              'Update Password',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
