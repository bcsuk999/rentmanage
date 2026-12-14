import 'package:flutter_test/flutter_test.dart';
import 'package:rentmanage/api.dart';
import 'package:rentmanage/receipt_formatter.dart';

/// Anchor every fixture to today so the test holds whenever it runs.
final _today = DateTime.now();
DateTime _day(int offset) =>
    DateTime(_today.year, _today.month, _today.day).add(Duration(days: offset));

String _iso(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).toIso8601String();

MemberPeriod _period({
  required String id,
  required int startOffset,
  required int endOffset,
  required double pending,
  String status = 'Pending',
  bool started = true,
}) => MemberPeriod(
  id: id,
  startIso: _iso(_day(startOffset)),
  endIso: _iso(_day(endOffset)),
  rent: 1000,
  paid: 0,
  pending: pending,
  status: status,
  started: started,
);

MemberProfile _profile(List<MemberPeriod> periods) => MemberProfile(
  member: const {'_id': 'm1', 'name': 'Amit'},
  periods: periods,
  outstanding: 490,
  due: 90,
  overdue: 400,
  notYetDue: 0,
  paidTotal: 0,
  totalBilled: 490,
  totalCollected: 0,
  waivedAmount: 0,
  roomNumber: '12B',
);

void main() {
  test('reminder message lists each cycle, total and due date', () {
    final message = buildRentReminderMessage(
      tenantName: 'Amit',
      roomName: '12B',
      dues: const [
        ReminderDueLine(
          amount: 400,
          period: '5 Oct 2026 to 4 Nov 2026',
          status: 'Overdue',
        ),
        ReminderDueLine(
          amount: 90,
          period: '5 Nov 2026 to 4 Dec 2026',
          status: 'Due this month',
        ),
      ],
      totalDue: 490,
      dueDate: '4 Dec 2026',
    );

    expect(
      message,
      'Hello *Amit*,\n'
      '\n'
      'This is a friendly reminder about your rent for *Room 12B*.\n'
      '\n'
      '*due amount:*\n'
      '- ₹400 — 5 Oct 2026 to 4 Nov 2026 (Overdue)\n'
      '- ₹90 — 5 Nov 2026 to 4 Dec 2026 (Due this month)\n'
      '\n'
      'Total due: ₹490\n'
      'Due date: 4 Dec 2026\n'
      '\n'
      'Please share a confirmation once paid. Thank you!',
    );
  });

  test('due lines skip paid and future cycles and read oldest first', () {
    final profile = _profile([
      _period(id: 'current', startOffset: -10, endOffset: 10, pending: 90),
      _period(
        id: 'future',
        startOffset: 11,
        endOffset: 31,
        pending: 1000,
        started: false,
      ),
      _period(
        id: 'paid',
        startOffset: -60,
        endOffset: -31,
        pending: 0,
        status: 'Paid',
      ),
      _period(
        id: 'overdue',
        startOffset: -60,
        endOffset: -31,
        pending: 400,
        status: 'Overdue',
      ),
    ]);

    final lines = reminderDueLinesFor(profile);

    expect(lines.map((l) => l.amount).toList(), [400, 90]);
    expect(lines.first.status, 'Overdue');
    expect(lines.last.status, anyOf('Due this month', 'Due next month'));
  });

  test('a lapsed cycle reads Overdue even when its status is stale', () {
    expect(reminderStatusLabel(status: 'Pending', end: _day(-1)), 'Overdue');
  });

  test('due date is the running cycle end', () {
    final profile = _profile([
      _period(id: 'current', startOffset: -10, endOffset: 10, pending: 90),
    ]);

    expect(
      reminderDueDateFor(profile),
      '${_day(10).day} '
      '${_month(_day(10).month)} ${_day(10).year}',
    );
  });

  test('overdue reminder lines use the cached rooms snapshot', () {
    final member = OverdueMember(
      memberId: 'm1',
      name: 'Amit',
      mobile: '9876543210',
      roomNumber: '12B',
      periodCount: 1,
      totalOverdue: 400,
      periods: [
        OverduePeriod(
          id: 'p1',
          start: _day(-40),
          end: _day(-10),
          rent: 400,
          paid: 0,
          pending: 400,
        ),
      ],
      currentPending: 90,
      dueDate: _day(20),
    );

    final lines = reminderDueLinesForOverdue(member);

    expect(lines.map((l) => l.amount).toList(), [400, 90]);
    expect(lines.first.status, 'Overdue');
    expect(lines.last.status, anyOf('Due this month', 'Due next month'));
    expect(
      reminderDueDateForOverdue(member),
      '${_day(20).day} ${_month(_day(20).month)} ${_day(20).year}',
    );
  });

  test('overdue reminder falls back to the snapshot total', () {
    final member = OverdueMember(
      memberId: 'm1',
      name: 'Amit',
      mobile: '9876543210',
      roomNumber: '12B',
      periodCount: 0,
      totalOverdue: 250,
      periods: const [],
    );

    final lines = reminderDueLinesForOverdue(member);

    expect(lines.single.amount, 250);
    expect(lines.single.status, 'Overdue');
    expect(reminderDueDateForOverdue(member), 'As per your rent cycle');
  });
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _month(int value) => _months[value - 1];
