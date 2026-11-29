import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'export_models.dart';

/// Saves the report in the app's documents folder, then offers it through the
/// OS share sheet so it can be stored elsewhere.
Future<void> downloadExport(
  ExportTable table,
  ExportFormat format,
  Uint8List bytes,
) async {
  final base = await getApplicationDocumentsDirectory();
  final folder = Directory('${base.path}${Platform.pathSeparator}exports');
  if (!await folder.exists()) {
    await folder.create(recursive: true);
  }
  final name = exportFileName(table, format);
  final file = File(
    '${folder.path}${Platform.pathSeparator}$name',
  );
  await file.writeAsBytes(bytes, flush: true);

  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile(
          file.path,
          name: name,
          mimeType: format.mime,
        ),
      ],
      subject: table.title,
    ),
  );
}
