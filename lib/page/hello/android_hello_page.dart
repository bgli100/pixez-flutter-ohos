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

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:bot_toast/bot_toast.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:pixez/component/painter_avatar.dart';
import 'package:pixez/constants.dart';
import 'package:pixez_deep_link/pixez_deep_link.dart';
import 'package:pixez/er/fetcher.dart';
import 'package:pixez/er/leader.dart';
import 'package:pixez/er/prefer.dart';
import 'package:pixez/harmony_adapt/harmony_channel.dart';
import 'package:pixez/i18n.dart';
import 'package:pixez/main.dart';
import 'package:pixez/page/Init/guide_page.dart';
import 'package:pixez/page/hello/new/new_page.dart';
import 'package:pixez/page/hello/ranking/rank_page.dart';
import 'package:pixez/page/hello/recom/recom_spotlight_page.dart';
import 'package:pixez/page/hello/setting/setting_page.dart';
import 'package:pixez/page/login/login_page.dart';
import 'package:pixez/page/saucenao/saucenao_page.dart';
import 'package:pixez/page/search/search_page.dart';
import 'package:pixez/page/search/suggest/search_suggestion_page.dart';
import 'package:pixez/page/webview/saucenao_webview_page.dart';
import 'package:pixez/store/account_store.dart';
import 'package:pixez/store/fullscreen_store.dart';
import 'package:pixez/store/save_store.dart';
import 'package:pixez/store/top_store.dart';
import 'package:pixez/store/user_setting.dart';
import 'package:pixez/utils/adaptive_layout.dart';
import 'package:pixez/utils/haptic_util.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

class AndroidHelloPage extends ConsumerStatefulWidget {
  const AndroidHelloPage({Key? key}) : super(key: key);

  @override
  _AndroidHelloPageState createState() => _AndroidHelloPageState();
}

class _AndroidHelloPageState extends ConsumerState<AndroidHelloPage> {
  late List<Widget> _pageList;
  DateTime? _preTime;
  double? bottomNavigatorHeight = null;

  void toggleFullscreen() {
    ref.read(fullScreenStoreProvider.notifier).toggle();
  }

  @override
  Widget build(BuildContext context) {
    final accountState = ref.watch(accountStoreProvider);
    if (accountState.now != null &&
        (Platform.isIOS || Platform.isAndroid || Platform.isOhos)) {
      return _buildScaffold(context);
    }
    if (accountState.now == null && accountState.fetching) {
      return Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return LoginPage();
  }

  Widget _buildScaffold(BuildContext context) {
    if (bottomNavigatorHeight == null) {
      bottomNavigatorHeight = MediaQuery.of(context).padding.bottom + 80;
    }
    final fullscreen = ref.watch(fullScreenStoreProvider);
    final isReturnAgainToExit = ref.watch(
      userSettingProvider.select((s) => s.isReturnAgainToExit),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // 按窗口宽度判断侧栏布局（平板 / 2in1 / 折叠屏展开 / 手机横屏），
        // 而不是只看横竖屏：平板竖屏宽 700+vp 时底部导航同样浪费横向空间。
        final wide = isWideNavigationLayout(
          constraints.maxWidth,
          constraints.maxHeight,
        );
        // 鸿蒙 HDS：侧栏布局时隐藏原生底栏，导航交给左侧 NavigationRail
        if (hdsController.useNativeTabs) {
          shellBarsObserver.onOrientationChanged(!wide);
        }
        return PopScope(
          onPopInvokedWithResult: (didPop, result) async {
            ref
                .read(userSettingProvider.notifier)
                .setAnimContainer(!ref.read(userSettingProvider).animContainer);
            if (didPop) return;
            if (!isReturnAgainToExit) {
              return;
            }
            if (_preTime == null ||
                DateTime.now().difference(_preTime!) > Duration(seconds: 2)) {
              setState(() {
                _preTime = DateTime.now();
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: Duration(seconds: 1),
                  content: Text(I18n.of(context).return_again_to_exit),
                ),
              );
            }
          },
          canPop:
              !isReturnAgainToExit ||
              _preTime != null &&
                  DateTime.now().difference(_preTime!) <= Duration(seconds: 2),
          child: Scaffold(
            // 注意：不做 body 底部整体预留（会露出纯色块）。
            // HDS 悬浮底栏浮于内容之上，内容可滚动到底栏之后（沉浸式），
            // 由各页面在滚动内容末尾追加空白（hdsBottomSpace）保证最后一项可拖到底栏之上。
            body: Row(
              children: [
                if (wide) ..._buildRail(context),
                Expanded(child: _buildPageView(context)),
              ],
            ),
            extendBody: true,
            // 鸿蒙 HDS 启用时 Flutter 底栏返回空组件（底栏由原生 HdsTabs 渲染）。
            // useNativeTabs 为异步就绪，就绪后由 _onHdsChanged 触发重建移除底栏，
            // 避免两条底栏重叠显示。
            bottomNavigationBar: wide || hdsController.useNativeTabs
                ? null
                : AnimatedContainer(
                    duration: const Duration(milliseconds: 400),
                    transform: Matrix4.translationValues(
                      0,
                      fullscreen ? bottomNavigatorHeight! : 0,
                      0,
                    ),
                    child: _buildNavigationBar(context),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildPageView(BuildContext context) {
    return Stack(
      children: [
        _buildPageContent(context),
        // 鸿蒙 HDS：启用时隐藏 Flutter 退出全屏钮（由原生迷你胶囊替代）
        if (!hdsController.useNativeTabs)
          Positioned(
            bottom: MediaQuery.of(context).padding.bottom + 16,
            right: 16,
            child: AnimatedToggleFullscreenFAB(
              isFullscreen: ref.watch(fullScreenStoreProvider),
              toggleFullscreen: toggleFullscreen,
            ),
          ),
      ],
    );
  }

  Widget _buildNavigationBar(BuildContext context) {
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            // 补一小段底部安全区：介于 0（太矮）与系统值 28（太高）之间，对齐卓易通 Android 版
            padding: MediaQuery.of(context).padding.copyWith(bottom: 16),
          ),
          child: NavigationBar(
            height: 68,
            backgroundColor: Theme.of(context).colorScheme.surface
                .withValues(alpha: 0.9),
            destinations: [
              NavigationDestination(
                icon: Icon(Icons.home),
                label: I18n.of(context).home,
              ),
              NavigationDestination(
                icon: Icon(Icons.leaderboard),
                label: I18n.of(context).rank,
              ),
              NavigationDestination(
                icon: Icon(Icons.favorite),
                label: I18n.of(context).quick_view,
              ),
              NavigationDestination(
                icon: Icon(Icons.search),
                label: I18n.of(context).search,
              ),
              NavigationDestination(
                icon: Icon(Icons.more_horiz),
                label: I18n.of(context).more,
              ),
            ],
            selectedIndex: index,
            onDestinationSelected: _onTabSelected,
          ),
        ),
      ),
    );
  }

  Widget _buildPageContent(BuildContext context) {
    return PageView.builder(
      physics: NeverScrollableScrollPhysics(),
      itemBuilder: (context, index) {
        return _pageList[index];
      },
      onPageChanged: (index) {
        setState(() {
          this.index = index;
        });
      },
      controller: _pageController,
      itemCount: _pageList.length,
    );
  }

  List<Widget> _buildRail(BuildContext context) {
    final account = ref.watch(accountStoreProvider).now;
    return [
      Stack(
        children: [
          NavigationRail(
            selectedIndex: index,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: _onTabSelected,
            destinations: <NavigationRailDestination>[
              NavigationRailDestination(
                icon: Icon(Icons.home),
                label: Text(I18n.of(context).home),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.leaderboard),
                label: Text(I18n.of(context).rank),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.favorite),
                label: Text(I18n.of(context).quick_view),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.search),
                label: Text(I18n.of(context).search),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.more_horiz),
                label: Text(I18n.of(context).more),
              ),
            ],
          ),
          Positioned(
            left: 0.0,
            right: 0.0,
            bottom: 0.0,
            child: Container(
              padding: EdgeInsets.only(
                left: MediaQuery.of(context).padding.left,
                bottom: MediaQuery.of(context).padding.bottom + 4.0,
              ),
              child: Container(
                alignment: Alignment.center,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    ),
                  ),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: account != null
                        ? PainterAvatar(
                            url: account.userImage,
                            id: int.tryParse(account.userId) ?? 0,
                          )
                        : Container(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      const VerticalDivider(thickness: 1, width: 1),
    ];
  }

  late int index;
  late PageController _pageController;
  late StreamSubscription _intentDataStreamSubscription;
  bool hasNewVersion = false;

  /// 鸿蒙 HDS：useNativeTabs 异步就绪后触发重建（移除 Flutter 底栏，避免与
  /// 原生 HDS 底栏重叠显示）
  void _onHdsChanged() {
    if (!mounted) return;
    setState(() {});
  }

  /// 鸿蒙 HDS：全屏模式联动隐藏原生底栏，并用原生迷你胶囊替代退出全屏钮
  void _onFullscreenChanged(bool fullscreen) {
    shellBarsObserver.setFullscreen(fullscreen);
    if (!hdsController.useNativeTabs) return;
    if (fullscreen) {
      HarmonyChannel.registerMiniBar(_exitFullscreen, icon: 'fullscreen');
    } else {
      HarmonyChannel.unregisterMiniBar(_exitFullscreen);
    }
  }

  /// 退出全屏（原生迷你胶囊回调）
  void _exitFullscreen() {
    toggleFullscreen();
  }

  /// 页签点击统一处理：Flutter 底栏与原生 HDS 底栏共用。
  /// 重复点击当前页签触发"回顶部"（topStore）。
  void _onTabSelected(int value) {
    HapticUtil.selectionClick();
    if (index == value) {
      ref.read(topStoreProvider).setTop("${value + 1}00");
    }
    setState(() {
      index = value;
    });
    if (_pageController.hasClients) _pageController.jumpToPage(value);
    hdsController.syncTabIndex(value);
  }

  @override
  void initState() {
    ref.read(fetcherProvider).context = context;
    Constants.type = 0;
    _pageList = [
      RecomSpolightPage(),
      RankPage(),
      NewPage(),
      SearchPage(),
      SettingPage(),
    ];
    index = ref.read(userSettingProvider).materialWelcomePageIndex;
    _pageController = PageController(initialPage: index);
    super.initState();
    // 鸿蒙 HDS 沉浸光感导航栏：初始化 + 监听状态变化
    hdsController.addListener(_onHdsChanged);
    hdsController.onShellTabSwitch = _onTabSelected;
    hdsController.syncTabIndex(index);
    hdsController.init(enableHdsBar: ref.read(userSettingProvider).enableHdsBar);
    // 主界面使用主界面底栏页签文案/图标（从小说模式返回时恢复）
    HarmonyChannel.setShellTabMode('main');
    // 主界面不显示迷你胶囊（安全兜底：清空所有胶囊所有者，确保回到
    // 主界面后胶囊一定隐藏——嵌套详情页可能残留未注销的所有者）
    HarmonyChannel.resetMiniBar();
    // 主界面挂载后再补发一次底栏显隐：登录成功后从登录页切到主界面时，
    // 路由事件与登录页 dispose 的先后顺序不固定，最后一次发送可能仍是
    // "隐藏"，这里以当前状态重算一次，确保登录完成后底栏能回来。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) shellBarsObserver.resync();
    });
    ref.listenManual(fullScreenStoreProvider, (previous, next) {
      _onFullscreenChanged(next);
    }, fireImmediately: true);
    final saveStore = ref.read(saveStoreProvider);
    saveStore.ctx = this.context;
    saveStore.saveStream.listen((stream) {
      saveStore.listenBehavior(stream);
    });
    initPlatformState();
    _intentDataStreamSubscription = ReceiveSharingIntent.instance
        .getMediaStream()
        .listen(
          (List<SharedMediaFile> value) {
            for (var i in value) {
              if (i.type == SharedMediaType.text) {
                _showChromeLink(i.path);
                continue;
              }
              if (i.type == SharedMediaType.image) {
                if (ref.read(userSettingProvider).useSaunceNaoWebview) {
                  Leader.push(context, SauncenaoWebview(path: i.path));
                } else {
                  Leader.push(context, SauceNaoPage(path: i.path));
                }
              }
            }
          },
          onError: (err) {
            print("getIntentDataStream error: $err");
          },
        );
    ReceiveSharingIntent.instance.getInitialMedia().then((
      List<SharedMediaFile> value,
    ) {
      for (var i in value) {
        if (i.type == SharedMediaType.text) {
          _showChromeLink(i.path);
          continue;
        }
        if (i.type == SharedMediaType.image) {
          if (ref.read(userSettingProvider).useSaunceNaoWebview) {
            Leader.push(context, SauncenaoWebview(path: i.path));
          } else {
            Leader.push(context, SauceNaoPage(path: i.path));
          }
        }
      }
    });
    initPlatform();
  }

  VoidCallback? _LinkCloser = null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 鸿蒙 HDS：同步主题主色到原生 HdsTabs 选中态
    hdsController.syncThemeColor(
      Theme.of(context).colorScheme.primary.toARGB32(),
    );
  }

  _showChromeLink(String link) {
    final numId = int.tryParse(link);
    if (numId != null) {
      Leader.push(context, SearchSuggestionPage(preword: link));
      return;
    }
    Uri? uri = Uri.tryParse(link);
    if (uri == null) return;
    if (uri.scheme == "pixiv") {
      if (uri.host.contains("account")) return;
    }
    _LinkCloser = BotToast.showCustomText(
      onlyOne: true,
      duration: Duration(seconds: 4),
      toastBuilder: (textCancel) => Align(
        alignment: Alignment(0, 0.8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.0),
          child: Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
            child: InkWell(
              onTap: () {
                if (_LinkCloser != null) _LinkCloser!();
                var uri = Uri.tryParse(link);
                if (uri != null) {
                  Leader.pushWithUri(context, uri);
                }
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 8.0,
                      ),
                      child: Text(link),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8.0),
                    child: IconButton(
                      icon: Icon(Icons.copy),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: link));
                        if (_LinkCloser != null) {
                          _LinkCloser!();
                        }
                      },
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8.0),
                    child: Icon(Icons.link_rounded),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  late StreamSubscription _sub;

  initPlatform() async {
    try {
      String? initLastLink = await DeepLinkPlugin.getLatestLink();
      Uri? initialLink = initLastLink != null
          ? Uri.tryParse(initLastLink)
          : null;
      if (initialLink != null) Leader.pushWithUri(context, initialLink);
      _sub = DeepLinkPlugin.uriLinkStream.listen(
        (Uri? link) => Leader.pushWithUri(context, link!),
      );
    } catch (e) {
      print(e);
    }
  }

  initPermission(BuildContext context) async {
    try {
      if (Platform.isAndroid && ref.read(userSettingProvider).saveMode != 1) {
        final info = await DeviceInfoPlugin().androidInfo;
        if (Constants.isGooglePlay && info.version.sdkInt >= 33) {
          return;
        }
        Permission permission = (info.version.sdkInt >= 33)
            ? Permission.photos
            : Permission.storage;
        var granted = await permission.status;
        if (!granted.isGranted) {
          var b = await permission.request();
          if (!b.isGranted) {
            _showPermissionDenied(context);
            return;
          }
        }
      }
    } catch (e) {}
  }

  _showPermissionDenied(BuildContext context) async {
    if (Prefer.getBool("storage_permission_denied") == true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(I18n.of(context).storage_permission_denied),
        action: SnackBarAction(
          label: I18n.of(context).dont_show_again,
          onPressed: () {
            Prefer.setBool("storage_permission_denied", true);
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    // 鸿蒙 HDS：解除监听与回调（仅当回调仍指向本页面时才清空，
    // 避免路由替换时误伤新页面已注册的回调）
    hdsController.removeListener(_onHdsChanged);
    HarmonyChannel.unregisterMiniBar(_exitFullscreen);
    hdsController.unregisterPage(_onTabSelected);
    _intentDataStreamSubscription.cancel();
    _pageController.dispose();
    _sub.cancel();
    super.dispose();
  }

  initPlatformState() async {
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      if (mounted && Prefer.getBool('guide_enable') == null) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => GuidePage()),
          (route) => false,
        );
        return;
      }
    });
    initPermission(context);
  }
}

// 用来实现退出全屏功能的FAB
class AnimatedToggleFullscreenFAB extends StatefulWidget {
  final bool isFullscreen;
  final Function toggleFullscreen;

  const AnimatedToggleFullscreenFAB({
    Key? key,
    required this.isFullscreen,
    required this.toggleFullscreen,
  }) : super(key: key);

  @override
  _AnimatedToggleFullscreenFABState createState() =>
      _AnimatedToggleFullscreenFABState();
}

class _AnimatedToggleFullscreenFABState
    extends State<AnimatedToggleFullscreenFAB>
    with SingleTickerProviderStateMixin {
  // 用动画实现滑动出现效果
  late Animation<Offset> _offsetAnimation = Tween<Offset>(
    begin: const Offset(0.0, 4.0),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.linear));
  late AnimationController _controller = AnimationController(
    duration: const Duration(milliseconds: 400),
    vsync: this,
  );

  @override
  void didUpdateWidget(covariant AnimatedToggleFullscreenFAB oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFullscreen != widget.isFullscreen) {
      if (widget.isFullscreen) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: widget.isFullscreen,
      child: SlideTransition(
        position: _offsetAnimation,
        child: SizedBox(
          child: FloatingActionButton(
            onPressed: () {
              widget.toggleFullscreen();
            },
            child: Container(child: Icon(Icons.close_fullscreen)),
          ),
        ),
      ),
    );
  }
}
