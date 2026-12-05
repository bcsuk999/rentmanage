import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Saves a member document in the app's documents folder, then offers it
/// through the OS share sheet so it can be stored anywhere.
Future<void> downloadMemberDocument(Uint8List bytes, String filename) async {
  final base = await getApplicationDocumentsDirectory();
  final folder = Directory(
    '${base.path}${Platform.pathSeparator}member-documents',
  );
  if (!await folder.exists()) {
    await folder.create(recursive: true);
  }
  final file = File('${folder.path}${Platform.pathSeparator}$filename');
  await file.writeAsBytes(bytes, flush: true);

  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, name: filename, mimeType: 'image/webp')],
      subject: 'Member document',
    ),
  );
}
