import 'dart:typed_data';

/// The two formats a landlord can download a report in.
enum ExportFormat { pdf, xlsx }

extension ExportFormatLabel on ExportFormat {
  String get extension => this == ExportFormat.pdf ? 'pdf' : 'xlsx';
  String get mime => this == ExportFormat.pdf
      ? 'application/pdf'
      : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
}

/// A cell that occupies several consecutive data rows.
///
/// Used for a room name shared by multiple members: the name appears once and
/// the cell grows to cover every member row in that room.
class ExportCellSpan {
  const ExportCellSpan({
    required this.row,
    required this.column,
    required this.rowSpan,
  });

  /// Zero-based data row where the merged cell starts.
  final int row;

  /// Zero-based column index to merge vertically.
  final int column;

  /// Number of data rows the cell covers, including the first one.
  final int rowSpan;
}

/// A page-agnostic description of a downloadable report.
///
/// Money columns hold plain numeric strings; the PDF rendering adds the rupee
/// symbol while Excel stores them as real numbers that can be summed.
class ExportTable {
  const ExportTable({
    required this.title,
    required this.fileNamePrefix,
    required this.headers,
    required this.rows,
    this.meta = const [],
    this.summary = const {},
    this.moneyColumns = const {},
    this.columnWeights = const {},
    this.spans = const [],
  });

  final String title;
  final String fileNamePrefix;
  final List<String> headers;
  final List<List<String>> rows;

  /// Small lines under the title: scope and active filters.
  final List<String> meta;

  /// Label/value pairs shown as a highlight strip.
  final Map<String, String> summary;

  /// Column indexes whose values are amounts.
  final Set<int> moneyColumns;

  /// Relative column widths for the PDF table (defaults to 1).
  final Map<int, double> columnWeights;

  /// Vertically merged cells, described with zero-based data row indexes.
  final List<ExportCellSpan> spans;
}

/// Timestamped download name, shared by the native and browser savers.
String exportFileName(ExportTable table, ExportFormat format) {
  final now = DateTime.now();
  final stamp = '${now.year.toString().padLeft(4, '0')}'
      '${now.month.toString().padLeft(2, '0')}'
      '${now.day.toString().padLeft(2, '0')}_'
      '${now.hour.toString().padLeft(2, '0')}'
      '${now.minute.toString().padLeft(2, '0')}';
  return '${table.fileNamePrefix}_$stamp.${format.extension}';
}

/// Platform-specific hand-off of already-generated report bytes.
typedef ExportSaver =
    Future<void> Function(
      ExportTable table,
      ExportFormat format,
      Uint8List bytes,
    );
