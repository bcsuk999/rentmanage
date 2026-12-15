import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'app_theme.dart';
import 'glass_asset.dart';
import 'member_document_preview_page.dart';
import 'member_document_upload_page.dart';
import 'export_service.dart';
import 'member_document_view_page.dart';
import 'member_export_service.dart';
import 'member_form_page.dart';
import 'member_image_utils.dart';
import 'motion.dart';
import 'payment_drawer.dart';
import 'payment_history_page.dart';
import 'phone_dialer.dart';
import 'receipt_formatter.dart';
import 'reminder_card_widget.dart';
import 'status_colors.dart';
import 'vacate_member_page.dart';
import 'waive_member_page.dart';
import 'whatsapp_service.dart';
import 'widgets.dart';

/// Member details: profile, rent facts, action buttons and payment records.
class MemberDetailPage extends StatefulWidget {
  const MemberDetailPage({
    super.key,
    required this.api,
    required this.memberId,
    required this.roomId,
    required this.roomNumber,
  });

  final ApiClient api;
  final String memberId;
  final String roomId;
  final String roomNumber;

  @override
  State<MemberDetailPage> createState() => _MemberDetailPageState();
}

class _MemberDetailPageState extends State<MemberDetailPage> {
  /// Last known profile, kept out of a FutureBuilder so a reload swaps the data
  /// in place instead of flashing the skeleton over content we already have.
  MemberProfile? _profile;
  bool _loading = true;
  String? _error;
  bool _inFlight = false;

  /// Set while an avatar/Aadhaar image is being compressed and uploaded, so
  /// the photo and document actions are disabled and show a spinner.
  bool _docsBusy = false;

  /// Prevents a second reminder preview while the first one is open.
  bool _reminderBusy = false;

  /// Lets the embedded ledger refresh right after a payment is recorded, so
  /// the new card appears at the top without leaving the page.
  final _paymentsKey = GlobalKey<PaymentHistoryListState>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// [soft] keeps the current profile on screen: no skeleton, just a quiet
  /// background refresh that replaces the numbers when it lands.
  Future<bool> _load({bool soft = false}) async {
    if (_inFlight) return false;
    _inFlight = true;
    if (!soft && mounted) {
      setState(() => _loading = true);
    }
    try {
      final profile = await widget.api.memberProfile(widget.memberId);
      if (!mounted) return false;
      setState(() {
        _profile = profile;
        _loading = false;
        _error = null;
      });
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        _loading = false;
        if (_profile == null) _error = e.message;
      });
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() {
        _loading = false;
        if (_profile == null) {
          _error =
              'Unable to load the latest data. Check your internet connection and try again.';
        }
      });
      return false;
    } finally {
      _inFlight = false;
    }
  }

  void _reload() => _load(soft: _profile != null);

  Future<bool> _refresh() => _load(soft: _profile != null);

  Future<void> _edit(MemberProfile profile) async {
    final updated = await Navigator.of(context).push<MemberSavedResult>(
      smoothRoute(
        MemberFormPage(
          api: widget.api,
          roomId: widget.roomId,
          roomNumber: widget.roomNumber,
          member: RoomMemberFormData(
            id: profile.id,
            name: profile.name,
            mobile: profile.mobile,
            monthlyRent: profile.monthlyRent,
            rentStartDate: profile.rentStartDate ?? DateTime.now(),
            aadhaarNumber: profile.aadhaar,
            parentName: profile.parentName,
            parentMobile: profile.parentMobile,
          ),
        ),
      ),
    );
    if (updated != null && mounted) _reload();
  }

  Future<void> _recordPayment(MemberProfile profile) async {
    final recorded = await showPaymentDrawer(
      context,
      api: widget.api,
      roomId: widget.roomId,
      roomNumber: widget.roomNumber,
      memberId: profile.id,
      memberName: profile.name,
      memberMobile: profile.mobile,
      memberAvatarUrl: profile.avatarUrl,
      periodId: profile.current?.id,
      // The member endpoint has already been fetched for this page, so the
      // drawer can open with real periods and the full outstanding balance.
      initialPeriods: profile.periods,
      initialDue: profile.outstanding,
    );
    if (recorded && mounted) {
      _reload();
      await _paymentsKey.currentState?.reload();
    }
  }

  /// Whether the active member's period summary warrants a rent reminder:
  /// anything still owed on a started cycle, or overdue carry-over. Paid and
  /// Upcoming cycles stay quiet.
  bool _canRemind(MemberProfile profile) {
    if (!profile.isActive) return false;
    if (profile.overdue > 0) return true;
    if (profile.due <= 0) return false;
    final status = (profile.current?.status ?? '').toLowerCase();
    return status != 'upcoming' && status != 'paid';
  }

  /// One-tap WhatsApp reminder with every unpaid cycle, the total and the
  /// current due date, shared as the branded reminder image with that message
  /// as its caption.
  Future<void> _remindMember(MemberProfile profile) async {
    if (_reminderBusy) return;
    if (!WhatsAppService.hasValidPhone(profile.mobile)) {
      toastError(
        context,
        'Add a 10-digit mobile number to send WhatsApp messages',
        actionLabel: 'Edit',
        onAction: () => _edit(profile),
      );
      return;
    }
    _reminderBusy = true;
    try {
      final lines = reminderDueLinesFor(profile);
      if (lines.isEmpty) {
        toastError(context, 'No rent is due for this member right now.');
        return;
      }
      final totalDue = lines.fold<double>(0, (sum, line) => sum + line.amount);
      final roomName = profile.roomNumber.trim().isEmpty
          ? widget.roomNumber
          : profile.roomNumber;
      final message = buildRentReminderMessage(
        tenantName: profile.name,
        roomName: roomName,
        dues: lines,
        totalDue: totalDue,
        dueDate: reminderDueDateFor(profile),
      );
      // Always share through the preview sheet: a WhatsApp deep link only
      // carries text, while the sheet shares the branded reminder image with
      // the message as its caption, so the tenant gets both together.
      if (!mounted) return;
      await showRentReminderSheet(
        context,
        data: ReminderData(
          tenantName: profile.name,
          roomName: roomName,
          totalDue: totalDue,
          message: message,
          phone: profile.mobile,
        ),
      );
    } finally {
      _reminderBusy = false;
    }
  }

  /// One tap opens the phone dialer with the member's mobile number.
  Future<void> _callMobile(MemberProfile profile) async {
    final opened = await PhoneDialer.dial(profile.mobile);
    if (!opened && mounted) {
      toastError(
        context,
        'Add a 10-digit mobile number to place a call',
        actionLabel: 'Edit',
        onAction: () => _edit(profile),
      );
    }
  }

  Future<void> _vacate(MemberProfile profile) async {
    final vacated = await Navigator.of(context).push<bool>(
      smoothRoute(VacateMemberPage(api: widget.api, profile: profile)),
    );
    if (vacated == true && mounted) await _load(soft: true);
  }

  Future<void> _waive(MemberProfile profile) async {
    if (profile.outstanding <= 0) {
      toastError(context, 'This member has no outstanding balance.');
      return;
    }
    final waived = await Navigator.of(context).push<bool>(
      smoothRoute(WaiveMemberPage(api: widget.api, profile: profile)),
    );
    if (waived == true && mounted) await _load(soft: true);
  }

  /// Pick, compress and upload one image slot, then refresh the profile so the
  /// new signed URL and KYC status appear without leaving the page.
  Future<void> _uploadImage(MemberImageKind kind) async {
    final profile = _profile;
    if (profile == null || _docsBusy) return;

    XFile? picked;
    try {
      picked = await pickMemberImage(context, kind: kind);
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Could not open the image picker. Check permissions and try again.',
        );
      }
      return;
    }
    if (picked == null || !mounted) return;

    setState(() => _docsBusy = true);
    try {
      final bytes = await prepareMemberImage(picked, kind);
      await widget.api.uploadMemberImage(
        memberId: profile.id,
        kind: kind.apiValue,
        bytes: bytes,
        filename: '${kind.apiValue}.webp',
      );
      if (!mounted) return;
      toastOk(context, '${kind.label} uploaded.');
      await _load(soft: true);
    } on ApiException catch (e) {
      if (mounted) {
        toastError(
          context,
          e.message,
          actionLabel: 'Retry',
          onAction: () => _uploadImage(kind),
        );
      }
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Upload failed. Check your connection and try again.',
          actionLabel: 'Retry',
          onAction: () => _uploadImage(kind),
        );
      }
    } finally {
      if (mounted) setState(() => _docsBusy = false);
    }
  }

  /// Open the document upload page for whatever Aadhaar side is still missing.
  Future<void> _uploadMissingAadhaar(MemberProfile profile) async {
    final kinds = <MemberImageKind>[];
    if (!profile.hasAadhaarFront) kinds.add(MemberImageKind.aadhaarFront);
    if (!profile.hasAadhaarBack) kinds.add(MemberImageKind.aadhaarBack);
    if (kinds.isEmpty) return;

    final saved = await Navigator.of(context).push<bool>(
      smoothRoute(
        MemberDocumentUploadPage(
          api: widget.api,
          memberId: profile.id,
          memberName: profile.name,
          kinds: kinds,
          initialAadhaarNumber: profile.aadhaar,
        ),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  /// Open the profile photo full screen.
  void _viewAvatar(MemberProfile profile) {
    final url = profile.avatarUrl;
    if (url == null) return;
    Navigator.of(context).push(
      smoothRoute(
        MemberDocumentPreviewPage(
          imageUrl: url,
          title: '${profile.name} · Profile photo',
        ),
      ),
    );
  }

  /// Open the document viewer for the uploaded Aadhaar images.
  void _viewDocuments(MemberProfile profile) {
    final front = profile.hasAadhaarFront ? profile.aadhaarFrontUrl : null;
    final back = profile.hasAadhaarBack ? profile.aadhaarBackUrl : null;
    if (front == null && back == null) return;
    Navigator.of(context).push(
      smoothRoute(
        MemberDocumentViewPage(
          memberName: profile.name,
          frontUrl: front,
          backUrl: back,
        ),
      ),
    );
  }

  /// Downloads the complete member record as a single PDF: personal details,
  /// rent summary, Aadhaar card images, profile photo and payment records.
  /// The export sheet owns the loading/result state, like other exports.
  Future<void> _export(MemberProfile profile) {
    return showExportSheet(
      context,
      exportPdf: () async {
        // The embedded ledger already knows the paging endpoint; ask it for
        // every payment on this member. A failure only drops that section.
        final payments = await _paymentsKey.currentState?.buildExportTable(
          memberPdf: true,
        );
        await exportMemberDetailsPdf(profile, payments: payments);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(
        // Same shadowed header as the dashboard and room details.
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        leading: const PressScale(child: BackButton()),
        centerTitle: true,
        title: Text(
          profile != null && !profile.isActive
              ? 'Vacated Member'
              : 'Member Details',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: _body(context),
      bottomNavigationBar: profile == null ? null : _bottomActions(profile),
    );
  }

  Widget _body(BuildContext context) {
    // Skeleton only while there is nothing to show yet.
    if (_loading && _profile == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          SkeletonBlock(height: 90),
          SizedBox(height: 12),
          SkeletonBlock(height: 64),
          SizedBox(height: 12),
          SkeletonBlock(height: 220),
          SizedBox(height: 12),
          SkeletonBlock(height: 150),
        ],
      );
    }
    final error = _error;
    if (error != null && _profile == null) {
      return ListView(
        children: [ErrorPanel(message: error, onRetry: () => _load())],
      );
    }
    final profile = _profile!;
    return RefreshIndicator(
      onRefresh: () async {
        final ok = await _refresh();
        if (ok && context.mounted) toastOk(context, 'Refresh success');
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        children: [
          Reveal(child: _profileCard(profile)),
          const SizedBox(height: 12),
          Reveal(delay: MotionDuration.stagger, child: _actionsCard(profile)),
          const SizedBox(height: 12),
          Reveal(
            delay: MotionDuration.stagger * 2,
            child: _documentsCard(profile),
          ),
          const SizedBox(height: 12),
          Reveal(
            delay: MotionDuration.stagger * 3,
            child: _infoCard(context, profile),
          ),
          const SizedBox(height: 18),
          // The ledger starts here, so it gets its own rule and a centred
          // heading instead of hanging off the facts card.
          Divider(height: 1, thickness: 1, color: AppColors.border),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: Text(
              'Payment records',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 8),
          PaymentHistoryList(
            key: _paymentsKey,
            api: widget.api,
            isAdmin: true,
            memberId: widget.memberId,
            memberName: profile.name,
            memberAvatarUrl: profile.avatarUrl,
            embedded: true,
            showFilters: false,
          ),
        ],
      ),
    );
  }

  Widget _profileCard(MemberProfile profile) {
    final theme = Theme.of(context);
    final active = profile.isActive;
    final color = active ? AppColors.success : AppColors.secondaryText;
    return Card(
      child: LandlordProfileCardBackground(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Avatar with a black camera strip along its bottom edge. The
              // whole stack is clipped to the avatar's circle so the strip
              // never spills outside the round photo.
              ClipOval(
                child: Stack(
                  children: [
                    PressScale(
                      enabled: profile.avatarUrl != null,
                      child: GestureDetector(
                        onTap: profile.avatarUrl == null
                            ? null
                            : () => _viewAvatar(profile),
                        child: CircleAvatar(
                          radius: 21,
                          backgroundColor: Colors.transparent,
                          foregroundImage: profile.avatarUrl == null
                              ? null
                              : NetworkImage(profile.avatarUrl!),
                          onForegroundImageError: profile.avatarUrl == null
                              ? null
                              : (_, _) {},
                          child: GlassInitialAvatar(
                            name: profile.name,
                            size: 42,
                          ),
                        ),
                      ),
                    ),
                    // Tap the strip to add, change or edit the profile photo.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Tooltip(
                        message: 'Add or edit photo',
                        child: Material(
                          // Half-transparent black: the photo stays visible
                          // under the strip.
                          color: Colors.black.withValues(alpha: 0.5),
                          child: InkWell(
                            onTap: _docsBusy
                                ? null
                                : () => _uploadImage(MemberImageKind.avatar),
                            child: SizedBox(
                              height: 14,
                              child: Center(
                                child: Icon(
                                  // No photo yet: offer the camera. Already
                                  // has one: offer the pencil.
                                  profile.avatarUrl == null
                                      ? Icons.photo_camera
                                      : Icons.edit,
                                  size: 9,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      profile.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    if (profile.mobile.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '+91 ${profile.mobile}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.secondaryText,
                              fontSize: 10.5,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(width: 4),
                          // Tapping the glass call mark opens the dialer with
                          // the member's number already entered.
                          InkWell(
                            onTap: () => _callMobile(profile),
                            borderRadius: BorderRadius.circular(12),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: GlassAsset(ActionAssets.call, size: 15),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Status reads as a bare dot plus its word: the coloured chip made
              // a small card feel crowded.
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    active ? 'Active' : 'Vacated',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: color,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Quick actions above the KYC card: export, remind, edit and vacate share
  /// one horizontal row, each a bare icon over its label.
  Widget _actionsCard(MemberProfile profile) {
    final active = profile.isActive;
    final canRemind = active && _canRemind(profile);

    Widget action({
      required String asset,
      required String label,
      required VoidCallback? onPressed,
    }) {
      final enabled = onPressed != null;
      return Expanded(
        child: PressScale(
          enabled: enabled,
          child: TextButton(
            onPressed: onPressed,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
              minimumSize: const Size(0, 64),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: enabled ? 1 : 0.4,
                  child: GlassAsset(asset, size: 34.1),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.5,
                    height: 1,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            action(
              asset: ActionAssets.homeDownload,
              label: 'Export',
              onPressed: () => _export(profile),
            ),
            const SizedBox(width: 8),
            action(
              asset: GlassAssets.whatsappShare,
              label: 'Remind',
              onPressed: canRemind ? () => _remindMember(profile) : null,
            ),
            const SizedBox(width: 8),
            action(
              asset: ActionAssets.edit,
              label: 'Edit',
              onPressed: active ? () => _edit(profile) : null,
            ),
            const SizedBox(width: 8),
            action(
              asset: ActionAssets.memberLeave,
              label: 'Vacate',
              onPressed: active ? () => _vacate(profile) : null,
            ),
          ],
        ),
      ),
    );
  }

  /// KYC card: Aadhaar status at a glance with a single View/Upload action.
  /// Uploaded images are never shown here; View opens the full-screen gallery
  /// and Add opens the upload page (images + Aadhaar number).
  Widget _documentsCard(MemberProfile profile) {
    final theme = Theme.of(context);
    final complete = profile.documentsComplete;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            if (_docsBusy)
              const SizedBox(
                height: 24,
                width: 24,
                child: Padding(
                  padding: EdgeInsets.all(3),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              GlassAsset(
                complete ? GlassAssets.successTick : GlassAssets.pendingTick,
                size: 24,
              ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Member KYC',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: _docsBusy
                  ? null
                  : (complete
                        ? () => _viewDocuments(profile)
                        : () => _uploadMissingAadhaar(profile)),
              child: Text(complete ? 'View' : 'Upload'),
            ),
          ],
        ),
      ),
    );
  }

  /// Facts as form-like fields in a two-column grid: each box carries its own
  /// label above the value, which scans faster than a label/value table.
  Widget _infoCard(BuildContext context, MemberProfile profile) {
    final theme = Theme.of(context);
    final period = profile.current;
    final active = profile.isActive;

    Widget field(String label, String value, {Color? valueColor}) {
      return Container(
        // Fixed height: a wrapped period or a long name must not make one tile
        // taller than its neighbours.
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.secondaryText,
                fontSize: 9,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 2),
            Expanded(
              child: Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: valueColor ?? AppColors.mainText,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final fields = <Widget>[
      field('Name', profile.name),
      if (profile.mobile.isNotEmpty) field('Mobile', '+91 ${profile.mobile}'),
      field(
        'Parent name',
        profile.parentName.isEmpty ? '—' : profile.parentName,
      ),
      field(
        'Parent mobile',
        profile.parentMobile.isEmpty ? '—' : '+91 ${profile.parentMobile}',
      ),
      field('Aadhaar no', profile.aadhaar.isEmpty ? '—' : profile.aadhaar),
      field(
        'Joined on',
        profile.joiningDate == null
            ? '—'
            : fmtDateIso(profile.joiningDate!.toIso8601String()),
      ),
      if (!active)
        field(
          'Vacate on',
          profile.vacatingDate == null
              ? '—'
              : fmtDateIso(profile.vacatingDate!.toIso8601String()),
        ),
      field('Rent amount', '${inr(profile.monthlyRent)} / month'),
      field(
        active ? 'Current rent period' : 'Last rent period',
        period == null
            ? 'No period yet'
            : '${fmtDateIso(period.startIso)} – ${fmtDateIso(period.endIso)}',
      ),
      // Active: due + overdue are disjoint cycles, never double counted.
      // Vacated: billed is the original obligation; collected and waived are
      // what cleared it, so all three reconcile with still-to-collect.
      if (active) ...[
        field(
          'Due amt',
          inr(profile.due),
          valueColor: profile.due > 0 ? AppColors.warning : AppColors.success,
        ),
        field(
          'Overdue amt',
          inr(profile.overdue),
          valueColor: profile.overdue > 0
              ? AppColors.danger
              : AppColors.success,
        ),
        field(
          'Total due amt',
          inr(profile.totalDue),
          valueColor: profile.totalDue > 0
              ? AppColors.danger
              : AppColors.success,
        ),
      ] else ...[
        field('Total due', inr(profile.totalBilled)),
        field(
          'Total collected',
          inr(profile.totalCollected),
          valueColor: AppColors.success,
        ),
        field(
          'Waived amount',
          inr(profile.waivedAmount),
          valueColor: profile.waivedAmount > 0
              ? AppColors.warning
              : AppColors.secondaryText,
        ),
        field(
          'Still need to collect',
          inr(profile.outstanding),
          valueColor: profile.outstanding > 0
              ? AppColors.danger
              : AppColors.success,
        ),
      ],
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Member facts',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = 10.0;
                final half = (constraints.maxWidth - gap) / 2;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final f in fields) SizedBox(width: half, child: f),
                  ],
                );
              },
            ),
            // The remark lives with the facts but spans the full width and
            // grows with the text: the server appends one tagged line per
            // vacate/waive, so it must keep its line breaks.
            if (profile.notes.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Remark',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryText,
                        fontSize: 9,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      profile.notes.trim(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: AppColors.mainText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Bottom bar matching the Room Details bar: white surface, upward shadow
  /// and a single full-width 'Record payment' pill. Vacate lives in the
  /// actions card; Waive is only added for vacated members.
  Widget _bottomActions(MemberProfile profile) {
    final canPay = profile.outstanding > 0;
    final active = profile.isActive;

    // Same pill as the room details page's payment action, dimmed instead of
    // greyed out when nothing is owed.
    Widget recordButton() => Opacity(
      opacity: canPay ? 1 : 0.5,
      child: ActionPill(
        asset: GlassAssets.receiptRupee,
        label: 'Record payment',
        color: AppColors.primary,
        background: AppColors.primarySoft,
        border: AppColors.primaryBorder,
        onTap: canPay ? () => _recordPayment(profile) : null,
        iconSize: 18,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        expand: true,
      ),
    );

    return Container(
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
          child: active
              ? recordButton()
              : Row(
                  children: [
                    Expanded(child: recordButton()),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PressScale(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            foregroundColor: AppColors.warning,
                            side: const BorderSide(color: AppColors.warning),
                          ),
                          onPressed: canPay ? () => _waive(profile) : null,
                          icon: const Icon(
                            Icons.money_off_csred_outlined,
                            size: 18,
                          ),
                          label: const Text('Waive'),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
