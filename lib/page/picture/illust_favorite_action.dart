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
import 'package:pixez/er/leader.dart';
import 'package:pixez/er/lprinter.dart';
import 'package:pixez/i18n.dart';
import 'package:pixez/models/illust.dart';
import 'package:pixez/page/picture/illust_store.dart';
import 'package:pixez/page/picture/tag_for_illust_page.dart';
import 'package:pixez/store/save_store.dart';
import 'package:pixez/store/user_setting.dart';
import 'package:pixez/utils/haptic_util.dart';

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

/// 长按收藏钮：打开收藏分组/标签选择页（TagForIllustPage），确认后按所选分组强制收藏。
/// 供详情页收藏 FAB 与鸿蒙 HDS 迷你胶囊长按共用（与上游详情页 `_showBookMarkTag` 一致）。
///
/// [saveAfterStar] / [followAfterStar] 对应竖屏详情页 FAB 长按语义
/// （收藏前保存、收藏成功后关注）；横屏详情页与卡片长按不传。
Future<void> showIllustBookMarkTag(
  BuildContext context,
  WidgetRef ref,
  int id, {
  Illusts? illusts,
  bool saveAfterStar = false,
  bool followAfterStar = false,
}) async {
  HapticUtil.heavy();
  final result = await Leader.pushWithScaffold(
    context,
    TagForIllustPage(id: id),
  );
  if (result is! Map) return;
  LPrinter.d(result);
  final String restrict = result['restrict'];
  final List<String>? tags = result['tags'];
  final setting = ref.read(userSettingProvider);
  final provider = illustStoreProvider(id, illusts);
  var state = ref.read(provider);
  // 详情尚未加载完成（例如从 id 直接打开）时先拉取，避免 saveAfterStar 解引用 null
  if (state.illusts == null) {
    await ref.read(provider.notifier).fetch();
    state = ref.read(provider);
  }
  if (saveAfterStar && setting.saveAfterStar && state.state == 0) {
    final target = state.illusts;
    if (target != null) {
      ref.read(saveStoreProvider).saveImage(target);
    }
  }
  final success = await ref
      .read(provider.notifier)
      .star(restrict: restrict, tags: tags, force: true);
  if (success && followAfterStar && setting.followAfterStar) {
    await ref.read(provider.notifier).followAfterStar();
  }
}
