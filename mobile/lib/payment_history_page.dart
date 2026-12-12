import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'export_service.dart';
import 'filter_bottom_sheet.dart';
import 'glass_asset.dart';
import 'motion.dart';
import 'payment_allocation.dart';
import 'receipt_card_widget.dart';
import 'receipt_formatter.dart';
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
  Future<ExportTable?> buildExportTable() async {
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
      headers: const [
        'Date',
        'Room',
        'Member',
        'Phone',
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
              r.roomNumber,
              r.memberName,
              r.memberMobile,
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
      moneyColumns: const {5},
      columnWeights: const {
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
                      hintText: 'Search name, phone, reference...',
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
              compactCard: widget.embedded,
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
  const _PaymentCard({required this.record, this.compactCard = false});

  final PaymentRecord record;

  /// When true (member details page) the expanded card shows only Method, Note
  /// and Allocation. When false (global payment page) it shows the full set.
  final bool compactCard;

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

  /// Bordered share tile matching the overdue page's Remind button: image on
  /// top, label underneath. With [wide] it becomes a rectangular bar with the
  /// icon beside the label, used inside the expanded member-details card.
  Widget _shareButton({bool wide = false}) {
    return PressScale(
      child: OutlinedButton(
        onPressed: _shareReceipt,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.border),
          padding: wide
              ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
              : const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          minimumSize: wide ? const Size(0, 36) : const Size(46, 48),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: wide
            ? const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  GlassAsset(GlassAssets.whatsappShare, size: 26),
                  SizedBox(width: 6),
                  Text(
                    'Share receipt',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ],
              )
            : const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlassAsset(GlassAssets.whatsappShare, size: 30),
                  SizedBox(height: 1),
                  Text(
                    'Share',
                    style: TextStyle(
                      fontSize: 9,
                      height: 1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return widget.compactCard ? _buildCompact(context) : _buildFull(context);
  }

  /// Compact card used on the member details page: Amount, Time and (on
  /// expand) Method, Note and Allocation. No member name ribbon, since the
  /// whole page is already about one member.
  Widget _buildCompact(BuildContext context) {
    final theme = Theme.of(context);
    final time = _paymentTime();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _toggle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const GlassAsset(
                          GlassAssets.receiptRupee,
                          size: 32,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            time,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.secondaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Paid: ',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.secondaryText,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    inr(record.amount),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.success,
                    ),
                  ),
                  IconButton(
                    tooltip: _expanded ? 'Hide details' : 'Show details',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 30),
                    icon: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: AppColors.secondaryText,
                    ),
                    onPressed: _toggle,
                  ),
                ],
              ),
              if (_expanded) ...[
                const SizedBox(height: 8),
                const Divider(height: 1),
                const SizedBox(height: 10),
                _detailRow(theme, 'Method', record.method),
                if (record.notes.isNotEmpty)
                  _detailRow(theme, 'Note', record.notes),
                _allocationRows(context, theme),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: _shareButton(wide: true),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Original full card for the global Payment Records page.
  Widget _buildFull(BuildContext context) {
    final theme = Theme.of(context);
    final time = _paymentTime();
    final rentPeriod = record.periodStartIso.isEmpty
        ? '-'
        : '${fmtDateShortIso(record.periodStartIso)} – ${fmtDateShortIso(record.periodEndIso)}';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _toggle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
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
                            AppColors.primary,
                            AppColors.primary.withValues(alpha: 0.7),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: const BorderRadius.only(
                          bottomRight: Radius.circular(20),
                        ),
                      ),
                      child: Text(
                        record.memberName,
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
                        'Paid :',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.secondaryText,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        inr(record.amount),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.success,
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
                      const GlassAsset(
                        GlassAssets.receiptRupee,
                        size: 32,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          time,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: _shareButton(),
                      ),
                    ],
                  ),
                  if (_expanded) ...[
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    _detailRow(theme, 'Room', record.roomNumber),
                    if (record.memberMobile.isNotEmpty)
                      _detailRow(theme, 'Phone', record.memberMobile),
                    _detailRow(theme, 'Rent period', rentPeriod),
                    _detailRow(theme, 'Method', record.method),
                    if (record.notes.isNotEmpty)
                      _detailRow(theme, 'Note', record.notes),
                    _allocationRows(context, theme),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 'HH:mm  ·  date' from the payment's own date, falling back to saved time.
  String _paymentTime() {
    final clock = fmtTimeIso(record.createdAtIso);
    final createdAt = DateTime.tryParse(record.createdAtIso)?.toLocal();
    final paymentDate = record.dateIso.isEmpty && createdAt != null
        ? fmtDateMedium(createdAt)
        : fmtDateIso(record.dateIso);
    return clock.isEmpty ? paymentDate : '$clock  ·  $paymentDate';
  }

  Widget _detailRow(ThemeData theme, String label, String value) {
    return Padding(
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
  }

  Widget _allocationRows(BuildContext context, ThemeData theme) {
    if (record.allocations.isNotEmpty) {
      return Column(
        children: [
          const SizedBox(height: 4),
          _allocationBreakdown(context, theme),
        ],
      );
    }
    if (record.allocOverdue != null) {
      return Column(
        children: [
          const SizedBox(height: 8),
          _detailRow(
            theme,
            'Allocation',
            'Overdue ${inr(record.allocOverdue!)} · Current ${inr(record.allocCurrent ?? 0)}',
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  /// Per-cycle split of what this payment actually paid for - the same view the
  /// record-payment drawer shows before saving. Rows come back from the server
  /// in allocation order (oldest overdue cycle first), so they are shown as-is.
  Widget _allocationBreakdown(BuildContext context, ThemeData theme) {
    final allocations = record.allocations;
    final overdueCount = allocations.where((a) => a.overdue).length;
    final toOverdue = allocations
        .where((a) => a.overdue)
        .fold<double>(0, (s, a) => s + a.amount);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.successSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Allocation',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                overdueCount == 0
                    ? 'Current only'
                    : overdueCount == allocations.length
                    ? 'All overdue'
                    : '${inr(toOverdue)} overdue',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final a in allocations)
            AllocationPeriodRow(
              label: cycleRangeLabel(a.periodStartIso, a.periodEndIso),
              amount: a.amount,
              overdue: a.overdue,
            ),
        ],
      ),
    );
  }
}
