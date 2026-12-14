import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'glass_asset.dart';
import 'motion.dart';

/// A single label/value row on a success screen.
class SuccessDetail {
  const SuccessDetail({
    required this.label,
    required this.value,
    this.icon,
    this.iconColor,
    this.valueColor,
  });

  final String label;
  final String value;
  final IconData? icon;

  /// Optional tint for the leading icon and the value, used to mark a status
  /// row (for example a green check for a completed KYC).
  final Color? iconColor;
  final Color? valueColor;
}

/// One filled primary action, outlined secondary actions, and a text-only way
/// out — with the same styling on every success screen.
enum SuccessActionStyle { filled, outlined, text }

class SuccessAction {
  const SuccessAction({
    required this.label,
    this.icon,
    this.iconWidget,
    required this.onPressed,
    this.style = SuccessActionStyle.outlined,
  }) : assert(icon != null || iconWidget != null);

  final String label;
  final IconData? icon;

  /// Optional custom leading widget, such as the WhatsApp brand logo, that
  /// replaces [icon] when present.
  final Widget? iconWidget;
  final VoidCallback onPressed;
  final SuccessActionStyle style;
}

/// Compact confirmation layout: the glass check sits first, then the outcome,
/// a one-line next step and the details card fade in. Everything is sized to
/// stay within the viewport; no scrolling on a normal phone screen.
class SuccessView extends StatelessWidget {
  const SuccessView({
    super.key,
    required this.title,
    required this.message,
    required this.details,
    this.detailsTitle = 'Details',
    this.nextStep,
    this.heroAsset = GlassAssets.successTick,
    this.heroSize = 72,
  });

  final String title;
  final String message;
  final List<SuccessDetail> details;
  final String detailsTitle;
  final String? nextStep;

  /// Confirmation mark. Every screen uses the glass success tick; the Add Room
  /// screen swaps in the glass room key.
  final String heroAsset;
  final double heroSize;

  @override
  Widget build(BuildContext context) {
    // The panel is centred above the sticky action bar, so measure the space
    // that is actually left instead of an unbounded scroll viewport.
    final available = MediaQuery.sizeOf(context).height - 150;
    final showNext = nextStep != null && available >= 470;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Semantics(
            label: 'Success',
            container: true,
            child: GlassAsset(heroAsset, size: heroSize),
          ),
        ),
        const SizedBox(height: 6),
        _reveal(
          context,
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.mainText,
              ),
            ),
          ),
          const Duration(milliseconds: 450),
        ),
        const SizedBox(height: 4),
        _reveal(
          context,
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.3,
              color: AppColors.secondaryText,
            ),
          ),
          const Duration(milliseconds: 550),
        ),
        if (showNext) ...[
          const SizedBox(height: 10),
          _reveal(
            context,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 15,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Next: $nextStep',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.3,
                      color: AppColors.secondaryText,
                    ),
                  ),
                ),
              ],
            ),
            const Duration(milliseconds: 650),
          ),
        ],
        const SizedBox(height: 12),
        if (details.isNotEmpty)
          _reveal(
            context,
            Card(
              surfaceTintColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      detailsTitle,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: AppColors.secondaryText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (var i = 0; i < details.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, color: AppColors.border),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            if (details[i].icon != null) ...[
                              Icon(
                                details[i].icon,
                                size: 15,
                                color:
                                    details[i].iconColor ?? AppColors.primary,
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                details[i].label,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.secondaryText,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 150),
                              child: Text(
                                details[i].value,
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      details[i].valueColor ??
                                      AppColors.mainText,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Duration(milliseconds: 750),
          ),
      ],
    );
  }

  /// Reduced-motion users get the content immediately, without the stagger.
  Widget _reveal(BuildContext context, Widget child, Duration delay) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return Reveal(delay: delay, child: child);
  }
}

/// All actions sit in one compact row at the bottom: the primary gets a
/// slightly wider share, then the outlined and text actions.
class SuccessActions extends StatelessWidget {
  const SuccessActions({super.key, required this.actions});

  final List<SuccessAction> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [
          BoxShadow(
            color: AppColors.mainText.withValues(alpha: 0.12),
            blurRadius: 18,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: SizedBox(
            height: 48,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    flex: actions[i].style == SuccessActionStyle.filled ? 3 : 2,
                    child: _SuccessButton(action: actions[i]),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-page confirmation shell used by every saved form: no title bar, a
/// floating back arrow at the top-left, compact content and one action row
/// pinned to the bottom.
class SuccessScreen extends StatelessWidget {
  const SuccessScreen({
    super.key,
    required this.title,
    required this.message,
    required this.details,
    required this.actions,
    required this.onBack,
    this.detailsTitle = 'Details',
    this.nextStep,
    this.heroAsset = GlassAssets.successTick,
    this.heroSize = 72,
  });

  final String title;
  final String message;
  final List<SuccessDetail> details;
  final List<SuccessAction> actions;
  final VoidCallback onBack;
  final String detailsTitle;
  final String? nextStep;
  final String heroAsset;
  final double heroSize;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Centred white panel: it floats above the action bar with a soft
          // bottom shadow so the confirmation reads as one focused card.
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(16, 52, 16, 16),
                          padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(32),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.mainText.withValues(
                                  alpha: 0.10,
                                ),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: SuccessView(
                            title: title,
                            message: message,
                            details: details,
                            detailsTitle: detailsTitle,
                            nextStep: nextStep,
                            heroAsset: heroAsset,
                            heroSize: heroSize,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          // Back arrow keeps the same inset as the panel, with a circular
          // white surface so it stays legible over any content.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 0, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: PressScale(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.mainText.withValues(alpha: 0.12),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: IconButton(
                        tooltip: 'Back',
                        icon: const Icon(Icons.arrow_back),
                        onPressed: onBack,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SuccessActions(actions: actions),
    );
  }
}

class _SuccessButton extends StatelessWidget {
  const _SuccessButton({required this.action});

  final SuccessAction action;

  Widget _icon(double size) =>
      action.iconWidget ?? Icon(action.icon, size: size);

  /// Same frosted pill language as the payment actions elsewhere in the app:
  /// a tinted surface, a hairline border and the existing icon beside the
  /// label.
  Widget _pill({
    required Color foreground,
    required Color background,
    required Color border,
    required double fontSize,
  }) {
    return PressScale(
      child: GestureDetector(
        onTap: action.onPressed,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme.merge(
                data: IconThemeData(color: foreground),
                child: _icon(15),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  action.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (action.style) {
      case SuccessActionStyle.filled:
        return _pill(
          foreground: AppColors.primary,
          background: AppColors.primarySoft,
          border: AppColors.primaryBorder,
          fontSize: 12,
        );
      case SuccessActionStyle.outlined:
        return _pill(
          foreground: AppColors.mainText,
          background: AppColors.card,
          border: AppColors.border,
          fontSize: 11.5,
        );
      case SuccessActionStyle.text:
        return PressScale(
          child: TextButton.icon(
            onPressed: action.onPressed,
            icon: _icon(14),
            label: Text(
              action.label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                decoration: TextDecoration.underline,
                decorationThickness: 1.2,
              ),
            ),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.secondaryText,
              padding: const EdgeInsets.symmetric(horizontal: 2),
            ),
          ),
        );
    }
  }
}
