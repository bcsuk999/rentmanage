import 'package:flutter_test/flutter_test.dart';
import 'package:rentmanage/api.dart';
import 'package:rentmanage/export_models.dart';
import 'package:rentmanage/member_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  MemberProfile profile({String status = 'active'}) => MemberProfile.fromJson({
    'member': {
      '_id': 'm1',
      'name': 'Ramesh Kumar',
      'mobile': '9876543210',
      'aadhaarNumber': '1234 5678 9012',
      'parentName': 'Suresh Kumar',
      'parentMobile': '9123456780',
      'monthlyRent': 5000,
      'status': status,
      'rentStartDate': '2026-10-01T00:00:00.000Z',
      'joiningDate': '2026-10-01T00:00:00.000Z',
    },
    'periods': <Object>[],
    'room': {'roomNumber': 'A-101'},
    'outstanding': 5000,
    'due': 5000,
    'overdue': 0,
    'paidTotal': 0,
    'totalBilled': 5000,
    'totalCollected': 0,
    'waivedAmount': 0,
  });

  test('builds a member details PDF', () async {
    final pdf = await buildMemberDetailsPdf(profile());
    expect(pdf.isNotEmpty, isTrue);
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
  });

  test('includes payment records when they are available', () async {
    final payments = ExportTable(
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
      rows: const [
        [
          '05 Oct 2026',
          'A-101',
          'Ramesh',
          '9876543210',
          'Cash',
          '5000',
          'Oct rent',
          'RCPT-1',
          '',
        ],
      ],
      moneyColumns: const {5},
    );
    final pdf = await buildMemberDetailsPdf(
      profile(status: 'vacated'),
      payments: payments,
    );
    expect(pdf.isNotEmpty, isTrue);
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
  });

  test('file name is safe and ends with .pdf', () {
    final name = memberExportFileName(profile());
    expect(name, startsWith('member_Ramesh_Kumar_'));
    expect(name, endsWith('.pdf'));
  });
}
