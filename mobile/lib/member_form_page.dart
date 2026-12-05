import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'app_theme.dart';
import 'contacts_picker_page.dart';
import 'member_image_utils.dart';
import 'member_image_view.dart';
import 'motion.dart';
import 'status_colors.dart';
import 'success_page.dart';

String _dateInput(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// What the caller should do after the confirmation screen is dismissed.
enum MemberSavedNext { done, viewMember }

/// Popped by [MemberFormPage] on success so the caller can refresh and, when
/// asked, open the saved member's profile.
class MemberSavedResult {
  const MemberSavedResult({
    required this.next,
    required this.memberId,
    required this.memberName,
    required this.roomId,
    required this.roomNumber,
  });

  final MemberSavedNext next;
  final String memberId;
  final String memberName;
  final String roomId;
  final String roomNumber;
}

/// Backend returns `{ member, message }`; accept both Mongo and generic ids.
String? _idFrom(Map<String, dynamic> response) {
  final member = response['member'];
  if (member is! Map) return null;
  final id = member['_id'] ?? member['id'];
  return id == null ? null : '$id';
}

/// Add or edit a member. Pops a [MemberSavedResult] on success.
class MemberFormPage extends StatefulWidget {
  const MemberFormPage({
    super.key,
    required this.api,
    required this.roomId,
    required this.roomNumber,
    this.member,
  });

  final ApiClient api;
  final String roomId;
  final String roomNumber;

  /// Existing member to edit; null adds a new one.
  final RoomMemberFormData? member;

  bool get isEdit => member != null;

  @override
  State<MemberFormPage> createState() => _MemberFormPageState();
}

/// Minimal member data needed to populate the edit form.
class RoomMemberFormData {
  const RoomMemberFormData({
    required this.id,
    required this.name,
    required this.mobile,
    required this.monthlyRent,
    required this.rentStartDate,
    this.aadhaarNumber,
    this.parentName,
    this.parentMobile,
  });

  final String id;
  final String name;
  final String mobile;
  final double monthlyRent;
  final DateTime rentStartDate;
  final String? aadhaarNumber;
  final String? parentName;
  final String? parentMobile;
}

class _MemberFormPageState extends State<MemberFormPage> {
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _parentName = TextEditingController();
  final _parentMobile = TextEditingController();
  final _rent = TextEditingController();
  final _aadhaar = TextEditingController();
  late DateTime _start;
  bool _busy = false;
  String? _error;
  String _busyLabel = '';

  /// Images selected in the add-member flow. They are uploaded after the member
  /// is created, so a failed upload never loses the member's rent details.
  XFile? _avatarPick;
  XFile? _frontPick;
  XFile? _backPick;
  bool _uploadLater = false;

  /// Snapshot shown on the confirmation screen after a successful save.
  _SavedMember? _saved;

  @override
  void initState() {
    super.initState();
    final m = widget.member;
    _start = m?.rentStartDate ?? DateTime.now();
    if (m != null) {
      _name.text = m.name;
      _mobile.text = m.mobile;
      _parentName.text = m.parentName ?? '';
      _parentMobile.text = m.parentMobile ?? '';
      _rent.text = m.monthlyRent.toStringAsFixed(0);
      _aadhaar.text = m.aadhaarNumber ?? '';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    _parentName.dispose();
    _parentMobile.dispose();
    _rent.dispose();
    _aadhaar.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _start = picked);
  }

  /// Open the Khata-book style address book and fill name + mobile from the
  /// contact the landlord taps. Only offered while adding a new member.
  Future<void> _pickFromContacts() async {
    final choice = await Navigator.of(context).push<ContactChoice>(
      MaterialPageRoute(builder: (_) => const ContactsPickerPage()),
    );
    if (choice == null || !mounted) return;
    setState(() {
      _name.text = choice.name;
      _mobile.text = choice.phone;
      _error = null;
    });
  }

  Future<void> _pickImage(MemberImageKind kind) async {
    if (_busy) return;
    try {
      final picked = await pickMemberImage(context, kind: kind);
      if (picked == null || !mounted) return;
      setState(() {
        if (kind == MemberImageKind.avatar) {
          _avatarPick = picked;
        } else if (kind == MemberImageKind.aadhaarFront) {
          _frontPick = picked;
        } else {
          _backPick = picked;
        }
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error =
              'Could not open the image picker. Check camera and photo permissions.';
        });
      }
    }
  }

  void _clearPick(MemberImageKind kind) {
    if (_busy) return;
    setState(() {
      if (kind == MemberImageKind.avatar) {
        _avatarPick = null;
      } else if (kind == MemberImageKind.aadhaarFront) {
        _frontPick = null;
      } else {
        _backPick = null;
      }
    });
  }

  /// Upload whichever images were picked. Returns false when any failed after
  /// the user chose not to retry; the member itself is already saved by then.
  Future<bool> _uploadPickedImages(String memberId) async {
    final jobs = <MemberImageKind, XFile?>{
      MemberImageKind.avatar: _avatarPick,
      MemberImageKind.aadhaarFront: _frontPick,
      MemberImageKind.aadhaarBack: _backPick,
    };
    final failures = <String>[];
    for (final entry in jobs.entries) {
      final file = entry.value;
      if (file == null) continue;
      if (mounted) {
        setState(() {
          _busyLabel = 'Uploading ${entry.key.label.toLowerCase()}…';
        });
      }
      try {
        final bytes = await prepareMemberImage(file, entry.key);
        await widget.api.uploadMemberImage(
          memberId: memberId,
          kind: entry.key.apiValue,
          bytes: bytes,
          filename: '${entry.key.apiValue}.webp',
        );
      } on ApiException catch (e) {
        failures.add('${entry.key.label}: ${e.message}');
      } catch (_) {
        failures.add('${entry.key.label}: upload failed');
      }
    }
    if (failures.isEmpty) return true;
    if (!mounted) return false;

    final retry = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Some images could not be uploaded'),
        content: Text(
          '${failures.join('\n')}\n\nThe member was saved. Retry now, or upload the missing images from the member profile later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Upload later'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
    if (retry == true && mounted) return _uploadPickedImages(memberId);
    return false;
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!widget.isEdit &&
        !_uploadLater &&
        (_frontPick == null || _backPick == null)) {
      setState(() {
        _error = _frontPick == null && _backPick == null
            ? 'Add Aadhaar front and back, or switch on "Save now, upload Aadhaar later".'
            : (_frontPick == null
                  ? 'Add the Aadhaar front photo, or switch on "Save now, upload Aadhaar later".'
                  : 'Add the Aadhaar back photo, or switch on "Save now, upload Aadhaar later".');
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _busyLabel = widget.isEdit ? 'Saving changes…' : 'Saving member…';
    });
    final payload = {
      'name': _name.text.trim(),
      'mobile': _mobile.text.trim(),
      'parentName': _parentName.text.trim(),
      'parentMobile': _parentMobile.text.trim(),
      'monthlyRent': _rent.text.trim(),
      'rentStartDate': _dateInput(_start),
      if (_aadhaar.text.trim().isNotEmpty)
        'aadhaarNumber': _aadhaar.text.trim(),
    };
    try {
      final response = widget.isEdit
          ? await widget.api.updateMember(widget.member!.id, payload)
          : await widget.api.addMember(widget.roomId, payload);
      final memberId =
          _idFrom(response) ?? (widget.isEdit ? widget.member!.id : '');
      if (memberId.isEmpty) {
        throw ApiException(
          'Member was saved but the server did not return its id.',
        );
      }
      final uploadsOk = widget.isEdit
          ? true
          : await _uploadPickedImages(memberId);
      if (!mounted) return;
      final docsPending =
          !widget.isEdit &&
          (!uploadsOk || _frontPick == null || _backPick == null);
      setState(() {
        _saved = _SavedMember(
          memberId: memberId,
          memberName: _name.text.trim(),
          roomId: widget.roomId,
          roomNumber: widget.roomNumber,
          mobile: _mobile.text.trim(),
          monthlyRent: double.tryParse(_rent.text.trim()) ?? 0,
          rentStart: _dateInput(_start),
          documentsPending: docsPending,
        );
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Could not reach the server.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = '';
        });
      }
    }
  }

  /// Aadhaar + avatar pickers for the add-member flow. Aadhaar images are
  /// requested here, but "upload later" keeps onboarding unblocked.
  Widget _documentsSection() {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Documents',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _frontPick != null && _backPick != null
                      ? AppColors.successSoft
                      : AppColors.warningSoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _frontPick != null && _backPick != null
                      ? 'Ready'
                      : 'Aadhaar required',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _frontPick != null && _backPick != null
                        ? AppColors.success
                        : AppColors.warning,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Add clear photos of both sides of the Aadhaar card. Images stay private and are optimized before upload.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.secondaryText,
              fontSize: 10,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _aadhaarTile(MemberImageKind.aadhaarFront, _frontPick),
              const SizedBox(width: 10),
              _aadhaarTile(MemberImageKind.aadhaarBack, _backPick),
            ],
          ),
          const SizedBox(height: 12),
          _avatarTile(),
          const SizedBox(height: 2),
          // The card above paints a background, which hides a ListTile's ink.
          // Give the switch its own transparent Material to paint on.
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _uploadLater,
              onChanged: _busy
                  ? null
                  : (value) {
                      setState(() {
                        _uploadLater = value;
                        if (value) _error = null;
                      });
                    },
              title: const Text('Save now, upload Aadhaar later'),
              subtitle: const Text(
                'Adds the member with a pending KYC reminder. You can upload from the profile anytime.',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _aadhaarTile(MemberImageKind kind, XFile? pick) {
    final theme = Theme.of(context);
    final has = pick != null;
    final radius = BorderRadius.circular(12);

    return Expanded(
      child: PressScale(
        enabled: !_busy,
        child: InkWell(
          borderRadius: radius,
          onTap: _busy ? null : () => _pickImage(kind),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: radius,
              border: Border.all(
                color: has ? AppColors.primary : AppColors.border,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 1.55,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (has)
                        memberImageWidget(pick.path)
                      else
                        Container(
                          color: AppColors.neutralChip,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.add_a_photo_outlined,
                                color: AppColors.secondaryText,
                                size: 24,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Required',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: AppColors.secondaryText,
                                  fontSize: 9.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (has)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: GestureDetector(
                            onTap: _busy ? null : () => _clearPick(kind),
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Colors.black54,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          kind.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(
                        has ? Icons.edit_outlined : Icons.add,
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

  Widget _avatarTile() {
    final theme = Theme.of(context);
    final has = _avatarPick != null;
    return Row(
      children: [
        CircleAvatar(
          radius: 24,
          backgroundColor: AppColors.skySoft,
          backgroundImage: has ? memberImageProvider(_avatarPick!.path) : null,
          child: has
              ? null
              : const Icon(
                  Icons.person_outline,
                  color: AppColors.sky,
                  size: 22,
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
                'Optional · add, change or remove anytime',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.secondaryText,
                  fontSize: 9.5,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        if (has)
          IconButton(
            tooltip: 'Remove photo',
            visualDensity: VisualDensity.compact,
            onPressed: _busy ? null : () => _clearPick(MemberImageKind.avatar),
            icon: const Icon(Icons.close, size: 18),
          ),
        TextButton(
          onPressed: _busy ? null : () => _pickImage(MemberImageKind.avatar),
          child: Text(has ? 'Change' : 'Add'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    if (saved != null) {
      MemberSavedResult result(MemberSavedNext next) => MemberSavedResult(
        next: next,
        memberId: saved.memberId,
        memberName: saved.memberName,
        roomId: saved.roomId,
        roomNumber: saved.roomNumber,
      );
      return SuccessScreen(
        title: widget.isEdit
            ? 'Member updated successfully'
            : 'Member added successfully',
        message: widget.isEdit
            ? '${saved.memberName} has been updated.'
            : '${saved.memberName} was added to Room ${saved.roomNumber}.',
        detailsTitle: 'Member details',
        nextStep: widget.isEdit
            ? 'Return to the profile to see the latest details.'
            : saved.documentsPending
            ? 'Open the profile to upload Aadhaar and complete KYC.'
            : 'Open the new profile to record payments.',
        details: [
          SuccessDetail(
            label: 'Name',
            value: saved.memberName,
            icon: Icons.person_outline,
          ),
          SuccessDetail(
            label: 'Mobile',
            value: saved.mobile,
            icon: Icons.phone_outlined,
          ),
          SuccessDetail(
            label: 'Monthly rent',
            value: '${inr(saved.monthlyRent)}/mo',
            icon: Icons.currency_rupee,
          ),
          SuccessDetail(
            label: 'Rent start',
            value: saved.rentStart,
            icon: Icons.event_outlined,
          ),
          if (!widget.isEdit)
            SuccessDetail(
              label: 'Aadhaar',
              value: saved.documentsPending ? 'Upload pending' : 'Uploaded',
              icon: Icons.badge_outlined,
            ),
        ],
        onBack: () => Navigator.of(context).pop(result(MemberSavedNext.done)),
        actions: [
          if (!widget.isEdit)
            SuccessAction(
              label: 'View room',
              icon: Icons.meeting_room_outlined,
              style: SuccessActionStyle.outlined,
              onPressed: () =>
                  Navigator.of(context).pop(result(MemberSavedNext.done)),
            ),
          SuccessAction(
            label: 'View member',
            icon: Icons.person_outline,
            style: SuccessActionStyle.filled,
            onPressed: () =>
                Navigator.of(context).pop(result(MemberSavedNext.viewMember)),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.isEdit
              ? 'Edit member · Room ${widget.roomNumber}'
              : 'Add member to Room ${widget.roomNumber}',
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              ShakeOnError(
                trigger: _error,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(_error!),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (!widget.isEdit) ...[
              OutlinedButton.icon(
                onPressed: _pickFromContacts,
                icon: const Icon(Icons.contacts_outlined),
                label: const Text('Choose from contacts'),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name *'),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _mobile,
              decoration: const InputDecoration(
                labelText: 'Mobile (10 digits) *',
                prefixIcon: Padding(
                  padding: EdgeInsets.only(left: 12, right: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [_IndiaFlag(), SizedBox(width: 6), Text('+91')],
                  ),
                ),
                prefixIconConstraints: BoxConstraints(
                  minWidth: 0,
                  minHeight: 0,
                ),
              ),
              keyboardType: TextInputType.number,
              maxLength: 10,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _parentName,
              decoration: const InputDecoration(
                labelText: "Parent / guardian name (optional)",
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _parentMobile,
              decoration: const InputDecoration(
                labelText: "Parent / guardian mobile (optional)",
              ),
              keyboardType: TextInputType.number,
              maxLength: 10,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _rent,
              decoration: const InputDecoration(
                labelText: 'Monthly rent (₹) *',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _aadhaar,
              decoration: const InputDecoration(
                labelText: 'Aadhaar (optional, 12 digits)',
              ),
              keyboardType: TextInputType.number,
              maxLength: 12,
            ),
            if (!widget.isEdit) ...[
              const SizedBox(height: 8),
              _documentsSection(),
            ],
            const SizedBox(height: 12),
            PressScale(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: const BorderSide(color: AppColors.border),
                ),
                title: const Text('Rent start date'),
                subtitle: Text(_dateInput(_start)),
                trailing: const Icon(Icons.calendar_month_outlined),
                onTap: _pickDate,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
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
                enabled: !_busy,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: _busy ? null : _submit,
                  child: AnimatedSwitcher(
                    duration: MotionDuration.quick,
                    child: _busy
                        ? Row(
                            key: const ValueKey('busy'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  _busyLabel.isEmpty ? 'Working…' : _busyLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          )
                        : Text(
                            widget.isEdit ? 'Save changes' : 'Add member',
                            key: const ValueKey('idle'),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tiny Indian-flag mark shown ahead of the +91 prefix in the mobile field.
class _IndiaFlag extends StatelessWidget {
  const _IndiaFlag();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: Container(
        width: 20,
        height: 14,
        decoration: const BoxDecoration(color: Colors.white),
        child: Column(
          children: [
            Expanded(child: Container(color: const Color(0xFFFF9933))),
            Expanded(
              child: Center(
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: const BoxDecoration(
                    color: Color(0xFF000080),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
            Expanded(child: Container(color: const Color(0xFF138808))),
          ],
        ),
      ),
    );
  }
}

/// Values captured at save time so the confirmation shows exactly what was
/// submitted.
class _SavedMember {
  const _SavedMember({
    required this.memberId,
    required this.memberName,
    required this.roomId,
    required this.roomNumber,
    required this.mobile,
    required this.monthlyRent,
    required this.rentStart,
    required this.documentsPending,
  });

  final String memberId;
  final String memberName;
  final String roomId;
  final String roomNumber;
  final String mobile;
  final double monthlyRent;
  final String rentStart;
  final bool documentsPending;
}
