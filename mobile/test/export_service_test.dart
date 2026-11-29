import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentmanage/export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('builds readable PDF and XLSX bytes for a report table', () async {
    final table = ExportTable(
      title: 'Payment Records',
      fileNamePrefix: 'payments',
      headers: const ['Date', 'Room', 'Member', 'Amount'],
      rows: const [
        ['05 Oct 2026', 'A-101', 'Ramesh', '5000.50'],
      ],
      meta: const ['Generated: 29 Nov 2026', 'Method: All'],
      summary: const {'Records': '1', 'Total collected': '₹5,000'},
      moneyColumns: const {3},
      columnWeights: const {0: 2, 1: 1, 2: 2, 3: 1},
    );

    final pdf = await buildExportBytes(table, ExportFormat.pdf);
    expect(pdf.isNotEmpty, isTrue);
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');

    final xlsx = await buildExportBytes(table, ExportFormat.xlsx);
    expect(xlsx.isNotEmpty, isTrue);
    // An .xlsx file is a ZIP archive, which starts with the "PK" signature.
    expect(xlsx[0], 0x50);
    expect(xlsx[1], 0x4B);

    final workbook = Excel.decodeBytes(xlsx);
    final amount = workbook['Payments']
        .cell(CellIndex.indexByString('D2'))
        .value;
    expect(amount, isA<DoubleCellValue>());
    expect((amount as DoubleCellValue).value, 5000.5);
  });
}
