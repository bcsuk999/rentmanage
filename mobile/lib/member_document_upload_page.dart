import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'app_theme.dart';
import 'member_image_utils.dart';
import 'member_image_view.dart';
import 'motion.dart';
import 'widgets.dart';

/// Upload page opened from the member details page. Uploads the missing
/// Aadhaar side(s) for a member and lets the owner enter the card number before
/// saving. Pops with true when the Aadhaar details were saved.
class MemberDocumentUploadPage extends StatefulWidget {
  const MemberDocumentUploadPage({
    super.key,
    required this.api,
    required this.memberId,
    required this.memberName,
    required this.kinds,
    this.initialAadhaarNumber,
  });

  final ApiClient api;
  final String memberId;
  final String memberName;
  final List<MemberImageKind> kinds;
  final String? initialAadhaarNumber;

  @override
  State<MemberDocumentUploadPage> createState() =>
      _MemberDocumentUploadPageState();
}

class _MemberDocumentUploadPageState extends State<MemberDocumentUploadPage> {
  final _aadhaarController = TextEditingController();
  final Map<MemberImageKind, XFile?> _picks = {};

  /// Slots already uploaded to the server in this visit.
  final Set<MemberImageKind> _uploaded = {};
  final Set<MemberImageKind> _uploading = {};
  bool _busy = false;
  String _busyLabel = '';

  @override
  void initState() {
    super.initState();
    _aadhaarController.text = widget.initialAadhaarNumber ?? '';
  }

  @override
  void dispose() {
    _aadhaarController.dispose();
    super.dispose();
  }

  XFile? _pickFor(MemberImageKind kind) => _picks[kind];

  bool _isUploading(MemberImageKind kind) => _uploading.contains(kind);

  bool _isUploaded(MemberImageKind kind) => _uploaded.contains(kind);

  /// Picked images that still need to go to the server.
  bool get _hasPendingUploads => widget.kinds.any(
    (kind) => _picks[kind] != null && !_uploaded.contains(kind),
  );

  Future<void> _pick(MemberImageKind kind) async {
    if (_busy || _isUploading(kind)) return;
    try {
      final picked = await pickMemberImage(context, kind: kind);
      if (picked == null || !mounted) return;
      setState(() {
        _picks[kind] = picked;
        // A new pick replaces whatever was uploaded before.
        _uploaded.remove(kind);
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

  Future<bool> _upload(MemberImageKind kind, XFile file) async {
    setState(() => _uploading.add(kind));
    try {
      final bytes = await prepareMemberImage(file, kind);
      await widget.api.uploadMemberImage(
        memberId: widget.memberId,
        kind: kind.apiValue,
        bytes: bytes,
        filename: '${kind.apiValue}.webp',
      );
      if (mounted) setState(() => _uploaded.add(kind));
      return true;
    } on ApiException catch (e) {
      if (mounted) toastError(context, '${kind.label}: ${e.message}');
      return false;
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          '${kind.label} could not be uploaded. Check your connection and try again.',
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _uploading.remove(kind));
    }
  }

  Future<bool> _uploadPending() async {
    for (final kind in widget.kinds) {
      final pick = _picks[kind];
      if (pick == null || _uploaded.contains(kind)) continue;
      if (!await _upload(kind, pick)) return false;
    }
    return true;
  }

  /// Bottom-bar Upload: sends every picked image that is not on the server yet.
  Future<void> _uploadNow() async {
    if (_busy || !_hasPendingUploads) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Uploading…';
    });
    final ok = await _uploadPending();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
    });
    if (ok) toastOk(context, 'Images uploaded.');
  }

  /// Bottom-bar Save: stores the Aadhaar number. Selected images that were not
  /// uploaded yet go up first so the number and the documents stay in sync.
  Future<void> _save() async {
    if (_busy) return;
    final aadhaar = _aadhaarController.text.trim();
    if (aadhaar.isEmpty) {
      toastError(context, 'Enter the Aadhaar number to save.');
      return;
    }
    if (!RegExp(r'^\d{12}$').hasMatch(aadhaar)) {
      toastError(context, 'Aadhaar number must be 12 digits.');
      return;
    }
    setState(() {
      _busy = true;
      _busyLabel = 'Saving…';
    });
    try {
      if (_hasPendingUploads) {
        if (mounted) setState(() => _busyLabel = 'Uploading images…');
        if (!await _uploadPending()) return;
      }
      await widget.api.updateMember(widget.memberId, {
        'aadhaarNumber': aadhaar,
      });
      if (!mounted) return;
      toastOk(context, 'Aadhaar documents saved.');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) toastError(context, e.message);
    } catch (_) {
      if (mounted) {
        toastError(
          context,
          'Could not save the Aadhaar details. Check your connection and try again.',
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

  Widget _slotTile(MemberImageKind kind) {
    final theme = Theme.of(context);
    final pick = _pickFor(kind);
    final uploading = _isUploading(kind);
    final uploaded = _isUploaded(kind);
    final statusColor = uploading
        ? AppColors.warning
        : (uploaded ? AppColors.success : AppColors.secondaryText);
    final statusSoft = uploading
        ? AppColors.warningSoft
        : (uploaded ? AppColors.successSoft : AppColors.neutralChip);
    final statusLabel = uploading
        ? 'Uploading'
        : (pick == null ? 'Not uploaded' : (uploaded ? 'Uploaded' : 'Ready'));

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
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
                  kind.label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusSoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  statusLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusColor,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 1.55,
            child: InkWell(
              onTap: _busy || uploading ? null : () => _pick(kind),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: pick != null ? AppColors.primary : AppColors.border,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: pick != null
                    ? memberImageWidget(pick.path)
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.badge_outlined,
                            color: AppColors.secondaryText,
                            size: 26,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tap to add a photo',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.secondaryText,
                              fontSize: 9.5,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy || uploading ? null : () => _pick(kind),
              icon: Icon(
                pick == null
                    ? Icons.add_a_photo_outlined
                    : Icons.refresh_outlined,
                size: 18,
              ),
              label: Text(pick == null ? 'Choose photo' : 'Replace photo'),
            ),
          ),
        ],
      ),
    );
  }

  /// Same bar as the add-member form: white surface, upward shadow and two
  /// full-height actions.
  Widget _bottomBar() {
    final canUpload = !_busy && _hasPendingUploads;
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
            child: Row(
              children: [
                Expanded(
                  child: PressScale(
                    enabled: canUpload,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: canUpload ? _uploadNow : null,
                      icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: const Text('Upload'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PressScale(
                    enabled: !_busy,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: _busy ? null : _save,
                      child: Text(
                        _busy
                            ? (_busyLabel.isEmpty ? 'Working…' : _busyLabel)
                            : 'Save',
                      ),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        elevation: 8,
        scrolledUnderElevation: 8,
        shadowColor: AppColors.mainText.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.kinds.length > 1
              ? 'Upload Aadhaar documents'
              : 'Upload Aadhaar card',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Upload the Aadhaar card of ${widget.memberName}. You can add the other side later.',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 12,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 12),
            for (final kind in widget.kinds) _slotTile(kind),
            const SizedBox(height: 12),
            TextFormField(
              controller: _aadhaarController,
              decoration: const InputDecoration(
                labelText: 'Aadhaar number (12 digits) *',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 12,
            ),
          ],
        ),
      ),
      bottomNavigationBar: _bottomBar(),
    );
  }
}
