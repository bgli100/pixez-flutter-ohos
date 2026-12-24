import 'dart:io';

import 'package:url_launcher/url_launcher_string.dart';

import 'messages.g.dart';

class CustomTabPlugin {
  static final _api = CustomTabApi();

  static Future<void> launch(String url) async {
    if (Platform.isAndroid) {
      await _api.launch(url);
    } else {
      // 非 Android（含 OHOS）：url_launcher_ohos 的 platformDefault 会走
      // 应用内 WebView 并要求配置 harmony_browser_page，本应用未配置 →
      // 表现为“点不开”。与分叉旧 custom_tab_plugin 一致，用系统浏览器打开。
      await launchUrlString(url, mode: LaunchMode.externalApplication);
    }
  }
}
