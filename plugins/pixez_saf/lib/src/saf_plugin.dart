import 'dart:io';

import 'package:file_picker_ohos/file_picker_ohos.dart';
import 'package:flutter/services.dart';

import 'messages.g.dart';

class SAFPlugin {
  static final _api = SafApi();

  static Future<String?> createFile(String name, String type) async {
    // 分叉：OHOS 没有 Android SAF，复用 file_picker_ohos（与旧 lib/saf_plugin.dart 行为一致）。
    if (Platform.isOhos) {
      return await FilePicker.platform.saveFile(
        fileName: name,
        type: FileType.any,
      );
    }
    return _api.createFile(name, type);
  }

  static Future<void> writeUri(String uri, Uint8List data) async {
    if (Platform.isOhos) {
      await FilePicker.platform.writeFile(uri: uri, bytes: data);
      return;
    }
    await _api.writeUri(uri, data);
  }

  static Future<Uint8List?> openFile() async {
    if (Platform.isOhos) {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ["json"],
        withData: true,
      );
      if (result != null && result.files.isNotEmpty) {
        return result.files.first.bytes;
      }
      return null;
    }
    return _api.openFile('application/json');
  }
}
