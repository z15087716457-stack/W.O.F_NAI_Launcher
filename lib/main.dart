import 'package:nai_launcher/core/constants/brand.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';
import 'package:window_manager/window_manager.dart';
import 'package:screen_retriever/screen_retriever.dart';

import 'package:timeago/timeago.dart' as timeago;

import 'core/constants/app_version.dart';
import 'core/utils/studio_asset_licenses.dart';
import 'core/constants/storage_keys.dart';
import 'core/storage/local_storage_service.dart';
import 'l10n/app_localizations.dart';
import 'core/autocomplete/retired_dictionary_cleanup.dart';
import 'core/utils/app_language.dart';
import 'core/utils/initial_app_language.dart';
import 'core/network/proxy_service.dart';
import 'core/network/system_proxy_http_overrides.dart';
import 'core/shortcuts/shortcut_storage.dart';
import 'core/database/database_manager.dart';
import 'core/services/data_migration_service.dart';
import 'core/services/app_data_startup.dart';
import 'core/services/app_visibility.dart';
import 'core/services/desktop_app_shutdown_service.dart';
import 'core/services/windows_start_on_login.dart';
import 'core/services/resource_window_bootstrap.dart';
import 'core/services/resource_window_protocol.dart';
import 'core/services/resource_window_service.dart';
import 'presentation/ui/kit/app_visibility_scope.dart';
import 'presentation/resource_window/resource_window_entry.dart';
import 'core/services/sqflite_bootstrap_service.dart';
import 'core/utils/app_error_reporter.dart';
import 'core/utils/fatal_diagnostics.dart';
import 'core/utils/app_logger.dart';
import 'core/utils/hive_startup_box_opener.dart';
import 'core/utils/hive_storage_helper.dart';
import 'core/utils/image_share_sanitizer.dart';
import 'core/utils/app_support_directory.dart';
import 'core/utils/app_bundle_paths.dart';
import 'core/utils/desktop_platform.dart';
import 'core/utils/file_explorer_utils.dart';
import 'core/utils/gallery_path_utils.dart';
import 'presentation/utils/control_click.dart';
import 'core/utils/studio_sandbox.dart';
import 'core/utils/window_focus_tracker.dart';
import 'core/utils/window_state_coercion.dart';
import 'core/utils/window_state_persistence.dart';
import 'data/datasources/local/nai_tags_data_source.dart';
import 'data/models/gallery/nai_image_metadata.dart';
import 'data/repositories/collection_repository.dart';
import 'data/repositories/gallery_folder_repository.dart';
import 'data/repositories/gallery_category_repository.dart';
import 'core/cache/gallery_cache_manager.dart';

import 'data/services/gallery/gallery_trash_service.dart';
import 'data/services/gallery/index.dart';
import 'data/services/image_metadata_service.dart';
import 'data/services/metadata/isolate_metadata_service.dart';
import 'data/services/temp_image_service.dart';
import 'data/services/thumbnail_service.dart';
import 'presentation/providers/online_gallery_blacklist_provider.dart';
import 'presentation/screens/splash/app_bootstrap.dart';
import 'presentation/providers/warmup_provider.dart';
import 'presentation/wiring/style_lab_wiring.dart' show styleBookStoreProvider;
import 'presentation/screens/splash/startup_data_recovery.dart';

AppLanguage _storedLanguage() => AppLanguage.fromStorage(
  Hive.box(StorageKeys.settingsBox).get(StorageKeys.locale) as String?,
);

/// Get localized strings based on the stored locale setting
/// Used in main() before the app is initialized
AppLocalizations _getLocalizedStrings() =>
    lookupAppLocalizations(_storedLanguage().locale);

Future<void> _openHiveBoxIfNeeded<E>(String name, {String? hivePath}) async {
  if (!Hive.isBoxOpen(name)) {
    await HiveStartupBoxOpener.openBox<E>(name, hivePath: hivePath);
  }
}

Future<void> _runNonFatalStartupStep(
  String name,
  Future<void> Function() action,
) async {
  final stopwatch = Stopwatch()..start();
  try {
    await action();
  } catch (e, stackTrace) {
    AppLogger.e(
      '$name failed after ${stopwatch.elapsedMilliseconds}ms; continuing startup',
      e,
      stackTrace,
      'Main',
    );
    return;
  }

  AppLogger.i(
    '$name completed in ${stopwatch.elapsedMilliseconds}ms',
    'Startup',
  );
}

void _runDeferredStartupStep(
  String name,
  Future<void> servicesReady,
  Future<void> Function() action,
) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(
      _runNonFatalStartupStep(name, () async {
        await servicesReady;
        if (!DesktopAppShutdownService.isShuttingDown) await action();
      }),
    );
  });
}

void scheduleStyleLabStartup(
  ProviderContainer container,
  Future<void> servicesReady,
) {
  // Rotate once for the main launcher, including tray starts. Opening the
  // page early joins this same store operation instead of clearing it twice.
  _runDeferredStartupStep('Style Lab history', servicesReady, () async {
    await DesktopAppShutdownService.runCriticalStartupTask(
      'Style Lab history',
      () async {
        final store = await container.read(styleBookStoreProvider.future);
        await store.beginSession();
      },
    );
  });
}

const _windowControlChannel = MethodChannel('com.nailauncher/window_control');

Future<Rect?> _visibleWindowsBounds() async {
  final bounds = await _windowControlChannel.invokeListMethod<double>(
    'getVisibleBounds',
    windowManager.getDevicePixelRatio(),
  );
  if (bounds == null) return null;
  return Rect.fromLTWH(bounds[0], bounds[1], bounds[2], bounds[3]);
}

Future<WindowStateSnapshot?> _saveCurrentWindowState() async {
  final bounds = Platform.isWindows
      ? await _visibleWindowsBounds()
      : await windowManager.getBounds();
  if (bounds == null) return null;
  final snapshot = WindowStateSnapshot(
    size: bounds.size,
    position: bounds.topLeft,
  );
  final box = Hive.box(StorageKeys.settingsBox);
  await persistWindowStateSnapshot(
    put: (key, value) => box.put(key, value),
    snapshot: snapshot,
  );
  return snapshot;
}

/// 窗口状态观察者，用于保存窗口位置和大小
class WindowStateObserver extends WidgetsBindingObserver {
  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    // 仅桌面端保存窗口状态
    if (!isSupportedDesktop || DesktopAppShutdownService.isShuttingDown) {
      return;
    }

    if (state == AppLifecycleState.detached) {
      await DesktopAppShutdownService.flushEditorState();
    }

    // 应用暂停或即将退出时保存窗口状态
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      try {
        final snapshot = await _saveCurrentWindowState();
        if (snapshot == null) return;

        AppLogger.i(
          'Window state saved: ${snapshot.size.width}x${snapshot.size.height} at (${snapshot.position.dx}, ${snapshot.position.dy})',
          'Main',
        );
        await AppLogger.flush();
      } catch (e) {
        AppLogger.e('Failed to save window state: $e', 'Main');
      }
    }
  }
}

/// 系统托盘监听器，处理托盘图标交互
class AppTrayListener extends TrayListener {
  @override
  Future<void> onTrayIconMouseDown() async {
    if (DesktopAppShutdownService.isShuttingDown) return;
    // 左键点击托盘图标 - 恢复窗口
    try {
      await windowManager.show();
      await windowManager.focus();
      await refreshWindowFrame();
      AppLogger.d('Window restored from tray (left click)', 'TrayListener');
    } catch (e) {
      AppLogger.e('Failed to restore window from tray: $e', 'TrayListener');
    }
  }

  @override
  void onTrayIconRightMouseDown() {
    if (DesktopAppShutdownService.isShuttingDown) return;
    // 右键点击托盘图标 - 显示上下文菜单 (Windows)
    trayManager.popUpContextMenu();
  }

  @override
  Future<void> onTrayMenuItemClick(MenuItem menuItem) async {
    try {
      if (menuItem.key == 'show') {
        if (DesktopAppShutdownService.isShuttingDown) return;
        // 显示窗口
        await windowManager.show();
        await windowManager.focus();
        await refreshWindowFrame();
        AppLogger.d('Window shown via tray menu', 'TrayListener');
      } else if (menuItem.key == 'exit') {
        await DesktopAppShutdownService.shutdownAndExit(0);
      }
    } catch (e) {
      AppLogger.e('Failed to handle tray menu click: $e', 'TrayListener');
    }
  }
}

/// 窗口监听器，处理窗口关闭、大小变化和显示事件
class AppWindowListener extends WindowListener {
  DateTime? _lastResizeSave;

  @override
  Future<void> onWindowClose() async {
    if (DesktopAppShutdownService.isShuttingDown) return;
    // 阻止默认关闭行为，改为隐藏到托盘
    try {
      // 阻止窗口关闭
      await windowManager.setPreventClose(true);
      await windowManager.hide();
      if (Platform.isWindows) await ResourceWindowService.instance.closeAll();
      AppLogger.d('Window hidden to tray', 'WindowListener');
    } catch (e) {
      AppLogger.e('Failed to hide window to tray: $e', 'WindowListener');
    }
  }

  @override
  Future<void> onWindowFocus() async {
    // 窗口获得焦点时的处理
    WindowFocusTracker.markFocused();
    AppLogger.d('Window focused', 'WindowListener');
  }

  @override
  Future<void> onWindowBlur() async {
    // 窗口失焦时记录时间，用于规避外部截图工具引发的焦点抖动
    WindowFocusTracker.markBlurred();
    AppLogger.d('Window blurred', 'WindowListener');
  }

  @override
  Future<void> onWindowResize() async {
    if (DesktopAppShutdownService.isShuttingDown) return;
    // 窗口大小变化时实时保存（带防抖）
    final now = DateTime.now();
    if (_lastResizeSave != null &&
        now.difference(_lastResizeSave!) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastResizeSave = now;

    try {
      final snapshot = await _saveCurrentWindowState();
      if (snapshot == null) return;

      AppLogger.d(
        'Window size/position saved: ${snapshot.size.width}x${snapshot.size.height} at (${snapshot.position.dx}, ${snapshot.position.dy})',
        'WindowListener',
      );
    } catch (e) {
      AppLogger.w(
        'Failed to save window state on resize: $e',
        'WindowListener',
      );
    }
  }

  @override
  Future<void> onWindowMove() async {
    if (DesktopAppShutdownService.isShuttingDown) return;
    // 窗口移动时也保存位置
    final now = DateTime.now();
    if (_lastResizeSave != null &&
        now.difference(_lastResizeSave!) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastResizeSave = now;

    try {
      final snapshot = await _saveCurrentWindowState();
      if (snapshot == null) return;

      AppLogger.d(
        'Window position saved: (${snapshot.position.dx}, ${snapshot.position.dy})',
        'WindowListener',
      );
    } catch (e) {
      AppLogger.w(
        'Failed to save window position on move: $e',
        'WindowListener',
      );
    }
  }
}

/// 处理来自 Windows 原生层的唤醒消息
/// 当新实例启动时，已存在的实例会收到此消息
void setupWindowsWakeUpChannel() {
  if (!Platform.isWindows) return;

  _windowControlChannel.setMethodCallHandler((call) async {
    if (call.method == 'wakeUp') {
      if (DesktopAppShutdownService.isShuttingDown) return;
      try {
        // 确保窗口显示并置于前台
        await windowManager.show();
        await windowManager.focus();
        await windowManager.restore();
        await refreshWindowFrame();
        AppLogger.i('Window woken up by new instance', 'Main');
      } catch (e) {
        AppLogger.e('Failed to wake up window: $e', 'Main');
      }
    }
  });
}

/// 请求原生层强制重绘窗口非客户区（SWP_FRAMECHANGED）。
/// Windows 11 的 DWM 在托盘隐藏→显示后偶尔不重绘 caption 按钮
/// （最小化/最大化按钮不可见，但命中测试仍生效），需在每次恢复显示后调用。
Future<void> refreshWindowFrame() async {
  if (!Platform.isWindows) return;
  try {
    await _windowControlChannel.invokeMethod('refreshFrame');
  } catch (e) {
    AppLogger.w('refreshWindowFrame failed: $e', 'Main');
  }
}

void main(List<String> arguments) {
  final startInTray =
      Platform.isWindows && arguments.contains(WindowsStartOnLogin.argument);
  final bootstrap = runZonedGuarded<Future<void>>(
    () => _bootstrapApplication(startInTray),
    (error, stackTrace) {
      AppErrorReporter.reportError(
        error,
        stackTrace,
        source: 'runZonedGuarded',
        fatal: true,
      );
    },
  );
  if (bootstrap != null) {
    unawaited(bootstrap);
  }
}

Future<void> _bootstrapApplication(bool startInTray) async {
  if (Platform.isMacOS) {
    AppWidgetsBinding.ensureInitialized();
    AppLifecycleListener(
      onExitRequested: () async {
        await DesktopAppShutdownService.prepareForExit();
        return AppExitResponse.exit;
      },
    );
  } else {
    WidgetsFlutterBinding.ensureInitialized();
  }
  if (Platform.isWindows) {
    final controller = await waitForResourceWindowPlugins();
    await dispatchResourceWindow(
      arguments: controller.arguments,
      startMain: () => _bootstrapMainWindow(startInTray),
      startResource: (arguments) => runResourceWindow(controller, arguments),
    );
    return;
  }
  await _bootstrapMainWindow(startInTray);
}

Future<void> _bootstrapMainWindow(bool startInTray) async {
  AppVisibility.instance.attach(initiallyHidden: startInTray);
  if (Platform.isWindows) {
    final resources = ResourceWindowService.instance;
    await resources.initialize();
    DesktopAppShutdownService.registerCleanup(
      resources.closeAll,
      name: 'Resource windows',
    );
  }
  registerStudioAssetLicenses();
  AppErrorReporter.installGlobalHandlers();

  initializeSandboxStorage();

  // 先初始化控制台日志；文件日志稍后读取设置后按需开启，默认关闭。
  await AppLogger.initialize(
    isTestEnvironment: false,
    enableFileLogging: false,
  );
  AppLogger.i('Application starting', 'Main');

  await _prepareDataAndStart(startInTray);
}

void _runMainApp(Widget child) => runApp(
  AppVisibilityScope(visibility: AppVisibility.instance, child: child),
);

Future<void> _prepareDataAndStart(bool startInTray) => startWithPreparedAppData(
  prepare: prepareApplicationSupportForStartup,
  start: () => _bootstrapPreparedApplication(startInTray),
  onFailure: (error, stackTrace) async {
    AppErrorReporter.reportError(
      error,
      stackTrace,
      source: 'Application data preparation',
      fatal: true,
    );
    _runMainApp(
      StartupDataRecoveryApp(
        error: error,
        onRetry: () async {
          await prepareApplicationSupportForStartup();
          _runMainApp(const StartupDataLoadingApp());
          unawaited(_bootstrapPreparedApplication(false));
        },
        onCopy: (text) => Clipboard.setData(ClipboardData(text: text)),
        onOpenDirectory: (path) async {
          final directory = Directory(path);
          await FileExplorerUtils.openDirectory(
            await directory.exists() ? directory.path : directory.parent.path,
          );
        },
        onClose: () => Platform.isMacOS
            ? DesktopAppShutdownService.shutdownAndExit(0)
            : windowManager.close(),
      ),
    );
    if (isSupportedDesktop) {
      await windowManager.ensureInitialized();
      await windowManager.waitUntilReadyToShow(
        WindowOptions(
          size: const Size(900, 700),
          minimumSize: const Size(480, 360),
          center: true,
          title: studioWindowTitle(Brand.name),
          titleBarStyle: TitleBarStyle.normal,
        ),
        () async {
          await windowManager.show();
          await windowManager.focus();
        },
      );
    }
  },
);

Future<void> _initializeMainServices() async {
  try {
    final manager = await DatabaseManager.initialize();
    await manager.initialized;
    AppLogger.i('数据库初始化完成', 'Main');
  } catch (e, stack) {
    AppLogger.e('数据库初始化失败', e, stack, 'Main');
  }
  await _runNonFatalStartupStep('Gallery archive relocation', () async {
    await GalleryCategoryRepository.instance.recognizeMovedArchive();
  });
  // 启动清理删除池：仅清理当前活跃图库来源内、未变动且符合图库原图规则的待删文件。
  // Recognize files moved to a new archive before draining pending deletes.
  final deletePoolCleanup = _runNonFatalStartupStep(
    'Delete pool cleanup',
    () async {
      if (!Hive.isBoxOpen(StorageKeys.settingsBox)) {
        AppLogger.w('跳过删除池启动清理：设置库尚未打开，无法核对活跃图库来源', 'Main');
        return;
      }
      final deletedCount =
          await GalleryTrashService.cleanupPendingFilesForActiveSources();
      if (deletedCount > 0) {
        AppLogger.i('删除池清理完成: 删除了 $deletedCount 个文件', 'Main');
      }
    },
  );

  // 初始化图像元数据服务（包含持久化缓存，用于详情页快速加载）
  await _runNonFatalStartupStep(
    'Image metadata service initialization',
    () async {
      await ImageMetadataService().initialize();
      AppLogger.i('图像元数据服务初始化完成', 'Main');
    },
  );

  // 初始化统一缩略图服务
  final thumbnailService = ThumbnailService.instance;
  await _runNonFatalStartupStep('Thumbnail service initialization', () async {
    await thumbnailService.initialize();
    AppLogger.i('缩略图服务初始化完成', 'Main');
  });

  // 【修复】初始化收藏集合仓库
  await _runNonFatalStartupStep(
    'Collection repository initialization',
    () async {
      await CollectionRepository.instance.initialize();
      AppLogger.i('收藏集合仓库初始化完成', 'Main');
    },
  );

  // 【修复】初始化扫描状态管理器（确保检查点功能正常工作）
  await _runNonFatalStartupStep('Scan state manager initialization', () async {
    await ScanStateManager.instance.initialize();
    AppLogger.i('扫描状态管理器初始化完成', 'Main');
  });

  // 【修复】初始化 Isolate 元数据服务（详情页快速解析）
  await _runNonFatalStartupStep(
    'Isolate metadata service initialization',
    () async {
      await IsolateMetadataService.instance.initialize();
      AppLogger.i('Isolate 元数据服务初始化完成', 'Main');
    },
  );

  await deletePoolCleanup;
}

Future<void> _bootstrapPreparedApplication(bool startInTray) async {
  await AppBundlePaths.prepare();
  // Finish storage migration before Hive, SQLite or background services open.
  // _prepareDataAndStart has completed it; retry never repeats opened services.

  await _runNonFatalStartupStep('Fatal diagnostics initialization', () async {
    await FatalDiagnostics.initialize();
  });

  // 初始化版本信息（从 pubspec.yaml 读取）
  await _runNonFatalStartupStep('App version initialization', () async {
    await AppVersion.initialize();
    AppLogger.i('App version: ${AppVersion.fullVersion}', 'Main');
  });

  // 增加图片缓存限制，防止本地画廊滚动时图片被回收变白
  PaintingBinding.instance.imageCache.maximumSize = 500; // 最大缓存 500 张图片
  PaintingBinding.instance.imageCache.maximumSizeBytes = 200 << 20; // 200MB

  try {
    // 初始化桌面端视频播放支持 (media_kit)
    VideoPlayerMediaKit.ensureInitialized(
      windows: Platform.isWindows,
      macOS: Platform.isMacOS,
    );
  } catch (e, stackTrace) {
    AppLogger.e(
      'Video player initialization failed; continuing startup',
      e,
      stackTrace,
      'Main',
    );
  }

  // 日志系统已自动初始化，无需显式调用

  // 初始化 SQLite FFI
  await SqfliteBootstrapService.instance.ensureInitialized();

  // 初始化 Hive（使用子目录存储，支持迁移旧数据）
  await HiveStorageHelper.instance.init();
  final hivePath = await HiveStorageHelper.instance.getPath();

  // 注册 Hive adapters（用于元数据存储）
  if (!Hive.isAdapterRegistered(24)) {
    Hive.registerAdapter(NaiImageMetadataAdapter());
  }
  if (!Hive.isAdapterRegistered(25)) {
    Hive.registerAdapter(CharacterPromptInfoAdapter());
  }

  // 先迁移 Hive 文件，再打开 box，避免 Windows 文件锁阻止旧数据覆盖占位文件。
  await HiveStorageHelper.instance.migrateFromOldLocation(hivePath);

  await _openHiveBoxIfNeeded(StorageKeys.settingsBox, hivePath: hivePath);
  final settingsBox = Hive.box(StorageKeys.settingsBox);
  final fileLoggingEnabled =
      settingsBox.get(StorageKeys.fileLoggingEnabled, defaultValue: false) ==
      true;
  await AppLogger.setFileLoggingEnabled(fileLoggingEnabled);

  // 在 Hive 初始化之后执行文件迁移
  try {
    final migrationResult = await DataMigrationService.instance.migrateAll();
    AppLogger.i('Startup migration result: $migrationResult', 'Main');
  } catch (e) {
    AppLogger.w('Startup migration failed (will continue): $e', 'Main');
  }

  await initializeAppLanguage(
    storage: LocalStorageService(),
    systemLocales: WidgetsBinding.instance.platformDispatcher.locales,
  );

  // Migration is complete; independent boxes can open together.
  await Future.wait([
    _openHiveBoxIfNeeded(StorageKeys.settingsBox, hivePath: hivePath),
    _openHiveBoxIfNeeded(StorageKeys.historyBox, hivePath: hivePath),
    _openHiveBoxIfNeeded(StorageKeys.tagCacheBox, hivePath: hivePath),
    _openHiveBoxIfNeeded(StorageKeys.galleryBox, hivePath: hivePath),
    _openHiveBoxIfNeeded(StorageKeys.localFavoritesBox, hivePath: hivePath),
    _openHiveBoxIfNeeded(StorageKeys.tagsBox, hivePath: hivePath),
    _openHiveBoxIfNeeded(StorageKeys.searchIndexBox, hivePath: hivePath),
    _openHiveBoxIfNeeded(StorageKeys.statisticsCacheBox, hivePath: hivePath),
    _openHiveBoxIfNeeded(StorageKeys.collectionsBox, hivePath: hivePath),
    _openHiveBoxIfNeeded<String>(
      StorageKeys.promptBlockLibraryBox,
      hivePath: hivePath,
    ),
    _openHiveBoxIfNeeded<String>(
      StorageKeys.promptWorkspaceStateBox,
      hivePath: hivePath,
    ),
  ]);
  // 扫描已由 UnifiedGalleryService 处理，在打开本地画廊时自动执行

  // 初始化快捷键存储
  final shortcutStorage = ShortcutStorage();
  await _runNonFatalStartupStep('Shortcut storage initialization', () async {
    await shortcutStorage.init();
    AppLogger.d('Shortcut storage initialized', 'Main');
  });

  // Timeago 本地化配置
  timeago.setLocaleMessages('zh', timeago.ZhCnMessages());
  timeago.setLocaleMessages('zh_CN', timeago.ZhCnMessages());
  timeago.setLocaleMessages('zh_TW', timeago.ZhMessages());
  timeago.setLocaleMessages('ja', timeago.JaMessages());
  timeago.setLocaleMessages('ko', timeago.KoMessages());

  // 桌面端窗口配置
  if (isSupportedDesktop) {
    try {
      await windowManager.ensureInitialized();

      // 设置 Windows 唤醒消息处理（单实例唤醒）
      setupWindowsWakeUpChannel();

      // 从 Hive 读取保存的窗口状态
      final box = Hive.box(StorageKeys.settingsBox);
      final savedWidth = coerceWindowDimension(
        box.get(StorageKeys.windowWidth, defaultValue: 1600.0),
        fallback: 1600.0,
      );
      final savedHeight = coerceWindowDimension(
        box.get(StorageKeys.windowHeight, defaultValue: 900.0),
        fallback: 900.0,
      );
      final savedX = coerceWindowPosition(box.get(StorageKeys.windowX));
      final savedY = coerceWindowPosition(box.get(StorageKeys.windowY));

      // 读取屏幕可用工作区
      double effWidth = savedWidth;
      double effHeight = savedHeight;
      try {
        final display = await screenRetriever.getPrimaryDisplay();
        final work = display.visibleSize ?? display.size;

        // clamp 到工作区，避免窗口超出屏幕
        final maxW = (work.width - 40).clamp(800.0, double.infinity).toDouble();
        final maxH = (work.height - 40)
            .clamp(600.0, double.infinity)
            .toDouble();
        effWidth = savedWidth.clamp(800.0, maxW).toDouble();
        effHeight = savedHeight.clamp(600.0, maxH).toDouble();
      } catch (e) {
        AppLogger.w('获取屏幕工作区失败，使用默认窗口尺寸: $e', 'Main');
      }

      final windowOptions = WindowOptions(
        size: Size(effWidth, effHeight),
        minimumSize: const Size(800, 600),
        center: savedX == null || savedY == null,
        // Windows DWM owns the title-bar backdrop. Flutter pages stay opaque;
        // a solid native accent here would cover the system acrylic material.
        backgroundColor: null,
        skipTaskbar: false,
        // FEAT-23 内置一体标题栏：隐藏原生栏，由 Flutter 自绘
        // （拖拽/双击/Aero Snap 经 runner WM_NCHITTEST 返回 HTCAPTION）。
        titleBarStyle: Platform.isMacOS
            ? TitleBarStyle.normal
            : TitleBarStyle.hidden,
        title: studioWindowTitle(Brand.name),
      );

      await windowManager.waitUntilReadyToShow(windowOptions, () async {
        if (savedX != null && savedY != null) {
          await windowManager.setPosition(Offset(savedX, savedY));
          if (Platform.isWindows && await _visibleWindowsBounds() == null) {
            await windowManager.center();
            AppLogger.i(
              'Saved window was outside the displays; centered',
              'Main',
            );
          } else {
            AppLogger.d(
              'Window state restored: ${effWidth}x$effHeight at ($savedX, $savedY)',
              'Main',
            );
          }
        } else {
          AppLogger.d(
            'Window initialized with default state: ${effWidth}x$effHeight (centered)',
            'Main',
          );
        }

        if (!startInTray) {
          await windowManager.show();
          await windowManager.focus();
          await refreshWindowFrame();
        }
      });

      // 初始化系统托盘
      try {
        // 设置托盘图标和提示
        // tray_manager 使用 Flutter 资源路径格式（相对于 data/flutter_assets/）
        await trayManager.setIcon(
          Platform.isMacOS
              ? 'assets/icons/tray_icon_macos.png'
              : 'assets/icons/window_icon.ico',
          isTemplate: Platform.isMacOS,
        );
        await trayManager.setToolTip(Brand.name);

        // 获取本地化字符串
        final l10n = _getLocalizedStrings();

        final menu = Menu(
          items: [
            MenuItem(key: 'show', label: l10n.tray_show),
            MenuItem.separator(),
            MenuItem(key: 'exit', label: l10n.tray_exit),
          ],
        );
        await trayManager.setContextMenu(menu);

        // 设置阻止关闭（关闭时隐藏到托盘）
        await windowManager.setPreventClose(true);

        trayManager.addListener(AppTrayListener());
        windowManager.addListener(AppWindowListener());
        DesktopAppShutdownService.registerCleanup(() async {
          await _saveCurrentWindowState();
        }, name: 'Window state');

        AppLogger.d('System tray initialized', 'Main');
      } catch (e) {
        AppLogger.e('Failed to initialize system tray: $e', 'Main');
        if (startInTray) await windowManager.show();
      }
    } catch (e, stackTrace) {
      AppLogger.e(
        'Desktop window initialization failed; continuing startup',
        e,
        stackTrace,
        'Main',
      );
    }
  }

  // 系统代理配置（根据用户设置）
  if (isSupportedDesktop) {
    final settingsBox = Hive.box(StorageKeys.settingsBox);
    final proxyEnabled =
        settingsBox.get(StorageKeys.proxyEnabled, defaultValue: true) as bool;

    if (proxyEnabled) {
      final proxyMode =
          settingsBox.get(StorageKeys.proxyMode, defaultValue: 'auto')
              as String;

      String? proxyAddress;

      if (proxyMode == 'manual') {
        // 手动模式：从设置读取
        final host = settingsBox.get(StorageKeys.proxyManualHost) as String?;
        final port = settingsBox.get(StorageKeys.proxyManualPort) as int?;
        if (host != null && host.isNotEmpty && port != null && port > 0) {
          proxyAddress = '$host:$port';
        }
      } else {
        // 自动模式：从系统获取
        proxyAddress = ProxyService.getSystemProxyAddress();
      }

      if (proxyAddress != null && proxyAddress.isNotEmpty) {
        HttpOverrides.global = SystemProxyHttpOverrides('PROXY $proxyAddress');
        AppLogger.i(
          'Applied proxy: $proxyAddress (mode: $proxyMode)',
          'NETWORK',
        );
      } else {
        AppLogger.w(
          'Proxy enabled but no proxy address available (mode: $proxyMode)',
          'NETWORK',
        );
      }
    } else {
      AppLogger.d('Proxy disabled by user settings', 'NETWORK');
    }
  }

  // 注册窗口状态观察者
  if (isSupportedDesktop) {
    WidgetsBinding.instance.addObserver(WindowStateObserver());
    AppLogger.d('Window state observer registered', 'Main');
  }

  final servicesReady = WidgetsBinding.instance.endOfFrame.then(
    (_) => DesktopAppShutdownService.runCriticalStartupTask(
      'Startup services',
      _initializeMainServices,
    ),
  );
  final container = ProviderContainer(
    overrides: [appStartupReadyProvider.overrideWithValue(servicesReady)],
  );

  scheduleStyleLabStartup(container, servicesReady);

  // 后台执行 L2 Hive 缓存清理（不阻塞启动）
  _runDeferredStartupStep('Metadata cache cleanup', servicesReady, () async {
    try {
      await L2CacheCleaner().checkAndClean();
    } catch (e) {
      AppLogger.w('L2 cache cleanup failed: $e', 'Main');
    }
  });

  // 【修复】启动时清理嵌套缩略图（修复递归生成bug遗留问题；按根目录只执行一次）
  _runDeferredStartupStep('Nested thumbnail cleanup', servicesReady, () async {
    try {
      final rootPath = await GalleryFolderRepository.instance.getRootPath();
      if (rootPath == null) return;
      final rootKey = galleryFilePathKey(rootPath);
      final box = Hive.box(StorageKeys.settingsBox);
      if (box.get(StorageKeys.nestedThumbsCleanedRoot) == rootKey) {
        return;
      }
      final cleanedCount = await ThumbnailService.instance.cleanupNestedThumbs(
        rootPath,
      );
      if (cleanedCount > 0) {
        AppLogger.i('启动清理完成: 删除了 $cleanedCount 个嵌套缩略图目录', 'Main');
      }
      await box.put(StorageKeys.nestedThumbsCleanedRoot, rootKey);
    } catch (e) {
      AppLogger.w('清理嵌套缩略图失败: $e', 'Main');
    }
  });

  // 清理过期临时文件（不阻塞启动）
  _runDeferredStartupStep('Stale drag copies', servicesReady, () async {
    // Give active drop targets and other windows time to read recent files.
    await ImageShareSanitizer.cleanupStaleShareTempFiles(
      olderThan: const Duration(days: 1),
    );
  });
  _runDeferredStartupStep('Temporary image cleanup', servicesReady, () async {
    try {
      await TempImageService().cleanupOldTempFiles();
    } catch (e) {
      AppLogger.w('Temp files cleanup failed: $e', 'Main');
    }
  });

  // 后台预加载 NAI 标签数据（不阻塞启动）
  // 使用已创建的 container
  _runDeferredStartupStep('NAI tag preload', servicesReady, () async {
    try {
      await container.read(naiTagsDataSourceProvider).loadData();
      AppLogger.d('NAI tags preloaded successfully', 'Main');
    } catch (e) {
      AppLogger.w('NAI tags preload failed: $e', 'Main');
      // 预加载失败不影响应用启动
    }
  });

  // 启动时自动同步在线画廊黑名单（不阻塞启动）
  Future.delayed(const Duration(seconds: 8), () async {
    await servicesReady;
    if (DesktopAppShutdownService.isShuttingDown) return;
    try {
      await container
          .read(onlineGalleryBlacklistNotifierProvider.notifier)
          .syncOnStartup();
    } catch (e) {
      AppLogger.w('Online gallery blacklist auto-sync failed: $e', 'Main');
    }
  });

  _runDeferredStartupStep(
    'Retired ffdkj dictionary cleanup',
    servicesReady,
    () async {
      if (await removeRetiredZhDictionary()) {
        AppLogger.i('Removed the retired ffdkj dictionary folder', 'Main');
      }
    },
  );

  _runMainApp(
    UncontrolledProviderScope(
      container: container,
      child: const AppBootstrap(),
    ),
  );
}
