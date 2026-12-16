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

import 'package:bot_toast/bot_toast.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:pixez/er/app_container.dart';
import 'package:pixez/er/illust_cacher.dart';
import 'package:pixez/harmony_adapt/harmony_channel.dart';
import 'package:pixez/harmony_adapt/hds_controller.dart';
import 'package:pixez/harmony_adapt/shell_bars_observer.dart';
import 'package:pixez/i18n.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pixez/page/splash/splash_page.dart';
import 'package:pixez/store/account_store.dart';
import 'package:pixez/store/book_tag_store.dart';
import 'package:pixez/store/mute_store.dart';
import 'package:pixez/store/top_store.dart';
import 'package:pixez/store/user_setting.dart';
import 'package:pixez/src/generated/i18n/app_localizations.dart';
import 'package:pixez_paths/pixez_paths.dart';
import 'package:pixez/single_instance_plugin.dart';
import 'package:pixez_win32/pixez_win32.dart';
import 'package:rhttp/rhttp.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();

/// 鸿蒙 HDS 沉浸光感导航栏：全局路由显隐观察者
final ShellBarsObserver shellBarsObserver = ShellBarsObserver();

/// 鸿蒙 HDS 沉浸光感导航栏：状态控制器
final HdsController hdsController = HdsController();

/// 鸿蒙 HDS：内容末尾应追加的空白高度（vp）。
/// 开启 HDS 时返回底栏高度，否则为 0。把该高度追加到滚动内容末尾的空白项，
/// 使内容可滚动到悬浮底栏之后（沉浸式），且最后一项能拖到底栏之上。
double hdsBottomSpace() =>
    hdsController.useNativeTabs ? kHdsBarBottomPadding : 0.0;

/// 鸿蒙 HDS：计算应用当前生效的明暗模式（'dark'/'light'/'system'），
/// 供原生 HDS 底栏材质跟随应用主题而非系统主题。
String _effectiveColorMode(ThemeMode mode) {
  switch (mode) {
    case ThemeMode.dark:
      return 'dark';
    case ThemeMode.light:
      return 'light';
    case ThemeMode.system:
      return 'system';
  }
}

main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // 鸿蒙 HDS：useNativeTabs 异步就绪（hdsController.init 完成、原生底栏首次启用）后
  // 重新同步底栏显隐；登录/引导页隐藏锁释放后也补发一次。
  // （注：不能在 main.dart 顶层直接 addListener，会让导入方把 hdsController
  // 误解析为 Function 类型。）
  hdsController.addListener(shellBarsObserver.resync);
  HarmonyChannel.onLockReleased = shellBarsObserver.resync;
  await Rhttp.init();
  await MmapCache.init();
  // 鸿蒙 HDS：监听应用主题模式变化，同步到原生底栏明暗材质（替代原 mobx reaction）
  appContainer.listen(
    userSettingProvider.select((s) => s.themeMode),
    (_, next) => hdsController.syncColorMode(_effectiveColorMode(next)),
    fireImmediately: true,
  );

  if (Platform.isWindows || Platform.isLinux) {
    // sqflite ffi init
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    final dbPath = await getApplicationSupportDirectory();
    await Paths.setApplicationSupportDirectory(dbPath.path);
    if (Platform.isWindows) {
      await Win32.migrationAppData();
    }
    databaseFactory.setDatabasesPath(dbPath.path);

    // 确保只有一个实例正在运行
    // Android 和 iOS 应用本身就是单例程序，无需额外操作
    SingleInstancePlugin.initialize();
  }
  runApp(
    UncontrolledProviderScope(
      container: appContainer,
      child: MyApp(arguments: args),
    ),
  );
}

class MyApp extends ConsumerStatefulWidget {
  final List<String> arguments;

  const MyApp({super.key, required this.arguments});
  @override
  _MyAppState createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  AppLifecycleState? _appState;

  @override
  void didChangePlatformBrightness() {
    // ThemeMode.system 时跟随系统明暗切换，同步 HDS 底栏材质
    if (Platform.isOhos &&
        ref.read(userSettingProvider).themeMode == ThemeMode.system) {
      hdsController.syncColorMode('system');
    }
    super.didChangePlatformBrightness();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isIOS) {
      setState(() {
        _appState = state;
      });
    }
  }

  @override
  void dispose() {
    fetcherSubscription.cancel();
    if (Platform.isIOS || Platform.isOhos) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  late StreamSubscription<String> fetcherSubscription;

  @override
  void initState() {
    fetcherSubscription = ref.read(topStoreProvider).topStream.listen((event) {
      if (event == "main") {
        setState(() {});
      }
    });
    Future.microtask(() {
      ref.read(userSettingProvider.notifier).askInit();
      ref.read(userSettingProvider.notifier).init();
      ref.read(accountStoreProvider.notifier).fetch();
      ref.read(bookTagStoreProvider.notifier).init();
      ref.read(muteStoreProvider.notifier).init();
    });

    super.initState();
    if (Platform.isIOS || Platform.isOhos) {
      WidgetsBinding.instance.addObserver(this);
    }
    Future.delayed(Duration.zero, () {
      SingleInstancePlugin.argsParser(widget.arguments);
    });
  }

  @override
  Widget build(BuildContext context) {
    final userSetting = ref.watch(userSettingProvider);
    return _buildMaterial(context, userSetting);
  }

  Widget _buildMaterial(BuildContext context, UserSettingState userSetting) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        statusBarColor: Colors.transparent,
      ),
    );
    final botToastBuilder = BotToastInit();
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        ColorScheme lightColorScheme;
        ColorScheme darkColorScheme;
        if (userSetting.useDynamicColor &&
            lightDynamic != null &&
            darkDynamic != null) {
          lightColorScheme = lightDynamic.harmonized();
          darkColorScheme = darkDynamic.harmonized();
        } else {
          Color primary = userSetting.seedColor;
          lightColorScheme = ColorScheme.fromSeed(seedColor: primary);
          darkColorScheme = ColorScheme.fromSeed(
            seedColor: primary,
            brightness: Brightness.dark,
          );
        }
        final brightness =
            SchedulerBinding.instance.platformDispatcher.platformBrightness;
        if (userSetting.themeInitState != 1) {
          return Container(
            color: brightness == Brightness.dark ? Colors.black : Colors.white,
            child: Center(child: Material(child: CircularProgressIndicator())),
          );
        }
        return MaterialApp(
          navigatorObservers: [
            BotToastNavigatorObserver(),
            routeObserver,
            shellBarsObserver,
          ],
          locale: userSetting.locale,
          home: Builder(
            builder: (context) {
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarDividerColor: Colors.transparent,
                  systemNavigationBarContrastEnforced: false,
                  statusBarColor: Colors.transparent,
                ),
                child: SplashPage(),
              );
            },
          ),
          title: 'PixEz',
          builder: (context, child) {
            if (Platform.isIOS) child = _buildMaskBuilder(context, child);
            child = botToastBuilder(context, child);
            I18n.context = context;
            return child;
          },
          themeMode: userSetting.themeMode,
          theme: ThemeData(
            brightness: Brightness.light,
            useMaterial3: true,
            fontFamily: userSetting.useBundledFont
                ? 'HarmonyOS_Sans'
                : null,
            primaryColor: lightColorScheme.primary,
            colorScheme: lightColorScheme,
            scaffoldBackgroundColor: lightColorScheme.surface,
            cardColor: lightColorScheme.surfaceContainer,
            chipTheme: ChipThemeData(backgroundColor: lightColorScheme.surface),
            canvasColor: lightColorScheme.surfaceContainer,
            dialogTheme: DialogThemeData(
              backgroundColor: lightColorScheme.surfaceContainer,
            ),
            pageTransitionsTheme: PageTransitionsTheme(
              builders: {
                TargetPlatform.android: ZoomPageTransitionsBuilder(),
                TargetPlatform.ohos: ZoomPageTransitionsBuilder(),
                TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              },
            ),
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            useMaterial3: true,
            fontFamily: userSetting.useBundledFont
                ? 'HarmonyOS_Sans'
                : null,
            scaffoldBackgroundColor: userSetting.isAMOLED ? Colors.black : null,
            pageTransitionsTheme: PageTransitionsTheme(
              builders: {
                TargetPlatform.android: ZoomPageTransitionsBuilder(),
                TargetPlatform.ohos: ZoomPageTransitionsBuilder(),
                TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              },
            ),
            // tabBarTheme: TabBarTheme(dividerColor: Colors.transparent),
            tabBarTheme: TabBarThemeData(dividerColor: Colors.transparent),
            colorScheme: darkColorScheme,
          ),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
        );
      },
    );
  }

  Widget? _buildMaskBuilder(BuildContext context, Widget? widget) {
    if (!ref.read(userSettingProvider).nsfwMask) return widget;
    final needShowMask = _appState == AppLifecycleState.inactive;
    return Stack(
      children: [
        widget ?? const SizedBox.shrink(),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          child: needShowMask
              ? Container(
                  key: const ValueKey('recent_screen_mask'),
                  color: Theme.of(context).canvasColor,
                  child: const Center(child: Icon(Icons.privacy_tip_outlined)),
                )
              : const SizedBox.shrink(key: ValueKey('recent_screen_unmask')),
        ),
      ],
    );
  }
}
