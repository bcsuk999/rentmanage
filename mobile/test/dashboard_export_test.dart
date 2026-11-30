import 'package:excel_plus/excel_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentmanage/api.dart';
import 'package:rentmanage/export_service.dart';
import 'package:rentmanage/home_page.dart';
import 'package:rentmanage/overdue_page.dart';

Room room({
  required String id,
  required String number,
  required List<RoomMember> members,
  String? notes,
}) =>
    Room(
      id: id,
      roomNumber: number,
      status: members.isEmpty ? 'vacant' : 'occupied',
      capacity: 1,
      memberCount: members.length,
      isFull: members.isNotEmpty,
      paymentState: members.isEmpty ? 'pending' : 'partial',
      totalRent: members.fold(0, (sum, m) => sum + m.rent),
      totalPaid: members.fold(0, (sum, m) => sum + m.paid),
      totalPending: members.fold(0, (sum, m) => sum + m.pending),
      notes: notes,
      members: members,
    );

LandlordSummary summary() => LandlordSummary(
      from: '2026-09-01',
      to: '2026-09-30',
      totalRent: 1800,
      collected: 1450,
      due: 350,
      overdue: 200,
      expense: 0,
      totalRooms: 3,
      totalMembers: 4,
      notYetDue: 0,
      receivedInRange: 1450,
      paymentCount: 5,
    );

OverduePeriod period({
  required DateTime end,
  required double pending,
  DateTime? start,
}) =>
    OverduePeriod(
      id: end.toIso8601String(),
      start: start ?? end.subtract(const Duration(days: 30)),
      end: end,
      rent: 600,
      paid: 600 - pending,
      pending: pending,
    );

OverdueMember overdueMember({
  required String id,
  required String name,
  required List<OverduePeriod> periods,
  double currentPending = 0,
  String? roomNumber,
}) =>
    OverdueMember(
      memberId: id,
      name: name,
      mobile: '99900000$id',
      roomNumber: roomNumber ?? 'A-$id',
      periodCount: periods.length,
      totalOverdue: periods.fold(0, (sum, p) => sum + p.pending),
      periods: periods,
      currentPending: currentPending,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('home report has one summable row per member plus empty rooms', () async {
    final table = buildHomeExportTable(
      rooms: [
        room(
          id: 'r1',
          number: 'A-101',
          notes: 'Near lift',
          members: [
            RoomMember(
              id: 'm1',
              name: 'Ramesh',
              rent: 600,
              paid: 450,
              pending: 150,
              status: 'active',
              mobile: '999',
              joiningDate: DateTime.utc(2026, 1, 15),
              overdue: MemberOverdue(
                period: '11 Aug to 10 Sept',
                amount: 200,
              ),
            ),
            RoomMember(
              id: 'm2',
              name: 'Suresh',
              rent: 600,
              paid: 400,
              pending: 200,
              status: 'active',
              mobile: '888',
            ),
          ],
        ),
        room(id: 'r2', number: '', members: const []),
      ],
      summary: summary(),
    );

    expect(
      table.headers,
      [
        'Room',
        'Member',
        'Joining date',
        'Mobile',
        'Rent amount',
        'Current due',
        'Overdue',
      ],
    );
    expect(table.rows.length, 3);
    expect(
      table.rows[0],
      ['A-101', 'Ramesh', '15 Jan 2026', '999', '600', '150', '200'],
    );
    expect(
      table.rows[1],
      ['', 'Suresh', '-', '888', '600', '200', '0'],
    );
    expect(
      table.rows[2],
      ['[ empty ]', '-', '-', '-', '0', '0', '0'],
    );
    expect(table.spans.length, 1);
    expect(table.spans.single.row, 0);
    expect(table.spans.single.column, 0);
    expect(table.spans.single.rowSpan, 2);
    expect(table.moneyColumns, {4, 5, 6});
    expect(table.summary['Rooms'], '3');
    expect(table.summary['Members'], '4');

    final pdf = await buildExportBytes(table, ExportFormat.pdf);
    expect(pdf.isNotEmpty, isTrue);
    final xlsx = await buildExportBytes(table, ExportFormat.xlsx);
    expect(xlsx.isNotEmpty, isTrue);
    final workbook = Excel.decodeBytes(xlsx);
    expect(workbook['Payments'].spannedItems, contains('A2:A3'));
  });

  test('home search report keeps both hit kinds and flags truncation', () {
    final table = buildHomeExportTable(
      hits: [
        SearchRoomHit(
          matchedOn: 'roomNumber',
          id: 'r1',
          roomNumber: 'A-101',
          status: 'occupied',
          capacity: 1,
          memberCount: 1,
          notes: 'corner room',
          members: [
            SearchRoomMember(
              id: 'm1',
              name: 'Ramesh',
              mobile: '999',
              status: 'active',
              joiningDate: DateTime.utc(2026, 2, 3),
            ),
          ],
        ),
        SearchMemberHit(
          matchedOn: 'mobile',
          id: 'm2',
          name: 'Suresh',
          mobile: '888',
          aadhaarNumber: '',
          monthlyRent: 600,
          status: 'active',
          roomId: 'r2',
          roomNumber: 'B-1',
          rent: 600,
          paid: 0,
          pending: 600,
          cycleStatus: 'pending',
          joiningDate: DateTime.utc(2026, 3, 4),
          overdue: MemberOverdue(period: '1 Jul to 31 Jul', amount: 300),
        ),
      ],
      searchTerm: '99',
      truncated: true,
    );

    expect(table.rows.length, 2);
    expect(table.rows[0][1], 'Ramesh');
    expect(table.rows[0][2], '3 Feb 2026');
    expect(table.rows[0][4], '-');
    expect(table.rows[1][2], '4 Mar 2026');
    expect(table.rows[1][4], '600');
    expect(table.rows[1][5], '600');
    expect(table.rows[1][6], '300');
    expect(table.meta, contains('Search: 99'));
    expect(table.meta, contains('Search results were capped by the server.'));
  });

  test('overdue period cell uses one dated line per cycle', () {
    final table = buildOverdueExportTable(
      OverdueReport(
        members: [
          overdueMember(
            id: '1',
            name: 'Ramesh',
            periods: [
              period(
                start: DateTime.utc(2026, 8, 11),
                end: DateTime.utc(2026, 9, 10),
                pending: 300,
              ),
            ],
          ),
        ],
        memberCount: 1,
        totalOverdue: 300,
      ),
      'All',
    );

    expect(
      table.headers,
      [
        'Room',
        'Member',
        'Phone',
        'Days overdue',
        'Overdue',
        'Current due',
        'Total due',
      ],
    );
    expect(table.rows.single[4], '₹300 [11 Aug 2026 - 10 Sept 2026]');
    expect(table.rows.single[5], '0');
    expect(table.rows.single[6], '300');
  });

  test('overdue room cell spans members in the same room', () async {
    final table = buildOverdueExportTable(
      OverdueReport(
        members: [
          overdueMember(
            id: '1',
            name: 'Ramesh',
            roomNumber: 'A-101',
            periods: [
              period(
                end: DateTime.now().subtract(const Duration(days: 3)),
                pending: 400,
              ),
            ],
          ),
          overdueMember(
            id: '3',
            name: 'Suresh',
            roomNumber: 'B-202',
            periods: [
              period(
                end: DateTime.now().subtract(const Duration(days: 5)),
                pending: 100,
              ),
            ],
          ),
          overdueMember(
            id: '2',
            name: 'Mahesh',
            roomNumber: 'A-101',
            periods: [
              period(
                end: DateTime.now().subtract(const Duration(days: 8)),
                pending: 200,
              ),
            ],
          ),
        ],
        memberCount: 3,
        totalOverdue: 700,
      ),
      'All',
    );

    expect(table.rows[0][0], 'A-101');
    expect(table.rows[0][1], 'Mahesh');
    expect(table.rows[1][0], '');
    expect(table.rows[1][1], 'Ramesh');
    expect(table.rows[2][0], 'B-202');
    expect(table.rows[2][1], 'Suresh');
    expect(table.spans.length, 1);
    expect(table.spans.single.row, 0);
    expect(table.spans.single.column, 0);
    expect(table.spans.single.rowSpan, 2);

    final xlsx = await buildExportBytes(table, ExportFormat.xlsx);
    expect(Excel.decodeBytes(xlsx)['Payments'].spannedItems, contains('A2:A3'));
  });

  test('overdue report exports only the selected bucket', () {
    final recent = overdueMember(
      id: '1',
      name: 'Ramesh',
      currentPending: 100,
      periods: [
        period(
          end: DateTime.now().subtract(const Duration(days: 3)),
          pending: 400,
        ),
      ],
    );
    final old = overdueMember(
      id: '2',
      name: 'Suresh',
      periods: [
        period(
          end: DateTime.now().subtract(const Duration(days: 40)),
          pending: 800,
        ),
      ],
    );
    final report = OverdueReport(
      members: [recent, old],
      memberCount: 2,
      totalOverdue: 1200,
    );

    final all = buildOverdueExportTable(report, 'All');
    expect(all.rows.length, 2);

    final bucket = buildOverdueExportTable(report, '1–7 days');
    expect(bucket.rows.length, 1);
    expect(bucket.rows.single[1], 'Ramesh');
    expect(bucket.rows.single[5], '100');
    expect(bucket.rows.single[6], '500');
    expect(bucket.summary['Members'], '1');
    expect(bucket.meta, contains('Showing 1 of 2 overdue members'));
    expect(bucket.moneyColumns, {5, 6});
  });
}
