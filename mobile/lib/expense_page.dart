import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'export_service.dart';
import 'expense_drawer.dart';
import 'filter_bottom_sheet.dart';
import 'glass_asset.dart';
import 'motion.dart';
import 'selection_sheet.dart';
import 'status_colors.dart';
import 'widgets.dart';

/// Expense records (electricity, water, damages, other): summary card, search,
/// type/date filters, newest-first paging, export and a sheet for recording a
/// new expense.
class ExpensePage extends StatefulWidget {
  const ExpensePage({super.key, required this.api});

  final ApiClient api;

  @override
  State<ExpensePage> createState() => _ExpensePageState();
}

class _ExpensePageState extends State<ExpensePage> {
  final List<ExpenseRecord> _rows = [];
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  String _searchQuery = '';
  int _page = 1;
  int _pages = 1;
  int _total = 0;
  double _totalAmount = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String _type = 'All';
  DateTime? _from;
  DateTime? _to;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String? _dateInput(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  bool get _hasFilters => _type != 'All' || _from != null || _to != null;

  bool get _hasQuery => _hasFilters || _searchQuery.isNotEmpty;

  Future<bool> _load({bool reset = false, bool soft = false}) async {
    if (reset) {
      setState(() {
        // Keep the rows on screen when soft: no skeleton flash over data we
        // already have.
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
      final result = await widget.api.expenses(
        expenseType: _type == 'All' ? null : _type,
        q: _searchQuery.isEmpty ? null : _searchQuery,
        from: _dateInput(_from),
        to: _dateInput(_to),
        page: reset ? 1 : _page + 1,
      );
      if (!mounted) return false;
      setState(() {
        if (reset) _rows.clear();
        _rows.addAll(result.rows);
        _page = result.page;
        _pages = result.pages;
        _total = result.total;
        _totalAmount = result.totalAmount;
        _loading = false;
        _loadingMore = false;
      });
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

  void _runSearch([String? value]) {
    _searchFocus.unfocus();
    setState(() => _searchQuery = (value ?? _searchController.text).trim());
    _load(reset: true, soft: _rows.isNotEmpty);
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _type = 'All';
      _from = null;
      _to = null;
      _searchQuery = '';
    });
    _load(reset: true);
  }

  /// Same filter sheet (and loading state) as the payment records page, with
  /// the expense type in place of the payment mode.
  Future<void> _openFilters() async {
    await FilterBottomSheet.show(
      context,
      accent: AppColors.primary,
      options: ['All', ...expenseTypes],
      modeLabel: 'Expense Type',
      initial: FilterSelection(method: _type, from: _from, to: _to),
      onApply: (selection) async {
        setState(() {
          _type = selection.method;
          _from = selection.from;
          _to = selection.to;
        });
        // Keep the current rows on screen: the sheet owns the loading state.
        await _load(reset: true, soft: true);
      },
    );
  }

  Future<void> _openAddExpense() async {
    final added = await showExpenseDrawer(
      context,
      api: widget.api,
      totalExpense: _totalAmount,
    );
    if (added && mounted) {
      toastOk(context, 'Expense recorded');
      await _load(reset: true, soft: _rows.isNotEmpty);
    }
  }

  /// Every record matching the on-screen filters, not just the loaded pages.
  Future<ExportTable?> _buildExportTable() async {
    final rows = <ExpenseRecord>[];
    try {
      var page = 1;
      var pages = 1;
      do {
        final result = await widget.api.expenses(
          expenseType: _type == 'All' ? null : _type,
          q: _searchQuery.isEmpty ? null : _searchQuery,
          from: _dateInput(_from),
          to: _dateInput(_to),
          page: page,
        );
        rows.addAll(result.rows);
        pages = result.pages;
        page++;
      } while (page <= pages);
    } catch (_) {
      return null;
    }
    final total = rows.fold<double>(0, (sum, r) => sum + r.amount);
    return ExportTable(
      title: 'Expense Records',
      fileNamePrefix: 'expenses',
      headers: const ['Date', 'Type', 'Remark', 'Amount'],
      rows: rows
          .map(
            (r) => <String>[
              fmtDateIso(r.dateIso),
              r.type,
              r.remark,
              r.amount.toStringAsFixed(0),
            ],
          )
          .toList(),
      meta: [
        'Generated: ${fmtDateMedium(DateTime.now())}',
        'Type: $_type',
        if (_from != null) 'From: ${fmtDateMedium(_from!)}',
        if (_to != null) 'To: ${fmtDateMedium(_to!)}',
        if (_searchQuery.isNotEmpty) 'Search: $_searchQuery',
      ],
      summary: {'Records': '${rows.length}', 'Total expense': inr(total)},
      moneyColumns: const {3},
      columnWeights: const {0: 1.2, 1: 1.2, 2: 4.0, 3: 1.3},
    );
  }

  Future<void> _export() =>
      showExportSheet(context, loadTable: _buildExportTable);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        leading: const BackButton(),
        centerTitle: true,
        title: const Text(
          'Expenses',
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddExpense,
        backgroundColor: AppColors.danger,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Add Expense'),
      ),
      body: Column(
        children: [
          _filterBar(context),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }

  /// Search field followed by the search and filter triggers, like the payment
  /// records page.
  Widget _filterBar(BuildContext context) {
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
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
                hintText: 'Search any expense',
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
          _IconTrigger(
            asset: ActionAssets.homeSearch,
            tooltip: 'Search',
            onPressed: () => _runSearch(),
          ),
          const SizedBox(width: 6),
          _IconTrigger(
            asset: ActionAssets.recordsFilter,
            tooltip: 'Filters',
            active: _hasFilters,
            onPressed: _openFilters,
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          SkeletonBlock(height: 64),
          SizedBox(height: 12),
          SkeletonBlock(height: 84),
          SizedBox(height: 12),
          SkeletonBlock(height: 84),
        ],
      );
    }
    if (_error != null && _rows.isEmpty) {
      return ListView(
        children: [
          ErrorPanel(message: _error!, onRetry: () => _load(reset: true)),
        ],
      );
    }
    if (_rows.isEmpty) {
      return ListView(
        children: [
          EmptyPanel(
            icon: _hasQuery
                ? Icons.search_off_outlined
                : Icons.receipt_long_outlined,
            illustration: _hasQuery
                ? EmptyAssets.noSearch
                : EmptyAssets.noPayments,
            title: _hasQuery ? 'No Matching Expenses' : 'No Expenses Recorded',
            body: _hasQuery
                ? 'Try clearing your search or filters.'
                : 'Electricity, water, damages and other expenses will appear here.',
            actionLabel: _hasQuery ? 'Reset Filters' : null,
            onAction: _hasQuery ? _resetFilters : null,
          ),
        ],
      );
    }
    final list = ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      itemCount: _rows.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: _summaryCard(),
            ),
          );
        }
        final rowIndex = index - 1;
        if (rowIndex == _rows.length) {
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
        final row = _rows[rowIndex];
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Reveal(
                key: ValueKey('expense-${row.id}'),
                delay: MotionDuration.stagger * (rowIndex % 8),
                duration: MotionDuration.fast,
                offset: MotionDistance.base,
                child: _ExpenseCard(record: row),
              ),
            ),
          ),
        );
      },
    );
    return RefreshIndicator(
      onRefresh: () async {
        final ok = await _load(reset: true, soft: true);
        if (ok && context.mounted) toastOk(context, 'Refresh success');
      },
      child: list,
    );
  }

  /// Same split card as the overdue page: total spent on the left, record count
  /// on the right, both for the whole filtered set.
  Widget _summaryCard() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SplitSummaryCard(
        left: SplitSummaryFigure(
          iconAsset: SummaryAssets.expense,
          value: inr(_totalAmount),
          label: 'Total expense',
          color: AppColors.danger,
        ),
        right: SplitSummaryFigure(
          iconAsset: SummaryAssets.records,
          value: '$_total',
          label: 'Records',
          color: AppColors.danger,
        ),
      ),
    );
  }
}

/// Square outlined trigger used for the search and filter buttons.
class _IconTrigger extends StatelessWidget {
  const _IconTrigger({
    required this.asset,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final String asset;
  final String tooltip;
  final VoidCallback onPressed;

  /// Tinted when a filter is applied.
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
          message: tooltip,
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
            child: GlassAsset(asset, size: 24),
          ),
        ),
      ),
    );
  }
}

/// One expense row: type, remark, date and amount.
/// One expense record as a receipt card, mirroring the payment records card:
/// a coloured edge, a tappable summary and an expandable metadata stub.
class _ExpenseCard extends StatefulWidget {
  const _ExpenseCard({required this.record});

  final ExpenseRecord record;

  @override
  State<_ExpenseCard> createState() => _ExpenseCardState();
}

class _ExpenseCardState extends State<_ExpenseCard> {
  bool _expanded = false;

  ExpenseRecord get record => widget.record;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final style = expenseTypeStyle(record.type);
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
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(width: 4, color: style.color),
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
                      _summary(style),
                      AnimatedSize(
                        duration: MotionDuration.fast,
                        curve: MotionCurve.smoothOut,
                        alignment: Alignment.topCenter,
                        child: _expanded
                            ? _details()
                            : const SizedBox(width: double.infinity),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 14),
                        child: DottedDivider(),
                      ),
                      _footer(),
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

  /// Always-visible head: type mark, type + remark, amount and the expander.
  Widget _summary(ExpenseTypeStyle style) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: style.soft,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: GlassAsset(ExpenseAssets.forType(record.type), size: 24),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.type,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.mainText,
                    height: 1.2,
                  ),
                ),
                if (record.remark.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    record.remark,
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
              ],
            ),
          ),
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Spent',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.secondaryText,
                  height: 1.2,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                inr(record.amount),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.danger,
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
        ],
      ),
    );
  }

  /// Receipt stub revealed under the summary: the metadata grid.
  Widget _details() {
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
                  Expanded(child: _meta('Expense Type', record.type)),
                  const SizedBox(width: 16),
                  Expanded(child: _meta('Amount', inr(record.amount))),
                ],
              ),
              if (record.remark.isNotEmpty) ...[
                const SizedBox(height: 10),
                _meta('Remark', record.remark.trim()),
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

  /// Receipt footer: the saved clock beside the expense date.
  Widget _footer() {
    final clock = fmtTimeIso(record.createdAtIso);
    final date = fmtDateIso(record.dateIso);
    final stamp = clock.isEmpty
        ? date
        : date.isEmpty
        ? clock
        : '$clock · $date';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Text(
        stamp.isEmpty ? 'Date unavailable' : stamp,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.secondaryText,
        ),
      ),
    );
  }
}
