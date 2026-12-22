import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

class ExcelFile {
  static const mime =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  static String safeName(String name) =>
      name.replaceAll(RegExp(r'[/\\?%*:|"<>]'), '_');

  static Future<Uri?> download(String name, Uint8List bytes) =>
      FilePicker.saveFile(
          fileName: safeName(name), bytes: bytes, mimeType: mime);

  static Future<void> share(
      BuildContext context, String name, Uint8List bytes) async {
    final box = context.findRenderObject()! as RenderBox;
    final fileName = safeName(name);
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(bytes, name: fileName, mimeType: mime)],
      fileNameOverrides: [fileName],
      sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
    ));
  }
}
