import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'app_theme.dart';
import 'glass_asset.dart';
import 'motion.dart';
import 'receipt_formatter.dart';
import 'status_colors.dart';
import 'whatsapp_service.dart';
import 'widgets.dart';

/// Opens the branded receipt card as an image preview, ready to share.
Future<void> sharePaymentReceipt(
  BuildContext context, {
  required ReceiptData data,
}) {
  return showReceiptPreviewSheet(context, data: data);
}

/// Opens the branded receipt preview with its share button.
Future<void> showReceiptPreviewSheet(
  BuildContext context, {
  required ReceiptData data,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ReceiptPreviewSheet(data: data),
  );
}

class _ReceiptPreviewSheet extends StatefulWidget {
  const _ReceiptPreviewSheet({required this.data});

  final ReceiptData data;

  @override
  State<_ReceiptPreviewSheet> createState() => _ReceiptPreviewSheetState();
}

class _ReceiptPreviewSheetState extends State<_ReceiptPreviewSheet> {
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
      final fileStem = widget.data.receiptNumber
          .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_|_$'), '');
      await WhatsAppService.shareReceiptImage(
        pngBytes: bytes.buffer.asUint8List(),
        fileName: 'rent_receipt_$fileStem.png',
        caption:
            'Rent receipt ${widget.data.receiptNumber} · '
            '${widget.data.tenantName} · ${inr(widget.data.amountPaid)}',
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Could not share the receipt image. Please try again.',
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
              'Receipt preview',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Shared as a high-resolution image',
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
                    child: RepaintBoundary(
                      key: _boundaryKey,
                      child: ReceiptCardWidget(data: widget.data),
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
                      : const GlassAsset(
                          GlassAssets.whatsappShare,
                          size: 24,
                        ),
                  label: const Text('Share receipt image'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fixed-width branded rent receipt, designed to be captured as a PNG and
/// shared on WhatsApp.
///
/// PhonePe-style layout: brand header, receipt number and date with time, a
/// coloured amount in figures and words, tenant/property/payment-method
/// details (plus the payment note when one was saved), the rent allocation
/// ledger and the balance after payment.
class ReceiptCardWidget extends StatelessWidget {
  const ReceiptCardWidget({super.key, required this.data});

  final ReceiptData data;

  /// Logical width of the card. Fixed so the captured image looks the same on
  /// every phone, independent of the screen it was rendered on.
  static const double width = 360;

  String get _tenantLabel {
    final name = data.tenantName.trim();
    return name.isEmpty ? 'Tenant' : name;
  }

  String get _roomLabel {
    final room = data.roomName.trim();
    return room.isEmpty ? 'Rent' : 'Room $room';
  }

  Widget _headerLabel(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 8,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
      color: Colors.white.withValues(alpha: 0.68),
    ),
  );

  Widget _headerValue(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      color: Colors.white,
    ),
  );

  Widget _info(
    String title,
    String text, {
    bool alignEnd = false,
    int maxLines = 2,
  }) {
    final alignment = alignEnd
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final textAlign = alignEnd ? TextAlign.right : TextAlign.left;
    return Column(
      crossAxisAlignment: alignment,
      children: [
        Text(
          title,
          textAlign: textAlign,
          style: const TextStyle(
            fontSize: 8.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.9,
            color: AppColors.secondaryText,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          text,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            height: 1.3,
            color: AppColors.mainText,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final paid = !data.isPartial;
    final accent = paid ? AppColors.success : AppColors.warning;
    final accentSoft = paid ? AppColors.successSoft : AppColors.warningSoft;
    final balance = data.remainingBalance;

    return Container(
      width: width,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Brand header: app mark, title and payment status.
          Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.primary, AppColors.primaryPressed],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const GlassAsset(GlassAssets.receiptRupee, size: 32),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'PAYMENT RECEIPT',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.all(Radius.circular(999)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            paid
                                ? Icons.verified_rounded
                                : Icons.schedule_rounded,
                            size: 12,
                            color: accent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            data.statusLabel,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _headerLabel('RECEIPT NO.'),
                          const SizedBox(height: 3),
                          _headerValue(data.receiptNumber),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _headerLabel('PAID ON'),
                        const SizedBox(height: 3),
                        _headerValue(data.paymentDate),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Hero: a status mark, the amount in the receipt's accent colour and
          // the amount written out in words.
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: accentSoft,
                    shape: BoxShape.circle,
                    border: Border.all(color: accent.withValues(alpha: 0.35)),
                  ),
                  child: Icon(
                    paid ? Icons.check_rounded : Icons.schedule_rounded,
                    color: accent,
                    size: 26,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  paid ? 'Payment Successful' : 'Payment Recorded',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'AMOUNT RECEIVED',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    color: AppColors.secondaryText,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  inr(data.amountPaid),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    color: accent,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  amountInWords(data.amountPaid),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 10,
                    height: 1.35,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          // Structured payment facts.
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              border: Border(
                top: BorderSide(color: AppColors.border),
                bottom: BorderSide(color: AppColors.border),
              ),
            ),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _info('RECEIVED FROM', _tenantLabel)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _info('PROPERTY', _roomLabel, alignEnd: true),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _info('PAYMENT MODE', data.paymentMode)),
                    if (data.note.isNotEmpty) ...[
                      const SizedBox(width: 16),
                      Expanded(
                        child: _info(
                          'REMARK',
                          data.note,
                          alignEnd: true,
                          maxLines: 4,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          // Where the money went, cycle by cycle.
          if (data.allocations.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'RENT ALLOCATION',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                        color: AppColors.secondaryText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (var i = 0; i < data.allocations.length; i++) ...[
                      if (i > 0) const SizedBox(height: 5),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              data.allocations[i].label,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.mainText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            inr(data.allocations[i].amount),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: AppColors.mainText,
                              fontFeatures: [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          // Balance after this payment, omitted when it cannot be known.
          if (balance != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: accentSoft,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.28)),
                ),
                child: Row(
                  children: [
                    Icon(
                      paid
                          ? Icons.check_circle_outline
                          : Icons.account_balance_wallet_outlined,
                      size: 16,
                      color: accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        paid
                            ? 'Rent fully paid for this period'
                            : 'Balance due after this payment',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.mainText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      inr(balance),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: accent,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // Footer.
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
            decoration: const BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(18)),
            ),
            child: const Column(
              children: [
                Text(
                  'Generated via Rent Manager',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondaryText,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Keep this receipt for your records.',
                  style: TextStyle(
                    fontSize: 8.5,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Exposed for tests: the raw PNG of a receipt card, without the sheet.
Future<Uint8List?> captureReceiptPng(
  RenderRepaintBoundary boundary, {
  double pixelRatio = 3,
}) async {
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
