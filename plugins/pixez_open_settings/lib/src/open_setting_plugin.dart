import 'dart:io';

import 'messages.g.dart';

class OpenSettingPlugin {
  static final _api = OpenSettingsApi();

  //ACTION_APP_OPEN_BY_DEFAULT_SETTINGS
  static Future<void> open() async {
    // 分叉：OHOS 没有该 Pigeon 插件实现，直接 no-op，避免 MissingPluginException。
    if (Platform.isOhos) return;
    await _api.open();
  }
}
