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

import 'package:flutter/gestures.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pixez/harmony_adapt/harmony_channel.dart';
import 'package:pixez/lighting/lighting_store.dart';
import 'package:pixez/main.dart';
import 'package:pixez/models/illust.dart';
import 'package:pixez/page/picture/illust_favorite_action.dart';
import 'package:pixez/page/picture/illust_lighting_page.dart';
import 'package:pixez/page/picture/illust_store.dart';
import 'package:pixez/store/user_setting.dart';

class PictureListPage extends ConsumerStatefulWidget {
  final Illusts illusts;
  final List<Illusts> illustsList;
  final String? heroString;
  final String? lightingStoreTag;

  const PictureListPage({
    Key? key,
    required this.illusts,
    required this.illustsList,
    this.heroString,
    this.lightingStoreTag,
  }) : super(key: key);

  @override
  ConsumerState<PictureListPage> createState() => _PictureListPageState();
}

class _PictureListPageState extends ConsumerState<PictureListPage>
    with RouteAware {
  late PageController _pageController;
  late int nowPosition;
  double screenWidth = 0;

  /// 迷你胶囊是否已显示（去重，防止 onPageChanged 反复 +1 引用计数）
  bool _miniBarShown = false;

  /// 是否正在退出（返回开始即隐藏胶囊，避免返回过渡中胶囊上移闪烁）
  bool _popping = false;

  /// 是否被上层路由覆盖（覆盖期间不注册/不推送胶囊，
  /// 防止底层页异步状态变化时抢占上层页面的胶囊）
  bool _covered = false;

  /// 是否已订阅 routeObserver（在 didChangeDependencies 里订阅，避免 initState
  /// 阶段访问 ModalRoute/InheritedWidget 的 debug 断言）
  bool _routeSubscribed = false;

  /// 当前推送到原生的激活态（收藏态），用于避免重复推送相同内容
  bool? _miniBarActive;

  /// 当前插画收藏状态监听：收藏状态变化时同步胶囊图标
  ProviderSubscription<bool>? _stateSubscription;

  @override
  void initState() {
    nowPosition = widget.illustsList.indexOf(widget.illusts);
    _pageController = PageController(initialPage: nowPosition);
    super.initState();
    // 鸿蒙 HDS 迷你胶囊：详情页收藏钮（由当前页状态驱动）。
    // 注册为胶囊所有者（入栈为顶层）；useNativeTabs 异步就绪（启动初期可能
    // 为 false），由 _syncMiniBar 内部检查，未就绪时不会真正显示胶囊。
    // 订阅路由可见性：嵌套详情页弹出返回时（didPopNext）重新注册为顶层，
    // 恢复本页收藏状态与点击回调。
    hdsController.addListener(_onHdsChanged);
    _bindStateListener();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_routeSubscribed) {
      final route = ModalRoute.of(context);
      if (route != null) {
        _routeSubscribed = true;
        routeObserver.subscribe(this, route);
      }
    }
  }

  /// useNativeTabs 异步就绪后回调：补发胶囊显示，无需等待翻页触发
  void _onHdsChanged() {
    if (mounted && hdsController.useNativeTabs) {
      _syncMiniBar();
    }
  }

  /// 嵌套详情页弹出、本页重新可见（didPopNext）：重新注册为胶囊顶层
  /// 所有者，恢复本页收藏状态与点击回调（否则胶囊仍绑定被弹出页）。
  @override
  void didPopNext() {
    if (!mounted) return;
    _covered = false;
    if (!hdsController.useNativeTabs) return;
    _miniBarShown = false; // 强制走注册分支，重新入栈为顶层
    _syncMiniBar();
  }

  /// 上层页面（大图页、评论、用户页等）覆盖本页时隐藏迷你胶囊，
  /// 避免遮挡上层内容（与非 HDS 模式一致：收藏钮只在详情页自身显示）。
  @override
  void didPushNext() {
    if (!mounted) return;
    _covered = true;
    if (!hdsController.useNativeTabs || !_miniBarShown) return;
    _miniBarShown = false;
    _miniBarActive = null;
    HarmonyChannel.unregisterMiniBar(_onMiniBarTap);
  }

  @override
  void dispose() {
    if (_routeSubscribed) routeObserver.unsubscribe(this);
    hdsController.removeListener(_onHdsChanged);
    _stateSubscription?.close();
    if (_miniBarShown) {
      _miniBarShown = false;
      HarmonyChannel.unregisterMiniBar(_onMiniBarTap);
    }
    _pageController.dispose();
    super.dispose();
  }

  /// 当前展示的插画下标（最后一个「下一页」占位页也归到最后一幅）
  int get _currentIndex => nowPosition < widget.illustsList.length
      ? nowPosition
      : widget.illustsList.length - 1;

  /// 当前展示的插画（与子页使用同一个 Illusts 实例，保证 illustStoreProvider
  /// 的 family 参数一致，父页与子页共享同一份收藏状态）
  Illusts get _currentIllust => widget.illustsList[_currentIndex];

  /// 监听当前插画的收藏状态，变化时同步迷你栏图标（含异步加载完成后的首次同步）
  void _bindStateListener() {
    _stateSubscription?.close();
    final illust = _currentIllust;
    _stateSubscription = ref.listenManual(
      illustStoreProvider(illust.id, illust).select((s) => s.state != 0),
      (previous, next) => _syncMiniBar(active: next),
      fireImmediately: true,
    );
  }

  /// 当前插画是否已收藏
  bool _readCurrentActive() {
    final illust = _currentIllust;
    return ref.read(illustStoreProvider(illust.id, illust)).state != 0;
  }

  /// 将当前收藏状态同步到原生迷你胶囊（激活态：已收藏）
  void _syncMiniBar({bool? active}) {
    if (_popping || _covered || !mounted || !hdsController.useNativeTabs) {
      return;
    }
    final isActive = active ?? _readCurrentActive();
    if (!_miniBarShown) {
      _miniBarShown = true;
      _miniBarActive = isActive;
      HarmonyChannel.registerMiniBar(
        _onMiniBarTap,
        icon: 'favorite',
        active: isActive,
        onLongPress: _onMiniBarLongPress,
      );
    } else {
      // 非顶层页面（被嵌套详情页覆盖）不推送内容，避免覆盖上层页面的状态
      if (!HarmonyChannel.isMiniBarOwner(_onMiniBarTap)) return;
      if (_miniBarActive == isActive) return;
      _miniBarActive = isActive;
      HarmonyChannel.updateMiniBar(icon: 'favorite', active: isActive);
    }
  }

  /// 迷你胶囊点击：与收藏悬浮钮同逻辑（含保存/标签/关注选项）
  Future<void> _onMiniBarTap() async {
    final illust = _currentIllust;
    // 插画尚未加载完成时 toggleIllustFavorite 会先拉取，避免 star() 对 null 抛错
    await toggleIllustFavorite(context, ref, illust.id, illusts: illust);
    // 收藏请求期间页面可能已退出，避免退出后重新显示胶囊
    if (!mounted) return;
    _syncMiniBar();
  }

  /// 当前详情是否为横屏布局（IllustRowPage；padMode: 0 跟随方向、1 竖屏、2 横屏），
  /// 与 IllustLightingPage.build 的选择保持一致，用于匹配长按后的保存/关注语义。
  bool _isRowDetailLayout() {
    final padMode = ref.read(userSettingProvider).padMode;
    if (padMode == 1) return false;
    if (padMode == 2) return true;
    final size = MediaQuery.of(context).size;
    return size.width > size.height;
  }

  /// 迷你胶囊长按：打开收藏分组/标签选择页（与当前布局的详情 FAB 长按同逻辑）。
  Future<void> _onMiniBarLongPress() async {
    if (_popping || _covered || !mounted) return;
    final illust = _currentIllust;
    final vertical = !_isRowDetailLayout();
    await showIllustBookMarkTag(
      context,
      ref,
      illust.id,
      illusts: illust,
      saveAfterStar: vertical,
      followAfterStar: vertical,
    );
    if (!mounted) return;
    _syncMiniBar();
  }

  @override
  Widget build(BuildContext context) {
    screenWidth = MediaQuery.of(context).size.width / 2;
    final swipeChangeArtwork = ref.watch(
      userSettingProvider.select((s) => s.swipeChangeArtwork),
    );
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        // 详情页开始退出时立即注销胶囊所有者：
        // 否则返回过渡期间 shellBarsHidden 翻转会让胶囊先上移避让底栏再消失（闪烁）
        if (didPop && _miniBarShown && hdsController.useNativeTabs) {
          _popping = true;
          _miniBarShown = false;
          _miniBarActive = null;
          HarmonyChannel.unregisterMiniBar(_onMiniBarTap);
        }
      },
      child: MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(gestureSettings: DeviceGestureSettings(touchSlop: 50)),
        child: ScrollConfiguration(
          // Flutter excludes mouse from dragDevices by default (#1308).
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.mouse,
            },
          ),
          child: PageView.builder(
            controller: _pageController,
            physics: swipeChangeArtwork ? null : NeverScrollableScrollPhysics(),
            onPageChanged: (index) {
              nowPosition = index;
              _syncMiniBar();
              _bindStateListener();
            },
            itemBuilder: (BuildContext context, int index) {
              if (index == widget.illustsList.length &&
                  widget.lightingStoreTag != null) {
                return PictureListNextPage(
                  lightingStoreTag: widget.lightingStoreTag!,
                );
              }
              final f = widget.illustsList[index];
              String? tag = nowPosition == index ? widget.heroString : null;
              return MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  gestureSettings: DeviceGestureSettings(touchSlop: kTouchSlop),
                ),
                child: IllustLightingPage(
                  id: f.id,
                  heroString: tag,
                  illusts: f,
                  // 胶囊由本页统一持有（翻页/收藏状态同步），子页不再注册
                  ownsMiniBar: false,
                  onHorizontalDragEnd: (details) {
                    _onDrag(details);
                  },
                ),
              );
            },
            itemCount: widget.illustsList.length + 1,
          ),
        ),
      ),
    );
  }

  _onDrag(DragEndDetails details) {
    final swipeChangeArtwork = ref.read(userSettingProvider).swipeChangeArtwork;
    if (!swipeChangeArtwork) return;
    final pixelsPerSecond = details.velocity.pixelsPerSecond;
    if (pixelsPerSecond.dy.abs() > pixelsPerSecond.dx.abs()) return;
    if (pixelsPerSecond.dx.abs() > screenWidth) {
      int result = nowPosition;
      if (pixelsPerSecond.dx < 0)
        result++;
      else
        result--;
      _pageController.animateToPage(
        result,
        duration: Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
      if (result >= widget.illustsList.length) {
        result = widget.illustsList.length - 1;
      }
      if (result < 0) result = 0;
      setState(() {
        nowPosition = result;
      });
    }
  }
}

class PictureListNextPage extends ConsumerStatefulWidget {
  final String lightingStoreTag;
  const PictureListNextPage({super.key, required this.lightingStoreTag});

  @override
  ConsumerState<PictureListNextPage> createState() =>
      _PictureListNextPageState();
}

class _PictureListNextPageState extends ConsumerState<PictureListNextPage> {
  bool? loadResult;

  LightingStore get _lightingStore =>
      ref.read(lightingStoreProvider(widget.lightingStoreTag).notifier);

  @override
  void initState() {
    super.initState();
    _maybeFetch(true);
  }

  _maybeFetch(bool firstIn) async {
    if (_lightingStore.nextUrl == null) return;
    try {
      if (!firstIn) {
        setState(() {
          loadResult = null;
        });
      }
      final result = await _lightingStore.fetchNext();
      if (mounted) {
        setState(() {
          loadResult = result;
        });
      }
    } catch (e) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_lightingStore.nextUrl == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text("No More")),
      );
    }
    if (loadResult == false) {
      return Scaffold(
        appBar: AppBar(),
        body: Container(
          child: Center(
            child: Column(
              children: [
                Text("Load Failed"),
                TextButton(
                  onPressed: () {
                    _maybeFetch(false);
                  },
                  child: Text("Retry"),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
