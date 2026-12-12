import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:lottie/lottie.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'app_theme.dart';
import 'export_download_io.dart' if (dart.library.html) 'export_download_web.dart';
import 'export_models.dart';
import 'glass_asset.dart';
import 'motion.dart';
import 'status_colors.dart';

export 'export_models.dart';

/// Generates the bytes for a report without touching the filesystem.
Future<Uint8List> buildExportBytes(
  ExportTable table,
  ExportFormat format,
) async {
  switch (format) {
    case ExportFormat.pdf:
      return _buildPdf(table);
    case ExportFormat.xlsx:
      return _buildXlsx(table);
  }
}

/// Generates the report and hands it to the platform saver: a browser download
/// on web, or a documents-folder file plus share sheet on mobile/desktop.
Future<void> saveExport(ExportTable table, ExportFormat format) async {
  final bytes = await buildExportBytes(table, format);
  await downloadExport(table, format, bytes);
}

/// Failure with a message that is safe to show inside the export sheet.
class ExportFailure implements Exception {
  const ExportFailure(this.message);

  final String message;
}

/// Phases rendered inside the one export sheet.
enum _ExportPhase { choosing, loading, success, error }

/// The same check animation used by the app's success screens.
const String exportSuccessAsset = 'assets/success.json';

/// Opens the export sheet. It owns the whole flow — format choice, loading and
/// the result — so the user stays in one place from start to finish.
///
/// Pass [loadTable] for a regular table report (PDF/Excel choice). Pass
/// [exportPdf] for a custom PDF-only export; the sheet opens and runs it
/// immediately, with the same loading and result states.
Future<void> showExportSheet(
  BuildContext context, {
  Future<ExportTable?> Function()? loadTable,
  Future<void> Function()? exportPdf,
}) {
  assert(loadTable != null || exportPdf != null);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    backgroundColor: Colors.white,
    elevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ExportSheet(loadTable: loadTable, exportPdf: exportPdf),
  );
}

class _ExportSheet extends StatefulWidget {
  const _ExportSheet({this.loadTable, this.exportPdf});

  final Future<ExportTable?> Function()? loadTable;
  final Future<void> Function()? exportPdf;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  late _ExportPhase _phase;
  ExportFormat _format = ExportFormat.pdf;
  ExportTable? _table;
  String _error = '';

  bool get _pdfOnly => widget.exportPdf != null;

  @override
  void initState() {
    super.initState();
    // PDF-only exports skip format choice and run as soon as the sheet opens.
    _phase = _pdfOnly ? _ExportPhase.loading : _ExportPhase.choosing;
    if (_pdfOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runPdf());
    }
  }

  String get _formatLabel =>
      _format == ExportFormat.pdf ? 'PDF' : 'Excel workbook';

  Future<void> _run(ExportFormat format) async {
    setState(() {
      _format = format;
      _phase = _ExportPhase.loading;
    });
    try {
      final table = await widget.loadTable?.call();
      if (table == null) {
        throw const ExportFailure(
          'Could not load the report. Try again.',
        );
      }
      if (table.rows.isEmpty) {
        throw const ExportFailure('Nothing to export for these filters.');
      }
      await saveExport(table, format);
      if (!mounted) return;
      setState(() {
        _table = table;
        _phase = _ExportPhase.success;
      });
    } catch (e) {
      debugPrint('Export failed: $e');
      if (!mounted) return;
      setState(() {
        _error = e is ExportFailure
            ? e.message
            : 'Could not download the export. Please try again.';
        _phase = _ExportPhase.error;
      });
    }
  }

  Future<void> _runPdf() async {
    setState(() => _phase = _ExportPhase.loading);
    try {
      await widget.exportPdf!();
      if (!mounted) return;
      setState(() => _phase = _ExportPhase.success);
    } catch (e) {
      debugPrint('Export failed: $e');
      if (!mounted) return;
      setState(() {
        _error = 'Could not download the export. Please try again.';
        _phase = _ExportPhase.error;
      });
    }
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope<void>(
      canPop: _phase != _ExportPhase.loading,
      child: SafeArea(
        child: AnimatedSize(
          duration: MotionDuration.fast,
          curve: MotionCurve.smoothOut,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.dividerColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _heading(theme),
                const SizedBox(height: 12),
                switch (_phase) {
                  _ExportPhase.choosing => _choosing(),
                  _ExportPhase.loading => _loading(),
                  _ExportPhase.success => _success(),
                  _ExportPhase.error => _errorView(),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _heading(ThemeData theme) {
    final title = switch (_phase) {
      _ExportPhase.choosing => 'Download report',
      _ExportPhase.loading => 'Preparing your file',
      _ExportPhase.success => 'Download ready',
      _ExportPhase.error => 'Export failed',
    };
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (_phase != _ExportPhase.loading)
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close, size: 20),
            onPressed: _close,
          ),
      ],
    );
  }

  Widget _choosing() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _formatTile(
          icon: const GlassAsset(ActionAssets.pdfDownload, size: 32),
          title: 'PDF document',
          subtitle: 'Ready to print or send',
          onTap: () => _run(ExportFormat.pdf),
        ),
        const SizedBox(height: 8),
        _formatTile(
          icon: const GlassAsset(ActionAssets.excelDownload, size: 32),
          title: 'Excel workbook',
          subtitle: 'Editable .xlsx spreadsheet',
          onTap: () => _run(ExportFormat.xlsx),
        ),
      ],
    );
  }

  Widget _formatTile({
    required Widget icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      leading: icon,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right, size: 20),
      onTap: onTap,
    );
  }

  Widget _loading() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFFF1F0FD),
            ),
            child: const Center(
              child: SizedBox(
                width: 46,
                height: 46,
                child: CircularProgressIndicator(strokeWidth: 4),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Preparing $_formatLabel...',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 6),
          const Text(
            'Fetching every record that matches your filters.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _success() {
    final rows = _table?.summary['Records'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _SheetSuccessAnimation(),
          const SizedBox(height: 12),
          Text(
            '$_formatLabel downloaded',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            rows == null
                ? 'You can find the file in your downloads.'
                : '$rows records saved to your downloads.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.secondaryText,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _close,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _errorView() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.dangerSoft,
            ),
            child: const Center(
              child: Icon(
                Icons.error_outline_rounded,
                size: 38,
                color: AppColors.danger,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Could not download $_formatLabel',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 6),
          Text(
            _error,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.secondaryText,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _pdfOnly
                      ? _runPdf
                      : () => setState(() => _phase = _ExportPhase.choosing),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Try again'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: _close,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SheetSuccessAnimation extends StatelessWidget {
  const _SheetSuccessAnimation();

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.successSoft.withValues(alpha: 0.5),
      ),
      alignment: Alignment.center,
      child: reduceMotion
          ? const Icon(
              Icons.check_circle_rounded,
              size: 60,
              color: AppColors.success,
            )
          : Lottie.asset(
              exportSuccessAsset,
              fit: BoxFit.contain,
              repeat: false,
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// PDF
// ---------------------------------------------------------------------------

/// Builds the PDF table with every cell painted explicitly. Using hand-built
/// rows instead of [pw.TableHelper] guarantees one solid header and one global
/// light-gray/white stripe sequence across all columns, including the nested
/// grid used for a room name that spans several member rows.
pw.Widget _pdfReportTable(
  ExportTable table, {
  required pw.Font font,
  required pw.TextStyle cellStyle,
  required String Function(String) moneyText,
}) {
  final headerStyle = pw.TextStyle(
    font: font,
    fontSize: 8,
    fontWeight: pw.FontWeight.bold,
    color: PdfColors.white,
  );
  final line = PdfColor.fromInt(0xFFD9DEE8);
  final cellPadding = const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4);
  final headerDecoration = const pw.BoxDecoration(
    color: PdfColor.fromInt(0xFF34405A),
  );
  final stripeDecoration = const pw.BoxDecoration(
    color: PdfColor.fromInt(0xFFF1F3F5),
  );
  // No colour: the page's white shows through without painting a solid fill.
  const plainDecoration = pw.BoxDecoration();
  final border = pw.TableBorder.all(color: line, width: 0.5);

  String textAt(int row, int column) {
    final raw = table.rows[row][column];
    return table.moneyColumns.contains(column) ? moneyText(raw) : raw;
  }

  pw.Alignment alignment(int column) => table.moneyColumns.contains(column)
      ? pw.Alignment.centerRight
      : pw.Alignment.centerLeft;

  pw.BoxDecoration decorationFor(int row) =>
      row.isEven ? stripeDecoration : plainDecoration;

  pw.Widget cell(
    String text, {
    required int column,
    required int row,
    required bool header,
  }) {
    return pw.Container(
      padding: cellPadding,
      decoration: header ? headerDecoration : decorationFor(row),
      alignment: alignment(column),
      child: pw.Text(text, style: header ? headerStyle : cellStyle),
    );
  }

  pw.Table grid({
    required List<int> columns,
    required List<int> dataRows,
    bool includeHeader = true,
  }) {
    final children = <pw.TableRow>[];
    if (includeHeader) {
      children.add(
        pw.TableRow(
          verticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            for (final c in columns)
              cell(table.headers[c], column: c, row: 0, header: true),
          ],
        ),
      );
    }
    for (final r in dataRows) {
      children.add(
        pw.TableRow(
          verticalAlignment: pw.TableCellVerticalAlignment.full,
          children: [
            for (final c in columns)
              cell(textAt(r, c), column: c, row: r, header: false),
          ],
        ),
      );
    }
    return pw.Table(
      tableWidth: pw.TableWidth.max,
      border: border,
      columnWidths: {
        for (var i = 0; i < columns.length; i++)
          i: pw.FlexColumnWidth(table.columnWeights[columns[i]] ?? 1),
      },
      children: children,
    );
  }

  final allColumns = List<int>.generate(table.headers.length, (i) => i);
  if (table.spans.isEmpty) {
    return grid(
      columns: allColumns,
      dataRows: List<int>.generate(table.rows.length, (i) => i),
    );
  }

  final restColumns = allColumns.skip(1).toList();
  final spanByRow = {for (final span in table.spans) span.row: span};
  final groups = <List<int>>[];
  var r = 0;
  while (r < table.rows.length) {
    final span = spanByRow[r];
    var end = span == null ? r + 1 : r + span.rowSpan;
    if (end > table.rows.length) end = table.rows.length;
    groups.add([r, end]);
    r = end;
  }

  final restWeight = table.columnWeights.entries
      .where((entry) => entry.key > 0)
      .fold<double>(0, (sum, entry) => sum + entry.value);

  return pw.Table(
    tableWidth: pw.TableWidth.max,
    columnWidths: {
      0: pw.FlexColumnWidth(table.columnWeights[0] ?? 1),
      1: pw.FlexColumnWidth(restWeight <= 0 ? 1 : restWeight),
    },
    border: border,
    children: [
      pw.TableRow(
        verticalAlignment: pw.TableCellVerticalAlignment.middle,
        children: [
          cell(table.headers[0], column: 0, row: 0, header: true),
          grid(columns: restColumns, dataRows: const <int>[]),
        ],
      ),
      for (var g = 0; g < groups.length; g++)
        pw.TableRow(
          verticalAlignment: pw.TableCellVerticalAlignment.full,
          children: [
            // Room cells alternate per room, not per member row. Passing the
            // group index keeps the column striped even when a room spans
            // several rows.
            cell(
              textAt(groups[g][0], 0),
              column: 0,
              row: g,
              header: false,
            ),
            grid(
              columns: restColumns,
              dataRows: List.generate(
                groups[g][1] - groups[g][0],
                (i) => groups[g][0] + i,
              ),
              includeHeader: false,
            ),
          ],
        ),
    ],
  );
}

Future<Uint8List> _buildPdf(ExportTable table) async {
  pw.Font font;
  bool rupeeFont;
  try {
    final fontData = await rootBundle.load('assets/fonts/Lato-Regular.ttf');
    font = pw.Font.ttf(fontData);
    rupeeFont = true;
  } catch (_) {
    font = pw.Font.helvetica();
    rupeeFont = false;
  }

  final baseStyle = pw.TextStyle(font: font, fontSize: 8);
  final smallStyle = pw.TextStyle(
    font: font,
    fontSize: 8,
    color: PdfColors.grey700,
  );
  String moneyText(String raw) {
    final value = double.tryParse(raw.replaceAll(',', '')) ?? 0;
    return rupeeFont ? inr(value) : 'Rs. ${value.round()}';
  }

  final logo = await loadReportLogo();

  final pdf = pw.Document();
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      maxPages: 200,
      build: (context) => pdfReportBody(
        table,
        font: font,
        smallStyle: smallStyle,
        cellStyle: baseStyle,
        moneyText: moneyText,
        logo: logo,
      ),
      footer: (context) => _pdfFooter(context, smallStyle),
    ),
  );
  return pdf.save();
}

/// Loads the app logo used in PDF report headers.
Future<pw.MemoryImage?> loadReportLogo() async {
  try {
    final data = await rootBundle.load('logo.png');
    return pw.MemoryImage(data.buffer.asUint8List());
  } catch (_) {
    return null;
  }
}

/// One report's page content: the purple title bar, the meta lines, the
/// summary strip and the striped table. Shared so the member details PDF can
/// append payment records in exactly the same format as the Payments export.
List<pw.Widget> pdfReportBody(
  ExportTable table, {
  required pw.Font font,
  required pw.TextStyle smallStyle,
  required pw.TextStyle cellStyle,
  required String Function(String) moneyText,
  pw.MemoryImage? logo,
}) {
  return [
    pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF635BDB)),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Text(
            table.title,
            style: pw.TextStyle(
              font: font,
              fontSize: 17,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
          ),
          if (logo != null)
            pw.Container(
              width: 34,
              height: 34,
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(6),
              ),
              padding: const pw.EdgeInsets.all(3),
              child: pw.Image(logo, fit: pw.BoxFit.contain),
            )
          else
            pw.SizedBox(width: 34, height: 34),
        ],
      ),
    ),
    pw.SizedBox(height: 10),
    ...table.meta.map(
      (line) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Text(line, style: smallStyle),
      ),
    ),
    if (table.summary.isNotEmpty) ...[
      pw.SizedBox(height: 8),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: pw.BoxDecoration(
          color: PdfColor.fromInt(0xFFF1F0FD),
          borderRadius: pw.BorderRadius.circular(4),
        ),
        child: pw.Wrap(
          spacing: 18,
          runSpacing: 4,
          children: table.summary.entries
              .map(
                (entry) => pw.Text(
                  '${entry.key}: ${entry.value}',
                  style: pw.TextStyle(
                    font: font,
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromInt(0xFF3F35A8),
                  ),
                ),
              )
              .toList(),
        ),
      ),
    ],
    pw.SizedBox(height: 12),
    _pdfReportTable(
      table,
      font: font,
      cellStyle: cellStyle,
      moneyText: moneyText,
    ),
  ];
}

/// Bottom line shared by every report page: generator name and page number.
pw.Widget _pdfFooter(pw.Context context, pw.TextStyle style) {
  return pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text('Generated by Rent Manager', style: style),
      pw.Text(
        'Page ${context.pageNumber} of ${context.pagesCount}',
        style: style,
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Excel
// ---------------------------------------------------------------------------

Future<Uint8List> _buildXlsx(ExportTable table) async {
  final excel = Excel.createExcel();
  excel.rename('Sheet1', 'Payments');
  final sheet = excel['Payments'];

  final headerStyle = CellStyle(
    bold: true,
    fontColorHex: ExcelColor.fromHexString('FFFFFFFF'),
    backgroundColorHex: ExcelColor.fromHexString('FF34405A'),
    horizontalAlign: HorizontalAlign.Left,
    verticalAlign: VerticalAlign.Center,
    textWrapping: TextWrapping.WrapText,
  );
  // Allocation cells hold one line per cycle, so wrap and top-align them.
  final textStyle = CellStyle(
    textWrapping: TextWrapping.WrapText,
    verticalAlign: VerticalAlign.Top,
  );
  final moneyStyle = CellStyle(
    numberFormat: NumFormat.standard_4,
    horizontalAlign: HorizontalAlign.Right,
  );
  // Merged room names read better vertically centred in the tall cell.
  final mergedStyle = CellStyle(
    bold: true,
    horizontalAlign: HorizontalAlign.Left,
    verticalAlign: VerticalAlign.Center,
    textWrapping: TextWrapping.WrapText,
  );
  final titleStyle = CellStyle(
    bold: true,
    fontSize: 13,
    fontColorHex: ExcelColor.fromHexString('FF635BDB'),
  );

  for (var c = 0; c < table.headers.length; c++) {
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
        .value = TextCellValue(table.headers[c]);
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
        .cellStyle = headerStyle;
    var width = 12.0;
    if (table.moneyColumns.contains(c)) {
      width = 14;
    } else {
      final longest = table.rows.fold<int>(
        table.headers[c].length,
        (max, row) => row[c].length > max ? row[c].length : max,
      );
      width = (longest + 2).clamp(10, 32).toDouble();
    }
    sheet.setColumnWidth(c, width);
  }
  sheet.freezePanes(rows: 1);

  final spanStarts = {
    for (final span in table.spans) '${span.row}:${span.column}': span,
  };

  for (var r = 0; r < table.rows.length; r++) {
    final row = table.rows[r];
    var maxLines = 1;
    for (var c = 0; c < row.length; c++) {
      final index = CellIndex.indexByColumnRow(
        columnIndex: c,
        rowIndex: r + 1,
      );
      if (table.moneyColumns.contains(c)) {
        final cell = sheet.cell(index);
        cell.value = DoubleCellValue(
          double.tryParse(row[c].replaceAll(',', '')) ?? 0,
        );
        cell.cellStyle = moneyStyle;
      } else {
        final lines = row[c].split('\n').length;
        if (lines > maxLines) maxLines = lines;
        final cell = sheet.cell(index);
        cell.value = TextCellValue(row[c]);
        cell.cellStyle = spanStarts.containsKey('$r:$c') ? mergedStyle : textStyle;
      }
    }
    // Without a taller row the extra allocation lines stay hidden in Excel.
    sheet.setRowHeight(r + 1, (maxLines * 15).clamp(15, 90).toDouble());
  }

  for (final span in table.spans) {
    sheet.merge(
      CellIndex.indexByColumnRow(
        columnIndex: span.column,
        rowIndex: span.row + 1,
      ),
      CellIndex.indexByColumnRow(
        columnIndex: span.column,
        rowIndex: span.row + span.rowSpan,
      ),
    );
  }

  final summary = excel['Summary'];
  summary.cell(CellIndex.indexByString('A1')).value =
      TextCellValue(table.title);
  summary.cell(CellIndex.indexByString('A1')).cellStyle = titleStyle;
  var rowIndex = 2;
  for (final line in table.meta) {
    summary.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex))
        .value = TextCellValue(line);
    rowIndex++;
  }
  rowIndex++;
  for (final entry in table.summary.entries) {
    summary.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex))
        .value = TextCellValue(entry.key);
    summary.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex))
        .cellStyle = titleStyle;
    summary.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex))
        .value = TextCellValue(entry.value);
    rowIndex++;
  }
  summary.setColumnWidth(0, 24);
  summary.setColumnWidth(1, 22);
  excel.setDefaultSheet('Payments');

  final bytes = excel.save();
  if (bytes == null) {
    throw StateError('Could not build the Excel workbook.');
  }
  return Uint8List.fromList(bytes);
}
