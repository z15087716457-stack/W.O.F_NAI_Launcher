import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cache/thumbnail_cache_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../services/image_clipboard_service.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/gallery/local_image_record.dart';
import '../../../data/services/thumbnail_service.dart';
import '../../providers/canvas_settings_provider.dart';
import '../../providers/local_gallery_provider.dart';
import '../common/app_toast.dart';
import 'gallery_nai_versions.dart';
import '../common/studio_icons.dart';

enum _ImageLoadState { idle, loading, loaded, error, failed }

/// 本地画廊图片卡片。
///
/// 平时只显示图片本身；悬停在底部渐变上显示版本、尺寸与收藏/复制/发送，
/// 左上角出现选择圈。查看中的图片有强调色内描边，多选中的图片再加实心勾。
class LocalImageCard extends ConsumerStatefulWidget {
  final LocalImageRecord record;
  final double width;
  final double height;

  /// 图片原始尺寸（来自索引；记录未加载时也能显示）
  final int? imageWidth;
  final int? imageHeight;

  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;
  final void Function(TapDownDetails)? onSecondaryTapDown;

  /// 点击左上角选择圈（进入多选并切换本图）
  final VoidCallback? onSelectionToggle;
  final bool isSelected;
  final bool mixed, stackCover;
  final bool isFocused;

  /// 多选进行中：所有卡片显示选择圈
  final bool selectionMode;
  final void Function(Offset anchor)? onFavoriteToggle;

  /// Open the shared image-use dialog directly from the card arrow.
  final Future<void> Function()? onUseImage;
  final bool isVisible;
  final int priority;

  /// 可选的拖拽包装器，用于将卡片内容包装在 DragItemWidget 中
  final Widget Function(Widget child)? dragWrapper;

  const LocalImageCard({
    super.key,
    required this.record,
    required this.width,
    required this.height,
    this.mixed = false,
    this.stackCover = false,
    this.imageWidth,
    this.imageHeight,
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.onSelectionToggle,
    this.isSelected = false,
    this.isFocused = false,
    this.selectionMode = false,
    this.onFavoriteToggle,
    this.onUseImage,
    this.isVisible = false,
    this.priority = 5,
    this.dragWrapper,
  });

  @override
  ConsumerState<LocalImageCard> createState() => _LocalImageCardState();
}

class _LocalImageCardState extends ConsumerState<LocalImageCard> {
  static const _radius = 6.0;

  bool _isHovered = false;
  String? _displayPath;
  ThumbnailCacheService? _thumbnailService;
  _ImageLoadState _loadState = _ImageLoadState.idle;
  bool _isLoadingThumbnail = false;
  double _devicePixelRatio = 1.0;

  /// 最近一次请求的缩略图档位（用于检测尺寸/质量变化后是否需要换档重载）
  ThumbnailSize? _requestedSize;
  GalleryThumbnailQuality? _requestedQuality;
  bool _didInitialLoad = false;

  /// 锁存解码尺寸：同一张图微小宽/高变动（如行内展开邻图微调）时不改变 cacheWidth/cacheHeight，
  /// 避免 Flutter ImageCache 未命中触发重复解码闪烁。
  String? _latchedDecodePath;
  GalleryThumbnailQuality? _latchedDecodeQuality;
  ThumbnailSize? _latchedDecodeTier;
  ({int? width, int? height})? _latchedDecodeSize;

  /// 尺寸变化换档重载的防抖器：拖动大小滑块期间只记目标档位，
  /// 停止 ~300ms 后才真正换档重载，避免拖动过程反复入队。
  Timer? _reloadDebounceTimer;

  /// 只在失败时等待后台完成，避免缩略图已落盘而卡片仍停留在占位态。
  StreamSubscription<ThumbnailTask>? _thumbnailCompletionSubscription;

  /// 手动双击判定：单击立即生效（查看/选择），第二下在时限内再打开大图，
  /// 不挂 onDoubleTap 识别器——它会让每次单击等满 300ms。
  DateTime? _lastTapAt;
  Offset? _lastTapPosition;

  @override
  void initState() {
    super.initState();
    _thumbnailService = ThumbnailCacheService.instance;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devicePixelRatio = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    if (!_didInitialLoad) {
      _didInitialLoad = true;
      _trySyncCachedThumbnail();
      if (_displayPath == null) {
        unawaited(_initAndLoadThumbnail());
      }
    }
  }

  /// 优先从内存热点缓存同步拿到已核验的缩略图路径，让首帧直接出图、零灰块闪烁。
  void _trySyncCachedThumbnail() {
    final quality = ref.read(localGalleryNotifierProvider).thumbnailQuality;
    final size = _pickSizeForCurrentWidth();
    final cached = _thumbnailService?.peekVerifiedThumbnailPath(
      widget.record.path,
      size: size,
      originalModifiedAt: widget.record.modifiedAt,
      originalSize: widget.record.size > 0 ? widget.record.size : null,
    );
    if (cached != null) {
      _displayPath = cached;
      _requestedSize = size;
      _requestedQuality = quality;
      _loadState = _ImageLoadState.loaded;
    }
  }

  @override
  void didUpdateWidget(LocalImageCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    final pathChanged = oldWidget.record.path != widget.record.path;
    final modifiedChanged =
        oldWidget.record.modifiedAt != widget.record.modifiedAt;
    // 占位记录（size == 0）被 SQLite 真实记录补全时不是磁盘文件改动，不清空当前画面或驱逐缓存。
    final hydratedFromPlaceholder =
        !pathChanged &&
        !modifiedChanged &&
        oldWidget.record.size == 0 &&
        widget.record.size > 0 &&
        _loadState != _ImageLoadState.error &&
        _loadState != _ImageLoadState.failed;
    if (pathChanged ||
        modifiedChanged ||
        (oldWidget.record.size != widget.record.size &&
            !hydratedFromPlaceholder)) {
      final previousPath = _displayPath;
      final previousQuality = _requestedQuality;
      final previousSize = _requestedSize;
      final previousLatched = _latchedDecodeSize;
      _displayPath = null;
      _latchedDecodePath = null;
      _latchedDecodeSize = null;
      _loadState = _ImageLoadState.idle;
      _stopWaitingForThumbnail();
      // 仅在切换到另一张图时尝试同步命中内存缓存；同路径修改时间/大小变化时强制走磁盘复核。
      if (pathChanged) {
        _trySyncCachedThumbnail();
      } else {
        _thumbnailService?.invalidateVerifiedPath(widget.record.path);
      }
      unawaited(() async {
        if (previousPath != null && previousQuality != null) {
          final decode =
              previousLatched ??
              thumbnailCoverCacheDecodeSize(
                cardWidth: oldWidget.width,
                cardHeight: oldWidget.height,
                imageAspect: _imageAspect,
                devicePixelRatio: _devicePixelRatio,
                quality: previousQuality,
                tier: previousSize ?? _pickSizeForCurrentWidth(),
              );
          await ResizeImage.resizeIfNeeded(
            decode.width,
            decode.height,
            FileImage(File(previousPath)),
          ).evict();
        }
        if (mounted && _displayPath == null) await _loadThumbnail();
      }());
      return;
    }

    final widthChanged =
        oldWidget.width != widget.width ||
        oldWidget.height != widget.height ||
        oldWidget.imageWidth != widget.imageWidth ||
        oldWidget.imageHeight != widget.imageHeight ||
        oldWidget.record.metadata?.width != widget.record.metadata?.width ||
        oldWidget.record.metadata?.height != widget.record.metadata?.height;
    final sizeChanged =
        widthChanged &&
        _displayPath != null &&
        _pickSizeForCurrentWidth() != _requestedSize;

    if (oldWidget.priority != widget.priority ||
        (oldWidget.isVisible != widget.isVisible && widget.isVisible)) {
      if (_displayPath == null) unawaited(_loadThumbnail());
    }

    if (sizeChanged || (widthChanged && _displayPath == null)) {
      _scheduleDebouncedReload();
    }
  }

  void _scheduleDebouncedReload() {
    _reloadDebounceTimer?.cancel();
    _reloadDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final quality = ref.read(localGalleryNotifierProvider).thumbnailQuality;
      if (_pickSizeForCurrentWidth() != _requestedSize ||
          quality != _requestedQuality) {
        unawaited(_loadThumbnail());
      }
    });
  }

  double get _imageAspect {
    final w = widget.imageWidth ?? widget.record.metadata?.width ?? 0;
    final h = widget.imageHeight ?? widget.record.metadata?.height ?? 0;
    return w > 0 && h > 0 ? w / h : widget.width / widget.height;
  }

  ThumbnailSize _pickSizeForCurrentWidth() => resolveThumbnailTier(
    widget.width,
    _devicePixelRatio,
    ref.read(localGalleryNotifierProvider).thumbnailQuality,
    cardHeight: widget.height,
    imageAspect: _imageAspect,
  );

  Future<void> _initAndLoadThumbnail() async {
    _thumbnailService = ThumbnailCacheService.instance;
    await _thumbnailService!.init();
    // 滚动会成批卸载卡片：init() 等待期间卡片可能已卸载
    if (!mounted) return;
    await _loadThumbnail();
  }

  Future<void> _loadThumbnail() async {
    if (_isLoadingThumbnail) return;

    _isLoadingThumbnail = true;
    final path = widget.record.path;
    final modifiedAt = widget.record.modifiedAt;
    final fileSize = widget.record.size;
    bool isCurrent() =>
        mounted &&
        widget.record.path == path &&
        widget.record.modifiedAt == modifiedAt &&
        (widget.record.size == fileSize ||
            (fileSize == 0 && widget.record.size > 0));
    final fileName = path.split(Platform.pathSeparator).last;
    final quality = ref.read(localGalleryNotifierProvider).thumbnailQuality;
    final size = _pickSizeForCurrentWidth();
    _requestedSize = size;
    _requestedQuality = quality;

    try {
      if (_displayPath == null && _loadState != _ImageLoadState.loading) {
        setState(() => _loadState = _ImageLoadState.loading);
      }

      // 先查缩略图缓存（内部已校验原图存在与 mtime），命中时省掉一次多余的 File.exists 系统调用。
      final existingPath = await _thumbnailService?.getThumbnailPath(
        path,
        size: size,
      );
      if (existingPath != null) {
        _stopWaitingForThumbnail();
        if (isCurrent() &&
            (_displayPath != existingPath ||
                _loadState != _ImageLoadState.loaded)) {
          setState(() {
            _displayPath = existingPath;
            _loadState = _ImageLoadState.loaded;
          });
        }
        return;
      }

      final originalFile = File(path);
      if (!await originalFile.exists()) {
        AppLogger.e(
          '[CardLoad] Original file NOT FOUND: $path',
          'LocalImageCard',
        );
        if (isCurrent()) setState(() => _loadState = _ImageLoadState.error);
        return;
      }

      final thumbnailService = ThumbnailService.instance;
      await thumbnailService.initialize();
      thumbnailService.updateVisibility(
        path,
        isVisible: widget.isVisible,
        priority: widget.priority,
      );

      final generatedPath = await thumbnailService.getThumbnail(
        path,
        size: size,
        priority: widget.priority,
      );

      if (!isCurrent()) return;

      if (generatedPath != null) {
        _stopWaitingForThumbnail();
        setState(() {
          _displayPath = generatedPath;
          _loadState = _ImageLoadState.loaded;
        });
      } else {
        // 生成失败/超时保持轻量占位，等待后台重试完成，不解码原图。
        _markThumbnailFailed();
      }
    } catch (e, stack) {
      AppLogger.e('[CardLoad] ERROR: $fileName', e, stack, 'LocalImageCard');
      if (isCurrent()) _markThumbnailFailed();
    } finally {
      _isLoadingThumbnail = false;
      if (mounted) {
        final currentQuality = ref
            .read(localGalleryNotifierProvider)
            .thumbnailQuality;
        if (!isCurrent()) {
          unawaited(_loadThumbnail());
        } else if (currentQuality != _requestedQuality ||
            _pickSizeForCurrentWidth() != _requestedSize) {
          _scheduleDebouncedReload();
        }
      }
    }
  }

  /// 服务自行重试；卡片只响应对应路径、档位的成功通知，不另设重试循环。
  void _markThumbnailFailed() {
    if (!mounted) return;
    setState(() => _loadState = _ImageLoadState.failed);
    _thumbnailCompletionSubscription ??= ThumbnailService.instance.taskStream
        .listen((task) {
          if (task.state == ThumbnailTaskState.completed &&
              task.originalPath == widget.record.path &&
              task.size == _requestedSize) {
            unawaited(_loadThumbnail());
          }
        });
  }

  void _stopWaitingForThumbnail() {
    unawaited(_thumbnailCompletionSubscription?.cancel());
    _thumbnailCompletionSubscription = null;
  }

  void _handleTapUp(TapUpDetails details) {
    final now = DateTime.now();
    final last = _lastTapAt;
    final lastPosition = _lastTapPosition;
    final isDouble =
        last != null &&
        lastPosition != null &&
        now.difference(last) <= kDoubleTapTimeout &&
        (details.globalPosition - lastPosition).distance <= kDoubleTapSlop;
    widget.onTap?.call();
    if (isDouble) {
      _lastTapAt = null;
      _lastTapPosition = null;
      widget.onDoubleTap?.call();
    } else {
      _lastTapAt = now;
      _lastTapPosition = details.globalPosition;
    }
  }

  Future<void> _copyImageToClipboard() async {
    try {
      final sourceFile = File(widget.record.path);
      if (!await sourceFile.exists()) {
        if (mounted) AppToast.error(context, context.l10n.gallery_fileMissing);
        return;
      }

      await ref.read(imageClipboardServiceProvider).copyFile(sourceFile.path);

      if (mounted) {
        AppToast.success(context, context.l10n.gallery_copiedToClipboard);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, context.l10n.gallery_copyFailed('$e'));
      }
    }
  }

  /// 以卡片左上角为锚点打开收藏菜单（默认出现在卡片左侧）
  void _openFavoriteMenu() {
    final cardBox = context.findRenderObject() as RenderBox?;
    if (cardBox == null || !cardBox.attached) return;
    widget.onFavoriteToggle?.call(cardBox.localToGlobal(Offset.zero));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<GalleryThumbnailQuality>(
      localGalleryNotifierProvider.select((state) => state.thumbnailQuality),
      (previous, next) {
        if (previous == null || previous == next) return;
        _scheduleDebouncedReload();
      },
    );
    final quality = ref.watch(
      localGalleryNotifierProvider.select((state) => state.thumbnailQuality),
    );
    final reducedMotion =
        ref.watch(canvasReducedMotionNotifierProvider) ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 140);
    final colors = Theme.of(context).colorScheme;
    final highlighted = widget.isSelected || widget.isFocused;
    final showCheck = _isHovered || widget.selectionMode || widget.isSelected;

    // 手势层只包图像；选择圈、收藏/复制/发送按钮是它的兄弟节点，
    // 不在卡片手势子树里，点击立即响应。
    final Widget image = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: _handleTapUp,
      onLongPress: widget.onLongPress,
      onSecondaryTapDown: widget.onSecondaryTapDown,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: colors.surfaceContainerHighest),
          _buildImageLayer(quality),
          if (widget.record.isFavorite && !_isHovered)
            Positioned(
              top: widget.stackCover ? 39 : 8,
              right: 8,
              child: const IgnorePointer(
                child: Icon(
                  StudioIcons.galleryHeartFilled,
                  size: 16,
                  color: Colors.white,
                  shadows: [Shadow(color: Color(0x8C000000), blurRadius: 3)],
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 64,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _isHovered ? 1 : 0,
                duration: duration,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0x9E000000)],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (highlighted)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  key: const Key('gallery-card-highlight'),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(_radius),
                    border: Border.all(color: colors.primary, width: 2),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(_radius - 2),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.85),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    Widget card = ClipRRect(
      borderRadius: BorderRadius.circular(_radius),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            image,
            if (showCheck && widget.onSelectionToggle != null)
              Positioned(
                top: 8,
                left: 8,
                child: _SelectionCircle(
                  mixed: widget.mixed,
                  selected: widget.isSelected,
                  onTap: widget.onSelectionToggle!,
                ),
              ),
            if (_isHovered && widget.width >= 78) _buildHoverBar(context),
          ],
        ),
      ),
    );

    if (widget.dragWrapper != null) {
      card = widget.dragWrapper!(card);
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: card,
    );
  }

  Widget _buildHoverBar(BuildContext context) {
    final l10n = context.l10n;
    final metadata = widget.record.metadata;
    final version = GalleryNaiVersions.labelForModel(metadata?.effectiveModel);
    final width = widget.imageWidth ?? metadata?.width;
    final height = widget.imageHeight ?? metadata?.height;
    final compact = widget.width < 150;
    // 版本和尺寸靠左，按钮贴右下角（原型 .ov：底 8、右 8、左 10）。
    return Positioned(
      left: 10,
      right: 8,
      bottom: 8,
      child: Row(
        children: [
          if (version != null && !compact)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _FrostedChip(
                radius: 4,
                opacity: 0.2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  child: Text(
                    version,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ),
          // 尺寸独占剩余宽度（而不是和 Spacer 平分），按钮因此总在最右。
          Expanded(
            child: width != null && height != null && widget.width >= 190
                ? Text(
                    '$width×$height',
                    key: const Key('gallery-card-dimensions'),
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontSize: 11.5,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (widget.onFavoriteToggle != null)
            _HoverAction(
              icon: widget.record.isFavorite
                  ? StudioIcons.galleryHeartFilled
                  : StudioIcons.galleryHeart,
              tooltip: l10n.common_favorite,
              onTap: (_) => _openFavoriteMenu(),
            ),
          if (!compact)
            _HoverAction(
              icon: StudioIcons.galleryCopy,
              tooltip: l10n.common_copy,
              onTap: (_) => unawaited(_copyImageToClipboard()),
            ),
          if (widget.onUseImage != null)
            _HoverAction(
              icon: StudioIcons.gallerySend,
              tooltip: l10n.imageUse_title,
              onTap: (_) => unawaited(widget.onUseImage!()),
            ),
        ],
      ),
    );
  }

  Widget _buildImageLayer(GalleryThumbnailQuality quality) {
    final path = _displayPath;
    return switch (_loadState) {
      _ImageLoadState.error => _buildPlaceholderIcon(
        Icons.broken_image_outlined,
        onRetry: () => unawaited(_loadThumbnail()),
      ),
      _ImageLoadState.failed => _buildPlaceholderIcon(
        Icons.image_not_supported_outlined,
        onRetry: () => unawaited(_loadThumbnail()),
      ),
      _ when path != null => _buildOptimizedImage(path, quality),
      _ => const SizedBox.shrink(),
    };
  }

  Widget _buildPlaceholderIcon(IconData icon, {VoidCallback? onRetry}) {
    final colors = Theme.of(context).colorScheme;
    final iconWidget = Icon(icon, size: 24, color: colors.onSurfaceVariant);
    return Center(
      child: onRetry == null
          ? iconWidget
          : Tooltip(
              message: context.l10n.common_retry,
              child: IconButton(onPressed: onRetry, icon: iconWidget),
            ),
    );
  }

  Widget _buildOptimizedImage(
    String imagePath,
    GalleryThumbnailQuality quality,
  ) {
    final pixelRatio = MediaQuery.of(context).devicePixelRatio;
    final tier = _requestedSize ?? _pickSizeForCurrentWidth();
    var decode = thumbnailCoverCacheDecodeSize(
      cardWidth: widget.width,
      cardHeight: widget.height,
      imageAspect: _imageAspect,
      devicePixelRatio: pixelRatio,
      quality: quality,
      tier: tier,
    );
    final prev = _latchedDecodeSize;
    if (prev != null &&
        _latchedDecodePath == imagePath &&
        _latchedDecodeQuality == quality &&
        _latchedDecodeTier == tier) {
      final sameAxis =
          (prev.width != null) == (decode.width != null) &&
          (prev.height != null) == (decode.height != null);
      final diff = prev.width != null
          ? (prev.width! - (decode.width ?? 0)).abs()
          : (prev.height != null
                ? (prev.height! - (decode.height ?? 0)).abs()
                : 0);
      if (sameAxis && diff < 28) {
        decode = prev;
      } else {
        _latchedDecodeSize = decode;
      }
    } else {
      _latchedDecodePath = imagePath;
      _latchedDecodeQuality = quality;
      _latchedDecodeTier = tier;
      _latchedDecodeSize = decode;
    }
    return Image.file(
      File(imagePath),
      fit: BoxFit.cover,
      cacheWidth: decode.width,
      cacheHeight: decode.height,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return const SizedBox.shrink();
      },
      errorBuilder: (context, error, stackTrace) {
        AppLogger.w(
          'Image load failed, attempting fallback: $imagePath',
          'LocalImageCard',
        );
        if (imagePath != widget.record.path) {
          _thumbnailService?.invalidateVerifiedPath(
            widget.record.path,
            size: tier,
          );
          return Image.file(
            File(widget.record.path),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) =>
                _buildPlaceholderIcon(Icons.broken_image_outlined),
          );
        }
        return _buildPlaceholderIcon(Icons.broken_image_outlined);
      },
    );
  }

  @override
  void dispose() {
    _reloadDebounceTimer?.cancel();
    _stopWaitingForThumbnail();
    super.dispose();
  }
}

/// 左上角选择圈：未选为白描边半透明圈，选中为实心强调色加白勾。
class _SelectionCircle extends StatelessWidget {
  const _SelectionCircle({
    required this.selected,
    required this.onTap,
    required this.mixed,
  });
  final bool mixed;

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        key: const Key('gallery-card-select'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected
                ? colors.primary
                : Colors.black.withValues(alpha: 0.2),
            border: Border.all(
              color: selected
                  ? colors.primary
                  : Colors.white.withValues(alpha: 0.95),
              width: 1.5,
            ),
          ),
          child: mixed
              ? const Icon(Icons.remove, size: 14, color: Colors.white)
              : selected
              ? Icon(
                  StudioIcons.galleryCheckBold,
                  size: 14,
                  color: colors.onPrimary,
                )
              : null,
        ),
      ),
    );
  }
}

/// 悬停底栏的小方按钮（半透明白底，白色图标）。
class _HoverAction extends StatelessWidget {
  const _HoverAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final ValueChanged<Offset> onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => onTap(details.globalPosition),
          child: _FrostedChip(
            radius: 5,
            opacity: 0.16,
            child: SizedBox(
              width: 26,
              height: 26,
              child: Icon(icon, size: 14, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

/// 悬停底栏的磨砂小块：模糊下方图像后叠半透明白底（原型 blur 6px）。
class _FrostedChip extends StatelessWidget {
  const _FrostedChip({
    required this.radius,
    required this.opacity,
    required this.child,
  });

  final double radius;
  final double opacity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: DecoratedBox(
          key: const Key('gallery-card-frosted'),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: opacity),
            borderRadius: borderRadius,
          ),
          child: child,
        ),
      ),
    );
  }
}
