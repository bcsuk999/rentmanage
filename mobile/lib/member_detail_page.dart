import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'app_theme.dart';
import 'member_document_preview_page.dart';
import 'member_form_page.dart';
import 'member_image_utils.dart';
import 'motion.dart';
import 'payment_drawer.dart';
import 'payment_history_page.dart';
import 'status_colors.dart';
import 'vacate_member_page.dart';
import 'waive_member_page.dart';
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

  /// Set while an avatar/Aadhaar image is being compressed and uploaded. The
  /// documents card disables its actions and shows the current step.
  bool _docsBusy = false;
  String _docsBusyLabel = '';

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

    setState(() {
      _docsBusy = true;
      _docsBusyLabel = 'Uploading ${kind.label.toLowerCase()}…';
    });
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
      if (mounted) {
        setState(() {
          _docsBusy = false;
          _docsBusyLabel = '';
        });
      }
    }
  }

  Future<void> _uploadMissingAadhaar(MemberProfile profile) async {
    if (!profile.hasAadhaarFront) {
      return _uploadImage(MemberImageKind.aadhaarFront);
    }
    if (!profile.hasAadhaarBack) {
      return _uploadImage(MemberImageKind.aadhaarBack);
    }
  }

  Future<void> _removeAvatar() async {
    final profile = _profile;
    if (profile == null || _docsBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove profile photo?'),
        content: const Text(
          'The photo will be deleted from storage. Aadhaar images are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _docsBusy = true;
      _docsBusyLabel = 'Removing profile photo…';
    });
    try {
      await widget.api.deleteMemberImage(
        memberId: profile.id,
        kind: MemberImageKind.avatar.apiValue,
      );
      if (!mounted) return;
      toastOk(context, 'Profile photo removed.');
      await _load(soft: true);
    } on ApiException catch (e) {
      if (mounted) toastError(context, e.message);
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Could not remove the photo. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _docsBusy = false;
          _docsBusyLabel = '';
        });
      }
    }
  }

  void _viewImage(String url, String title) {
    Navigator.of(
      context,
    ).push(smoothRoute(MemberDocumentPreviewPage(imageUrl: url, title: title)));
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
        actions: [
          if (profile != null && profile.isActive)
            PressScale(
              child: IconButton(
                tooltip: 'Edit member',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _edit(profile),
              ),
            ),
          if (profile != null && profile.isActive)
            PressScale(
              child: IconButton(
                tooltip: 'Vacate member',
                icon: const Icon(Icons.logout, color: AppColors.danger),
                onPressed: () => _vacate(profile),
              ),
            ),
          const SizedBox(width: 4),
        ],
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
        if (ok && context.mounted) toastOk(context, 'Member updated.');
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        children: [
          Reveal(child: _profileCard(profile)),
          const SizedBox(height: 12),
          Reveal(delay: MotionDuration.stagger, child: _documentsCard(profile)),
          const SizedBox(height: 12),
          Reveal(
            delay: MotionDuration.stagger * 2,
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
    final soft = active ? AppColors.successSoft : AppColors.neutralChip;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 21,
              backgroundColor: soft,
              foregroundImage: profile.avatarUrl == null
                  ? null
                  : NetworkImage(profile.avatarUrl!),
              onForegroundImageError: profile.avatarUrl == null
                  ? null
                  : (_, _) {},
              child: Text(
                profile.name.isEmpty ? '?' : profile.name[0].toUpperCase(),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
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
                    Text(
                      '+91 ${profile.mobile}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryText,
                        fontSize: 10.5,
                        height: 1.15,
                      ),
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
    );
  }

  /// Documents card: profile photo plus the two private Aadhaar images. This is
  /// also the "upload later" surface when a member was saved without documents.
  Widget _documentsCard(MemberProfile profile) {
    final theme = Theme.of(context);
    final status = profile.kycStatus;
    final color = kycStatusColor(status);
    final soft = kycStatusSoft(status);
    final complete = profile.documentsComplete;

    Widget statusPill() => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        kycStatusLabel(status),
        style: theme.textTheme.bodySmall?.copyWith(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
      ),
    );

    Widget placeholder(MemberImageKind kind, {required bool has}) {
      return Container(
        color: AppColors.neutralChip,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              kind.isAadhaar ? Icons.badge_outlined : Icons.person_outline,
              color: AppColors.secondaryText,
              size: 26,
            ),
            const SizedBox(height: 4),
            Text(
              has ? 'Could not load' : 'Not uploaded',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.secondaryText,
                fontSize: 9.5,
              ),
            ),
          ],
        ),
      );
    }

    Widget aadhaarSlot(MemberImageKind kind, String? url, bool has) {
      final radius = BorderRadius.circular(12);
      final Widget preview = has && url != null
          ? Image.network(
              url,
              fit: BoxFit.cover,
              width: double.infinity,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return Container(
                  color: AppColors.neutralChip,
                  alignment: Alignment.center,
                  child: const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              },
              errorBuilder: (_, _, _) => placeholder(kind, has: true),
            )
          : placeholder(kind, has: has);

      return Expanded(
        child: PressScale(
          enabled: !_docsBusy,
          child: InkWell(
            borderRadius: radius,
            onTap: _docsBusy
                ? null
                : (has && url != null
                      ? () => _viewImage(url, kind.label)
                      : () => _uploadImage(kind)),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: radius,
                border: Border.all(color: AppColors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(aspectRatio: 1.55, child: preview),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                kind.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                ),
                              ),
                              Text(
                                has ? 'Tap to view' : 'Tap to add',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.secondaryText,
                                  fontSize: 9,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          has
                              ? Icons.visibility_outlined
                              : Icons.add_a_photo_outlined,
                          size: 15,
                          color: AppColors.secondaryText,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Documents & photo',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                statusPill(),
              ],
            ),
            if (!complete) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: color, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        profile.hasAadhaarFront && profile.hasAadhaarBack
                            ? 'Aadhaar images are uploaded. KYC will complete after verification.'
                            : 'Add both sides of the Aadhaar card to complete KYC.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.mainText,
                          fontSize: 10.5,
                          height: 1.25,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _docsBusy
                          ? null
                          : () => _uploadMissingAadhaar(profile),
                      child: const Text('Upload'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                aadhaarSlot(
                  MemberImageKind.aadhaarFront,
                  profile.aadhaarFrontUrl,
                  profile.hasAadhaarFront,
                ),
                const SizedBox(width: 10),
                aadhaarSlot(
                  MemberImageKind.aadhaarBack,
                  profile.aadhaarBackUrl,
                  profile.hasAadhaarBack,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Aadhaar images are private. Only you can view them, through short-lived links.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.secondaryText,
                fontSize: 9.5,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 12),
            Divider(height: 1, thickness: 1, color: AppColors.border),
            const SizedBox(height: 10),
            Row(
              children: [
                CircleAvatar(
                  radius: 21,
                  backgroundColor: AppColors.skySoft,
                  foregroundImage: profile.avatarUrl == null
                      ? null
                      : NetworkImage(profile.avatarUrl!),
                  onForegroundImageError: profile.avatarUrl == null
                      ? null
                      : (_, _) {},
                  child: Text(
                    profile.name.isEmpty ? '?' : profile.name[0].toUpperCase(),
                    style: const TextStyle(
                      color: AppColors.sky,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Profile photo',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        profile.hasAvatar
                            ? 'Tap change or remove anytime'
                            : 'Optional · add anytime',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.secondaryText,
                          fontSize: 9.5,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                if (profile.hasAvatar)
                  IconButton(
                    tooltip: 'Remove profile photo',
                    visualDensity: VisualDensity.compact,
                    onPressed: _docsBusy ? null : _removeAvatar,
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 20,
                      color: AppColors.danger,
                    ),
                  ),
                TextButton(
                  onPressed: _docsBusy
                      ? null
                      : () => _uploadImage(MemberImageKind.avatar),
                  child: Text(profile.hasAvatar ? 'Change' : 'Add'),
                ),
              ],
            ),
            if (_docsBusy) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const SizedBox(
                    height: 14,
                    width: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _docsBusyLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.secondaryText,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
              ),
            ],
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
      if (profile.parentName.isNotEmpty)
        field('Parent name', profile.parentName),
      if (profile.parentMobile.isNotEmpty)
        field('Parent mobile', '+91 ${profile.parentMobile}'),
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
          ],
        ),
      ),
    );
  }

  /// Bottom bar matching the Room Details bar: white surface, upward shadow
  /// and a single full-width 'Record Rent Payment' button. Vacate lives in the
  /// header; Waive is only added for vacated members.
  Widget _bottomActions(MemberProfile profile) {
    final canPay = profile.outstanding > 0;
    final active = profile.isActive;

    // Exactly the button used on the room details page.
    Widget recordButton() => PressScale(
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          // Squarer than the default pill, and full width so it reads as
          // the bar's single action.
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: canPay ? () => _recordPayment(profile) : null,
        icon: const Icon(Icons.payments_outlined, size: 18),
        label: const Text('Record Rent Payment'),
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
          child: SizedBox(
            height: 50,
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
      ),
    );
  }
}
