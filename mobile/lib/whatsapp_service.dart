import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'phone.dart';
import 'whatsapp_temp_file_stub.dart'
    if (dart.library.io) 'whatsapp_temp_file_io.dart';

/// Launches WhatsApp with pre-filled text and shares generated receipt files.
///
/// Phone numbers are normalized through [normalizeIndianMobile] first, so a
/// saved 10-digit number, a +91 number or a number picked from the address
/// book all resolve to the same chat.
class WhatsAppService {
  WhatsAppService._();

  static const _whatsappChannel = MethodChannel('rentmanage/whatsapp');

  /// International form WhatsApp expects (`91XXXXXXXXXX`), or null when
  /// [rawPhone] is not a usable Indian mobile number.
  static String? formatIndianPhone(String? rawPhone) {
    if (rawPhone == null || rawPhone.trim().isEmpty) return null;
    final local = normalizeIndianMobile(rawPhone);
    return local == null ? null : '91$local';
  }

  static bool hasValidPhone(String? rawPhone) =>
      formatIndianPhone(rawPhone) != null;

  /// Opens the tenant's chat with [message] already typed in.
  ///
  /// Tries the native `whatsapp://` scheme first (Android then offers both
  /// WhatsApp Messenger and WhatsApp Business when both are installed), then
  /// the `wa.me` universal link. Returns false when neither can be launched so
  /// the caller can fall back to the system share sheet.
  static Future<bool> sendTextMessage({
    required String? rawPhone,
    required String message,
  }) async {
    final phone = formatIndianPhone(rawPhone);
    if (phone == null) return false;

    final appUri = Uri.parse(
      'whatsapp://send?phone=$phone&text=${Uri.encodeComponent(message)}',
    );
    if (await _canLaunch(appUri)) return _launch(appUri);

    final webUri = Uri.https('wa.me', '/$phone', {'text': message});
    if (await _canLaunch(webUri)) return _launch(webUri);
    return false;
  }

  static Future<bool> _canLaunch(Uri uri) async {
    try {
      return await canLaunchUrl(uri);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _launch(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// Fallback when WhatsApp is not installed: hand the message to the OS
  /// share sheet instead.
  static Future<void> shareText(String message) async {
    await SharePlus.instance.share(ShareParams(text: message));
  }

  /// Shares a rendered image through the native share sheet, where WhatsApp
  /// is one of the targets. [caption] travels as the image's text message.
  static Future<void> shareImageWithText({
    required Uint8List pngBytes,
    required String fileName,
    required String caption,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(pngBytes, mimeType: 'image/png', name: fileName),
        ],
        text: caption,
      ),
    );
  }

  /// Android only: sends [pngBytes] straight into the tenant's WhatsApp chat
  /// with [caption] as the image caption.
  ///
  /// WhatsApp's deep links carry text only, so the image goes through an
  /// `ACTION_SEND` intent with the chat's `jid` extra (see MainActivity.kt).
  /// WhatsApp only honours `jid` when a chat with [rawPhone] already exists;
  /// otherwise it shows its own contact picker. Returns false when the intent
  /// is unavailable (non-Android, no WhatsApp, no temp file), so the caller
  /// can fall back to [shareImageWithText].
  static Future<bool> shareImageToWhatsAppChat({
    required String? rawPhone,
    required Uint8List pngBytes,
    required String fileName,
    required String caption,
  }) async {
    final phone = formatIndianPhone(rawPhone);
    if (phone == null) return false;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    final path = await writeWhatsAppTempImage(pngBytes, fileName);
    if (path == null) return false;
    try {
      final shared = await _whatsappChannel.invokeMethod<bool>(
        'shareImageToChat',
        {'phone': phone, 'text': caption, 'path': path},
      );
      return shared ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Shares a rendered receipt PNG through the native share sheet, where
  /// WhatsApp is one of the targets.
  static Future<void> shareReceiptImage({
    required Uint8List pngBytes,
    required String fileName,
    required String caption,
  }) {
    return shareImageWithText(
      pngBytes: pngBytes,
      fileName: fileName,
      caption: caption,
    );
  }
}
