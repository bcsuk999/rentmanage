import 'api.dart';
import 'session_cache.dart';
import 'status_colors.dart';

/// Indian rupee text with the rupee sign and lakh/crore grouping, e.g.
/// ₹1,23,456. Delegates to the app-wide formatter so receipts, cards and
/// payment lists always read the same.

String formatReceiptAmount(double value) => inr(value);

/// Sign-off shared by the reminder and receipt templates. The landlord's
/// name comes from the in-memory session, so every screen can sign messages
/// without threading the user profile through its constructors.
String _landlordName() {
  final name = '${SessionCache.currentUser?['name'] ?? ''}'.trim();
  return name.isEmpty ? 'Rent Manager' : name;
}

String _signOff() => '- ${_landlordName()} (Rent Manager)';

/// `11 Sept 2026 - 10 Oct 2026` for a rent period, degrading gracefully when
/// one or both ends are missing (older builds, provisional snapshots).
String receiptPeriodLabel(String startIso, String endIso) {
  final start = DateTime.tryParse(startIso);
  final end = DateTime.tryParse(endIso);
  if (start == null && end == null) return 'Current rent period';
  if (start == null) return 'Till ${fmtDateMedium(end!)}';
  if (end == null) return 'From ${fmtDateMedium(start)}';
  return '${fmtDateMedium(start)} – ${fmtDateMedium(end)}';
}

/// Stable, human-readable receipt number derived from a payment id, e.g.
/// `#RCP-2026-439011`. Re-sharing an old payment therefore prints the same
/// number every time, without a server round trip.
String receiptNumberFor(String paymentId, String dateIso) {
  final date = DateTime.tryParse(dateIso) ?? DateTime.now();
  final clean = paymentId.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  final suffix = clean.isEmpty
      ? '${date.millisecondsSinceEpoch % 10000}'.padLeft(4, '0')
      : clean
            .substring(clean.length - (clean.length < 6 ? clean.length : 6))
            .toUpperCase();
  return '#RCP-${date.year}-$suffix';
}

/// One line in the receipt's allocation list: how much of the payment went to
/// which rent cycle.
class ReceiptAllocation {
  const ReceiptAllocation({required this.label, required this.amount});

  final String label;
  final double amount;
}

/// '11 Dec 2026 · 04:32 PM': the payment date with its saved clock time,
/// falling back to whichever half is known.
String receiptStamp(String dateIso, String createdAtIso) {
  final date = dateIso.isEmpty ? '' : fmtDateIso(dateIso);
  // fmtTimeIso prints seconds; a receipt only needs hours and minutes.
  final clock = fmtTimeIso(createdAtIso).replaceFirst(RegExp(r':\d{2} '), ' ');
  if (date.isEmpty) return clock.isEmpty ? 'Today' : clock;
  return clock.isEmpty ? date : '$date · $clock';
}

/// Allocation lines printed on the receipt: the exact cycles a payment
/// cleared, else the overdue/current split, else one generic rent line.
List<ReceiptAllocation> receiptAllocationsFor({
  required double amount,
  List<PaymentAllocation> allocations = const [],
  double? allocOverdue,
  double? allocCurrent,
}) {
  if (allocations.isNotEmpty) {
    return [
      for (final a in allocations)
        ReceiptAllocation(
          label:
              '${receiptPeriodLabel(a.periodStartIso, a.periodEndIso)}'
              '${a.overdue ? ' · Overdue' : ''}',
          amount: a.amount,
        ),
    ];
  }
  final overdue = allocOverdue ?? 0;
  final current = allocCurrent ?? 0;
  if (overdue > 0 || current > 0) {
    return [
      if (overdue > 0) ReceiptAllocation(label: 'Overdue dues', amount: overdue),
      if (current > 0)
        ReceiptAllocation(label: 'Current rent cycle', amount: current),
    ];
  }
  return [ReceiptAllocation(label: 'Rent payment', amount: amount)];
}

/// Everything a text or branded receipt prints. [remainingBalance] is null
/// when the caller cannot know it (an old payment record), in which case the
/// line is omitted instead of printing a wrong zero.
class ReceiptData {
  const ReceiptData({
    required this.receiptNumber,
    required this.tenantName,
    required this.roomName,
    required this.amountPaid,
    required this.paymentMode,
    required this.paymentDate,
    this.note = '',
    this.remainingBalance,
    this.allocations = const [],
  });

  final String receiptNumber;
  final String tenantName;
  final String roomName;
  final double amountPaid;
  final String paymentMode;
  final String paymentDate;

  /// Free-text note saved with the payment (e.g. a UPI reference). Printed on
  /// the receipt card only when non-empty.
  final String note;
  final double? remainingBalance;

  /// Where the money went, one line per cycle. Falls back to a single
  /// 'Rent payment' line when the caller has no allocation ledger.
  final List<ReceiptAllocation> allocations;

  /// True when the tenant still owes something after this payment.
  bool get isPartial => (remainingBalance ?? 0) > 0.004;

  String get statusLabel => isPartial ? 'DUE' : 'PAID';

  /// Builds a receipt from one saved payment record (Payment Records page and
  /// the embedded member ledger). The balance after the payment is not part
  /// of the record, so that line is left out.
  factory ReceiptData.fromPayment(PaymentRecord record) => ReceiptData(
    receiptNumber: receiptNumberFor(record.id, record.dateIso),
    tenantName: record.memberName,
    roomName: record.roomNumber,
    amountPaid: record.amount,
    paymentMode: record.method,
    paymentDate: receiptStamp(record.dateIso, record.createdAtIso),
    note: record.notes.trim(),
    allocations: receiptAllocationsFor(
      amount: record.amount,
      allocations: record.allocations,
      allocOverdue: record.allocOverdue,
      allocCurrent: record.allocCurrent,
    ),
  );
}

const _ones = [
  '',
  'One',
  'Two',
  'Three',
  'Four',
  'Five',
  'Six',
  'Seven',
  'Eight',
  'Nine',
  'Ten',
  'Eleven',
  'Twelve',
  'Thirteen',
  'Fourteen',
  'Fifteen',
  'Sixteen',
  'Seventeen',
  'Eighteen',
  'Nineteen',
];

const _tens = [
  '',
  '',
  'Twenty',
  'Thirty',
  'Forty',
  'Fifty',
  'Sixty',
  'Seventy',
  'Eighty',
  'Ninety',
];

String _twoDigits(int n) {
  if (n < 20) return _ones[n];
  final tens = _tens[n ~/ 10];
  final ones = _ones[n % 10];
  return ones.isEmpty ? tens : '$tens $ones';
}

String _threeDigits(int n) {
  final hundreds = n ~/ 100;
  final rest = n % 100;
  final parts = <String>[];
  if (hundreds > 0) parts.add('${_ones[hundreds]} Hundred');
  if (rest > 0) parts.add(_twoDigits(rest));
  return parts.join(' ');
}

/// Indian numbering system words: thousand, lakh and crore.
String _indianWords(int n) {
  if (n == 0) return 'Zero';
  final crore = n ~/ 10000000;
  final lakh = (n ~/ 100000) % 100;
  final thousand = (n ~/ 1000) % 100;
  final rest = n % 1000;
  final parts = <String>[];
  if (crore > 0) parts.add('${_indianWords(crore)} Crore');
  if (lakh > 0) parts.add('${_twoDigits(lakh)} Lakh');
  if (thousand > 0) parts.add('${_twoDigits(thousand)} Thousand');
  if (rest > 0) parts.add(_threeDigits(rest));
  return parts.join(' ');
}

/// `₹12,500` printed as `Twelve Thousand Five Hundred Rupees Only`, the line
/// professional receipts carry under the amount in figures.
String amountInWords(double value) {
  if (value <= 0) return 'Zero Rupees Only';
  final rupees = value.floor();
  final paise = ((value - rupees) * 100).round();
  final buffer = StringBuffer(_indianWords(rupees));
  buffer.write(rupees == 1 ? ' Rupee' : ' Rupees');
  if (paise > 0) {
    buffer.write(
      ' and ${_indianWords(paise)} ${paise == 1 ? 'Paisa' : 'Paise'}',
    );
  }
  buffer.write(' Only');
  return buffer.toString();
}

/// The polite reminder sent from the Overdue tab, Room Details and Member
/// Details.
String buildRentReminderMessage({
  required String tenantName,
  required String roomName,
  required String rentPeriod,
  required double pendingAmount,
  required String dueDate,
}) {
  return 'Hello *$tenantName*\n'
      '\n'
      'A gentle reminder that your rent for *Room $roomName* ($rentPeriod) is due.\n'
      '\n'
      '• *Amount due:* ${inr(pendingAmount)}\n'
      '• *Due date:* $dueDate\n'
      '\n'
      'Kindly complete the payment and share a confirmation. Thank you!\n'
      '${_signOff()}';
}
