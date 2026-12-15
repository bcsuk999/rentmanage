import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'glass_asset.dart';
import 'motion.dart';
import 'selection_sheet.dart';
import 'status_colors.dart';
import 'success_page.dart';
import 'widgets.dart';

/// Colour and soft background for one expense type. The mark itself is the
/// glass asset from [ExpenseAssets].
class ExpenseTypeStyle {
  const ExpenseTypeStyle(this.color, this.soft);

  final Color color;
  final Color soft;
}

ExpenseTypeStyle expenseTypeStyle(String type) {
  switch (type) {
    case 'Electricity':
      return const ExpenseTypeStyle(AppColors.warning, AppColors.warningSoft);
    case 'Water':
      return const ExpenseTypeStyle(AppColors.sky, AppColors.skySoft);
    case 'Damages':
      return const ExpenseTypeStyle(AppColors.danger, AppColors.dangerSoft);
    default:
      return const ExpenseTypeStyle(AppColors.primary, AppColors.primarySoft);
  }
}

/// Opens the record-expense drawer and returns true when an expense was saved.
/// Same presentation and layout as the record-payment drawer.
Future<bool> showExpenseDrawer(
  BuildContext context, {
  required ApiClient api,
  double? totalExpense,
}) async {
  final result = await Navigator.of(context).push<bool>(
    DrawerRoute<bool>(
      page: ExpenseDrawer(api: api, totalExpense: totalExpense),
      barrierColor: AppColors.mainText.withValues(alpha: 0.35),
    ),
  );
  return result == true;
}

/// Full-screen drawer for recording one expense: type, amount and remark, then
/// the same confirmation screen the payment drawer shows.
class ExpenseDrawer extends StatefulWidget {
  const ExpenseDrawer({super.key, required this.api, this.totalExpense});

  final ApiClient api;

  /// Current expense total, mirrored in the header like "Total due" on the
  /// payment drawer.
  final double? totalExpense;

  @override
  State<ExpenseDrawer> createState() => _ExpenseDrawerState();
}

/// Values captured at save time so the confirmation shows what was submitted.
class _SavedExpense {
  const _SavedExpense({
    required this.amount,
    required this.type,
    required this.remark,
    required this.date,
  });

  final double amount;
  final String type;
  final String remark;
  final String date;
}

class _ExpenseDrawerState extends State<ExpenseDrawer> {
  final _remark = TextEditingController();
  final _amount = TextEditingController();
  String _type = expenseTypes.first;
  bool _busy = false;
  String? _error;
  _SavedExpense? _saved;

  @override
  void dispose() {
    _remark.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickType() async {
    final picked = await showSelectionSheet<String>(
      context: context,
      title: 'Expense type',
      options: [
        for (final type in expenseTypes)
          SelectionOption(
            value: type,
            label: type,
            leadingWidget: GlassAsset(ExpenseAssets.forType(type), size: 24),
            selected: type == _type,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _type = picked);
  }

  Future<void> _submit() async {
    final remark = _remark.text.trim();
    final amountText = _amount.text.trim().replaceAll(',', '');
    final amount = double.tryParse(amountText);
    if (remark.isEmpty) {
      setState(() => _error = 'Remark is required.');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Amount must be greater than zero.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await widget.api.recordExpense(
        expenseType: _type,
        remark: remark,
        amount: amountText,
      );
      if (!mounted) return;
      setState(() {
        _saved = _SavedExpense(
          amount: saved.amount,
          type: saved.type,
          remark: saved.remark,
          date: fmtDateIso(saved.dateIso),
        );
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not reach the server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _recordAnother() {
    setState(() {
      _saved = null;
      _amount.clear();
      _remark.clear();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    if (saved != null) {
      return SuccessScreen(
        title: 'Expense recorded successfully',
        message: '${inr(saved.amount)} recorded for ${saved.type}.',
        detailsTitle: 'Expense details',
        nextStep: 'The expense total has been updated.',
        details: [
          SuccessDetail(
            label: 'Type',
            value: saved.type,
            icon: Icons.receipt_long_outlined,
          ),
          SuccessDetail(
            label: 'Amount',
            value: inr(saved.amount),
            icon: Icons.currency_rupee,
          ),
          SuccessDetail(
            label: 'Remark',
            value: saved.remark,
            icon: Icons.notes_outlined,
          ),
          SuccessDetail(
            label: 'Date',
            value: saved.date,
            icon: Icons.calendar_today_outlined,
          ),
        ],
        onBack: () => Navigator.of(context).pop(true),
        actions: [
          SuccessAction(
            label: 'Record another',
            icon: Icons.add_task,
            style: SuccessActionStyle.outlined,
            onPressed: _recordAnother,
          ),
          SuccessAction(
            label: 'Done',
            icon: Icons.check,
            style: SuccessActionStyle.filled,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
    }
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _header(theme),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
              child: _form(theme),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.card,
          boxShadow: [
            BoxShadow(
              color: AppColors.mainText.withValues(alpha: 0.16),
              blurRadius: 12,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: SizedBox(
              height: 50,
              child: BarActionPill(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GlassAsset(GlassAssets.saveChanges, size: 18),
                          SizedBox(width: 6),
                          Text('Record Expense'),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        boxShadow: [
          BoxShadow(
            color: AppColors.mainText.withValues(alpha: 0.16),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: kToolbarHeight,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: PressScale(
                  enabled: !_busy,
                  child: IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).pop(false),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 104),
                child: Text(
                  'Record Expense',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
              if (widget.totalExpense != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Total expense',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.secondaryText,
                          ),
                        ),
                        Text(
                          inr(widget.totalExpense!),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _form(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.dangerSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(_error!),
          ),
          const SizedBox(height: 12),
        ],
        _label(theme, 'Expense Type *'),
        const SizedBox(height: 6),
        PressScale(
          child: InkWell(
            onTap: _pickType,
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              decoration: const InputDecoration(
                suffixIcon: Icon(Icons.keyboard_arrow_down),
              ),
              child: Row(
                children: [
                  GlassAsset(ExpenseAssets.forType(_type), size: 24),
                  const SizedBox(width: 8),
                  Text(_type, style: theme.textTheme.bodyLarge),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _label(theme, 'Amount *'),
        const SizedBox(height: 6),
        TextField(
          controller: _amount,
          decoration: const InputDecoration(
            labelText: 'Amount (₹)',
            prefixText: '₹ ',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        _label(theme, 'Remark *'),
        const SizedBox(height: 6),
        TextField(
          controller: _remark,
          decoration: const InputDecoration(
            labelText: 'Remark',
            hintText: 'e.g. October EB bill',
          ),
          maxLines: 2,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
        ),
      ],
    );
  }

  Widget _label(ThemeData theme, String text) => Text(
    text,
    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
  );
}
