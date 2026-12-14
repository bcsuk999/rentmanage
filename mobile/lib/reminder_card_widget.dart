import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'app_theme.dart';
import 'glass_asset.dart';
import 'motion.dart';
import 'status_colors.dart';
import 'whatsapp_service.dart';
import 'widgets.dart';

/// Everything the reminder image and its WhatsApp caption need.
class ReminderData {
  const ReminderData({
    required this.tenantName,
    required this.roomName,
    required this.totalDue,
    required this.message,
    this.phone,
  });

  final String tenantName;
  final String roomName;
  final double totalDue;

  /// The full reminder text, shared as the image's caption.
  final String message;

  /// Tenant's saved mobile, used to open their WhatsApp chat directly.
  final String? phone;
}

/// Opens the branded reminder image preview, with its share action.
Future<void> showRentReminderSheet(
  BuildContext context, {
  required ReminderData data,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ReminderPreviewSheet(data: data),
  );
}

class _ReminderPreviewSheet extends StatefulWidget {
  const _ReminderPreviewSheet({required this.data});

  final ReminderData data;

  @override
  State<_ReminderPreviewSheet> createState() => _ReminderPreviewSheetState();
}

class _ReminderPreviewSheetState extends State<_ReminderPreviewSheet> {
  final _boundaryKey = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    if (_busy) return;
    // Capture before setState rebuilds the sheet: toImage asserts that the
    // boundary does not need another paint.
    final boundary =
        _boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) return;
    setState(() => _busy = true);
    try {
      final image = await boundary.toImage(pixelRatio: 3);
      final ByteData? bytes;
      try {
        bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (bytes == null) return;
      final cleanName = widget.data.tenantName
          .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_|_$'), '');
      final stem = cleanName.isEmpty ? 'tenant' : cleanName.toLowerCase();
      final fileName = 'rent_reminder_$stem.png';
      final pngBytes = bytes.buffer.asUint8List();
      // Prefer opening the tenant's chat with the image attached; WhatsApp
      // only does that for numbers that already have a chat, so fall back to
      // the system share sheet (where WhatsApp is a target) otherwise.
      final sentToChat = await WhatsAppService.shareImageToWhatsAppChat(
        rawPhone: widget.data.phone,
        pngBytes: pngBytes,
        fileName: fileName,
        caption: widget.data.message,
      );
      if (!sentToChat) {
        await WhatsAppService.shareImageWithText(
          pngBytes: pngBytes,
          fileName: fileName,
          caption: widget.data.message,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Could not share the reminder image. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.dividerColor,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Reminder preview',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Image and message shared together',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: RepaintBoundary(
                        key: _boundaryKey,
                        child: ReminderCardWidget(data: widget.data),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: PressScale(
                enabled: !_busy,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _share,
                  icon: _busy
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const GlassAsset(GlassAssets.whatsappShare, size: 24),
                  label: const Text('Share reminder'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fixed-size themed reminder card, designed to be captured as a landscape
/// PNG and shared on WhatsApp with the reminder message as its caption.
class ReminderCardWidget extends StatelessWidget {
  const ReminderCardWidget({super.key, required this.data});

  final ReminderData data;

  /// Logical size of the image. Fixed so the captured rectangle looks the
  /// same on every phone, independent of the screen it was rendered on.
  static const double width = 480;
  static const double height = 250;

  String get _tenantLabel {
    final name = data.tenantName.trim();
    return name.isEmpty ? 'Tenant' : name;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.background, Color(0xFFEDE9FE)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -80,
            right: -60,
            child: _Glow(
              size: 230,
              color: AppColors.primary.withValues(alpha: 0.16),
            ),
          ),
          Positioned(
            bottom: -90,
            left: -70,
            child: _Glow(
              size: 220,
              color: AppColors.sky.withValues(alpha: 0.10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 24, 26, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                const Text(
                  'TOTAL DUE',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.4,
                    color: AppColors.secondaryText,
                  ),
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    inr(data.totalDue),
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 66,
                      fontWeight: FontWeight.w800,
                      height: 1,
                      color: AppColors.danger,
                      fontFeatures: [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Container(
                    width: 46,
                    height: 3,
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const Spacer(),
                Text.rich(
                  TextSpan(
                    text: 'Rent due for ',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: AppColors.secondaryText,
                    ),
                    children: [
                      TextSpan(
                        text: _tenantLabel,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Soft circular wash used behind the card content.
class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
