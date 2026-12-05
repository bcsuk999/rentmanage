import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'app_theme.dart';
import 'contacts_picker_page.dart';
import 'member_image_utils.dart';
import 'member_image_view.dart';
import 'motion.dart';
import 'status_colors.dart';
import 'success_page.dart';
import 'widgets.dart';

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
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _parentName = TextEditingController();
  final _parentMobile = TextEditingController();
  final _rent = TextEditingController();
  final _aadhaar = TextEditingController();
  late DateTime _start;
  bool _busy = false;
  bool _attempted = false;
  String _busyLabel = '';

  /// Images selected in the add-member flow.
  XFile? _avatarPick;
  XFile? _frontPick;
  XFile? _backPick;

  /// Staged upload ids keyed by image slot. Images are uploaded before the
  /// member exists, then the ids are linked to the new member in one request.
  final Map<MemberImageKind, String> _staged = {};
  final Set<MemberImageKind> _uploading = {};
  bool _uploadingAll = false;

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
    // Best-effort cleanup for staged images the user abandons. The backend
    // also expires unlinked uploads, so a failed delete here is harmless.
    for (final id in _staged.values) {
      unawaited(widget.api.deleteStagedMemberImage(id).catchError((_) {}));
    }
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

  /// New members must provide an Aadhaar number; edits stay optional so older
  /// members without one can still have their other details updated.
  bool get _aadhaarRequired => !widget.isEdit;

  AutovalidateMode get _autoValidate => _attempted
      ? AutovalidateMode.onUserInteraction
      : AutovalidateMode.disabled;

  String? _validateName(String? value) {
    final name = (value ?? '').trim();
    if (name.isEmpty) return "Enter the member's full name";
    if (name.length > 120) return 'Name must be 120 characters or fewer';
    return null;
  }

  String? _validateMobile(String? value) {
    final mobile = (value ?? '').trim();
    if (mobile.isEmpty) return 'Enter the mobile number';
    if (!RegExp(r'^\d{10}$').hasMatch(mobile)) {
      return 'Mobile number must be 10 digits';
    }
    return null;
  }

  String? _validateParentName(String? value) {
    final name = (value ?? '').trim();
    if (name.length > 120) return 'Parent name must be 120 characters or fewer';
    return null;
  }

  String? _validateParentMobile(String? value) {
    final mobile = (value ?? '').trim();
    if (mobile.isEmpty) return null;
    if (!RegExp(r'^\d{10}$').hasMatch(mobile)) {
      return 'Parent mobile must be 10 digits';
    }
    return null;
  }

  String? _validateRent(String? value) {
    final rent = (value ?? '').trim().replaceAll(',', '');
    if (rent.isEmpty) return 'Enter the monthly rent';
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(rent)) {
      return 'Enter a valid amount (up to 2 decimals)';
    }
    final amount = double.tryParse(rent);
    if (amount == null) return 'Enter a valid amount';
    if (amount < 1) return 'Rent must be at least ₹1';
    if (amount > 10000000) return 'Rent looks too large';
    return null;
  }

  String? _validateAadhaar(String? value) {
    final aadhaar = (value ?? '').trim();
    if (aadhaar.isEmpty) {
      return _aadhaarRequired ? 'Enter the Aadhaar number' : null;
    }
    if (!RegExp(r'^\d{12}$').hasMatch(aadhaar)) {
      return 'Aadhaar number must be 12 digits';
    }
    return null;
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
    });
  }

  XFile? _pickFor(MemberImageKind kind) {
    if (kind == MemberImageKind.avatar) return _avatarPick;
    if (kind == MemberImageKind.aadhaarFront) return _frontPick;
    return _backPick;
  }

  void _setPick(MemberImageKind kind, XFile? file) {
    if (kind == MemberImageKind.avatar) {
      _avatarPick = file;
    } else if (kind == MemberImageKind.aadhaarFront) {
      _frontPick = file;
    } else {
      _backPick = file;
    }
  }

  bool _isStaged(MemberImageKind kind) => _staged.containsKey(kind);

  bool _isUploading(MemberImageKind kind) => _uploading.contains(kind);

  /// Drop a staged upload that no longer belongs to a picked image.
  void _dropStaged(MemberImageKind kind) {
    final id = _staged.remove(kind);
    if (id == null) return;
    unawaited(widget.api.deleteStagedMemberImage(id).catchError((_) {}));
  }

  Future<void> _pickImage(MemberImageKind kind) async {
    if (_busy || _uploadingAll || _isUploading(kind)) return;
    try {
      final picked = await pickMemberImage(context, kind: kind);
      if (picked == null || !mounted) return;
      setState(() {
        _setPick(kind, picked);
        // Replacing an uploaded image makes the old staged copy useless.
        _dropStaged(kind);
      });
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Could not open the image picker. Check camera and photo permissions.',
        );
      }
    }
  }

  void _clearPick(MemberImageKind kind) {
    if (_busy || _uploadingAll || _isUploading(kind)) return;
    setState(() {
      _setPick(kind, null);
      _dropStaged(kind);
    });
  }

  /// Upload one picked image to staging. Returns null on success, or a short
  /// error message the caller can show in a single toast.
  Future<String?> _uploadKind(
    MemberImageKind kind, {
    bool quiet = false,
  }) async {
    if (_isStaged(kind)) return null;
    final file = _pickFor(kind);
    if (file == null) {
      if (mounted && !quiet) {
        toastError(context, 'Choose ${kind.label.toLowerCase()} first.');
      }
      return 'No image selected.';
    }
    if (_isUploading(kind)) return 'Upload already in progress.';

    setState(() => _uploading.add(kind));
    try {
      final bytes = await prepareMemberImage(file, kind);
      final response = await widget.api.uploadStagedMemberImage(
        kind: kind.apiValue,
        bytes: bytes,
        filename: '${kind.apiValue}.webp',
      );
      final upload = response['upload'];
      final id = upload is Map ? '${upload['id'] ?? ''}' : '';
      if (id.isEmpty) {
        throw ApiException('The server did not return an upload id.');
      }
      if (!mounted) return null;
      setState(() => _staged[kind] = id);
      if (!quiet) toastOk(context, '${kind.label} uploaded.');
      return null;
    } on ApiException catch (e) {
      if (mounted && !quiet) toastError(context, '${kind.label}: ${e.message}');
      return e.message;
    } catch (_) {
      const message = 'Check your connection and try again.';
      if (mounted && !quiet) {
        toastError(context, '${kind.label} could not be uploaded. $message');
      }
      return message;
    } finally {
      if (mounted) setState(() => _uploading.remove(kind));
    }
  }

  /// Upload every picked image that has not been staged yet.
  Future<bool> _uploadAll({bool quiet = false}) async {
    if (_uploadingAll) return false;
    final pending = MemberImageKind.values
        .where((kind) => _pickFor(kind) != null && !_isStaged(kind))
        .toList();
    if (pending.isEmpty) {
      final missing = MemberImageKind.values
          .where((kind) => _pickFor(kind) == null)
          .toList();
      if (mounted && !quiet) {
        toastError(
          context,
          missing.isEmpty
              ? 'All selected images are already uploaded.'
              : 'Choose ${missing.map((kind) => kind.label.toLowerCase()).join(' and ')} first.',
        );
      }
      return false;
    }

    setState(() => _uploadingAll = true);
    final failures = <String>[];
    for (final kind in pending) {
      final error = await _uploadKind(kind, quiet: true);
      if (error != null) failures.add('${kind.label}: $error');
    }
    if (!mounted) return failures.isEmpty;
    setState(() => _uploadingAll = false);

    if (failures.isEmpty) {
      if (!quiet) {
        toastOk(
          context,
          'All images uploaded. They will be linked when you add the member.',
        );
      }
      return true;
    }
    if (!quiet) toastError(context, failures.join('\n'));
    return false;
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();

    setState(() => _attempted = true);
    final detailsValid = _formKey.currentState?.validate() ?? false;
    if (!detailsValid) {
      toastError(context, 'Please fix the highlighted fields and try again.');
      return;
    }
    if (!widget.isEdit && (_frontPick == null || _backPick == null)) {
      toastError(
        context,
        'Add both sides of the Aadhaar card before creating the member.',
      );
      return;
    }

    setState(() {
      _busy = true;
      _busyLabel = widget.isEdit ? 'Saving changes…' : 'Saving member…';
    });
    try {
      // Upload any picked image the user did not upload manually, so the new
      // member is linked to every selected document in the same request.
      if (!widget.isEdit) {
        final pending = MemberImageKind.values
            .where((kind) => _pickFor(kind) != null && !_isStaged(kind))
            .toList();
        if (pending.isNotEmpty) {
          if (mounted) setState(() => _busyLabel = 'Uploading images…');
          final uploaded = await _uploadAll(quiet: true);
          if (!uploaded) {
            throw ApiException(
              'Some images could not be uploaded. Nothing was saved; please retry.',
            );
          }
        }
      }

      final stagedImages = <String, String>{
        for (final entry in _staged.entries) entry.key.apiValue: entry.value,
      };
      final payload = {
        'name': _name.text.trim(),
        'mobile': _mobile.text.trim(),
        'parentName': _parentName.text.trim(),
        'parentMobile': _parentMobile.text.trim(),
        'monthlyRent': _rent.text.trim(),
        'rentStartDate': _dateInput(_start),
        if (_aadhaar.text.trim().isNotEmpty)
          'aadhaarNumber': _aadhaar.text.trim(),
        if (!widget.isEdit && stagedImages.isNotEmpty)
          'stagedImages': stagedImages,
      };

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
      if (!mounted) return;
      final docsPending =
          !widget.isEdit &&
          !(_isStaged(MemberImageKind.aadhaarFront) &&
              _isStaged(MemberImageKind.aadhaarBack));
      // The server consumed the staged uploads; they no longer need cleanup.
      _staged.clear();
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
      if (mounted) toastError(context, e.message);
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Could not reach the server. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = '';
        });
      }
    }
  }

  /// Aadhaar + avatar pickers for the add-member flow. Both Aadhaar sides are
  /// required; the profile photo stays optional. Images are uploaded to storage
  /// first and then linked to the new member on save, so the create request and
  /// its documents always arrive together.
  Widget _documentsSection() {
    final theme = Theme.of(context);
    final hasBoth = _frontPick != null && _backPick != null;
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
          Text(
            'Aadhaar card',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          if (hasBoth)
            Align(
              alignment: Alignment.topRight,
              child: _uploadAllButton(),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              _aadhaarTile(MemberImageKind.aadhaarFront, _frontPick),
              const SizedBox(width: 10),
              _aadhaarTile(MemberImageKind.aadhaarBack, _backPick),
            ],
          ),
          TextFormField(
            controller: _aadhaar,
            decoration: const InputDecoration(labelText: 'Enter aadhaar number'),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 12,
            textInputAction: TextInputAction.next,
            autovalidateMode: _autoValidate,
            validator: _validateAadhaar,
          ),
          const SizedBox(height: 12),
          _avatarTile(),
          const SizedBox(height: 2),
        ],
      ),
    );
  }

  /// Single upload button that sends every picked-but-not-yet-uploaded image.
  Widget _uploadAllButton() {
    return OutlinedButton.icon(
      onPressed: _busy || _uploadingAll ? null : () => _uploadAll(),
      icon: _uploadingAll
          ? const SizedBox(
              height: 16,
              width: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.cloud_upload_outlined, size: 18),
      label: Text(_uploadingAll ? 'Uploading…' : 'Upload all images'),
    );
  }

  /// Per-image upload control: button when an image is picked, spinner while it
  /// is uploading, and a "Uploaded" marker once it is staged for the new member.
  Widget _uploadStatus(MemberImageKind kind) {
    final theme = Theme.of(context);
    if (_isUploading(kind)) {
      return const SizedBox(
        height: 20,
        width: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (_isStaged(kind)) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_done_outlined, size: 14, color: AppColors.success),
          const SizedBox(width: 3),
          Text(
            'Uploaded',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.success,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
    }
    return TextButton(
      onPressed: _busy ? null : () => _uploadKind(kind),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        minimumSize: const Size(60, 32),
      ),
      child: const Text('Upload'),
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
                        memberImageWidget(pick.path, fit: BoxFit.contain)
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
                                'Add photo',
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
    final avatarKind = MemberImageKind.avatar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: AppColors.skySoft,
              backgroundImage: has
                  ? memberImageProvider(_avatarPick!.path)
                  : null,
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
                onPressed: _busy ? null : () => _clearPick(avatarKind),
                icon: const Icon(Icons.close, size: 18),
              ),
            TextButton(
              onPressed: _busy ? null : () => _pickImage(avatarKind),
              child: Text(has ? 'Change' : 'Add'),
            ),
          ],
        ),
        if (has) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(width: 180, child: _uploadStatus(avatarKind)),
          ),
        ],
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
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Member name'),
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autovalidateMode: _autoValidate,
                validator: _validateName,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _mobile,
                decoration: InputDecoration(
                  labelText: 'Enter mobile',
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(left: 12, right: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [_IndiaFlag(), SizedBox(width: 6), Text('+91')],
                    ),
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 0,
                    minHeight: 0,
                  ),
                  suffixIcon: widget.isEdit
                      ? null
                      : IconButton(
                          tooltip: 'Choose from contacts',
                          icon: const Icon(Icons.contacts_outlined),
                          onPressed: _busy ? null : _pickFromContacts,
                        ),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 10,
                textInputAction: TextInputAction.next,
                autovalidateMode: _autoValidate,
                validator: _validateMobile,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _parentName,
                decoration: const InputDecoration(labelText: 'Parent name'),
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autovalidateMode: _autoValidate,
                validator: _validateParentName,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _parentMobile,
                decoration: const InputDecoration(labelText: 'Parent mobile'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 10,
                textInputAction: TextInputAction.next,
                autovalidateMode: _autoValidate,
                validator: _validateParentMobile,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rent,
                decoration: const InputDecoration(
                  labelText: 'Enter monthly rent (₹)',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                textInputAction: TextInputAction.next,
                autovalidateMode: _autoValidate,
                validator: _validateRent,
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
              if (widget.isEdit) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _aadhaar,
                  decoration: const InputDecoration(
                    labelText: 'Enter aadhaar number',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 12,
                  textInputAction: TextInputAction.next,
                  autovalidateMode: _autoValidate,
                  validator: _validateAadhaar,
                ),
              ],
            ],
          ),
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
