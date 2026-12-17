import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'glass_asset.dart';
import 'motion.dart';

/// Confirmation dialog for deleting one payment, built as the "tinted top
/// band" variant: a soft red header with an overlapping glass trash badge,
/// the amount/member pill and two equal-width actions.
class DeletePaymentDialog extends StatefulWidget {
  const DeletePaymentDialog({
    super.key,
    required this.amountFormatted,
    required this.memberName,
    this.onConfirm,
  });

  /// Amount already formatted for display, e.g. `₹8,000`.
  final String amountFormatted;
  final String memberName;

  /// When given, the Delete button awaits it with a spinner and keeps the
  /// dialog open (showing the error) if it throws. When null, Delete simply
  /// pops `true` and the caller performs the work.
  final Future<void> Function()? onConfirm;

  @override
  State<DeletePaymentDialog> createState() => _DeletePaymentDialogState();
}

class _DeletePaymentDialogState extends State<DeletePaymentDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    final run = widget.onConfirm;
    if (run == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await run();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not delete the payment. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = reduceMotionOf(context);
    final pressDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 100);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Material(
            color: AppColors.card,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: AppColors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _header(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 36, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Text(
                        'Delete Payment?',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.mainText,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _contextPill(),
                      const SizedBox(height: 8),
                      const Text(
                        'This action cannot be undone.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.secondaryText,
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: PressScale(
                              duration: pressDuration,
                              child: _cancelButton(),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: PressScale(
                              duration: pressDuration,
                              enabled: !_busy,
                              child: _deleteButton(),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Soft red band with a curved bottom edge and the glass trash badge
  /// overlapping it by half its height.
  Widget _header() {
    return SizedBox(
      height: 76,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          const Positioned.fill(
            child: ClipPath(
              clipper: _TintedBandClipper(),
              child: ColoredBox(color: AppColors.dangerSoft),
            ),
          ),
          Positioned(
            bottom: -26,
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.20),
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.danger.withValues(alpha: 0.18),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: Container(
                    color: Colors.white.withValues(alpha: 0.78),
                    child: const Center(
                      child: GlassAsset(ActionAssets.delete, size: 34),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Compact neutral pill: red amount, then the member name.
  Widget _contextPill() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.neutralChip,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: widget.amountFormatted,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
            TextSpan(
              text: ' · ${widget.memberName}',
              style: const TextStyle(
                color: AppColors.mainText,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _cancelButton() {
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _busy ? null : () => Navigator.pop(context, false),
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: const SizedBox(
          height: 44,
          child: Center(
            child: Text(
              'Cancel',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.mainText,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _deleteButton() {
    return Material(
      color: AppColors.danger,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _busy ? null : _confirm,
        borderRadius: BorderRadius.circular(12),
        splashFactory: NoSplash.splashFactory,
        // The only colour feedback: the pressed state darkens the fill.
        highlightColor: const Color(0xFFB91C1C),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: SizedBox(
          height: 44,
          child: Center(
            child: _busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Delete',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Subtle downward curve on the bottom edge of the tinted band.
class _TintedBandClipper extends CustomClipper<Path> {
  const _TintedBandClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..lineTo(0, size.height - 12)
      ..quadraticBezierTo(
        size.width / 2,
        size.height + 12,
        size.width,
        size.height - 12,
      )
      ..lineTo(size.width, 0)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// Shows [DeletePaymentDialog] over a blurred, dimmed backdrop.
/// Returns true only when the user confirmed.
Future<bool> showDeletePaymentDialog(
  BuildContext context, {
  required String amountFormatted,
  required String memberName,
  Future<void> Function()? onConfirm,
}) async {
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.18),
    transitionDuration: MotionDuration.fast,
    pageBuilder: (_, _, _) => BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
      child: DeletePaymentDialog(
        amountFormatted: amountFormatted,
        memberName: memberName,
        onConfirm: onConfirm,
      ),
    ),
    transitionBuilder: (dialogContext, animation, _, child) {
      if (reduceMotionOf(dialogContext)) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: MotionCurve.smoothOut,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
  return result ?? false;
}
