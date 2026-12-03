import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

import '../../../data/models/auth/saved_account.dart';

/// 账户头像统一品牌底（FEAT-30）：W.O.F logo 主蓝 #0160FB。
/// 静拍板「深蓝色内部字体为白色」——所有账号同底色、按首字区分。
const Color kAvatarBackground = Color(0xFF0160FB);

/// 头像字色：深蓝底恒白
const Color kAvatarForeground = Colors.white;

/// 微圆角方形：非锐利直角，半径 = 边长 × 0.2（40px→8、32px→6.4、100px→20）
BorderRadius avatarBorderRadius(double size) =>
    BorderRadius.circular(size * 0.2);

/// 异步读取并缓存本地头像字节，避免 build 内同步 `existsSync()` 和每次重建重复读盘闪烁。
class _AsyncAvatarFileImage extends StatefulWidget {
  const _AsyncAvatarFileImage({
    required this.path,
    required this.size,
    required this.fallback,
    this.isSelected = false,
  });

  final String path;
  final double size;
  final Widget fallback;
  final bool isSelected;

  @override
  State<_AsyncAvatarFileImage> createState() => _AsyncAvatarFileImageState();
}

class _AsyncAvatarFileImageState extends State<_AsyncAvatarFileImage> {
  static final Map<String, ({int mtimeUs, int size, Uint8List bytes})> _cache =
      {};
  static const int _maxCacheEntries = 32;

  Uint8List? _bytes;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _bytes = _cache[widget.path]?.bytes;
    _refresh();
  }

  @override
  void didUpdateWidget(covariant _AsyncAvatarFileImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _bytes = _cache[widget.path]?.bytes;
      _refresh();
    }
  }

  void _refresh() {
    final path = widget.path;
    final token = ++_generation;
    unawaited(_load(path, token));
  }

  Future<void> _load(String path, int token) async {
    try {
      final file = File(path);
      final stat = await file.stat();
      if (!mounted || token != _generation) return;
      if (stat.type == FileSystemEntityType.notFound) {
        _cache.remove(path);
        if (_bytes != null) setState(() => _bytes = null);
        return;
      }
      final mtimeUs = stat.modified.microsecondsSinceEpoch;
      final cached = _cache[path];
      if (cached != null &&
          cached.mtimeUs == mtimeUs &&
          cached.size == stat.size) {
        if (!identical(_bytes, cached.bytes)) {
          setState(() => _bytes = cached.bytes);
        }
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted || token != _generation) return;
      if (_cache.length >= _maxCacheEntries) {
        _cache.remove(_cache.keys.first);
      }
      _cache[path] = (mtimeUs: mtimeUs, size: stat.size, bytes: bytes);
      setState(() => _bytes = bytes);
    } catch (_) {
      if (!mounted || token != _generation) return;
      if (_bytes != null) setState(() => _bytes = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null || bytes.isEmpty) return widget.fallback;
    final image = ClipRRect(
      borderRadius: avatarBorderRadius(widget.size),
      child: Image.memory(
        bytes,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      ),
    );
    if (!widget.isSelected) return image;
    return Container(
      decoration: BoxDecoration(
        borderRadius: avatarBorderRadius(widget.size),
        border: Border.all(
          color: Theme.of(context).colorScheme.primary,
          width: 2,
        ),
      ),
      child: image,
    );
  }
}

/// 账号头像组件
/// 支持显示自定义头像或昵称首字
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({
    super.key,
    required this.account,
    this.size = 48,
    this.onTap,
    this.showEditBadge = true,
    this.muted = false,
    this.neutral = false,
  });

  final SavedAccount account;
  final double size;
  final VoidCallback? onTap;
  final bool showEditBadge;
  final bool muted;

  /// Settings can use a neutral fallback while preserving custom avatars.
  final bool neutral;

  @override
  Widget build(BuildContext context) {
    final radius = avatarBorderRadius(size);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        splashColor: Theme.of(
          context,
        ).colorScheme.primary.withValues(alpha: 0.2),
        customBorder: RoundedRectangleBorder(borderRadius: radius),
        child: Padding(
          padding: EdgeInsets.all(showEditBadge ? size * 0.15 : 0),
          child: Stack(
            children: [
              _buildAvatar(context),
              if (showEditBadge) _buildEditBadge(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAvatar(BuildContext context) {
    final theme = Theme.of(context);
    final avatarPath = account.avatarPath;
    final fallback = _buildDefaultAvatar(theme);

    if (avatarPath != null && avatarPath.isNotEmpty) {
      return _AsyncAvatarFileImage(
        path: avatarPath,
        size: size,
        fallback: fallback,
      );
    }

    // 默认头像：显示昵称首字
    return fallback;
  }

  Widget _buildDefaultAvatar(ThemeData theme) {
    final firstChar = account.displayName.isNotEmpty
        ? account.displayName.characters.first.toUpperCase()
        : '?';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: neutral
            ? theme.colorScheme.onSurface.withValues(alpha: .07)
            : muted
            ? theme.colorScheme.primary.withValues(alpha: .12)
            : kAvatarBackground,
        borderRadius: avatarBorderRadius(size),
      ),
      child: Center(
        child: Text(
          firstChar,
          style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.bold,
            color: neutral
                ? theme.colorScheme.onSurfaceVariant
                : muted
                ? theme.colorScheme.primary
                : kAvatarForeground,
          ),
        ),
      ),
    );
  }

  Widget _buildEditBadge(BuildContext context) {
    final theme = Theme.of(context);
    final badgeSize = size * 0.3;

    return Positioned(
      right: 0,
      bottom: 0,
      child: Container(
        width: badgeSize,
        height: badgeSize,
        decoration: BoxDecoration(
          color: theme.colorScheme.primary,
          shape: BoxShape.circle,
          border: Border.all(color: theme.colorScheme.surface, width: 2),
        ),
        child: Icon(
          Icons.camera_alt,
          size: badgeSize * 0.6,
          color: theme.colorScheme.onPrimary,
        ),
      ),
    );
  }
}

/// 简化版头像组件，用于列表项
class AccountAvatarSmall extends StatelessWidget {
  const AccountAvatarSmall({
    super.key,
    required this.account,
    this.size = 40,
    this.isSelected = false,
  });

  final SavedAccount account;
  final double size;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avatarPath = account.avatarPath;
    final fallback = _buildDefaultAvatar(theme, isSelected);

    if (avatarPath != null && avatarPath.isNotEmpty) {
      return _AsyncAvatarFileImage(
        path: avatarPath,
        size: size,
        isSelected: isSelected,
        fallback: fallback,
      );
    }

    // 默认头像：显示昵称首字
    return fallback;
  }

  Widget _buildDefaultAvatar(ThemeData theme, bool isSelected) {
    final firstChar = account.displayName.isNotEmpty
        ? account.displayName.characters.first.toUpperCase()
        : '?';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: kAvatarBackground,
        borderRadius: avatarBorderRadius(size),
        border: isSelected
            ? Border.all(color: theme.colorScheme.primary, width: 2)
            : null,
      ),
      child: Center(
        child: Text(
          firstChar,
          style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.bold,
            color: kAvatarForeground,
          ),
        ),
      ),
    );
  }
}
