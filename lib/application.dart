import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/hotkey_manager.dart';
import 'package:fl_clash/manager/manager.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/nodes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pages/pages.dart';

class Application extends ConsumerStatefulWidget {
  const Application({super.key});

  @override
  ConsumerState<Application> createState() => ApplicationState();
}

class ApplicationState extends ConsumerState<Application>
    with WidgetsBindingObserver {
  Timer? _autoUpdateProfilesTaskTimer;
  bool _preHasVpn = false;
  bool _isPaused = false;
  bool _switchingNode = false;
  bool _scanningQr = false;

  final _pageTransitionsTheme = const PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: commonSharedXPageTransitions,
      TargetPlatform.windows: commonSharedXPageTransitions,
      TargetPlatform.linux: commonSharedXPageTransitions,
      TargetPlatform.macOS: commonSharedXPageTransitions,
    },
  );

  ColorScheme _getAppColorScheme({
    required Brightness brightness,
    int? primaryColor,
  }) {
    return ref.read(genColorSchemeProvider(brightness));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemNavigator.setFrameworkHandlesBack(true);
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
      if (globalState.navigatorKey.currentContext != null) {
        await globalState.attach();
      } else {
        exit(0);
      }
      _autoUpdateProfilesTask();
      _initLink();
      await _initShortcuts();
    });
  }

  Future<void> _initShortcuts() async {
    final plugin = app;
    if (plugin == null) {
      return;
    }
    plugin.onShortcut = _handleShortcut;
    try {
      await plugin.initShortcuts();
    } catch (error) {
      commonPrint.log(
        'initShortcuts error: $error',
        logLevel: LogLevel.warning,
      );
    }
    try {
      final pending = await plugin.consumePendingShortcut();
      if (pending != null && pending.isNotEmpty) {
        await _handleShortcut(pending);
      }
    } catch (error) {
      commonPrint.log(
        'consumePendingShortcut error: $error',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<void> _handleShortcut(String shortcut) async {
    switch (shortcut) {
      case AppShortcut.switchNode:
        await _switchNode();
      case AppShortcut.scanQr:
        await _scanQr();
      default:
        break;
    }
  }

  Future<void> _switchNode() async {
    if (_switchingNode) {
      return;
    }
    _switchingNode = true;
    try {
      final groups = ref.read(groupsProvider);
      final selectedMap = ref.read(selectedMapProvider);
      final mode = ref.read(patchClashConfigProvider).mode;
      final plan = computeSwitchProxyPlan(
        groups: groups,
        selectedMap: selectedMap,
        mode: mode,
      );
      if (plan == null || plan.steps.isEmpty) {
        globalState.showNotifier('没有可切换的节点');
        return;
      }
      final profilesAction = ref.read(profilesActionProvider.notifier);
      final proxiesAction = ref.read(proxiesActionProvider.notifier);
      for (final step in plan.steps) {
        profilesAction.updateCurrentSelectedMap(step.groupName, step.proxyName);
        await proxiesAction.changeProxy(
          groupName: step.groupName,
          proxyName: step.proxyName,
        );
      }
      proxiesAction.updateGroupsDebounce();
      globalState.showNotifier('已切换到 ${plan.proxyName}');
    } catch (error) {
      commonPrint.log(
        'switchNode error: $error',
        logLevel: LogLevel.warning,
      );
      globalState.showNotifier('切换节点失败');
    } finally {
      _switchingNode = false;
    }
  }

  Future<void> _scanQr() async {
    if (_scanningQr) {
      return;
    }
    if (system.isDesktop) {
      globalState.showNotifier('请前往“配置 - 添加节点 - 扫码导入”识别二维码');
      return;
    }
    _scanningQr = true;
    try {
      final context = globalState.navigatorKey.currentContext;
      if (context == null) {
        return;
      }
      final content = await BaseNavigator.push<String>(
        context,
        const NodeScanPage(),
      );
      if (content == null || content.trim().isEmpty) {
        return;
      }
      await addNodesFromText(content);
    } catch (error) {
      commonPrint.log(
        'scanQr error: $error',
        logLevel: LogLevel.warning,
      );
      globalState.showNotifier('扫描二维码失败');
    } finally {
      _scanningQr = false;
    }
  }

  void _initLink() {
    linkManager.initAppLinksListen((url) async {
      final res = await globalState.showMessage(
        title: currentAppLocalizations.addProfile,
        message: TextSpan(
          children: [
            TextSpan(text: currentAppLocalizations.doYouWantToPass),
            TextSpan(
              text: ' $url ',
              style: TextStyle(
                color: context.colorScheme.primary,
                decoration: TextDecoration.underline,
                decorationColor: context.colorScheme.primary,
              ),
            ),
            TextSpan(text: currentAppLocalizations.createProfile),
          ],
        ),
      );
      if (res != true) return;
      ref.read(profilesActionProvider.notifier).addProfileFormURL(url);
    });
  }

  void _autoUpdateProfilesTask() {
    _autoUpdateProfilesTaskTimer = Timer(const Duration(minutes: 20), () async {
      await ref.read(profilesActionProvider.notifier).autoUpdateProfiles();
      _autoUpdateProfilesTask();
    });
  }

  Widget _buildPlatformState({required Widget child}) {
    if (system.isDesktop) {
      return WindowManager(
        child: TrayManager(
          child: HotKeyManager(child: ProxyManager(child: child)),
        ),
      );
    }
    return AndroidManager(child: TileManager(child: child));
  }

  Widget _buildState({required Widget child}) {
    return AppStateManager(
      child: CoreManager(
        child: ConnectivityManager(
          onConnectivityChanged: (results) async {
            commonPrint.log('connectivityChanged ${results.toString()}');
            ref.read(systemActionProvider.notifier).updateLocalIp();
            final hasVpn = results.contains(ConnectivityResult.vpn);
            if (_preHasVpn == hasVpn) {
              ref.read(checkIpNumProvider.notifier).add();
            }
            _preHasVpn = hasVpn;
          },
          child: child,
        ),
      ),
    );
  }

  Widget _buildPlatformApp({required Widget child}) {
    if (system.isDesktop) {
      return WindowHeaderContainer(child: child);
    }
    return VpnManager(child: child);
  }

  Widget _buildApp({required Widget child}) {
    return StatusManager(child: ThemeManager(child: child));
  }

  @override
  Widget build(context) {
    return Consumer(
      builder: (_, ref, child) {
        final locale = ref.watch(
          appSettingProvider.select((state) => state.locale),
        );
        final themeProps = ref.watch(themeSettingProvider);
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: globalState.navigatorKey,
          onNavigationNotification: (_) => true,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          builder: (_, child) {
            return AppEnvManager(
              child: _buildApp(
                child: _buildPlatformState(
                  child: _buildState(child: _buildPlatformApp(child: child!)),
                ),
              ),
            );
          },
          scrollBehavior: BaseScrollBehavior(),
          title: appName,
          locale: utils.getLocaleForString(locale),
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          themeMode: themeProps.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            pageTransitionsTheme: _pageTransitionsTheme,
            colorScheme: _getAppColorScheme(
              brightness: Brightness.light,
              primaryColor: themeProps.primaryColor,
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            pageTransitionsTheme: _pageTransitionsTheme,
            colorScheme: _getAppColorScheme(
              brightness: Brightness.dark,
              primaryColor: themeProps.primaryColor,
            ).toPureBlack(themeProps.pureBlack),
          ),
          home: child!,
        );
      },
      child: const HomePage(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final setupAction = ref.read(setupActionProvider.notifier);
    switch (state) {
      case AppLifecycleState.paused:
        // 仅暂停订阅自动更新（网络请求省电）。
        // 不再暂停 _runtimeTimer：流量轮询每秒一次的 IPC 开销极小，
        // 但能让后台期间持续监控 core 状态，避免"假死"。
        // 真正的 core 暂停由 SuspendModule.kt 的 Core.suspended()
        // 基于 PowerManager.isInteractive + isDeviceIdleMode 精确控制。
        if (!_isPaused) {
          _isPaused = true;
          _autoUpdateProfilesTaskTimer?.cancel();
          _autoUpdateProfilesTaskTimer = null;
        }
        break;
      case AppLifecycleState.resumed:
        // 回前台：触发连接重建（关闭后台期间失效的 TCP 连接），
        // 让 Mihomo 按需重建，解决"后台唤醒假死"。
        if (_isPaused) {
          _isPaused = false;
          setupAction.resumeRuntime();
          _autoUpdateProfilesTask();
        }
        break;
      case AppLifecycleState.detached:
        // 应用即将销毁：彻底停止 Timer，避免悬空回调。
        if (!_isPaused) {
          _isPaused = true;
          setupAction.pauseRuntime();
          _autoUpdateProfilesTaskTimer?.cancel();
          _autoUpdateProfilesTaskTimer = null;
        }
        break;
      default:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    linkManager.destroy();
    _autoUpdateProfilesTaskTimer?.cancel();
    super.dispose();
  }
}
