import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'app_theme.dart';

/// The three image slots a member can have. [apiValue] is the path segment the
/// backend expects (`avatar`, `aadhaar-front`, `aadhaar-back`).
enum MemberImageKind {
  avatar(
    apiValue: 'avatar',
    label: 'Profile photo',
    maxWidth: 512,
    maxHeight: 512,
    quality: 72,
  ),
  aadhaarFront(
    apiValue: 'aadhaar-front',
    label: 'Aadhaar front',
    maxWidth: 1600,
    maxHeight: 1600,
    quality: 80,
  ),
  aadhaarBack(
    apiValue: 'aadhaar-back',
    label: 'Aadhaar back',
    maxWidth: 1600,
    maxHeight: 1600,
    quality: 80,
  );

  const MemberImageKind({
    required this.apiValue,
    required this.label,
    required this.maxWidth,
    required this.maxHeight,
    required this.quality,
  });

  final String apiValue;
  final String label;
  final int maxWidth;
  final int maxHeight;
  final int quality;

  bool get isAadhaar =>
      this == MemberImageKind.aadhaarFront ||
      this == MemberImageKind.aadhaarBack;
}

/// Ask whether to use the camera or the gallery, then pick one image.
///
/// Returns null when the user cancels at either step. Pick/resize failures are
/// rethrown so the caller can show a toast with the real reason.
Future<XFile?> pickMemberImage(
  BuildContext context, {
  required MemberImageKind kind,
}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppColors.card,
    builder: (sheetContext) {
      Widget option(ImageSource value, IconData icon, String label) {
        return ListTile(
          leading: Icon(icon, color: AppColors.primary),
          title: Text(label),
          onTap: () => Navigator.of(sheetContext).pop(value),
        );
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Add ${kind.label}',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            option(
              ImageSource.camera,
              Icons.photo_camera_outlined,
              'Take a photo',
            ),
            option(
              ImageSource.gallery,
              Icons.photo_library_outlined,
              'Choose from gallery',
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
  if (source == null) return null;

  final picker = ImagePicker();
  return picker.pickImage(
    source: source,
    maxWidth: kind.maxWidth.toDouble(),
    maxHeight: kind.maxHeight.toDouble(),
    imageQuality: 95,
    requestFullMetadata: false,
  );
}

/// Compress an image locally and return the bytes to upload.
///
/// The server re-encodes everything with `sharp`, so this is purely a bandwidth
/// and latency optimization. Web has no `flutter_image_compress` backend, and
/// native compression can fail, so both cases fall back to the picked bytes so
/// the upload still works.
Future<Uint8List> prepareMemberImage(XFile file, MemberImageKind kind) async {
  if (kIsWeb) return file.readAsBytes();
  try {
    final dir = await getTemporaryDirectory();
    // One stable name per slot: repeated picks overwrite the old temp file
    // instead of leaving a trail of compressed images behind.
    final target = '${dir.path}/rentmanage_${kind.apiValue}.webp';
    final result = await FlutterImageCompress.compressAndGetFile(
      file.path,
      target,
      minWidth: kind.maxWidth,
      minHeight: kind.maxHeight,
      quality: kind.quality,
      format: CompressFormat.webp,
      keepExif: false,
      numberOfRetries: 1,
    );
    if (result == null) return file.readAsBytes();
    return XFile(result.path).readAsBytes();
  } catch (_) {
    return file.readAsBytes();
  }
}

/// Human label for a KYC state returned by the API.
String kycStatusLabel(String status) {
  switch (status) {
    case 'complete':
      return 'Documents complete';
    case 'verified':
      return 'Verified';
    case 'rejected':
      return 'Rejected';
    case 'pending_documents':
    default:
      return 'Aadhaar pending';
  }
}

Color kycStatusColor(String status) {
  switch (status) {
    case 'complete':
    case 'verified':
      return AppColors.success;
    case 'rejected':
      return AppColors.danger;
    case 'pending_documents':
    default:
      return AppColors.warning;
  }
}

Color kycStatusSoft(String status) {
  switch (status) {
    case 'complete':
    case 'verified':
      return AppColors.successSoft;
    case 'rejected':
      return AppColors.dangerSoft;
    case 'pending_documents':
    default:
      return AppColors.warningSoft;
  }
}
