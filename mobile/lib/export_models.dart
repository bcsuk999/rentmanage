import 'dart:typed_data';

/// The two formats a landlord can download a report in.
enum ExportFormat { pdf, xlsx }

extension ExportFormatLabel on ExportFormat {
  String get extension => this == ExportFormat.pdf ? 'pdf' : 'xlsx';
  String get mime => this == ExportFormat.pdf
      ? 'application/pdf'
      : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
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
