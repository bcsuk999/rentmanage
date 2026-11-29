import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentmanage/api.dart';
import 'package:rentmanage/export_service.dart';
import 'package:rentmanage/payment_history_page.dart';

PaymentRecord record({
  List<PaymentAllocation> allocations = const [],
  double? allocOverdue,
  double? allocCurrent,
}) =>
    PaymentRecord(
      id: 'p1',
      amount: 600,
      dateIso: '2026-12-05',
      method: 'Cash',
      reference: '',
      notes: '',
      memberName: 'Ramesh',
      memberMobile: '',
      roomNumber: 'A-101',
      periodStartIso: '2026-12-23',
      periodEndIso: '2027-01-22',
      allocOverdue: allocOverdue,
      allocCurrent: allocCurrent,
      allocations: allocations,
    );

void main() {
  test('allocation cell puts current first, then overdue cycles oldest-first',
      () {
    final cell = allocationCell(
      record(
        allocations: [
          PaymentAllocation(
            amount: 250,
            overdue: true,
            periodStartIso: '2026-10-23',
            periodEndIso: '2026-11-22',
          ),
          PaymentAllocation(
            amount: 100,
            overdue: false,
            periodStartIso: '2026-12-23',
            periodEndIso: '2027-01-22',
          ),
          PaymentAllocation(
            amount: 250,
            overdue: true,
            periodStartIso: '2026-11-23',
            periodEndIso: '2026-12-22',
          ),
        ],
      ),
    );

    expect(
      cell,
      'Current  ₹100 [23 Dec - 22 Jan]\n'
      'Overdue  ₹250 [23 Oct - 22 Nov]\n'
      '         ₹250 [23 Nov - 22 Dec]',
    );
  });

  test('legacy payment falls back to the summed split amounts', () {
    final cell = allocationCell(record(allocCurrent: 100, allocOverdue: 250));

    expect(
      cell,
      'Current  ₹100 [23 Dec - 22 Jan]\n'
      'Overdue  ₹250 [earlier cycles]',
    );
  });

  test('payment without allocation data shows only its period', () {
    expect(
      allocationCell(record()),
      'Single period [23 Dec - 22 Jan]',
    );
  });

  test('export date shows clock time, day, month and year', () {
    expect(
      exportDate('2026-09-26', '2026-09-26T17:26:12'),
      '5:26 pm, 26 Sept 2026',
    );
    expect(exportDate('2026-09-26', ''), '26 Sept 2026');
    expect(
      exportDateTime(DateTime(2026, 9, 26, 9, 5)),
      '9:05 am, 26 Sept 2026',
    );
  });

  test('Excel uses the same single allocation column with tall rows', () async {
    final text = allocationCell(
      record(
        allocations: [
          PaymentAllocation(
            amount: 100,
            overdue: false,
            periodStartIso: '2026-12-23',
            periodEndIso: '2027-01-22',
          ),
          PaymentAllocation(
            amount: 250,
            overdue: true,
            periodStartIso: '2026-10-23',
            periodEndIso: '2026-11-22',
          ),
        ],
      ),
    );
    final table = ExportTable(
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
      rows: [
        [
          '5:26 pm, 26 Sept 2026',
          'A-101',
          'Ramesh',
          '',
          'Cash',
          '600',
          text,
          '',
          '',
        ],
      ],
      moneyColumns: const {5},
      columnWeights: const {6: 4},
    );

    final bytes = await buildExportBytes(table, ExportFormat.xlsx);
    final sheet = Excel.decodeBytes(bytes)['Payments'];
    final cell = sheet.cell(CellIndex.indexByString('G2'));

    expect(cell.value, isA<TextCellValue>());
    expect((cell.value as TextCellValue).value.text, text);
    expect(sheet.getRowHeight(1), greaterThanOrEqualTo(30));
  });
}
