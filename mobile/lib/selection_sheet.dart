import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'motion.dart';

/// Keeps the picker from shrinking to a tiny strip when it only has a few
/// options, so it always reads as a proper selection sheet.
const double _minSelectionSheetHeight = 260;

/// One row in [showSelectionSheet].
class SelectionOption<T> {
  const SelectionOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.subtitleColor,
    this.inlineText,
    this.inlineTextColor,
    this.leadingIcon,
    this.leadingIconColor,
    this.leadingWidget,
    this.selected = false,
  });

  final T value;
  final String label;
  final String? subtitle;
  final Color? subtitleColor;

  /// Extra text shown right after [label] as `label: inlineText`.
  final String? inlineText;
  final Color? inlineTextColor;

  /// Optional icon before [label] in the option row.
  final IconData? leadingIcon;
  final Color? leadingIconColor;

  /// Optional custom leading widget (e.g. a glass asset) that takes the place
  /// of [leadingIcon] when present.
  final Widget? leadingWidget;
  final bool selected;
}

/// Dotted rule between the sheet heading and its options.
class DottedDivider extends StatelessWidget {
  const DottedDivider({super.key, this.color = AppColors.border});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 1,
      child: CustomPaint(painter: _DottedDividerPainter(color: color)),
    );
  }
}

class _DottedDividerPainter extends CustomPainter {
  const _DottedDividerPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const dash = 3.0;
    const gap = 3.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += dash + gap) {
      final end = (x + dash).clamp(0.0, size.width).toDouble();
      canvas.drawLine(Offset(x, 0.5), Offset(end, 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DottedDividerPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Card-style trigger shared by the payment filters and the payment drawer.
///
/// The styling is the one used by the Method card on Payment Records: a small
/// icon above a centred, bold value with a highlighted border when active.
class SelectionCard extends StatelessWidget {
  const SelectionCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.active = false,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: active ? AppColors.primary : AppColors.border,
          width: active ? 1.4 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 13,
                    color: active ? AppColors.primary : AppColors.secondaryText,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 10,
                        color: AppColors.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Align(
                alignment: Alignment.center,
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: active ? AppColors.primary : AppColors.mainText,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tappable field styled like the payment drawer's Method field: the current
/// value with a down arrow that opens a [showSelectionSheet] picker.
class SelectionField extends StatelessWidget {
  const SelectionField({
    super.key,
    required this.value,
    required this.onTap,
    this.labelText,
    this.prefixIcon,
    this.placeholder = false,
  });

  final String value;
  final VoidCallback? onTap;
  final String? labelText;
  final Widget? prefixIcon;

  /// Dims the value when nothing has been picked yet.
  final bool placeholder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PressScale(
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: labelText,
            prefixIcon: prefixIcon,
            suffixIcon: const Icon(Icons.keyboard_arrow_down),
            enabled: onTap != null,
          ),
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: placeholder
                ? theme.textTheme.bodyLarge?.copyWith(
                    color: AppColors.secondaryText,
                  )
                : theme.textTheme.bodyLarge,
          ),
        ),
      ),
    );
  }
}

/// Bottom-sheet picker with the same surface as the Payment Records method
/// filter: drag handle, bold title, dense option rows and a check on the
/// current selection.
Future<T?> showSelectionSheet<T>({
  required BuildContext context,
  required String title,
  required List<SelectionOption<T>> options,
}) {
  return showModalBottomSheet<T>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      return SafeArea(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: _minSelectionSheetHeight,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Center(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Divider(height: 1, thickness: 1),
              const SizedBox(height: 4),
              Flexible(
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: options.length,
                  separatorBuilder: (_, _) => const DottedDivider(),
                  itemBuilder: (_, index) {
                    final option = options[index];
                    final labelStyle = TextStyle(
                      fontWeight: option.selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: option.selected
                          ? AppColors.primary
                          : AppColors.mainText,
                    );
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      title:
                          option.inlineText == null &&
                              option.leadingIcon == null &&
                              option.leadingWidget == null
                          ? Text(
                              option.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: labelStyle,
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (option.leadingWidget != null) ...[
                                  option.leadingWidget!,
                                  const SizedBox(width: 10),
                                ] else if (option.leadingIcon != null) ...[
                                  Icon(
                                    option.leadingIcon,
                                    size: 20,
                                    color:
                                        option.leadingIconColor ??
                                        AppColors.secondaryText,
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                Flexible(
                                  child: Text(
                                    option.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: labelStyle,
                                  ),
                                ),
                                if (option.inlineText != null)
                                  Text(
                                    ': ${option.inlineText!}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color:
                                          option.inlineTextColor ??
                                          AppColors.secondaryText,
                                    ),
                                  ),
                              ],
                            ),
                      subtitle: option.subtitle == null
                          ? null
                          : Text(
                              option.subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color:
                                    option.subtitleColor ??
                                    AppColors.secondaryText,
                              ),
                            ),
                      trailing: option.selected
                          ? const Icon(
                              Icons.check_circle,
                              color: AppColors.primary,
                              size: 20,
                            )
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(option.value),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}
