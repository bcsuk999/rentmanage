import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'delete_payment_dialog.dart';
import 'export_service.dart';
import 'filter_bottom_sheet.dart';
import 'glass_asset.dart';
import 'motion.dart';
import 'payment_edit_page.dart';
import 'receipt_card_widget.dart';
import 'receipt_formatter.dart';
import 'selection_sheet.dart';
import 'status_colors.dart';
import 'widgets.dart';

/// Payment records with search, a filter-sheet trigger, member/room scoping
/// and newest-first paging.
class PaymentHistoryPage extends StatefulWidget {
  const PaymentHistoryPage({
    super.key,
    required this.api,
    required this.isAdmin,
    this.memberId,
    this.memberName,
    this.roomId,
    this.roomNumber,
  });

  final ApiClient api;
  final bool isAdmin;
  final String? memberId;
  final String? memberName;
  final String? roomId;
  final String? roomNumber;

  @override
  State<PaymentHistoryPage> createState() => _PaymentHistoryPageState();
}

class _PaymentHistoryPageState extends State<PaymentHistoryPage> {
  final _listKey = GlobalKey<PaymentHistoryListState>();

  @override
  Widget build(BuildContext context) {
    final scope = [
      if (widget.roomNumber != null) 'Room ${widget.roomNumber}',
      if (widget.memberName != null) widget.memberName!,
    ].join(' · ');
    return Scaffold(
      appBar: AppBar(
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        leading: const BackButton(),
        centerTitle: true,
        title: const Text(
          'Payment Records',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Export',
            icon: const GlassAsset(ActionAssets.homeDownload, size: 35),
            onPressed: _export,
          ),
        ],
      ),
      body: PaymentHistoryList(
        key: _listKey,
        api: widget.api,
        isAdmin: widget.isAdmin,
        memberId: widget.memberId,
        memberName: widget.memberName,
        roomId: widget.roomId,
        roomNumber: widget.roomNumber,
        scopeLabel: scope,
      ),
    );
  }

  /// Downloads every record matching the on-screen filters, not just the rows
  /// currently loaded by "Load more". The sheet itself shows progress and the
  /// result, including the app's success animation.
  Future<void> _export() async {
    await showExportSheet(
      context,
      loadTable: () async => _listKey.currentState?.buildExportTable(),
    );
  }
}

/// Orders payment cards newest first: by the payment date, then by when the
/// record was saved, so two payments on the same day still read correctly.
///
/// The API already sorts this way, but sorting again on-device keeps cached
/// pages, paging and client-side search from ever leaving an older card above
/// a more recent one.
void sortPaymentsNewestFirst(List<PaymentRecord> rows) {
  DateTime stamp(String iso) =>
      DateTime.tryParse(iso) ?? DateTime.fromMillisecondsSinceEpoch(0);
  rows.sort((a, b) {
    final byDate = stamp(b.dateIso).compareTo(stamp(a.dateIso));
    if (byDate != 0) return byDate;
    final bySaved = stamp(b.createdAtIso).compareTo(stamp(a.createdAtIso));
    if (bySaved != 0) return bySaved;
    return b.id.compareTo(a.id);
  });
}

const _exportMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sept',
  'Oct',
  'Nov',
  'Dec',
];

/// Date-only cycle labels must stay on the calendar day the caller supplied;
/// converting a UTC date-only value to local time could shift it by a day.
String exportShortDate(DateTime value) =>
    '${value.day} ${_exportMonths[value.month - 1]}';

/// A date-only report value, e.g. `26 Sept 2026`, without a clock time.
String exportDayMonthYear(DateTime value) =>
    '${exportShortDate(value)} ${value.year}';

/// Date-only ISO labels must stay on the calendar day the backend sent.
String _exportShortDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return exportShortDate(d);
}

String _exportTime(DateTime value) {
  final d = value.toLocal();
  final h24 = d.hour;
  final h = h24 % 12 == 0 ? 12 : h24 % 12;
  return '$h:${d.minute.toString().padLeft(2, '0')} ${h24 < 12 ? 'am' : 'pm'}';
}

/// '5:26 pm, 26 Sept 2026' — used for the generated-on line in exports.
String exportDateTime(DateTime value) {
  final d = value.toLocal();
  return '${_exportTime(d)}, ${d.day} ${_exportMonths[d.month - 1]} ${d.year}';
}

/// Payment date plus the clock time it was saved at, e.g.
/// '5:26 pm, 26 Sept 2026'. Falls back to the date alone on older records.
String exportDate(String dateIso, String createdAtIso) {
  final date = DateTime.tryParse(dateIso);
  if (date == null) {
    final created = DateTime.tryParse(createdAtIso);
    return created == null ? dateIso : exportDateTime(created);
  }
  final day = '${date.day} ${_exportMonths[date.month - 1]} ${date.year}';
  final created = DateTime.tryParse(createdAtIso);
  return created == null ? day : '${_exportTime(created)}, $day';
}

/// One line per credited cycle for the PDF's Allocation column: the current
/// cycle first, then overdue cycles oldest-first. Older payments without a
/// per-cycle ledger fall back to the summed amounts stored on the record.
String allocationCell(PaymentRecord r) {
  final lines = <String>[];

  String range(String start, String end) {
    if (start.isEmpty && end.isEmpty) return '';
    if (start.isEmpty) return _exportShortDate(end);
    if (end.isEmpty) return _exportShortDate(start);
    return '${_exportShortDate(start)} - ${_exportShortDate(end)}';
  }

  String entry(double amount, String period) {
    final value = inr(amount);
    return period.isEmpty ? value : '$value [$period]';
  }

  void append(String label, List<PaymentAllocation> items) {
    for (var i = 0; i < items.length; i++) {
      final a = items[i];
      final prefix = i == 0 ? label.padRight(9) : '         ';
      lines.add(
        '$prefix${entry(a.amount, range(a.periodStartIso, a.periodEndIso))}',
      );
    }
  }

  if (r.allocations.isNotEmpty) {
    final current = <PaymentAllocation>[];
    final overdue = <PaymentAllocation>[];
    for (final a in r.allocations) {
      if (a.amount <= 0) continue;
      (a.overdue ? overdue : current).add(a);
    }
    int byStart(PaymentAllocation a, PaymentAllocation b) =>
        a.periodStartIso.compareTo(b.periodStartIso);
    current.sort(byStart);
    overdue.sort(byStart);
    append('Current', current);
    append('Overdue', overdue);
  }

  if (lines.isEmpty) {
    final current = r.allocCurrent ?? 0;
    final overdue = r.allocOverdue ?? 0;
    if (current > 0 || overdue > 0) {
      final period = range(r.periodStartIso, r.periodEndIso);
      if (current > 0) {
        lines.add('Current  ${entry(current, period)}');
      }
      if (overdue > 0) {
        // The saved period is the cycle the payment was booked against, so it
        // cannot describe which older cycles the overdue part cleared.
        lines.add('Overdue  ${entry(overdue, 'earlier cycles')}');
      }
    }
  }

  if (lines.isEmpty) {
    final period = range(r.periodStartIso, r.periodEndIso);
    lines.add(period.isEmpty ? 'Not split' : 'Single period [$period]');
  }
  return lines.join('\n');
}

/// Embeddable records list (also used inside the Member Details page).
class PaymentHistoryList extends StatefulWidget {
  const PaymentHistoryList({
    super.key,
    required this.api,
    required this.isAdmin,
    this.memberId,
    this.memberName,
    this.roomId,
    this.roomNumber,
    this.scopeLabel,
    this.memberAvatarUrl,
    this.embedded = false,
    this.showFilters = true,
  });

  final ApiClient api;
  final bool isAdmin;
  final String? memberId;
  final String? memberName;
  final String? roomId;
  final String? roomNumber;
  final String? scopeLabel;

  /// Photo of the member these records belong to, when the caller has one
  /// (Member Details). The receipt card falls back to the initial avatar.
  final String? memberAvatarUrl;

  /// When true: shrink-wrapped, no pull-to-refresh (parent scrolls).
  final bool embedded;

  /// Hides the search/filter bar. Used where the list is a read-only ledger
  /// inside another page and those controls would only add noise.
  final bool showFilters;

  @override
  State<PaymentHistoryList> createState() => PaymentHistoryListState();
}

class PaymentHistoryListState extends State<PaymentHistoryList> {
  /// In-memory first-page cache keyed by scope. Lets the list paint instantly
  /// on revisit while a silent background fetch refreshes it - no skeleton
  /// flash after the very first load.
  static const Duration _cacheTtl = Duration(minutes: 15);
  static final Map<String, ({List<PaymentRecord> records, DateTime savedAt})>
  _cache = {};

  /// Drops every cached page (called on sign-out).
  static void clearCache() => _cache.clear();

  final List<PaymentRecord> _rows = [];
  int _page = 1;
  int _pages = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String _method = 'All';
  DateTime? _from;
  DateTime? _to;
  final _searchController = TextEditingController();
  String _searchQuery = '';
  final _searchFocus = FocusNode();

  String get _cacheKey => '${widget.roomId ?? ''}|${widget.memberId ?? ''}';

  /// Only the default, unfiltered first page is cached.
  bool get _cacheableQuery =>
      _method == 'All' && _from == null && _to == null && _searchQuery.isEmpty;

  @override
  void initState() {
    super.initState();
    final cached = _cache[_cacheKey];
    final isFresh =
        cached != null &&
        cached.records.isNotEmpty &&
        DateTime.now().difference(cached.savedAt) <= _cacheTtl;
    if (isFresh) {
      // Show the cached page immediately, then refresh silently.
      _rows.addAll(cached.records);
      sortPaymentsNewestFirst(_rows);
      _loading = false;
      _load(reset: true, soft: true);
    } else {
      if (cached != null) _cache.remove(_cacheKey);
      _load(reset: true);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Public so the page header can refresh after a payment is recorded.
  Future<void> reload() => _load(reset: true, soft: _rows.isNotEmpty);

  /// Fetches every record matching the current filters for download. Uses the
  /// same paged endpoint as the list, so no backend change is required.
  ///
  /// [memberPdf] drops the Room, Member and Phone columns: the member details
  /// PDF already identifies the member at the top of the document.
  Future<ExportTable?> buildExportTable({bool memberPdf = false}) async {
    final rows = <PaymentRecord>[];
    try {
      var page = 1;
      var pages = 1;
      do {
        final result = await widget.api.payments(
          roomId: widget.roomId,
          memberId: widget.memberId,
          paymentMethod: _method == 'All' ? null : _method,
          from: _dateInput(_from),
          to: _dateInput(_to),
          page: page,
        );
        var matched = result.rows;
        if (_searchQuery.isNotEmpty) {
          final q = _searchQuery.toLowerCase();
          matched = matched
              .where(
                (r) =>
                    r.memberName.toLowerCase().contains(q) ||
                    r.memberMobile.contains(q) ||
                    r.reference.toLowerCase().contains(q),
              )
              .toList();
        }
        rows.addAll(matched);
        pages = result.pages;
        page++;
      } while (page <= pages);
    } catch (_) {
      return null;
    }
    sortPaymentsNewestFirst(rows);

    final now = DateTime.now();
    final total = rows.fold<double>(0, (sum, r) => sum + r.amount);

    return ExportTable(
      title: 'Payment Records',
      fileNamePrefix: 'payments',
      headers: [
        'Date',
        if (!memberPdf) 'Room',
        if (!memberPdf) 'Member',
        if (!memberPdf) 'Phone',
        'Method',
        'Amount',
        'Allocation',
        'Reference',
        'Note',
      ],
      rows: rows
          .map(
            (r) => <String>[
              exportDate(r.dateIso, r.createdAtIso),
              if (!memberPdf) r.roomNumber,
              if (!memberPdf) r.memberName,
              if (!memberPdf) r.memberMobile,
              r.method,
              r.amount.toStringAsFixed(0),
              allocationCell(r),
              r.reference,
              r.notes,
            ],
          )
          .toList(),
      meta: [
        'Generated: ${exportDateTime(now)}',
        if (widget.roomNumber != null) 'Room: ${widget.roomNumber}',
        if (widget.memberName != null) 'Member: ${widget.memberName}',
        'Method: $_method',
        if (_from != null) 'From: ${fmtDateMedium(_from!)}',
        if (_to != null) 'To: ${fmtDateMedium(_to!)}',
        if (_searchQuery.isNotEmpty) 'Search: $_searchQuery',
      ],
      summary: {'Records': '${rows.length}', 'Total collected': inr(total)},
      moneyColumns: {memberPdf ? 2 : 5},
      columnWeights: memberPdf
          ? const {0: 1.4, 1: 1.0, 2: 1.2, 3: 4.0, 4: 1.4, 5: 1.5}
          : const {
              0: 1.4,
              1: 1.0,
              2: 1.4,
              3: 1.4,
              4: 1.0,
              5: 1.2,
              6: 4.0,
              7: 1.4,
              8: 1.5,
            },
    );
  }

  String? _dateInput(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  bool get _hasFilters => _method != 'All' || _from != null || _to != null;

  /// Clears the search box and the method/date filters, then reloads the
  /// first page. Used by the no-results empty state.
  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _method = 'All';
      _from = null;
      _to = null;
      _searchQuery = '';
    });
    _load(reset: true);
  }

  void _runSearch([String? value]) {
    _searchFocus.unfocus();
    setState(() => _searchQuery = (value ?? _searchController.text).trim());
    _load(reset: true, soft: _rows.isNotEmpty);
  }

  /// Opens the filter sheet and applies its three values to the list. The
  /// sheet keeps its Apply button in a loading state until the reload finishes.
  Future<void> _openFilters() async {
    await FilterBottomSheet.show(
      context,
      accent: AppColors.primary,
      initial: FilterSelection(method: _method, from: _from, to: _to),
      onApply: (selection) async {
        setState(() {
          _method = selection.method;
          _from = selection.from;
          _to = selection.to;
        });
        // Keep the current rows on screen: the sheet owns the loading state.
        await _load(reset: true, soft: true);
      },
    );
  }

  Future<bool> _load({bool reset = false, bool soft = false}) async {
    if (reset) {
      setState(() {
        // Keep the current rows on screen when soft: no skeleton flashes over
        // data we already have.
        if (!soft) {
          _loading = true;
          _rows.clear();
        }
        _error = null;
        _page = 1;
        _pages = 1;
      });
    }
    try {
      final result = await widget.api.payments(
        roomId: widget.roomId,
        memberId: widget.memberId,
        paymentMethod: _method == 'All' ? null : _method,
        from: _dateInput(_from),
        to: _dateInput(_to),
        page: reset ? 1 : _page + 1,
      );
      if (!mounted) return false;
      var filtered = result.rows;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        filtered = filtered
            .where(
              (r) =>
                  r.memberName.toLowerCase().contains(q) ||
                  r.memberMobile.contains(q) ||
                  r.reference.toLowerCase().contains(q),
            )
            .toList();
      }
      setState(() {
        if (reset) {
          _rows.clear();
        }
        _rows.addAll(filtered);
        // Always newest first: the most recent payment card sits on top and
        // older cards fall below, regardless of what order the server or a
        // cached page handed back.
        sortPaymentsNewestFirst(_rows);
        _page = result.page;
        _pages = result.pages;
        _loading = false;
        _loadingMore = false;
      });
      if (reset && _cacheableQuery) {
        _cache[_cacheKey] = (
          records: List<PaymentRecord>.of(_rows),
          savedAt: DateTime.now(),
        );
      }
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        _error = e.message;
        _loading = false;
        _loadingMore = false;
      });
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() {
        _error =
            'Could not reach the server. Check your internet connection and try again.';
        _loading = false;
        _loadingMore = false;
      });
      return false;
    }
  }

  /// Permanently deletes one payment after confirmation. The server removes
  /// the record and recalculates every rent cycle it had credited, so the list
  /// drops the card locally and the next fetch shows the restored balances.
  Future<void> _deletePayment(PaymentRecord record) async {
    final deleted = await showDeletePaymentDialog(
      context,
      amountFormatted: inr(record.amount),
      memberName: record.memberName,
      onConfirm: () => widget.api.deletePayment(record.id),
    );
    if (!deleted || !mounted) return;
    setState(() => _rows.removeWhere((r) => r.id == record.id));
    _cache.remove(_cacheKey);
    toastOk(context, 'Payment deleted. Rent totals updated.');
  }

  /// Opens the full-page editor for one payment, then refreshes the list so
  /// the card and the recalculated totals are both up to date.
  Future<void> _editPayment(PaymentRecord record) async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PaymentEditPage(api: widget.api, record: record),
      ),
    );
    if (updated != true || !mounted) return;
    _cache.remove(_cacheKey);
    await _load(reset: true, soft: true);
  }

  @override
  Widget build(BuildContext context) {
    final filters = widget.showFilters ? _filterBar(context) : null;
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (filters != null) ...[filters, const SizedBox(height: 8)],
          _body(context),
        ],
      );
    }
    return Column(
      children: [
        ?filters,
        Expanded(child: _body(context)),
      ],
    );
  }

  Widget _filterBar(BuildContext context) {
    final scope =
        widget.scopeLabel ??
        [
          if (widget.roomNumber != null) 'Room ${widget.roomNumber}',
          if (widget.memberName != null) widget.memberName!,
        ].join(' · ');
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.only(top: 10, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Search field followed by the search and filter triggers.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: _runSearch,
                    decoration: InputDecoration(
                      hintText: 'Search any payment',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                _runSearch('');
                              },
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _SearchButton(onPressed: _runSearch),
                const SizedBox(width: 6),
                _FilterButton(onPressed: _openFilters, active: _hasFilters),
              ],
            ),
          ),
          if (scope.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                scope,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.secondaryText),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) {
      if (widget.embedded) {
        return const Column(
          children: [
            SkeletonBlock(height: 84),
            SizedBox(height: 10),
            SkeletonBlock(height: 84),
          ],
        );
      }
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          SkeletonBlock(height: 84),
          SizedBox(height: 12),
          SkeletonBlock(height: 84),
          SizedBox(height: 12),
          SkeletonBlock(height: 84),
        ],
      );
    }
    if (_error != null && _rows.isEmpty) {
      final panel = ErrorPanel(
        message: _error!,
        onRetry: () => _load(reset: true),
      );
      return widget.embedded ? panel : ListView(children: [panel]);
    }
    if (_rows.isEmpty) {
      final filtered = _hasFilters || _searchQuery.isNotEmpty;
      final panel = EmptyPanel(
        icon: filtered
            ? Icons.search_off_outlined
            : Icons.receipt_long_outlined,
        illustration: filtered ? EmptyAssets.noSearch : EmptyAssets.noPayments,
        title: filtered ? 'No Matching Results' : 'No Payments Recorded',
        body: filtered
            ? 'Try clearing your filters or searching with a different name or room number.'
            : 'Past rent payments and digital receipts will appear here.',
        actionLabel: filtered ? 'Reset Filters' : null,
        onAction: filtered ? _resetFilters : null,
      );
      return widget.embedded ? panel : ListView(children: [panel]);
    }
    final list = ListView.builder(
      // Embedded in member details the parent ListView already supplies the
      // 16px side padding, so adding more here would make the cards narrower
      // than the facts card above.
      padding: widget.embedded
          ? const EdgeInsets.only(bottom: 24)
          : const EdgeInsets.fromLTRB(16, 12, 16, 24),
      shrinkWrap: widget.embedded,
      physics: widget.embedded ? const NeverScrollableScrollPhysics() : null,
      itemCount: _rows.length + 1,
      itemBuilder: (context, index) {
        if (index == _rows.length) {
          if (_page >= _pages) return const SizedBox(height: 8);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: _loadingMore
                  ? const CircularProgressIndicator()
                  : OutlinedButton(
                      onPressed: () {
                        setState(() => _loadingMore = true);
                        _load();
                      },
                      child: const Text('Load more'),
                    ),
            ),
          );
        }
        // Key by record id so newly loaded/filtered rows replay the fade while
        // rows already on screen keep their finished state. Stagger is capped
        // at eight rows so long histories never turn into a waiting game.
        final card = Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Reveal(
            key: ValueKey('payment-${_rows[index].id}'),
            delay: MotionDuration.stagger * (index % 8),
            duration: MotionDuration.fast,
            offset: MotionDistance.base,
            child: _PaymentCard(
              record: _rows[index],
              avatarUrl: widget.memberAvatarUrl,
              onEdit: widget.isAdmin ? () => _editPayment(_rows[index]) : null,
              onDelete: widget.isAdmin
                  ? () => _deletePayment(_rows[index])
                  : null,
            ),
          ),
        );
        // The global page centres a phone-width column. Embedded in member
        // details the cards must span the same width as the facts card above.
        if (widget.embedded) return card;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: card,
          ),
        );
      },
    );
    if (widget.embedded) return list;
    return RefreshIndicator(
      onRefresh: () async {
        final ok = await _load(reset: true, soft: true);
        if (ok && context.mounted) toastOk(context, 'Refresh success');
      },
      child: list,
    );
  }
}

/// Outlined magnifier trigger sitting to the right of the search field,
/// styled like the filter button next to it.
class _SearchButton extends StatelessWidget {
  const _SearchButton({required this.onPressed});

  final void Function([String?]) onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onPressed(),
        child: Tooltip(
          message: 'Search',
          child: Container(
            height: 38,
            width: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: const GlassAsset(ActionAssets.homeSearch, size: 24),
          ),
        ),
      ),
    );
  }
}

/// Filter trigger sitting immediately to the right of the search button.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.onPressed, this.active = false});

  final VoidCallback onPressed;

  /// Tinted when payment mode or dates are applied.
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active
          ? AppColors.primary.withValues(alpha: 0.10)
          : AppColors.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onPressed,
        child: Tooltip(
          message: 'Filters',
          child: Container(
            height: 38,
            width: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: active ? AppColors.primary : AppColors.border,
                width: active ? 1.4 : 1,
              ),
            ),
            child: const GlassAsset(ActionAssets.recordsFilter, size: 24),
          ),
        ),
      ),
    );
  }
}

class _PaymentCard extends StatefulWidget {
  const _PaymentCard({
    required this.record,
    this.avatarUrl,
    this.onEdit,
    this.onDelete,
  });

  final PaymentRecord record;

  /// Member photo when the caller has one; the initial avatar is the fallback.
  final String? avatarUrl;

  /// Opens the amount/note editor when non-null (admin only). Hidden otherwise.
  final VoidCallback? onEdit;

  /// Deletes this record when non-null (admin only). Hidden otherwise.
  final VoidCallback? onDelete;

  @override
  State<_PaymentCard> createState() => _PaymentCardState();
}

class _PaymentCardState extends State<_PaymentCard> {
  bool _expanded = false;

  PaymentRecord get record => widget.record;

  void _toggle() => setState(() => _expanded = !_expanded);

  /// Re-shares this saved payment as a branded image receipt.
  Future<void> _shareReceipt() =>
      sharePaymentReceipt(context, data: ReceiptData.fromPayment(record));

  @override
  Widget build(BuildContext context) {
    final timestamp = _paymentTime();
    final rentPeriod = _rentPeriod();
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Stack(
          children: [
            // Emerald edge: a completed payment, marked like a receipt stub.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(width: 4, color: AppColors.success),
            ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _toggle,
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _summary(),
                      AnimatedSize(
                        duration: MotionDuration.fast,
                        curve: MotionCurve.smoothOut,
                        alignment: Alignment.topCenter,
                        child: _expanded
                            ? _receiptDetails(rentPeriod)
                            : const SizedBox(width: double.infinity),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 14),
                        child: DottedDivider(),
                      ),
                      _footer(timestamp),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The always-visible receipt head: who paid, their room, how much and how.
  Widget _summary() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _avatar(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.memberName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.mainText,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Room ${record.roomNumber}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.secondaryText,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Paid',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.secondaryText,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(width: 4),
                  // The method reads as its frosted glass mark instead of a word:
                  // the expanded receipt still spells the method out in full.
                  GlassAsset(
                    PaymentModeAssets.forMethod(record.method),
                    size: 20,
                  ),
                  const Text(
                    ' : ',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.secondaryText,
                      height: 1.2,
                    ),
                  ),
                  Text(
                    inr(record.amount),
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.success,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(width: 2),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: MotionDuration.fast,
                    curve: MotionCurve.smoothOut,
                    child: const Icon(
                      Icons.expand_more,
                      size: 21,
                      color: AppColors.secondaryText,
                    ),
                  ),
                ],
              ),
              if (widget.onEdit != null || widget.onDelete != null) ...[
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.onEdit != null)
                      _summaryAction(
                        asset: ActionAssets.edit,
                        tooltip: 'Edit amount or note',
                        onTap: widget.onEdit!,
                      ),
                    if (widget.onEdit != null && widget.onDelete != null)
                      const SizedBox(width: 4),
                    if (widget.onDelete != null)
                      _summaryAction(
                        asset: ActionAssets.delete,
                        tooltip: 'Delete payment',
                        onTap: widget.onDelete!,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _avatar() {
    final url = widget.avatarUrl;
    final hasPhoto = url != null && url.isNotEmpty;
    return CircleAvatar(
      radius: 19,
      backgroundColor: Colors.transparent,
      foregroundImage: hasPhoto ? NetworkImage(url) : null,
      onForegroundImageError: hasPhoto ? (_, _) {} : null,
      child: GlassInitialAvatar(name: record.memberName, size: 38),
    );
  }

  /// The receipt stub revealed under the summary: metadata grid, perforation
  /// and the allocation breakdown.
  Widget _receiptDetails(String rentPeriod) {
    final allocationRows = _allocationLines();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(height: 1, color: AppColors.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _meta('Room', record.roomNumber),
                        const SizedBox(height: 10),
                        _meta(
                          'Phone',
                          record.memberMobile.isEmpty
                              ? '–'
                              : record.memberMobile,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _meta('Current Rent Period', rentPeriod),
                        const SizedBox(height: 10),
                        _meta('Payment Method', record.method),
                      ],
                    ),
                  ),
                ],
              ),
              if (record.notes.isNotEmpty) ...[
                const SizedBox(height: 10),
                _meta('Note', record.notes.trim()),
              ],
              if (allocationRows.isNotEmpty) ...[
                const SizedBox(height: 12),
                const DottedDivider(),
                const SizedBox(height: 12),
                _allocationBox(allocationRows),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _meta(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppColors.secondaryText,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value.isEmpty ? '–' : value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: AppColors.mainText,
            height: 1.25,
          ),
        ),
      ],
    );
  }

  /// Per-cycle credits for the breakdown box: the saved ledger first, then the
  /// summed overdue/current split on older payments.
  List<({String label, double amount, bool overdue})> _allocationLines() {
    final rows = <({String label, double amount, bool overdue})>[];
    for (final a in record.allocations) {
      if (a.amount <= 0) continue;
      rows.add((
        label: _allocationPeriod(a.periodStartIso, a.periodEndIso),
        amount: a.amount,
        overdue: a.overdue,
      ));
    }
    if (rows.isEmpty) {
      final overdue = record.allocOverdue ?? 0;
      final current = record.allocCurrent ?? 0;
      if (overdue > 0) {
        rows.add((label: 'Overdue dues', amount: overdue, overdue: true));
      }
      if (current > 0) {
        rows.add((
          label: 'Current rent cycle',
          amount: current,
          overdue: false,
        ));
      }
    }
    return rows;
  }

  Widget _allocationBox(
    List<({String label, double amount, bool overdue})> rows,
  ) {
    final overdueRows = rows.where((row) => row.overdue);
    final overdueTotal = overdueRows.fold<double>(
      0,
      (sum, row) => sum + row.amount,
    );
    final status = overdueRows.isEmpty
        ? 'Current only'
        : overdueRows.length == rows.length
        ? 'All overdue'
        : '${inr(overdueTotal)} overdue';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.successSoft.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.successBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Allocation Breakdown',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.mainText,
                  ),
                ),
              ),
              Text(
                status,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    rows[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.mainText,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  inr(rows[i].amount),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: rows[i].overdue
                        ? AppColors.danger
                        : AppColors.success,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Persistent receipt footer: the payment stamp in both states, with the
  /// share pill beside it. Edit and delete sit under the amount in the summary.
  Widget _footer(String timestamp) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              timestamp,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.secondaryText,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _sharePill(),
        ],
      ),
    );
  }

  /// Bare glass mark under the amount for the two record actions.
  Widget _summaryAction({
    required String asset,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        containedInkWell: true,
        highlightShape: BoxShape.circle,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: GlassAsset(asset, size: 32),
        ),
      ),
    );
  }

  Widget _sharePill() {
    return PressScale(
      child: Material(
        color: AppColors.successSoft,
        shape: const StadiumBorder(
          side: BorderSide(color: AppColors.successBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _shareReceipt,
          customBorder: const StadiumBorder(),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassAsset(GlassAssets.whatsappShare, size: 21),
                SizedBox(width: 5),
                Text(
                  'Share Receipt',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.success,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// '7:01:55 PM · 13 Dec 2026' from the payment's own date and saved clock.
  String _paymentTime() {
    final clock = fmtTimeIso(record.createdAtIso);
    final createdAt = DateTime.tryParse(record.createdAtIso)?.toLocal();
    final hasPaymentDate =
        record.dateIso.isNotEmpty && record.dateIso != 'null';
    final paymentDate = !hasPaymentDate && createdAt != null
        ? fmtDateMedium(createdAt)
        : fmtDateIso(record.dateIso);
    if (clock.isEmpty) {
      return paymentDate.isEmpty ? 'Date unavailable' : paymentDate;
    }
    return paymentDate.isEmpty ? clock : '$clock · $paymentDate';
  }

  /// '01 Oct 2026' - the year is part of every cycle label on the card.
  String _dateWithYear(String iso) => iso.isEmpty ? '' : fmtDateIso(iso);

  String _rentPeriod() {
    final start = _dateWithYear(record.periodStartIso);
    final end = _dateWithYear(record.periodEndIso);
    if (start.isEmpty && end.isEmpty) return '–';
    if (start.isEmpty) return end;
    if (end.isEmpty) return start;
    return '$start – $end';
  }

  /// '11 Aug 2026 - 10 Sep 2026' for one allocation row.
  String _allocationPeriod(String startIso, String endIso) {
    final start = _dateWithYear(startIso);
    final end = _dateWithYear(endIso);
    if (start.isEmpty && end.isEmpty) return 'Rent period';
    if (start.isEmpty) return end;
    if (end.isEmpty) return start;
    return '$start - $end';
  }
}
