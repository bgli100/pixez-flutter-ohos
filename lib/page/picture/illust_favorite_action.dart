/*
 * Copyright (C) 2020. by perol_notsf, All rights reserved
 *
 * This program is free software: you can redistribute it and/or modify it under
 * the terms of the GNU General Public License as published by the Free Software
 * Foundation, either version 3 of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
 * PARTICULAR PURPOSE.  See the GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along with
 * this program. If not, see <http://www.gnu.org/licenses/>.
 *
 */
import 'package:bot_toast/bot_toast.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixez/i18n.dart';
import 'package:pixez/models/illust.dart';
import 'package:pixez/page/picture/illust_store.dart';
import 'package:pixez/store/save_store.dart';
import 'package:pixez/store/user_setting.dart';

/// 收藏/取消收藏当前插画（与详情页收藏悬浮钮逻辑一致）。
/// 供详情页收藏 FAB 与鸿蒙 HDS 迷你胶囊共用（Riverpod 版）。
Future<void> toggleIllustFavorite(
  BuildContext context,
  WidgetRef ref,
  int id, {
  Illusts? illusts,
}) async {
  final provider = illustStoreProvider(id, illusts);
  var state = ref.read(provider);
  if (state.illusts == null) {
    await ref.read(provider.notifier).fetch();
    if (!context.mounted) return;
    state = ref.read(provider);
    if (state.illusts == null) return;
  }
  final setting = ref.read(userSettingProvider);
  final store = ref.read(provider.notifier);
  if (setting.saveAfterStar && (state.state == 0)) {
    ref.read(saveStoreProvider).saveImage(state.illusts!);
  }
  final List<String>? tags;
  if (setting.autoTagWhenStar) {
    final filters = [RegExp(r"\d+users入り")];
    tags = state.illusts!.tags
        .map((tag) => tag.name)
        .where((tag) => !filters.any((regex) => regex.hasMatch(tag)))
        .toList();
  } else {
    tags = null;
  }
  bool success = await store.star(
    restrict: setting.defaultPrivateLike ? "private" : "public",
    tags: tags,
  );
  if (success && setting.followAfterStar) {
    bool followSuccess = await store.followAfterStar();
    if (followSuccess) {
      if (!context.mounted) return;
      BotToast.showText(
        text: "${state.illusts!.user.name} ${I18n.of(context).followed}",
      );
    }
  }
}
