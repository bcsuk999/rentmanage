import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'export_service.dart';
import 'glass_asset.dart';
import 'member_detail_page.dart';
import 'motion.dart';
import 'payment_drawer.dart';
import 'payment_history_page.dart';
import 'receipt_formatter.dart';
import 'reminder_card_widget.dart';
import 'status_colors.dart';
import 'whatsapp_service.dart';
import 'widgets.dart';

/// Days since the member's earliest overdue period ended.
int overdueDays(OverdueMember m) {
  DateTime? earliest;
  for (final p in m.periods) {
    final end = p.end;
    if (end == null) continue;
    if (earliest == null || end.isBefore(earliest)) earliest = end;
  }
  if (earliest == null) return 0;
  final now = DateTime.now();
  final days = now
      .difference(DateTime(earliest.year, earliest.month, earliest.day))
      .inDays;
  return days < 0 ? 0 : days;
}

/// The same bucket rule used by the filter chips and the downloadable report.
bool overdueMemberInBucket(OverdueMember m, String bucket) {
  final days = overdueDays(m);
  return switch (bucket) {
    '1–7 days' => days >= 1 && days <= 7,
    '8–30 days' => days >= 8 && days <= 30,
    '30+ days' => days > 30,
    _ => true,
  };
}

/// One line per overdue period, e.g. `₹5,000 [11 Sept 2026 - 10 Oct 2026]`.
String overduePeriodCell(OverdueMember m) {
  final lines = <String>[];
  for (final p in m.periods) {
    final start = p.start == null ? '' : exportDayMonthYear(p.start!);
    final end = p.end == null ? '' : exportDayMonthYear(p.end!);
    final range = switch ((start.isEmpty, end.isEmpty)) {
      (true, true) => '',
      (true, false) => end,
      (false, true) => start,
      (false, false) => '$start - $end',
    };
    final amount = inr(p.pending);
    lines.add(range.isEmpty ? amount : '$amount [$range]');
  }
  return lines.join('\n');
}

/// Builds the overdue report for the currently selected days-overdue bucket.
ExportTable buildOverdueExportTable(OverdueReport report, String bucket) {
  final members =
      report.members.where((m) => overdueMemberInBucket(m, bucket)).toList()
        // The API does not guarantee members arrive grouped by room. Sorting
        // here keeps one room's members adjacent so the room cell can span them
        // instead of repeating the same name down the report.
        ..sort((a, b) {
          final byRoom = a.roomNumber.trim().toLowerCase().compareTo(
            b.roomNumber.trim().toLowerCase(),
          );
          if (byRoom != 0) return byRoom;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
  final rows = <List<String>>[];
  final roomKeys = <String>[];

  String roomLabel(String value) => value.trim().isEmpty ? '[ empty ]' : value;
  for (final m in members) {
    rows.add(<String>[
      roomLabel(m.roomNumber),
      m.name,
      m.mobile,
      '${overdueDays(m)}',
      overduePeriodCell(m),
      m.currentPending.toStringAsFixed(0),
      (m.totalOverdue + m.currentPending).toStringAsFixed(0),
    ]);
    roomKeys.add('room:${m.roomNumber.trim()}');
  }

  // One room cell spans every overdue member in that room.
  final spans = <ExportCellSpan>[];
  var start = 0;
  while (start < roomKeys.length) {
    var end = start + 1;
    while (end < roomKeys.length && roomKeys[end] == roomKeys[start]) {
      end++;
    }
    if (end - start > 1) {
      spans.add(ExportCellSpan(row: start, column: 0, rowSpan: end - start));
      for (var i = start + 1; i < end; i++) {
        rows[i][0] = '';
      }
    }
    start = end;
  }
  final currentDue = members.fold<double>(
    0,
    (sum, m) => sum + m.currentPending,
  );
  final totalOverdue = members.fold<double>(
    0,
    (sum, m) => sum + m.totalOverdue,
  );

  return ExportTable(
    title: 'Overdue Report',
    fileNamePrefix: 'overdue',
    headers: const [
      'Room',
      'Member',
      'Phone',
      'Days overdue',
      'Overdue',
      'Current due',
      'Total due',
    ],
    rows: rows,
    meta: [
      'Generated: ${exportDateTime(DateTime.now())}',
      'Bucket: $bucket',
      if (members.length != report.members.length)
        'Showing ${members.length} of ${report.members.length} overdue members',
    ],
    summary: {
      'Members': '${members.length}',
      'Periods': '${members.fold<int>(0, (sum, m) => sum + m.periods.length)}',
      'Current due': inr(currentDue),
      'Overdue': inr(totalOverdue),
    },
    moneyColumns: const {5, 6},
    columnWeights: const {
      0: 1.0,
      1: 1.3,
      2: 1.3,
      3: 1.1,
      4: 3.5,
      5: 1.1,
      6: 1.2,
    },
    spans: spans,
  );
}

/// Overdue tab: red summary, days-overdue buckets, per-period quick payment.
class OverduePage extends StatefulWidget {
  const OverduePage({
    super.key,
    required this.api,
    required this.isAdmin,
    required this.onAuthExpired,
    this.initialReport,
  });

  final ApiClient api;
  final bool isAdmin;
  final VoidCallback onAuthExpired;

  /// Overdue report derived from the room list snapshot. The overdue tab reuses
  /// this instead of calling `/api/overdue` separately.
  final OverdueReport? initialReport;

  @override
  State<OverduePage> createState() => OverduePageState();
}

class OverduePageState extends State<OverduePage> {
  OverdueReport? _report;
  Object? _error;
  bool _loading = false;
  String _bucket = 'All';

  /// Guards against overlapping fetches (silent refresh on top of a pull).
  bool _inFlight = false;
  bool _refreshAfterCurrentLoad = false;

  /// Prevents a second reminder while the first is still loading or open.
  bool _reminderBusy = false;

  /// Re-fetches in the background when the tab is revisited. Silent by design:
  /// the report already on screen stays visible and is swapped in place. Since
  /// the report is derived from the room list, this re-displays the latest
  /// snapshot passed in as [initialReport].
  Future<void> refreshSilently() async {
    await _load();
  }

  @override
  void initState() {
    super.initState();
    _report = widget.initialReport;
    // Skeleton only when there is nothing cached to show yet.
    _loading = _report == null;
    globalConnectionRestored.addListener(_onConnectionRestored);
    _load();
  }

  /// The report is passed in as [initialReport] and can change when the room
  /// list (its source) is re-fetched. Because state is preserved with a
  /// [GlobalKey], pick up a new snapshot whenever it arrives so the overdue
  /// tab never stays blank after the rooms load.
  @override
  void didUpdateWidget(OverduePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialReport != oldWidget.initialReport) {
      _report = widget.initialReport;
      _loading = _report == null;
      _error = null;
      if (mounted) _load();
    }
  }

  @override
  void dispose() {
    globalConnectionRestored.removeListener(_onConnectionRestored);
    super.dispose();
  }

  void _onConnectionRestored() {
    if (!mounted) return;
    if (_inFlight) {
      _refreshAfterCurrentLoad = true;
      return;
    }
    _load();
  }

  /// No separate endpoint is called: the report is derived from the room list
  /// and passed in as [initialReport].
  Future<OverdueReport?> _fetch() async => widget.initialReport;

  /// Fetches fresh data. When a report is already on screen this is silent:
  /// no skeleton, no spinner, just an in-place swap once the data arrives.
  Future<bool> _load() async {
    if (_inFlight) return false;
    _inFlight = true;
    if (_report == null && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final report = await _fetch();
      if (!mounted) return false;
      setState(() {
        _report = report;
        _loading = false;
        _error = null;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      if (e is ApiException && e.statusCode == 401) {
        return false; // signed out above
      }
      setState(() {
        _loading = false;
        if (_report == null) _error = e;
      });
      if (_report != null && (e is! ApiException || e.statusCode != null)) {
        toastError(
          context,
          e is ApiException ? e.message : 'Unable to refresh the overdue list.',
        );
      }
      return false;
    } finally {
      _inFlight = false;
      if (_refreshAfterCurrentLoad && mounted) {
        _refreshAfterCurrentLoad = false;
        _load();
      }
    }
  }

  Future<void> _retry() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    await _load();
  }

  /// Shared with the export builder so the list and the file agree.
  int _daysOverdue(OverdueMember m) => overdueDays(m);

  bool _inBucket(OverdueMember m) => overdueMemberInBucket(m, _bucket);

  /// Used by the overdue tab's export button in the parent app bar.
  Future<ExportTable> buildExportTable() async {
    final report = _report ?? widget.initialReport;
    if (report == null) {
      throw const ExportFailure('Overdue report is not loaded yet.');
    }
    return buildOverdueExportTable(report, _bucket);
  }

  /// Opens the payment drawer for one member. [periodId] pre-selects a rent
  /// period when the card's Record pill was tapped; without it the drawer
  /// picks the member's outstanding cycle itself (the footer Pay pill).
  Future<void> _openPayment(OverdueMember m, {String? periodId}) async {
    final recorded = await showPaymentDrawer(
      context,
      api: widget.api,
      roomNumber: m.roomNumber,
      memberId: m.memberId,
      memberName: m.name,
      memberMobile: m.mobile,
      periodId: periodId,
      // Full balance already known from the rooms list: ended-cycle carry-over
      // plus the rent still pending on the current cycle. The drawer fetches
      // the real periods in the background and replaces this snapshot.
      initialDue: m.totalOverdue + m.currentPending,
    );
    if (recorded && mounted) _load();
  }

  Future<void> _record(OverdueMember m, OverduePeriod p) =>
      _openPayment(m, periodId: p.id);

  Future<void> _pay(OverdueMember m) => _openPayment(m);

  /// WhatsApp reminder for one overdue member: the member's unpaid cycles are
  /// fetched so the message lists each cycle with its real dates, then the
  /// tenant's WhatsApp chat opens directly with it. Without a usable phone the
  /// toast offers to open the member page instead.
  Future<void> _remind(OverdueMember m) async {
    if (_reminderBusy) return;
    if (!WhatsAppService.hasValidPhone(m.mobile)) {
      toastError(
        context,
        'Add a 10-digit mobile number to send WhatsApp messages',
        actionLabel: m.roomId.isEmpty ? null : 'Edit',
        onAction: m.roomId.isEmpty ? null : () => _openMember(m),
      );
      return;
    }
    _reminderBusy = true;
    try {
      final MemberProfile profile;
      try {
        profile = await widget.api.memberProfile(m.memberId);
      } catch (e) {
        if (!mounted) return;
        toastError(
          context,
          e is ApiException
              ? e.message
              : "Could not load this member's rent details.",
        );
        return;
      }
      if (!mounted) return;
      final lines = reminderDueLinesFor(profile);
      if (lines.isEmpty) {
        toastError(context, 'No rent is due for this member right now.');
        return;
      }
      final totalDue = lines.fold<double>(
        0,
        (sum, line) => sum + line.amount,
      );
      final tenantName = profile.name.trim().isEmpty ? m.name : profile.name;
      final roomName = profile.roomNumber.trim().isEmpty
          ? m.roomNumber
          : profile.roomNumber;
      final message = buildRentReminderMessage(
        tenantName: tenantName,
        roomName: roomName,
        dues: lines,
        totalDue: totalDue,
        dueDate: reminderDueDateFor(profile),
      );
      // Open the tenant's WhatsApp chat directly with the reminder typed in.
      // Only when WhatsApp cannot be launched fall back to the preview sheet,
      // which shares the branded image through the system share sheet.
      final opened = await WhatsAppService.sendTextMessage(
        rawPhone: m.mobile,
        message: message,
      );
      if (!opened && mounted) {
        await showRentReminderSheet(
          context,
          data: ReminderData(
            tenantName: tenantName,
            roomName: roomName,
            totalDue: totalDue,
            message: message,
          ),
        );
      }
    } finally {
      _reminderBusy = false;
    }
  }

  Future<void> _openMember(OverdueMember m) async {
    await Navigator.of(context).push(
      smoothRoute(
        MemberDetailPage(
          api: widget.api,
          memberId: m.memberId,
          roomId: m.roomId,
          roomNumber: m.roomNumber,
        ),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        final ok = await _load();
        if (ok && context.mounted) toastOk(context, 'Refresh success');
      },
      child: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final report = _report;
    if (report == null) {
      if (_loading) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            Row(
              children: [
                Expanded(child: SkeletonBlock(height: 64)),
                SizedBox(width: 10),
                Expanded(child: SkeletonBlock(height: 64)),
              ],
            ),
            SizedBox(height: 12),
            SkeletonBlock(height: 120),
            SizedBox(height: 12),
            SkeletonBlock(height: 120),
          ],
        );
      }
      if (_error != null) {
        if (_error is ApiException &&
            (_error as ApiException).statusCode == null) {
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: const [SizedBox(height: 220)],
          );
        }
        final message = _error is ApiException
            ? (_error as ApiException).message
            : 'Unable to load the latest data. Check your internet connection and try again.';
        return ListView(
          children: [ErrorPanel(message: message, onRetry: _retry)],
        );
      }
      return const SizedBox.shrink();
    }
    if (report.members.isEmpty) {
      return ListView(
        children: const [
          EmptyPanel(
            icon: Icons.check_circle_outline,
            illustration: EmptyAssets.noOverdue,
            title: 'All Caught Up!',
            body: 'No overdue rent pending. All tenants have paid on time.',
          ),
        ],
      );
    }
    final members = report.members.where(_inBucket).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _summaryCards(context, report),
                _bucketRow(context),
                for (final m in members)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _OverdueCard(
                      member: m,
                      days: _daysOverdue(m),
                      isAdmin: widget.isAdmin,
                      onRecord: _record,
                      onPay: _pay,
                      onRemind: _remind,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _summaryCards(BuildContext context, OverdueReport report) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SplitSummaryCard(
        left: SplitSummaryFigure(
          iconAsset: SummaryAssets.overdue,
          value: inr(report.totalOverdue),
          label: 'Total overdue',
          color: AppColors.danger,
        ),
        right: SplitSummaryFigure(
          iconAsset: SummaryAssets.totalMembers,
          value: '${report.memberCount}',
          label: 'Overdue members',
          color: AppColors.danger,
        ),
      ),
    );
  }

  Widget _bucketRow(BuildContext context) {
    const buckets = ['All', '1–7 days', '8–30 days', '30+ days'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final b in buckets)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(b),
                  selected: _bucket == b,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _bucket = b),
                  selectedColor: AppColors.danger.withValues(alpha: 0.15),
                  checkmarkColor: AppColors.danger,
                  labelStyle: TextStyle(
                    color: _bucket == b
                        ? AppColors.danger
                        : AppColors.secondaryText,
                    fontWeight: _bucket == b
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                  side: BorderSide(
                    color: _bucket == b ? AppColors.danger : AppColors.border,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Frosted fills and hairline borders for the overdue card's action pills.
/// The design system carries the solid accents; these are their soft surfaces.
const _violetSoft = Color(0xFFEEF2FF);
const _violetBorder = Color(0xFFC7D2FE);
const _greenBorder = Color(0xFFBBF7D0);

/// One overdue member as a ledger card: a soft tinted header band, an inset
/// expandable ledger of metadata and rent periods, and a persistent footer
/// carrying the WhatsApp reminder and payment actions.
class _OverdueCard extends StatefulWidget {
  const _OverdueCard({
    required this.member,
    required this.days,
    required this.isAdmin,
    required this.onRecord,
    required this.onPay,
    required this.onRemind,
  });

  final OverdueMember member;
  final int days;
  final bool isAdmin;
  final Future<void> Function(OverdueMember m, OverduePeriod p) onRecord;
  final Future<void> Function(OverdueMember m) onPay;
  final Future<void> Function(OverdueMember m) onRemind;

  @override
  State<_OverdueCard> createState() => _OverdueCardState();
}

class _OverdueCardState extends State<_OverdueCard> {
  bool _expanded = false;

  OverdueMember get member => widget.member;
  int get days => widget.days;

  String get _daysLabel => '$days day${days == 1 ? '' : 's'}';

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Material(
        color: AppColors.card,
        child: Container(
          // Painted over the tinted band instead of around it, so the header
          // stays full-bleed inside the rounded clip.
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              AnimatedSize(
                duration: MotionDuration.fast,
                curve: MotionCurve.smoothOut,
                alignment: Alignment.topCenter,
                child: _expanded
                    ? _body()
                    : const SizedBox(width: double.infinity),
              ),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    return PressScale(
      scale: 0.98,
      child: GestureDetector(
        onTap: _toggle,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
          color: AppColors.dangerSoft.withValues(alpha: 0.65),
          child: Row(
            children: [
              _avatar(),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      member.name.trim().isEmpty ? '?' : member.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: AppColors.mainText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Room ${member.roomNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    inr(member.totalOverdue),
                    maxLines: 1,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: AppColors.danger,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  Text(
                    'Overdue',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.danger,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 2),
              AnimatedRotation(
                turns: _expanded ? 0.5 : 0,
                duration: MotionDuration.fast,
                curve: MotionCurve.smoothOut,
                child: const Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: AppColors.secondaryText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _avatar() {
    final url = member.avatarUrl;
    final photo = (url != null && url.isNotEmpty) ? url : null;
    // Same avatar treatment as the member rows on the home page: the glass
    // initial base with the member's photo layered over it when available.
    return CircleAvatar(
      radius: 19,
      backgroundColor: Colors.transparent,
      foregroundImage: photo == null ? null : NetworkImage(photo),
      onForegroundImageError: photo == null ? null : (_, _) {},
      child: GlassInitialAvatar(name: member.name, size: 38),
    );
  }

  Widget _body() {
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.all(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: member.periods.isEmpty
            ? const Text(
                'No rent periods to show.',
                style: TextStyle(
                  color: AppColors.secondaryText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < member.periods.length; i++)
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                      child: _periodCard(member.periods[i]),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _periodCard(OverduePeriod period) {
    final range =
        '${period.start == null ? '?' : fmtDateMedium(period.start!)} – '
        '${period.end == null ? '?' : fmtDateMedium(period.end!)}';
    final canRecord =
        widget.isAdmin && period.start != null && period.pending > 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.calendar_month_outlined,
                size: 15,
                color: AppColors.secondaryText,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  range,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.mainText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                inr(period.pending),
                style: const TextStyle(
                  color: AppColors.danger,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Rent ${inr(period.rent)} · Paid ${inr(period.paid)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.secondaryText,
                    fontSize: 12,
                  ),
                ),
              ),
              if (canRecord) ...[
                const SizedBox(width: 8),
                _RecordPill(onTap: () => widget.onRecord(member, period)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _footer() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule_rounded, size: 15, color: AppColors.danger),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              '$_daysLabel overdue',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.danger,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _ActionPill(
            asset: GlassAssets.whatsappShare,
            label: 'Remind',
            color: AppColors.success,
            background: AppColors.successSoft,
            border: _greenBorder,
            onTap: () => widget.onRemind(member),
            // Share mark 20% larger than the default pill icon, with the
            // surrounding padding pulled in so the pill stays compact.
            iconSize: 18,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            gap: 3,
          ),
          if (widget.isAdmin) ...[
            const SizedBox(width: 8),
            _ActionPill(
              asset: GlassAssets.receiptRupee,
              label: 'Pay',
              color: AppColors.primary,
              background: _violetSoft,
              border: _violetBorder,
              onTap: () => widget.onPay(member),
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact "Record" action on one rent period.
class _RecordPill extends StatelessWidget {
  const _RecordPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _violetSoft,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            'Record',
            style: TextStyle(
              color: AppColors.primary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }
}

/// Frosted footer pill: glass mark + label over a soft tinted surface.
class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.asset,
    required this.label,
    required this.color,
    required this.background,
    required this.border,
    required this.onTap,
    this.iconSize = 15,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.gap = 5,
  });

  final String asset;
  final String label;
  final Color color;
  final Color background;
  final Color border;
  final VoidCallback onTap;
  final double iconSize;
  final EdgeInsetsGeometry padding;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassAsset(asset, size: iconSize),
              SizedBox(width: gap),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
