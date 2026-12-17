import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'glass_asset.dart';
import 'motion.dart';
import 'status_colors.dart';
import 'success_page.dart';
import 'widgets.dart';

/// Edit one saved payment's amount and note on its own page, matching the
/// room/member edit forms. Returns true when the payment was updated.
class PaymentEditPage extends StatefulWidget {
  const PaymentEditPage({super.key, required this.api, required this.record});

  final ApiClient api;
  final PaymentRecord record;

  @override
  State<PaymentEditPage> createState() => _PaymentEditPageState();
}

class _PaymentEditPageState extends State<PaymentEditPage> {
  late final TextEditingController _amount;
  late final TextEditingController _notes;
  bool _busy = false;
  String? _error;

  /// Snapshot shown on the confirmation screen after a successful update.
  _SavedPayment? _saved;

  @override
  void initState() {
    super.initState();
    final value = widget.record.amount;
    _amount = TextEditingController(
      text: value % 1 == 0
          ? value.toStringAsFixed(0)
          : value.toStringAsFixed(2),
    );
    _notes = TextEditingController(text: widget.record.notes);
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _amount.text.trim().replaceAll(',', '');
    final parsed = double.tryParse(text);
    if (parsed == null || parsed <= 0) {
      setState(() => _error = 'Enter a valid amount greater than 0.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.updatePayment(
        paymentId: widget.record.id,
        amount: text,
        notes: _notes.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _saved = _SavedPayment(amount: parsed, notes: _notes.text.trim());
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not reach the server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    if (saved != null) {
      return SuccessScreen(
        title: 'Payment updated successfully',
        message: 'The payment for ${widget.record.memberName} has been saved.',
        detailsTitle: 'Payment details',
        nextStep: 'Rent totals were recalculated for every affected cycle.',
        details: [
          SuccessDetail(
            label: 'Amount',
            value: inr(saved.amount),
            icon: Icons.currency_rupee,
          ),
          SuccessDetail(
            label: 'Member',
            value: widget.record.memberName,
            icon: Icons.person_outline,
          ),
          if (saved.notes.isNotEmpty)
            SuccessDetail(
              label: 'Note',
              value: saved.notes,
              icon: Icons.notes_outlined,
            ),
        ],
        onBack: () => Navigator.of(context).pop(true),
        actions: [
          SuccessAction(
            label: 'View records',
            icon: Icons.receipt_long_outlined,
            style: SuccessActionStyle.filled,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        leading: PressScale(
          enabled: !_busy,
          child: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          ),
        ),
        centerTitle: true,
        title: const Text(
          'Edit Payment',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            if (_error != null) ...[
              ShakeOnError(
                trigger: _error,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(_error!),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _amount,
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
              maxLength: 500,
              maxLines: 3,
              minLines: 1,
            ),
          ],
        ),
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
                child: AnimatedSwitcher(
                  duration: MotionDuration.quick,
                  child: _busy
                      ? const SizedBox(
                          key: ValueKey('busy'),
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Row(
                          key: ValueKey('idle'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GlassAsset(GlassAssets.saveChanges, size: 18),
                            SizedBox(width: 8),
                            Text('Save changes'),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Values captured at save time so the confirmation shows exactly what was
/// submitted, even if the user would otherwise navigate away.
class _SavedPayment {
  const _SavedPayment({required this.amount, required this.notes});

  final double amount;
  final String notes;
}
