import 'dart:convert';
import 'dart:io';

import 'package:pixez/models/illust.dart';
import 'package:pixez_js_eval/pixez_js_eval.dart';

class JSEvalPlugin {
  static final _api = JsEvalApi();

  static Future<String?> eval(
    Illusts illusts,
    String func,
    int part,
    String memType,
  ) {
    // pixez_js_eval 只有 Android 实现，鸿蒙没有对应的 Pigeon handler，
    // 调用会抛 PlatformException；这里降级返回 null，让调用方回退到格式模板。
    if (Platform.isOhos) return Future.value(null);
    return _api.eval(jsonEncode(illusts.toJson()), func, part, memType);
  }
}
