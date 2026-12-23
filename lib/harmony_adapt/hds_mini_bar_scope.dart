/*
 * Copyright (C) 2020. by perol_notsf, All rights reserved
 *
 * This program is free software: you can redistribute it and/or modify it under
 * the terms of the GNU General Public License as published by the Free Software
 * Foundation, either version 3 of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS
 * FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along with
 * this program. If not, see <http://www.gnu.org/licenses/>.
 *
 */
import 'package:flutter/material.dart';
import 'package:pixez/harmony_adapt/harmony_channel.dart';
import 'package:pixez/main.dart';

/// 鸿蒙 HDS 迷你胶囊作用域：包裹任意页面，自动把该页面注册为原生胶囊的所有者。
///
/// - 页面成为顶层时显示胶囊（[icon]），点击触发 [onTap]（与原 Flutter 悬浮按钮同逻辑）；
/// - 被上层页面覆盖时隐藏（didPushNext），返回时恢复（didPopNext），销毁时注销；
/// - useNativeTabs 异步就绪后自动补注册；
/// - [active] 变化时同步胶囊激活态（如收藏：实心/空心），仅顶层所有者推送。
///
/// 用于把各类 Flutter 悬浮按钮（FAB）替换为原生沉浸胶囊，避免新旧按钮共存。
/// 非鸿蒙平台（useNativeTabs 为 false）下不注册，不影响其他平台。
class HdsMiniBarScope extends StatefulWidget {
  /// 胶囊图标名（对应 ArkTS 侧 miniIcon() 的映射键）：
  /// 'refresh' / 'close' / 'delete' / 'photo' / 'fullscreen' 等
  final String icon;

  /// 胶囊激活态（favorite 图标：true = 实心红心，false = 空心）
  final bool active;

  /// 胶囊点击回调（与原 Flutter 悬浮按钮的 onPressed 相同逻辑）
  final VoidCallback onTap;

  /// 胶囊长按回调（收藏分组选择等；null = 长按无动作）。
  /// 仅收藏胶囊会从原生收到长按事件。
  final VoidCallback? onLongPress;

  final Widget child;

  const HdsMiniBarScope({
    super.key,
    required this.icon,
    this.active = false,
    required this.onTap,
    this.onLongPress,
    required this.child,
  });

  @override
  State<HdsMiniBarScope> createState() => _HdsMiniBarScopeState();
}

class _HdsMiniBarScopeState extends State<HdsMiniBarScope> with RouteAware {
  bool _registered = false;
  bool _routeSubscribed = false;

  @override
  void initState() {
    super.initState();
    if (hdsController.useNativeTabs) {
      _register();
    } else {
      // useNativeTabs 异步就绪后补注册
      hdsController.addListener(_onHdsChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 订阅路由可见性（在 didChangeDependencies 里取 ModalRoute，避免 initState
    // 阶段访问 InheritedWidget 的断言）。
    if (!_routeSubscribed) {
      final route = ModalRoute.of(context);
      if (route != null) {
        _routeSubscribed = true;
        routeObserver.subscribe(this, route);
      }
    }
  }

  void _onHdsChanged() {
    if (mounted && hdsController.useNativeTabs) {
      _register();
    }
  }

  void _register() {
    if (_registered || !hdsController.useNativeTabs) return;
    _registered = true;
    HarmonyChannel.registerMiniBar(
      _handleTap,
      icon: widget.icon,
      active: widget.active,
      onLongPress: _handleLongPress,
    );
  }

  /// 内容（图标/激活态）变化时同步胶囊；非顶层所有者不推送，
  /// 避免覆盖嵌套在上层页面的胶囊状态（与 PictureListPage 的约定一致）。
  @override
  void didUpdateWidget(covariant HdsMiniBarScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_registered) return;
    if (oldWidget.icon == widget.icon && oldWidget.active == widget.active) {
      return;
    }
    if (!HarmonyChannel.isMiniBarOwner(_handleTap)) return;
    HarmonyChannel.updateMiniBar(icon: widget.icon, active: widget.active);
  }

  void _unregister() {
    if (!_registered) return;
    _registered = false;
    HarmonyChannel.unregisterMiniBar(_handleTap);
  }

  /// 稳定回调身份：始终指向本 State 的实例方法，
  /// 即使父级重建产生新的 [HdsMiniBarScope.onTap] 闭包也不影响注册/注销匹配。
  void _handleTap() => widget.onTap();

  /// 长按回调同样用稳定实例方法转发（未提供 onLongPress 时为空操作）。
  void _handleLongPress() => widget.onLongPress?.call();

  @override
  void didPushNext() => _unregister();

  @override
  void didPopNext() => _register();

  /// 本页开始退出时立即注销胶囊：dispose 要等返回过渡动画结束才执行，
  /// 若只靠 dispose 注销，过渡期间（约 300ms）胶囊会暂留闪现。
  @override
  void didPop() => _unregister();

  @override
  void dispose() {
    if (_routeSubscribed) routeObserver.unsubscribe(this);
    hdsController.removeListener(_onHdsChanged);
    _unregister();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
