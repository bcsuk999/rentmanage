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

  Future<void> _record(OverdueMember m, OverduePeriod _) async {
    final recorded = await showPaymentDrawer(
      context,
      api: widget.api,
      roomNumber: m.roomNumber,
      memberId: m.memberId,
      memberName: m.name,
      memberMobile: m.mobile,
      // Full balance already known from the rooms list: ended-cycle carry-over
      // plus the rent still pending on the current cycle. The drawer fetches
      // the real periods in the background and replaces this snapshot.
      initialDue: m.totalOverdue + m.currentPending,
    );
    if (recorded && mounted) _load();
  }

  /// WhatsApp reminder for one overdue member: the member's unpaid cycles are
  /// fetched so the message and image list each cycle with its real dates.
  /// Without a usable phone the toast offers to open the member page instead.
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
      await showRentReminderSheet(
        context,
        data: ReminderData(
          tenantName: tenantName,
          roomName: roomName,
          totalDue: totalDue,
          message: message,
        ),
      );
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

class _OverdueCard extends StatefulWidget {
  const _OverdueCard({
    required this.member,
    required this.days,
    required this.isAdmin,
    required this.onRecord,
    required this.onRemind,
  });

  final OverdueMember member;
  final int days;
  final bool isAdmin;
  final Future<void> Function(OverdueMember m, OverduePeriod p) onRecord;
  final Future<void> Function(OverdueMember m) onRemind;

  @override
  State<_OverdueCard> createState() => _OverdueCardState();
}

class _OverdueCardState extends State<_OverdueCard> {
  bool _expanded = false;

  OverdueMember get member => widget.member;
  int get days => widget.days;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget detail(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.secondaryText,
              ),
            ),
          ),
          Text(
            ':',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.secondaryText,
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: GestureDetector(
        onTap: _toggle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Ribbon sits flush against the card's top-left corner.
            Row(
              children: [
                // Expanded (not Flexible + Spacer) so the ribbon slot takes all
                // the leftover width and the amount stays pinned to the right edge.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppColors.danger,
                            AppColors.danger.withValues(alpha: 0.7),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: const BorderRadius.only(
                          bottomRight: Radius.circular(20),
                        ),
                      ),
                      child: Text(
                        member.name.isEmpty ? '?' : member.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Overdue :',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.secondaryText,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        inr(member.totalOverdue),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.danger,
                        ),
                      ),
                      PressScale(
                        child: IconButton(
                          tooltip: _expanded ? 'Hide details' : 'Show details',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            _expanded ? Icons.expand_less : Icons.expand_more,
                            size: 20,
                            color: AppColors.secondaryText,
                          ),
                          onPressed: _toggle,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Room ${member.roomNumber} · $days day${days == 1 ? '' : 's'} overdue',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ),
                      PressScale(
                        child: OutlinedButton(
                          onPressed: () => widget.onRemind(member),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: const BorderSide(color: AppColors.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: const Size(54, 58),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const GlassAsset(
                                GlassAssets.whatsappShare,
                                size: 24,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Remind',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_expanded) ...[
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    detail('Room', member.roomNumber),
                    if (member.mobile.isNotEmpty)
                      detail('Phone', member.mobile),
                    detail('Days overdue', '$days day${days == 1 ? '' : 's'}'),
                    const SizedBox(height: 6),
                    for (final p in member.periods)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.calendar_month_outlined,
                                  size: 16,
                                  color: AppColors.secondaryText,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${p.start == null ? '?' : fmtDateShort(p.start!)} – ${p.end == null ? '?' : fmtDateShort(p.end!)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  inr(p.pending),
                                  style: const TextStyle(
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (widget.isAdmin &&
                                    p.start != null &&
                                    p.pending > 0)
                                  PressScale(
                                    child: TextButton(
                                      onPressed: () =>
                                          widget.onRecord(member, p),
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        minimumSize: const Size(0, 30),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text('Record'),
                                    ),
                                  ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(left: 22),
                              child: Text(
                                'Rent ${inr(p.rent)} · Paid ${inr(p.paid)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.secondaryText,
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
          ],
        ),
      ),
    );
  }
}
