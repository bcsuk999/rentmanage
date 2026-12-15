import 'package:flutter/material.dart';

/// Palette for the sheet. Pass [FilterBottomSheet.accent] to match your theme.
const Color _accent = Color(0xFF635BDB);
const Color _surface = Colors.white;
const Color _text = Color(0xFF172033);
const Color _muted = Color(0xFF64748B);
const Color _border = Color(0xFFE5E9F2);
const Color _danger = Color(0xFFDC2626);

/// Payment modes offered by the records list, with "All" as the default.
const List<String> _paymentModes = <String>[
  'All',
  'Cash',
  'UPI',
  'Bank Transfer',
  'Other',
];

/// The three values this sheet owns.
@immutable
class FilterSelection {
  const FilterSelection({this.method = 'All', this.from, this.to});

  final String method;
  final DateTime? from;
  final DateTime? to;

  bool get isDefault => method == 'All' && from == null && to == null;
}

void main() => runApp(const FilterSheetDemo());

/// Minimal demo host for the sheet.
class FilterSheetDemo extends StatelessWidget {
  const FilterSheetDemo({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: _accent),
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      ),
      home: const _FilterDemoHome(),
    );
  }
}

class _FilterDemoHome extends StatelessWidget {
  const _FilterDemoHome();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payment Records')),
      body: Center(
        child: ActionChip(
          avatar: const Icon(Icons.tune_rounded, size: 18),
          label: const Text('Open Filters'),
          onPressed: () => FilterBottomSheet.show(context),
        ),
      ),
    );
  }
}

/// Navi-style transaction filter sheet: a category chip row, from date and to
/// date. Shared by Payment Records (payment mode) and Expenses (expense type).
class FilterBottomSheet extends StatefulWidget {
  const FilterBottomSheet({
    super.key,
    this.accent = _accent,
    this.options = _paymentModes,
    this.modeLabel = 'Payment Mode',
    this.initial = const FilterSelection(),
    this.onApply,
  });

  /// Single customizable accent used for selected controls and the CTA.
  final Color accent;

  /// Chip options. Defaults match the app's payment methods plus "All".
  final List<String> options;

  /// Title above the chip row, e.g. 'Payment Mode' or 'Expense Type'.
  final String modeLabel;

  /// Values shown when the sheet opens.
  final FilterSelection initial;

  /// Optional async work (e.g. reloading the list) run while loading is shown.
  final Future<void> Function(FilterSelection selection)? onApply;

  static Future<FilterSelection?> show(
    BuildContext context, {
    Color accent = _accent,
    List<String> options = _paymentModes,
    String modeLabel = 'Payment Mode',
    FilterSelection initial = const FilterSelection(),
    Future<void> Function(FilterSelection selection)? onApply,
  }) {
    return showModalBottomSheet<FilterSelection>(
      context: context,
      isScrollControlled: true,
      // Handles top/left/right insets; the footer adds its own bottom SafeArea.
      useSafeArea: true,
      backgroundColor: _surface,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      builder: (_) => FilterBottomSheet(
        accent: accent,
        options: options,
        modeLabel: modeLabel,
        initial: initial,
        onApply: onApply,
      ),
    );
  }

  @override
  State<FilterBottomSheet> createState() => _FilterBottomSheetState();
}

class _FilterBottomSheetState extends State<FilterBottomSheet> {
  late String _method;
  DateTime? _from;
  DateTime? _to;
  bool _applying = false;

  bool get _invalidRange =>
      _from != null && _to != null && _from!.isAfter(_to!);

  @override
  void initState() {
    super.initState();
    _method = widget.initial.method;
    _from = widget.initial.from;
    _to = widget.initial.to;
  }

  void _reset() {
    setState(() {
      _method = 'All';
      _from = null;
      _to = null;
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (isFrom ? _from : _to) ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
      helpText: isFrom ? 'Select from date' : 'Select to date',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _from = picked;
      } else {
        _to = picked;
      }
    });
  }

  Future<void> _apply() async {
    if (_invalidRange) return;
    final selection = FilterSelection(method: _method, from: _from, to: _to);
    final onApply = widget.onApply;
    if (onApply == null) {
      Navigator.of(context).pop(selection);
      return;
    }

    setState(() => _applying = true);
    try {
      await onApply(selection);
    } catch (_) {
      // The caller owns error reporting; still leave the loading state.
    } finally {
      if (mounted) {
        setState(() => _applying = false);
        // Let PopScope rebuild with canPop: true before popping.
        await Future<void>.delayed(Duration.zero);
        if (mounted) Navigator.of(context).pop(selection);
      }
    }
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: _text,
        ),
      ),
    );
  }

  Widget _modeChip(String mode, Color accent) {
    final selected = _method == mode;
    return ChoiceChip(
      label: Text(mode),
      labelStyle: TextStyle(
        fontSize: 13,
        color: selected ? accent : _muted,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
      selected: selected,
      showCheckmark: false,
      backgroundColor: _surface,
      selectedColor: accent.withValues(alpha: 0.10),
      side: BorderSide(color: selected ? accent : _border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _method = mode),
    );
  }

  Widget _dateBox({
    required String label,
    required DateTime? date,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final hasDate = date != null;
    final value = hasDate
        ? '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}'
        : 'Select date';
    return Material(
      color: _surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: hasDate ? accent : _border,
          width: hasDate ? 1.4 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(
                  Icons.calendar_today_rounded,
                  size: 18,
                  color: hasDate ? accent : _muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(fontSize: 11, color: _muted),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: hasDate ? _text : _muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Same loading treatment as the export sheet: tinted circle, thick ring and
  /// a short title + supporting line.
  Widget _loading(Color accent) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.08),
            ),
            child: Center(
              child: SizedBox(
                width: 46,
                height: 46,
                child: CircularProgressIndicator(strokeWidth: 4, color: accent),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Applying filters...',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 6),
          const Text(
            'Fetching records that match your selection.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _controls(Color accent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(widget.modeLabel),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mode in widget.options) _modeChip(mode, accent),
          ],
        ),
        const SizedBox(height: 24),
        _sectionTitle('Date Range'),
        Row(
          children: [
            Expanded(
              child: _dateBox(
                label: 'From Date',
                date: _from,
                accent: accent,
                onTap: () => _pickDate(isFrom: true),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _dateBox(
                label: 'To Date',
                date: _to,
                accent: accent,
                onTap: () => _pickDate(isFrom: false),
              ),
            ),
          ],
        ),
        if (_invalidRange)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'From date must be before to date.',
              style: TextStyle(fontSize: 12, color: _danger),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    return PopScope<void>(
      canPop: !_applying,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle.
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: _border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),

            // Header changes with the phase, like the export sheet.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Row(
                children: [
                  Text(
                    _applying ? 'Applying filters' : 'Filters',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: _text,
                    ),
                  ),
                  const Spacer(),
                  if (!_applying)
                    TextButton(
                      onPressed: _reset,
                      style: TextButton.styleFrom(
                        foregroundColor: accent,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text(
                        'Reset',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
            if (!_applying)
              const Divider(height: 1, thickness: 1, color: _border),

            if (_applying)
              _loading(accent)
            else
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                  child: _controls(accent),
                ),
              ),

            // Footer only in the choosing phase.
            if (!_applying)
              Container(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: _border, width: 1)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                    child: SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton(
                        onPressed: _invalidRange ? null : _apply,
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          disabledBackgroundColor: accent.withValues(
                            alpha: 0.55,
                          ),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: const Text('Apply Filters'),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
