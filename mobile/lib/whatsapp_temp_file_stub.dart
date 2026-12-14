import 'dart:typed_data';

/// Web has no file system to hand to the WhatsApp intent.
Future<String?> writeWhatsAppTempImage(Uint8List bytes, String fileName) async =>
    null;
