import 'package:flutter/material.dart';

import 'api.dart';
import 'app_theme.dart';
import 'glass_asset.dart';
import 'member_detail_page.dart';
import 'member_form_page.dart';
import 'motion.dart';
import 'payment_drawer.dart';
import 'receipt_formatter.dart';
import 'room_form_page.dart';
import 'status_colors.dart';
import 'whatsapp_service.dart';
import 'widgets.dart';

/// Room Details: overview, rent totals and the member list. Tapping a member
/// opens their own details page. The room itself is edited from the app bar.
class RoomDetailPage extends StatefulWidget {
  const RoomDetailPage({
    super.key,
    required this.api,
    required this.roomId,
    required this.roomNumber,
    required this.isAdmin,
    this.initialRoom,
  });

  final ApiClient api;
  final String roomId;
  final String roomNumber;
  final bool isAdmin;

  /// Latest room from `/api/landlord/rooms`. Used to paint the page instantly
  /// so the individual room request can run quietly in the background.
  final Room? initialRoom;

  @override
  State<RoomDetailPage> createState() => _RoomDetailPageState();
}

class _RoomDetailPageState extends State<RoomDetailPage> {
  /// Last known detail. Held here instead of in a FutureBuilder so a refresh
  /// swaps the data in place instead of throwing the page back to a skeleton.
  RoomDetail? _detail;
  bool _loading = true;
  String? _error;
  bool _inFlight = false;

  @override
  void initState() {
    super.initState();
    // The rooms list already contains the member rows and overdue figures, so
    // show them at once. The individual endpoint is still fetched in the
    // background for the period ids/dates and the authoritative summary.
    final room = widget.initialRoom;
    if (room != null && room.id == widget.roomId) {
      _detail = RoomDetail.fromRoom(room);
      _loading = false;
    }
    _load(soft: _detail != null);
  }

  /// [soft] keeps the current detail on screen: no skeleton, no spinner, the
  /// new numbers simply replace the old ones when they arrive.
  Future<bool> _load({bool soft = false}) async {
    if (_inFlight) return false;
    _inFlight = true;
    if (!soft && mounted) {
      setState(() => _loading = true);
    }
    try {
      final detail = await widget.api.roomDetail(widget.roomId);
      if (!mounted) return false;
      setState(() {
        _detail = detail;
        _loading = false;
        _error = null;
      });
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        _loading = false;
        if (_detail == null) _error = e.message;
      });
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() {
        _loading = false;
        if (_detail == null) {
          _error =
              'Unable to load the latest data. Check your internet connection and try again.';
        }
      });
      return false;
    } finally {
      _inFlight = false;
    }
  }

  Future<bool> _refresh() => _load(soft: _detail != null);

  Future<void> _openAddMember() async {
    final result = await Navigator.of(context).push<MemberSavedResult>(
      smoothRoute(
        MemberFormPage(
          api: widget.api,
          roomId: widget.roomId,
          roomNumber: widget.roomNumber,
        ),
      ),
    );
    if (result == null || !mounted) return;
    _refresh();
    if (result.next == MemberSavedNext.viewMember &&
        result.memberId.isNotEmpty) {
      await Navigator.of(context).push(
        smoothRoute(
          MemberDetailPage(
            api: widget.api,
            memberId: result.memberId,
            roomId: widget.roomId,
            roomNumber: widget.roomNumber,
          ),
        ),
      );
      if (mounted) _refresh();
    }
  }

  Future<void> _openMember(RoomDetailRow row) async {
    await Navigator.of(context).push(
      smoothRoute(
        MemberDetailPage(
          api: widget.api,
          memberId: row.memberId,
          roomId: widget.roomId,
          roomNumber: widget.roomNumber,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _openRecordFlow(RoomDetail detail) async {
    if (detail.rows.isEmpty) {
      toastError(context, 'No active members to collect from.');
      return;
    }
    final recorded = await showPaymentDrawer(
      context,
      api: widget.api,
      roomId: widget.roomId,
      roomNumber: detail.room.roomNumber,
      // The room rows already carry each member's full balance, so the drawer
      // can preselect someone and show their due without another room call.
      initialMembers: [
        for (final row in detail.rows)
          PaymentMemberPreset(
            id: row.memberId,
            name: row.name,
            due: row.totalDue,
            mobile: row.mobile,
          ),
      ],
    );
    if (recorded && mounted) _refresh();
  }

  /// WhatsApp reminder for one member row, only shown for Overdue/Partial
  /// rows. A missing phone opens that member's page instead.
  Future<void> _remindMember(RoomDetailRow row) async {
    if (!WhatsAppService.hasValidPhone(row.mobile)) {
      toastError(
        context,
        'Add a 10-digit mobile number to send WhatsApp messages',
        actionLabel: 'Edit',
        onAction: () => _openMember(row),
      );
      return;
    }
    final message = buildRentReminderMessage(
      tenantName: row.name,
      roomName: widget.roomNumber,
      rentPeriod: receiptPeriodLabel(
        row.periodStart?.toIso8601String() ?? '',
        row.periodEnd?.toIso8601String() ?? '',
      ),
      pendingAmount: row.totalDue,
      dueDate: row.periodEnd == null
          ? 'As per your rent cycle'
          : fmtDateMedium(row.periodEnd!),
    );
    final sent = await WhatsAppService.sendTextMessage(
      rawPhone: row.mobile,
      message: message,
    );
    if (!sent) await WhatsAppService.shareText(message);
  }

  Future<void> _editRoom(RoomDetail detail) async {
    final updated = await Navigator.of(
      context,
    ).push<bool>(smoothRoute(RoomFormPage(api: widget.api, room: detail.room)));
    if (updated == true && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final roomNumber = detail?.room.roomNumber ?? widget.roomNumber;
    return Scaffold(
      appBar: AppBar(
        // Same shadowed header as the dashboard: the list scrolls beneath it.
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        leading: const PressScale(child: BackButton()),
        centerTitle: true,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Room $roomNumber',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            if (detail != null) ...[
              const SizedBox(height: 1),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: roomStatusColor(detail.room.status),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${_statusLabel(detail.room.status)} · ${detail.memberCount}/${detail.capacity}',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      color: roomStatusColor(detail.room.status),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          if (detail != null)
            PressScale(
              child: IconButton(
                tooltip: 'Edit room',
                icon: const GlassAsset(ActionAssets.edit, size: 35),
                onPressed: () => _editRoom(detail),
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: _body(context),
      bottomNavigationBar: detail == null
          ? null
          : _bottomActions(context, detail),
    );
  }

  /// 'occupied' reads better as 'Occupied' in the header.
  String _statusLabel(String status) =>
      status.isEmpty ? status : status[0].toUpperCase() + status.substring(1);

  Widget _body(BuildContext context) {
    // Skeleton only while there is nothing to show yet.
    if (_loading && _detail == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          SkeletonBlock(height: 64),
          SizedBox(height: 12),
          SkeletonBlock(height: 120),
          SizedBox(height: 12),
          SkeletonBlock(height: 150),
        ],
      );
    }
    final error = _error;
    if (error != null && _detail == null) {
      return ListView(
        children: [ErrorPanel(message: error, onRetry: () => _load())],
      );
    }
    final detail = _detail!;
    return RefreshIndicator(
      onRefresh: () async {
        final ok = await _refresh();
        if (ok && context.mounted) toastOk(context, 'Room updated.');
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          _MoneyCards(detail: detail),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Members (${detail.rows.length})',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              PressScale(
                enabled: !detail.isFull,
                child: TextButton.icon(
                  onPressed: detail.isFull ? null : _openAddMember,
                  icon: const Icon(Icons.person_add_outlined, size: 18),
                  label: SwapText(detail.isFull ? 'Full' : 'Add'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (detail.rows.isEmpty)
            EmptyPanel(
              icon: Icons.person_off_outlined,
              illustration: EmptyAssets.noMembers,
              title: 'No Members Yet',
              body:
                  'Add a tenant to this room to start generating rent periods.',
              actionLabel: detail.isFull ? null : 'Add Member',
              onAction: detail.isFull ? null : _openAddMember,
            )
          else
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < detail.rows.length; i++) ...[
                    Reveal(
                      key: ValueKey('member-${detail.rows[i].memberId}'),
                      delay: MotionDuration.stagger * (i % 8),
                      child: MemberRow(
                        name: detail.rows[i].name,
                        status: detail.rows[i].status,
                        avatarUrl: detail.rows[i].avatarUrl,
                        rent: detail.rows[i].rent,
                        paid: detail.rows[i].paid,
                        // Balance, not just this cycle: carry-over from ended
                        // cycles belongs on the row too.
                        pending: detail.rows[i].totalDue,
                        subtitle: detail.rows[i].mobile,
                        dueDate: detail.rows[i].periodEnd,
                        onTap: () => _openMember(detail.rows[i]),
                        onRemind: canSendReminder(detail.rows[i].status)
                            ? () => _remindMember(detail.rows[i])
                            : null,
                        showPendingTick: false,
                      ),
                    ),
                    if (i < detail.rows.length - 1)
                      const Divider(
                        height: 1,
                        thickness: 1,
                        indent: 56,
                        color: AppColors.border,
                      ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _bottomActions(BuildContext context, RoomDetail detail) {
    return Container(
      // A bar that matches the header: white surface with a shadow thrown
      // upwards onto the content it floats over.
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
            child: PressScale(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  // Squarer than the default pill, and full width so it reads as
                  // the bar's single action.
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () => _openRecordFlow(detail),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: const Text('Record Rent Payment'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One card with the two money figures that matter here: collected and due,
/// separated by a `|` divider.
class _MoneyCards extends StatelessWidget {
  const _MoneyCards({required this.detail});

  final RoomDetail detail;

  @override
  Widget build(BuildContext context) {
    return SplitSummaryCard(
      left: SplitSummaryFigure(
        iconAsset: SummaryAssets.collected,
        value: inr(detail.totalPaid),
        label: 'Collected',
        color: AppColors.success,
      ),
      right: SplitSummaryFigure(
        iconAsset: SummaryAssets.due,
        value: inr(detail.totalDue),
        label: 'Due',
        color: AppColors.danger,
      ),
    );
  }
}
