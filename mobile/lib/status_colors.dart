import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Status -> text color. Paid green, partial amber, due red, overdue red.
/// Always paired with a readable pill label, never color alone.
Color memberStatusColor(String status) {
  switch (status.toLowerCase()) {
    case 'paid':
    case 'fully paid':
      return AppColors.success;
    case 'partial':
      return AppColors.warning;
    case 'no period':
    case 'upcoming':
      return AppColors.secondaryText;
    case 'overdue':
    case 'pending':
    default:
      return AppColors.danger;
  }
}

bool isOverdueStatus(String status) => status.toLowerCase() == 'overdue';

/// Display label for a rent status. Backend values stay untouched;
/// users see "Due" instead of "Pending" or "Partial" everywhere.
String displayStatus(String status) {
  switch (status.toLowerCase()) {
    case 'pending':
    case 'partial':
      return 'Due';
    default:
      return status;
  }
}

/// True when a rent status carries a balance worth reminding about:
/// Overdue, Due/Pending or Partial. Paid and Upcoming rows never show the
/// WhatsApp reminder action.
bool canSendReminder(String status) {
  switch (status.toLowerCase()) {
    case 'overdue':
    case 'pending':
    case 'due':
    case 'partial':
      return true;
    default:
      return false;
  }
}

/// Soft pill background for a status.
Color memberStatusSoft(String status) {
  switch (status.toLowerCase()) {
    case 'paid':
    case 'fully paid':
      return AppColors.successSoft;
    case 'partial':
      return AppColors.warningSoft;
    case 'no period':
    case 'upcoming':
      return AppColors.neutralChip;
    case 'overdue':
    case 'pending':
    default:
      return AppColors.dangerSoft;
  }
}

/// Red glow used around overdue member rows.
List<BoxShadow>? memberGlow(String status) {
  if (!isOverdueStatus(status)) return null;
  return [
    BoxShadow(
      color: AppColors.danger.withValues(alpha: 0.35),
      blurRadius: 12,
      spreadRadius: 1,
    ),
  ];
}

/// Room statuses accepted by the API, in the order shown in pickers.
const List<String> roomStatuses = ['Empty', 'Occupied', 'Maintenance'];

Color roomStatusColor(String status) {
  switch (status.toLowerCase()) {
    case 'occupied':
      return AppColors.success;
    case 'maintenance':
      return AppColors.warning;
    default:
      return AppColors.secondaryText;
  }
}

Color roomStatusSoft(String status) {
  switch (status.toLowerCase()) {
    case 'occupied':
      return AppColors.successSoft;
    case 'maintenance':
      return AppColors.warningSoft;
    default:
      return AppColors.neutralChip;
  }
}

String inr(double value) {
  final rounded = value.round();
  final text = rounded.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d\d)+\d$)'),
    (m) => '${m[1]},',
  );
  return '₹$text';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// '2026-10-01T00:00:00.000Z' -> '01 Oct 2026'. Falls back to raw text.
String fmtDateIso(String iso) {
  try {
    final d = DateTime.parse(iso).toUtc();
    return '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';
  } catch (_) {
    return iso;
  }
}

/// '2026-10-01T00:00:00.000Z' -> '01 Oct'. Falls back to raw text.
String fmtDateShortIso(String iso) {
  try {
    final d = DateTime.parse(iso).toUtc();
    return '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]}';
  } catch (_) {
    return iso;
  }
}

/// DateTime -> '01 Oct'.
String fmtDateShort(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]}';

/// DateTime -> '01-10-2026', for labels that spell out what the date is.
String fmtDateNumeric(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

/// DateTime -> '1 Oct 2026', the reading form used for due dates.
String fmtDateMedium(DateTime d) =>
    '${d.day} ${_months[d.month - 1]} ${d.year}';

/// ISO datetime -> '10:13:22 PM'. Empty string when absent/unparseable.
String fmtTimeIso(String iso) {
  if (iso.isEmpty) return '';
  try {
    final d = DateTime.parse(iso).toLocal();
    final h24 = d.hour;
    final h = h24 % 12 == 0 ? 12 : h24 % 12;
    final m = d.minute.toString().padLeft(2, '0');
    final s = d.second.toString().padLeft(2, '0');
    return '$h:$m:$s ${h24 < 12 ? 'AM' : 'PM'}';
  } catch (_) {
    return '';
  }
}

/// First day of the month containing [d], as 'YYYY-MM-DD'.
String monthStart(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-01';

/// Last day of the month containing [d], as 'YYYY-MM-DD'.
String monthEnd(DateTime d) {
  final last = DateTime(d.year, d.month + 1, 0).day;
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${last.toString().padLeft(2, '0')}';
}

/// '2026-10' style label for a month.
String monthLabel(DateTime d) => '${_months[d.month - 1]} ${d.year}';
