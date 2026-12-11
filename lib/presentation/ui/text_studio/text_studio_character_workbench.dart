import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_text.dart';
import 'text_studio_contract.dart';
import 'text_studio_visual_stage.dart';
import 'text_studio_widgets.dart';

/// 角色与实体库统一低饱和状态色调（与定稿原型 `final_step_43` 严格对齐）。
abstract final class CharacterLibraryTone {
  static Color leadDot(UiColors c) =>
      c.dark ? const Color(0xFF6B9FE8) : const Color(0xFF2F75D9);
  static Color leadBg(UiColors c) => c.dark
      ? const Color(0xFF6B9FE8).withValues(alpha: 0.13)
      : const Color(0xFF2F75D9).withValues(alpha: 0.10);
  static Color leadRim(UiColors c) => c.dark
      ? const Color(0xFF6B9FE8).withValues(alpha: 0.38)
      : const Color(0xFF2F75D9).withValues(alpha: 0.34);
  static Color leadFg(UiColors c) =>
      c.dark ? const Color(0xFF93BDF3) : const Color(0xFF1F5EB8);

  static Color castDot(UiColors c) =>
      c.dark ? const Color(0xFF5FA987) : const Color(0xFF3A8D66);
  static Color castBg(UiColors c) => c.dark
      ? const Color(0xFF5FA987).withValues(alpha: 0.13)
      : const Color(0xFF3A8D66).withValues(alpha: 0.10);
  static Color castRim(UiColors c) => c.dark
      ? const Color(0xFF5FA987).withValues(alpha: 0.36)
      : const Color(0xFF3A8D66).withValues(alpha: 0.32);
  static Color castFg(UiColors c) =>
      c.dark ? const Color(0xFF82C4A5) : const Color(0xFF267350);
}

/// 跨界面复用的圆角方头像组件：
/// - 优先渲染自定义上传 PNG 或默认立绘胸像同步（支持头身分离 1:1 叠层 + 焦点缩放）；
/// - 未配图时优雅回退为克制的中性灰首字圆角方徽标。
class TextPersonaAvatar extends StatelessWidget {
  const TextPersonaAvatar({
    super.key,
    required this.persona,
    this.imageResolver,
    this.size = 48,
    this.radius = 10,
    this.borderColor,
    this.onTap,
  });

  final TextPersona persona;
  final TextStageImageResolver? imageResolver;
  final double size;
  final double radius;
  final Color? borderColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final resolved = persona.resolveAvatarRender();
    final bodyProvider =
        (resolved.bodyRef != null && imageResolver != null)
            ? imageResolver!('', resolved.bodyRef!)
            : null;
    final headProvider =
        (resolved.headRef != null && imageResolver != null)
            ? imageResolver!('', resolved.headRef!)
            : null;
    final initial = persona.name.trim().isNotEmpty
        ? persona.name.trim().characters.first
        : '?';

    Widget content;
    if (bodyProvider != null) {
      if (resolved.isPropFit) {
        content = Padding(
          padding: EdgeInsets.all(math.max(2, size * 0.10)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image(
                image: bodyProvider,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => _monogram(c, initial),
              ),
              if (headProvider != null)
                Image(
                  image: headProvider,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
            ],
          ),
        );
      } else if (resolved.isSpriteCrop) {
        final alignY = -1.0 + (resolved.focusY.clamp(0.0, 0.85) * 2.0);
        final zoom = resolved.focusZoom.clamp(1.25, 2.6);
        final align = Alignment(0, alignY);
        content = Transform.scale(
          scale: zoom,
          alignment: align,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image(
                image: bodyProvider,
                fit: BoxFit.cover,
                alignment: align,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => _monogram(c, initial),
              ),
              if (headProvider != null)
                Image(
                  image: headProvider,
                  fit: BoxFit.cover,
                  alignment: align,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
            ],
          ),
        );
      } else {
        final zoom = persona.avatarZoom.clamp(1.0, 3.2);
        final ox = persona.avatarOffsetX.clamp(-1.0, 1.0);
        final oy = persona.avatarOffsetY.clamp(-1.0, 1.0);
        final align = Alignment(ox, oy);
        final img = Image(
          image: bodyProvider,
          fit: BoxFit.cover,
          alignment: align,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => _monogram(c, initial),
        );
        content = (zoom - 1.0).abs() > 0.005
            ? Transform.scale(scale: zoom, alignment: align, child: img)
            : img;
      }
    } else {
      content = _monogram(c, initial);
    }

    final box = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bodyProvider != null ? c.raised : c.control,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? (bodyProvider != null ? c.border : c.strong),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );

    if (onTap == null) return box;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: box),
    );
  }

  Widget _monogram(UiColors c, String initial) => Center(
    child: Text(
      initial,
      style: UiText.sans(
        (size * 0.37).clamp(10, 26),
        weight: FontWeight.w600,
        color: c.ink,
      ),
    ),
  );
}

/// 轻量纯 Flutter 透明棋盘格底纹（用于透明 PNG 预览区与缩略图底）。
class TextStageCheckerboard extends StatelessWidget {
  const TextStageCheckerboard({
    super.key,
    this.cellSize = 10,
    this.child,
  });

  final double cellSize;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final a = c.dark ? const Color(0xFF151517) : const Color(0xFFF2F2F4);
    final b = c.dark ? const Color(0xFF1B1B1E) : const Color(0xFFE7E7EB);
    return CustomPaint(
      painter: _CheckerPainter(cellSize: cellSize, colorA: a, colorB: b),
      child: child,
    );
  }
}

class _CheckerPainter extends CustomPainter {
  const _CheckerPainter({
    required this.cellSize,
    required this.colorA,
    required this.colorB,
  });

  final double cellSize;
  final Color colorA;
  final Color colorB;

  @override
  void paint(Canvas canvas, Size size) {
    final paintA = Paint()..color = colorA;
    final paintB = Paint()..color = colorB;
    canvas.drawRect(Offset.zero & size, paintA);
    final cols = (size.width / cellSize).ceil();
    final rows = (size.height / cellSize).ceil();
    for (var r = 0; r < rows; r++) {
      for (var col = 0; col < cols; col++) {
        if ((r + col).isOdd) {
          canvas.drawRect(
            Rect.fromLTWH(col * cellSize, r * cellSize, cellSize, cellSize),
            paintB,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CheckerPainter oldDelegate) =>
      oldDelegate.cellSize != cellSize ||
      oldDelegate.colorA != colorA ||
      oldDelegate.colorB != colorB;
}

/// 角色与实体库 · 分栏档案与演出立绘装配台（纯 Flutter，零 `dart:io` / `file_picker` 依赖）。
class TextStudioCharacterWorkbench extends StatefulWidget {
  const TextStudioCharacterWorkbench({
    super.key,
    required this.persona,
    required this.activeStory,
    required this.actions,
    this.imageResolver,
    required this.onBack,
  });

  final TextPersona persona;
  final TextStory? activeStory;
  final TextStudioActions actions;
  final TextStageImageResolver? imageResolver;
  final VoidCallback onBack;

  @override
  State<TextStudioCharacterWorkbench> createState() =>
      _TextStudioCharacterWorkbenchState();
}

enum _LeftTab { profile, style }

enum _NoteScope { pose, head, flat }

class _TextStudioCharacterWorkbenchState
    extends State<TextStudioCharacterWorkbench> {
  static const _tonePresets = <(String key, String label, Color? color)>[
    ('', '自动', null),
    ('#38BDF8', '冰蓝', Color(0xFF38BDF8)),
    ('#D4B475', '琥珀', Color(0xFFD4B475)),
    ('#E5484D', '绯红', Color(0xFFE5484D)),
    ('#3DD68C', '翡翠', Color(0xFF3DD68C)),
    ('#9E8CFC', '紫罗兰', Color(0xFF9E8CFC)),
  ];

  late TextPersona _draft;
  late TextEditingController _nameCtrl;
  late TextEditingController _stageIdCtrl;
  late TextEditingController _summaryCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _povCtrl;
  late TextEditingController _subHintCtrl;
  late TextEditingController _visualPromptCtrl;
  late TextEditingController _varKeyCtrl;
  late TextEditingController _varLabelCtrl;
  late TextEditingController _varNoteCtrl;

  _LeftTab _leftTab = _LeftTab.profile;
  double _leftPaneRatio = 0.46;
  bool _splitterHover = false;
  bool _splitterDragging = false;
  bool _darkPreviewBg = false;
  bool _showBustPreview = true;
  bool _busy = false;
  String _selPoseId = '';
  String _selHeadId = '';
  String _selFlatId = '';
  _NoteScope _noteScope = _NoteScope.flat;
  final Set<String> _uploadedSessionFiles = <String>{};
  bool _savedInSession = false;

  @override
  void initState() {
    super.initState();
    _initFromPersona(widget.persona);
  }

  @override
  void didUpdateWidget(covariant TextStudioCharacterWorkbench oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.persona.id != widget.persona.id) {
      _cleanupOrphansFor(oldWidget.persona);
      _disposeControllers();
      _initFromPersona(widget.persona);
    }
  }

  void _cleanupOrphansFor(TextPersona baseline) {
    if (_uploadedSessionFiles.isEmpty) return;
    final orphans = _uploadedSessionFiles.difference(
      baseline.referencedAssetFileNames,
    );
    _uploadedSessionFiles.clear();
    if (orphans.isNotEmpty) {
      widget.actions.onDeletePersonaAssetFiles?.call(baseline.id, orphans);
    }
  }

  void _initFromPersona(TextPersona p) {
    _draft = p;
    _savedInSession = false;
    _uploadedSessionFiles.clear();
    _nameCtrl = TextEditingController(text: p.name);
    _stageIdCtrl = TextEditingController(
      text: p.stageEntity?.id ?? '',
    );
    _summaryCtrl = TextEditingController(text: p.summary);
    _descCtrl = TextEditingController(text: p.description);
    _povCtrl = TextEditingController(text: p.povHint);
    _subHintCtrl = TextEditingController(text: p.subHint);
    _visualPromptCtrl = TextEditingController(text: p.visualPrompt);
    _varKeyCtrl = TextEditingController();
    _varLabelCtrl = TextEditingController();
    _varNoteCtrl = TextEditingController();

    final st = p.stageEntity;
    if (st != null && st.layered) {
      _selPoseId = st.defaultPoseId.isNotEmpty
          ? st.defaultPoseId
          : (st.poses.isNotEmpty ? st.poses.first.id : '');
      _selHeadId = st.defaultExprId.isNotEmpty
          ? st.defaultExprId
          : (st.variants.isNotEmpty ? st.variants.first.id : '');
      _noteScope = st.variants.isNotEmpty ? _NoteScope.head : _NoteScope.pose;
    } else if (st != null) {
      _selFlatId = st.defaultExprId.isNotEmpty
          ? st.defaultExprId
          : (st.variants.isNotEmpty ? st.variants.first.id : '');
      _noteScope = _NoteScope.flat;
    } else {
      _selPoseId = '';
      _selHeadId = '';
      _selFlatId = '';
      _noteScope = _NoteScope.flat;
    }
    _syncVariantNoteControllers();
  }

  void _disposeControllers() {
    _nameCtrl.dispose();
    _stageIdCtrl.dispose();
    _summaryCtrl.dispose();
    _descCtrl.dispose();
    _povCtrl.dispose();
    _subHintCtrl.dispose();
    _visualPromptCtrl.dispose();
    _varKeyCtrl.dispose();
    _varLabelCtrl.dispose();
    _varNoteCtrl.dispose();
  }

  @override
  void dispose() {
    if (!_savedInSession) {
      _cleanupOrphansFor(widget.persona);
    }
    _disposeControllers();
    super.dispose();
  }

  TextStageEntity _ensureStageEntity() {
    final existing = _draft.stageEntity;
    if (existing != null) return existing;
    final stageKind = _draft.isEntity
        ? TextStageEntityKind.prop
        : TextStageEntityKind.person;
    return TextStageEntity(
      id: _stageIdCtrl.text.trim().isNotEmpty
          ? _stageIdCtrl.text.trim()
          : _draft.effectiveStageId,
      name: _draft.name,
      kind: stageKind,
    );
  }

  void _updateStage(TextStageEntity Function(TextStageEntity cur) fn) {
    final nextStage = fn(_ensureStageEntity());
    setState(() {
      _draft = _draft.copyWith(stageEntity: nextStage);
    });
  }

  TextStagePoseLayer? _activePose(TextStageEntity? st) {
    if (st == null || st.poses.isEmpty) return null;
    return st.poses.where((p) => p.id == _selPoseId).firstOrNull ??
        st.poses.first;
  }

  TextStageSpriteVariant? _activeHead(TextStageEntity? st) {
    if (st == null || st.variants.isEmpty) return null;
    return st.variants.where((v) => v.id == _selHeadId).firstOrNull ??
        st.variants.first;
  }

  TextStageSpriteVariant? _activeFlat(TextStageEntity? st) {
    if (st == null || st.variants.isEmpty) return null;
    return st.variants.where((v) => v.id == _selFlatId).firstOrNull ??
        st.variants.first;
  }

  void _syncVariantNoteControllers() {
    final st = _draft.stageEntity;
    if (st == null) {
      _varKeyCtrl.text = '';
      _varLabelCtrl.text = '';
      _varNoteCtrl.text = '';
      return;
    }
    if (st.layered && _noteScope == _NoteScope.pose) {
      final p = _activePose(st);
      _varKeyCtrl.text = p?.id ?? '';
      _varLabelCtrl.text = p?.label ?? '';
      _varNoteCtrl.text = p?.note ?? '';
    } else if (st.layered) {
      final h = _activeHead(st);
      _varKeyCtrl.text = h?.id ?? '';
      _varLabelCtrl.text = h?.label ?? '';
      _varNoteCtrl.text = h?.note ?? '';
    } else {
      final v = _activeFlat(st);
      _varKeyCtrl.text = v?.id ?? '';
      _varLabelCtrl.text = v?.label ?? '';
      _varNoteCtrl.text = v?.note ?? '';
    }
  }

  void _applyActiveVariantEdit({String? id, String? label, String? note}) {
    final st = _draft.stageEntity;
    if (st == null) return;
    if (st.layered && _noteScope == _NoteScope.pose) {
      final cur = _activePose(st);
      if (cur == null) return;
      final nextId = (id ?? cur.id).trim();
      final duplicate =
          nextId.isNotEmpty &&
          st.poses.any((p) => p.id != cur.id && p.id == nextId);
      final effectiveId = (nextId.isEmpty || duplicate) ? cur.id : nextId;
      final nextPoses = [
        for (final p in st.poses)
          p.id == cur.id
              ? p.copyWith(
                  id: effectiveId,
                  label: label ?? p.label,
                  note: note ?? p.note,
                )
              : p,
      ];
      _selPoseId = effectiveId;
      _updateStage(
        (s) => s.copyWith(
          poses: List.unmodifiable(nextPoses),
          defaultPoseId: s.defaultPoseId == cur.id
              ? effectiveId
              : s.defaultPoseId,
        ),
      );
    } else {
      final cur = st.layered ? _activeHead(st) : _activeFlat(st);
      if (cur == null) return;
      final nextId = (id ?? cur.id).trim();
      final duplicate =
          nextId.isNotEmpty &&
          st.variants.any((v) => v.id != cur.id && v.id == nextId);
      final effectiveId = (nextId.isEmpty || duplicate) ? cur.id : nextId;
      final nextVariants = [
        for (final v in st.variants)
          v.id == cur.id
              ? v.copyWith(
                  id: effectiveId,
                  label: label ?? v.label,
                  note: note ?? v.note,
                )
              : v,
      ];
      // 若重命名头部表情 ID，同步更新姿态里的专属头图键
      final nextPoses = (st.layered && effectiveId != cur.id)
          ? [
              for (final p in st.poses)
                p.headOverrides.containsKey(cur.id)
                    ? p.copyWith(
                        headOverrides: Map.unmodifiable({
                          for (final e in p.headOverrides.entries)
                            (e.key == cur.id ? effectiveId : e.key): e.value,
                        }),
                      )
                    : p,
            ]
          : st.poses;
      if (st.layered) {
        _selHeadId = effectiveId;
      } else {
        _selFlatId = effectiveId;
      }
      _updateStage(
        (s) => s.copyWith(
          poses: List.unmodifiable(nextPoses),
          variants: List.unmodifiable(nextVariants),
          defaultExprId: s.defaultExprId == cur.id
              ? effectiveId
              : s.defaultExprId,
        ),
      );
    }
  }

  void _deleteActiveVariant() {
    final st = _draft.stageEntity;
    if (st == null) return;
    if (st.layered && _noteScope == _NoteScope.pose) {
      final cur = _activePose(st);
      if (cur == null) return;
      final nextPoses = st.poses
          .where((p) => p.id != cur.id)
          .toList(growable: false);
      _selPoseId = nextPoses.isNotEmpty ? nextPoses.first.id : '';
      _updateStage(
        (s) => s.copyWith(
          poses: List.unmodifiable(nextPoses),
          defaultPoseId: s.defaultPoseId == cur.id ? _selPoseId : s.defaultPoseId,
        ),
      );
    } else {
      final cur = st.layered ? _activeHead(st) : _activeFlat(st);
      if (cur == null) return;
      final nextVariants = st.variants
          .where((v) => v.id != cur.id)
          .toList(growable: false);
      final nextPoses = st.layered
          ? [
              for (final p in st.poses)
                p.headOverrides.containsKey(cur.id)
                    ? p.copyWith(
                        headOverrides: Map.unmodifiable(
                          Map<String, String>.from(p.headOverrides)
                            ..remove(cur.id),
                        ),
                      )
                    : p,
            ]
          : st.poses;
      final nextId = nextVariants.isNotEmpty ? nextVariants.first.id : '';
      if (st.layered) {
        _selHeadId = nextId;
      } else {
        _selFlatId = nextId;
      }
      _updateStage(
        (s) => s.copyWith(
          poses: List.unmodifiable(nextPoses),
          variants: List.unmodifiable(nextVariants),
          defaultExprId: s.defaultExprId == cur.id ? nextId : s.defaultExprId,
        ),
      );
    }
    _syncVariantNoteControllers();
  }

  Future<void> _pickAvatar() async {
    final fn = widget.actions.onImportPersonaAvatar;
    if (fn == null || _busy) return;
    setState(() => _busy = true);
    String? uploadedFile;
    try {
      final fileName = await fn(_draft.id);
      if (fileName != null && fileName.isNotEmpty && mounted) {
        uploadedFile = fileName;
        _uploadedSessionFiles.add(fileName);
        setState(() {
          _draft = _draft.copyWith(
            avatarPath: fileName,
            avatarSource: TextPersonaAvatarSource.custom,
            resetAvatarCrop: true,
          );
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (uploadedFile != null && mounted) {
      await _openAvatarCropper();
    }
  }

  Future<void> _openAvatarCropper() async {
    final resolved = _draft.resolveAvatarRender();
    if (_draft.resolvedAvatarSource != TextPersonaAvatarSource.custom ||
        resolved.bodyRef == null ||
        widget.imageResolver == null) {
      return;
    }
    final provider = widget.imageResolver!('', resolved.bodyRef!);
    if (provider == null) return;
    final res =
        await showDialog<({double zoom, double offsetX, double offsetY})>(
          context: context,
          builder: (_) => _PersonaAvatarCropDialog(
            personaName: _draft.name,
            image: provider,
            initialZoom: _draft.avatarZoom,
            initialOffsetX: _draft.avatarOffsetX,
            initialOffsetY: _draft.avatarOffsetY,
          ),
        );
    if (res != null && mounted) {
      setState(() {
        _draft = _draft.copyWith(
          avatarZoom: res.zoom,
          avatarOffsetX: res.offsetX,
          avatarOffsetY: res.offsetY,
        );
      });
    }
  }

  Future<void> _importSprite(_NoteScope target) async {
    final fn = widget.actions.onImportPersonaStageImage;
    if (fn == null || _busy) return;
    final st = _ensureStageEntity();
    final isLayered = st.layered || target == _NoteScope.pose;
    final prefix = switch (target) {
      _NoteScope.pose => 'pose',
      _NoteScope.head => 'head',
      _NoteScope.flat => 'state',
    };
    setState(() => _busy = true);
    try {
      final fileName = await fn(
        _draft.id,
        suggestedSlug: '${_draft.effectiveStageId}_$prefix',
        layered: isLayered,
      );
      if (fileName == null || fileName.isEmpty || !mounted) return;
      _uploadedSessionFiles.add(fileName);
      if (target == _NoteScope.pose) {
        final nextIdx = st.poses.length + 1;
        final id = st.poses.isEmpty ? 'default' : 'pose_$nextIdx';
        final label = st.poses.isEmpty ? '默认站姿' : '姿态 $nextIdx';
        final added = TextStagePoseLayer(
          id: id,
          label: label,
          bodyFileName: fileName,
        );
        _selPoseId = id;
        _noteScope = _NoteScope.pose;
        _updateStage(
          (s) => s.copyWith(
            layered: true,
            poses: List.unmodifiable([...s.poses, added]),
            defaultPoseId: s.defaultPoseId.isEmpty ? id : s.defaultPoseId,
          ),
        );
      } else {
        final nextIdx = st.variants.length + 1;
        final id = st.variants.isEmpty ? 'calm' : 'state_$nextIdx';
        final label = st.variants.isEmpty
            ? (_draft.isEntity ? '默认状态' : '平静')
            : (isLayered ? '表情 $nextIdx' : '状态 $nextIdx');
        final added = TextStageSpriteVariant(
          id: id,
          label: label,
          fileName: fileName,
        );
        if (isLayered) {
          _selHeadId = id;
          _noteScope = _NoteScope.head;
        } else {
          _selFlatId = id;
          _noteScope = _NoteScope.flat;
        }
        _updateStage(
          (s) => s.copyWith(
            variants: List.unmodifiable([...s.variants, added]),
            defaultExprId: s.defaultExprId.isEmpty ? id : s.defaultExprId,
          ),
        );
      }
      _syncVariantNoteControllers();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importPoseHeadOverride() async {
    final fn = widget.actions.onImportPersonaStageImage;
    final st = _draft.stageEntity;
    if (fn == null || st == null || !st.layered || _busy) return;
    final pose = _activePose(st);
    final head = _activeHead(st);
    if (pose == null || head == null) return;
    setState(() => _busy = true);
    try {
      final fileName = await fn(
        _draft.id,
        suggestedSlug: '${_draft.effectiveStageId}_${pose.id}_${head.id}',
        layered: true,
      );
      if (fileName == null || fileName.isEmpty || !mounted) return;
      _uploadedSessionFiles.add(fileName);
      _updateStage(
        (s) => s.copyWith(
          poses: List.unmodifiable([
            for (final p in s.poses)
              p.id == pose.id
                  ? p.copyWith(
                      headOverrides: Map.unmodifiable({
                        ...p.headOverrides,
                        head.id: fileName,
                      }),
                    )
                  : p,
          ]),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clearPoseHeadOverride() {
    final st = _draft.stageEntity;
    if (st == null || !st.layered) return;
    final pose = _activePose(st);
    final head = _activeHead(st);
    if (pose == null || head == null || !pose.headOverrides.containsKey(head.id)) {
      return;
    }
    _updateStage(
      (s) => s.copyWith(
        poses: List.unmodifiable([
          for (final p in s.poses)
            p.id == pose.id
                ? p.copyWith(
                    headOverrides: Map.unmodifiable(
                      Map<String, String>.from(p.headOverrides)..remove(head.id),
                    ),
                  )
                : p,
        ]),
      ),
    );
  }

  TextPersona _buildFinalDraft() {
    final cleanName = _nameCtrl.text.trim().isEmpty
        ? _draft.name
        : _nameCtrl.text.trim();
    final rawStageId = _stageIdCtrl.text.trim();
    final st = _draft.stageEntity;
    final hasCustomStageMeta =
        st != null || rawStageId.isNotEmpty;
    final cleanedStage = hasCustomStageMeta
        ? (st ?? _ensureStageEntity()).copyWith(
            id: rawStageId.isNotEmpty ? rawStageId : _draft.effectiveStageId,
            name: cleanName,
          )
        : null;
    final hasAnySprite = cleanedStage != null && cleanedStage.hasAnyAssets;
    final effectiveAvatarSource =
        _draft.avatarSource == TextPersonaAvatarSource.sprite && !hasAnySprite
        ? TextPersonaAvatarSource.none
        : _draft.avatarSource;
    final clearAvatar =
        effectiveAvatarSource != TextPersonaAvatarSource.custom;
    return _draft.copyWith(
      name: cleanName,
      summary: _summaryCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      povHint: _draft.isEntity ? '' : _povCtrl.text.trim(),
      subHint: _subHintCtrl.text.trim(),
      visualPrompt: _visualPromptCtrl.text.trim(),
      avatarSource: effectiveAvatarSource,
      clearAvatarPath: clearAvatar,
      stageEntity: cleanedStage,
      clearStageEntity: cleanedStage == null,
      isDefault: _draft.isEntity ? false : _draft.isDefault,
    );
  }

  void _cancelAndBack() {
    _cleanupOrphansFor(widget.persona);
    widget.onBack();
  }

  void _saveAndClose() {
    final finalPersona = _buildFinalDraft();
    _savedInSession = true;
    widget.actions.onUpdatePersona?.call(finalPersona);
    _cleanupOrphansFor(finalPersona);
    widget.onBack();
  }

  ImageProvider? _resolvePersonaFile(String? fileName) {
    if (fileName == null || fileName.trim().isEmpty || widget.imageResolver == null) {
      return null;
    }
    return widget.imageResolver!(
      '',
      TextPersona.makeAssetRef(_draft.id, fileName),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final activeStory = widget.activeStory;
    final isProtag = activeStory?.personaId == _draft.id;
    final isMounted =
        !isProtag &&
        (activeStory?.mountedPersonaIds.contains(_draft.id) ?? false);

    return Column(
      key: Key('character-workbench-${_draft.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部操作栏
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: c.bg,
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: Row(
                  spacing: 8,
                  children: [
                    UiChipButton(
                      key: const Key('character-workbench-back'),
                      height: 28,
                      onPressed: _cancelAndBack,
                      children: const [
                        Icon(Icons.arrow_back_rounded, size: 14),
                        Text('返回'),
                      ],
                    ),
                    Text('/', style: UiText.sans(13, color: c.border)),
                    Flexible(
                      child: Text(
                        _nameCtrl.text.trim().isEmpty
                            ? _draft.name
                            : _nameCtrl.text.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          14,
                          weight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.control,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: c.border),
                        ),
                        child: Text(
                          'id: ${_stageIdCtrl.text.trim().isEmpty ? _draft.effectiveStageId : _stageIdCtrl.text.trim()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(10.5, color: c.muted),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (activeStory != null &&
                  activeStory.isThirdPartyEngine &&
                  !_draft.isEntity &&
                  widget.actions.onBindStoryPersona != null)
                _StatusActionButton(
                  active: isProtag,
                  isLead: true,
                  label: isProtag ? '当前主角 {{user}}' : '绑为主角',
                  onTap: () => widget.actions.onBindStoryPersona!(
                    activeStory.id,
                    isProtag ? null : _draft.id,
                  ),
                ),
              if (activeStory != null &&
                  activeStory.isThirdPartyEngine &&
                  !isProtag &&
                  widget.actions.onToggleStoryMountedPersona != null)
                _StatusActionButton(
                  active: isMounted,
                  isLead: false,
                  label: isMounted
                      ? (_draft.isEntity ? '已挂载' : '已参演')
                      : (_draft.isEntity ? '+ 挂载到本故事' : '+ 挂载参演'),
                  onTap: () => widget.actions.onToggleStoryMountedPersona!(
                    activeStory.id,
                    _draft.id,
                  ),
                ),
              if (widget.actions.onExportPersonaBundle != null)
                UiChipButton(
                  height: 28,
                  onPressed: () {
                    widget.actions.onUpdatePersona?.call(_buildFinalDraft());
                    widget.actions.onExportPersonaBundle!(_draft.id);
                  },
                  children: const [
                    Icon(Icons.file_upload_outlined, size: 13.5),
                    Text('导出角色包'),
                  ],
                ),
              UiChipButton(
                key: const Key('character-workbench-save'),
                height: 28,
                primary: true,
                onPressed: _saveAndClose,
                children: const [Text('保存更改')],
              ),
            ],
          ),
        ),

        // 主分栏区
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;
              if (!wide) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      _buildLeftPane(context),
                      _buildRightStagePane(context),
                    ],
                  ),
                );
              }
              final totalW = constraints.maxWidth;
              const minLeft = 300.0;
              const minRight = 320.0;
              final leftW = (totalW * _leftPaneRatio)
                  .clamp(minLeft, math.max(minLeft, totalW - minRight))
                  .toDouble();
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: leftW,
                    child: ColoredBox(
                      color: c.page,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 16, 18, 32),
                        child: _buildLeftPane(context),
                      ),
                    ),
                  ),
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    onEnter: (_) => setState(() => _splitterHover = true),
                    onExit: (_) => setState(() => _splitterHover = false),
                    child: GestureDetector(
                      key: const Key('character-workbench-splitter'),
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragStart: (_) =>
                          setState(() => _splitterDragging = true),
                      onHorizontalDragUpdate: (d) {
                        if (totalW <= 0) return;
                        setState(() {
                          _leftPaneRatio =
                              ((leftW + d.delta.dx) / totalW).clamp(0.28, 0.72);
                        });
                      },
                      onHorizontalDragEnd: (_) =>
                          setState(() => _splitterDragging = false),
                      onDoubleTap: () => setState(() => _leftPaneRatio = 0.46),
                      child: Tooltip(
                        message: '拖动调整左右栏宽度，双击复位',
                        waitDuration: const Duration(milliseconds: 500),
                        child: SizedBox(
                          width: 9,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                width: (_splitterHover || _splitterDragging)
                                    ? 2.5
                                    : 1,
                                color: (_splitterHover || _splitterDragging)
                                    ? c.accent
                                    : c.border,
                              ),
                              if (_splitterHover || _splitterDragging)
                                Container(
                                  width: 5,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: c.accent,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ColoredBox(
                      color: c.panel,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 16, 20, 32),
                        child: _buildRightStagePane(context),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLeftPane(BuildContext context) {
    final c = context.ui;
    final avatarSourceLabel = switch (_draft.resolvedAvatarSource) {
      TextPersonaAvatarSource.custom => '自定义上传 PNG',
      TextPersonaAvatarSource.sprite => '同步默认立绘胸像',
      TextPersonaAvatarSource.none => '首字兜底',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        // 左侧子页签
        Container(
          padding: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: Row(
            spacing: 6,
            children: [
              _SubTabChip(
                label: '档案与身份',
                active: _leftTab == _LeftTab.profile,
                onTap: () => setState(() => _leftTab = _LeftTab.profile),
              ),
              _SubTabChip(
                label: '舞台风格与扩展留口',
                active: _leftTab == _LeftTab.style,
                onTap: () => setState(() => _leftTab = _LeftTab.style),
              ),
            ],
          ),
        ),

        if (_leftTab == _LeftTab.profile) ...[
          // 头像 PNG 编辑卡
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                TextPersonaAvatar(
                  persona: _draft,
                  imageResolver: widget.imageResolver,
                  size: 76,
                  radius: 14,
                  borderColor: c.strong,
                  onTap:
                      _draft.resolvedAvatarSource ==
                          TextPersonaAvatarSource.custom
                      ? _openAvatarCropper
                      : _pickAvatar,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 7,
                    children: [
                      Row(
                        spacing: 6,
                        children: [
                          Text(
                            '头像 PNG',
                            style: UiText.sans(
                              12.5,
                              weight: FontWeight.w600,
                              color: c.ink,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: c.control,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: c.border),
                            ),
                            child: Text(
                              avatarSourceLabel,
                              style: UiText.sans(10, color: c.muted),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '上传 PNG/JPG 后可弹出取景框缩放拖拽适配头像；也可从右侧默认立绘直接取胸像。',
                        softWrap: true,
                        style: UiText.sans(11, color: c.faint, height: 1.45),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          UiChipButton(
                            key: const Key('workbench-upload-avatar'),
                            height: 26,
                            primary: true,
                            onPressed: _busy ? null : _pickAvatar,
                            children: const [Text('上传本地 PNG')],
                          ),
                          if (_draft.resolvedAvatarSource ==
                              TextPersonaAvatarSource.custom)
                            UiChipButton(
                              key: const Key('workbench-adjust-avatar-crop'),
                              height: 26,
                              onPressed: _openAvatarCropper,
                              children: const [
                                Icon(Icons.crop_free_rounded, size: 13),
                                Text('调整取景'),
                              ],
                            ),
                          UiChipButton(
                            key: const Key('workbench-crop-avatar-from-sprite'),
                            height: 26,
                            onPressed: _draft.hasStageAssets
                                ? () => setState(() {
                                    _draft = _draft.copyWith(
                                      clearAvatarPath: true,
                                      resetAvatarCrop: true,
                                      avatarSource:
                                          TextPersonaAvatarSource.sprite,
                                    );
                                  })
                                : null,
                            children: const [Text('从默认立绘取胸像')],
                          ),
                          if (_draft.resolvedAvatarSource !=
                              TextPersonaAvatarSource.none)
                            UiChipButton(
                              key: const Key('workbench-clear-avatar'),
                              height: 26,
                              onPressed: () => setState(() {
                                _draft = _draft.copyWith(
                                  clearAvatarPath: true,
                                  resetAvatarCrop: true,
                                  avatarSource: TextPersonaAvatarSource.none,
                                );
                              }),
                              children: const [Text('退回首字')],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // 名称 + 舞台 ID
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: _LabeledField(
                  label: '名称',
                  child: TextStudioInputField(
                    key: const Key('workbench-name-field'),
                    controller: _nameCtrl,
                    hint: '例如：苍羽澪 / 旧无线电',
                    onChanged: (v) => setState(
                      () => _draft = _draft.copyWith(
                        name: v.trim().isEmpty ? _draft.name : v.trim(),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _LabeledField(
                  label: '舞台 ID',
                  hint: '供 <cue>/<expr> 调用',
                  child: TextStudioInputField(
                    key: const Key('workbench-stage-id-field'),
                    controller: _stageIdCtrl,
                    hint: '自动（${_draft.effectiveStageId}）',
                    onChanged: (v) {
                      if (_draft.stageEntity != null) {
                        _updateStage((s) => s.copyWith(id: v.trim()));
                      } else {
                        setState(() {});
                      }
                    },
                  ),
                ),
              ),
            ],
          ),

          // 资产类型 + 默认主角
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  Text(
                    '资产类型',
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w600,
                      color: c.muted,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SegPill(
                          label: '角色',
                          selected: _draft.kind == TextPersonaKind.character,
                          onTap: () => setState(() {
                            _draft = _draft.copyWith(
                              kind: TextPersonaKind.character,
                              stageEntity: _draft.stageEntity?.copyWith(
                                kind: TextStageEntityKind.person,
                              ),
                            );
                          }),
                        ),
                        _SegPill(
                          label: '实体 / 道具',
                          selected: _draft.kind == TextPersonaKind.entity,
                          onTap: () => setState(() {
                            final curSt = _draft.stageEntity;
                            _draft = _draft.copyWith(
                              kind: TextPersonaKind.entity,
                              isDefault: false,
                              stageEntity: curSt?.copyWith(
                                kind: curSt.kind == TextStageEntityKind.giant
                                    ? TextStageEntityKind.giant
                                    : TextStageEntityKind.prop,
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (!_draft.isEntity)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => setState(
                      () => _draft = _draft.copyWith(
                        isDefault: !_draft.isDefault,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        spacing: 7,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: Checkbox(
                              value: _draft.isDefault,
                              onChanged: (v) => setState(
                                () => _draft = _draft.copyWith(
                                  isDefault: v == true,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '新建故事时自动绑定为默认主角',
                              style: UiText.sans(12, color: c.ink),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),

          _LabeledField(
            label: '一句话简介',
            hint: '显示在卡片与选择列表',
            child: TextStudioInputField(
              controller: _summaryCtrl,
              hint: '例如：在无数世界间漂泊的银发少女…',
            ),
          ),

          _LabeledField(
            label: '档案与外貌性格设定',
            hint: '${estimateTextTokens(_descCtrl.text)} tok',
            child: TextStudioInputField(
              controller: _descCtrl,
              hint: '外貌特征、性格倾向、随身物件、背景经历…',
              maxLines: 6,
              onChanged: (_) => setState(() {}),
            ),
          ),

          if (!_draft.isEntity)
            _LabeledField(
              label: '作为主角时的叙事视角（POV）',
              hint: '仅绑定为 {{user}} 时注入',
              child: TextStudioInputField(
                controller: _povCtrl,
                hint: '例如：第二人称叙事，正文一律用「你」指代；不替她做决定。',
                maxLines: 2,
              ),
            ),
        ] else ...[
          // Tab 2: 舞台风格与扩展留口
          _LabeledField(
            label: '默认 <say> 对话色标',
            hint: '可选；选「自动」则交由 GM 自由发挥',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in _tonePresets)
                  InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => setState(
                      () => _draft = _draft.copyWith(sayTone: preset.$1),
                    ),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: preset.$3 ?? c.control,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _draft.sayTone == preset.$1
                              ? c.ink
                              : c.border,
                          width: _draft.sayTone == preset.$1 ? 2 : 1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: preset.$3 == null
                          ? Text(
                              '自',
                              style: UiText.sans(10.5, color: c.muted),
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),

          _LabeledField(
            label: '默认副标题 / 身份铭牌提示',
            hint: '可选，如「主频道 · 调度员」',
            child: TextStudioInputField(
              controller: _subHintCtrl,
              hint: '留空则由剧情实时生成',
            ),
          ),

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 7,
              children: [
                Row(
                  children: [
                    Text(
                      '生图外貌词 / OC 块联动',
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: c.border),
                      ),
                      child: Text(
                        '画师预留',
                        style: UiText.sans(10, color: c.muted),
                      ),
                    ),
                  ],
                ),
                Text(
                  '填写固定外貌英文 Tag 或关联块库 OC 名称，供后续「故事画师代理」直接复用以保持插图角色一致。',
                  style: UiText.sans(11, color: c.faint, height: 1.45),
                ),
                TextStudioInputField(
                  controller: _visualPromptCtrl,
                  hint: '例：1girl, silver long hair, black hair tips, ahoge, ice blue eyes...',
                  maxLines: 2,
                ),
              ],
            ),
          ),

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        '专属语音声线',
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      Text(
                        '未配置 · 预留给后续 TTS 语音混音管线绑定音色。',
                        style: UiText.sans(11, color: c.faint),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: c.border),
                  ),
                  child: Text('预留', style: UiText.sans(10, color: c.faint)),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRightStagePane(BuildContext context) {
    final c = context.ui;
    final st = _draft.stageEntity;
    final layered = st?.layered == true;
    final effectiveSlot = st?.defaultSlot;
    final effectiveScale = st?.defaultScale ?? 1.0;
    final effectiveFlip = st?.defaultFlip ?? false;
    final effectiveFocusY = st?.focusY ?? 0.20;
    final effectiveFocusZoom = st?.focusZoom ?? 1.65;

    final activePose = _activePose(st);
    final activeHead = _activeHead(st);
    final activeFlat = _activeFlat(st);
    final previewFiles = st == null
        ? (bodyFile: null, headFile: null)
        : st.resolveRenderFiles(
            poseId: activePose?.id,
            exprId: layered ? activeHead?.id : activeFlat?.id,
          );
    final bodyImg = _resolvePersonaFile(previewFiles.bodyFile);
    final headImg = _resolvePersonaFile(previewFiles.headFile);

    final comboLabel = st == null || !st.hasAnyAssets
        ? '未配置立绘'
        : (layered
              ? '${activePose?.id ?? "-"} × ${activeHead?.id ?? "-"}'
              : (activeFlat?.id ?? '-'));

    final stageCountLabel = st == null || !st.hasAnyAssets
        ? '0 张素材'
        : (layered
              ? '${st.poses.length} 姿态 · ${st.variants.length} 表情'
              : '${st.variants.length} 张单图差分');

    final effectivePreviewEntity = _buildFinalDraft().toEffectiveStageEntity();
    final promptPreviewLine = effectivePreviewEntity == null
        ? '纯文字档案（未配立绘，零视觉舞台 token 开销）'
        : effectivePreviewEntity.toCompactPromptLine();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        // 实时预览与舞台默认参数盒
        Container(
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 预览顶栏
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.bg,
                  border: Border(bottom: BorderSide(color: c.border)),
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    Text(
                      '演出立绘实时预览',
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: c.border),
                      ),
                      child: Text(
                        comboLabel,
                        style: UiText.mono(10.5, color: c.muted),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: c.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _SegPill(
                            label: '透明底',
                            selected: !_darkPreviewBg,
                            onTap: () => setState(() => _darkPreviewBg = false),
                          ),
                          _SegPill(
                            label: '暗舞台',
                            selected: _darkPreviewBg,
                            onTap: () => setState(() => _darkPreviewBg = true),
                          ),
                        ],
                      ),
                    ),
                    UiChipButton(
                      height: 24,
                      primary: _showBustPreview,
                      onPressed: () => setState(
                        () => _showBustPreview = !_showBustPreview,
                      ),
                      children: const [Text('胸像框')],
                    ),
                  ],
                ),
              ),

              // 实时叠层预览画布
              SizedBox(
                height: 256,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_darkPreviewBg)
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment(0, 0.55),
                            radius: 0.95,
                            colors: [Color(0xFF1E222B), Color(0xFF0D0E11)],
                          ),
                        ),
                      )
                    else
                      const TextStageCheckerboard(cellSize: 12),

                    if (bodyImg != null)
                      Align(
                        alignment: _draft.isEntity
                            ? Alignment.center
                            : Alignment.bottomCenter,
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: _draft.isEntity ? 16 : 8,
                            bottom: _draft.isEntity ? 16 : 0,
                          ),
                          child: Transform(
                            alignment: _draft.isEntity
                                ? Alignment.center
                                : Alignment.bottomCenter,
                            transform: Matrix4.diagonal3Values(
                              (effectiveFlip ? -1.0 : 1.0) *
                                  effectiveScale.clamp(0.55, 1.35),
                              effectiveScale.clamp(0.55, 1.35),
                              1.0,
                            ),
                            child: SizedBox(
                              width: _draft.isEntity ? 160 : 220,
                              height: _draft.isEntity ? 160 : 246,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image(
                                    image: bodyImg,
                                    fit: BoxFit.contain,
                                    alignment: _draft.isEntity
                                        ? Alignment.center
                                        : Alignment.bottomCenter,
                                    filterQuality: FilterQuality.medium,
                                  ),
                                  if (headImg != null)
                                    Image(
                                      image: headImg,
                                      fit: BoxFit.contain,
                                      alignment: _draft.isEntity
                                          ? Alignment.center
                                          : Alignment.bottomCenter,
                                      filterQuality: FilterQuality.medium,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            Icon(
                              Icons.image_outlined,
                              size: 26,
                              color: c.faint,
                            ),
                            Text(
                              '尚未导入透明 PNG 立绘或状态图',
                              style: UiText.sans(12, color: c.faint),
                            ),
                            Text(
                              '点击下方「+ 导入」即可直接预览叠加效果',
                              style: UiText.sans(11, color: c.faint),
                            ),
                          ],
                        ),
                      ),

                    // 右上角：单角浮窗 / 头像胸像裁切实时预览
                    if (_showBustPreview && bodyImg != null)
                      Positioned(
                        right: 12,
                        top: 12,
                        child: Column(
                          spacing: 4,
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: const Color(0xCC111216),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.16),
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: _draft.isEntity
                                  ? Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Image(
                                        image: bodyImg,
                                        fit: BoxFit.contain,
                                      ),
                                    )
                                  : (() {
                                      final alignY =
                                          -1.0 +
                                          (effectiveFocusY.clamp(0.0, 0.85) *
                                              2.0);
                                      final align = Alignment(0, alignY);
                                      final zoom = effectiveFocusZoom.clamp(
                                        1.0,
                                        2.8,
                                      );
                                      return Transform(
                                        alignment: align,
                                        transform: Matrix4.diagonal3Values(
                                          (effectiveFlip ? -1.0 : 1.0) * zoom,
                                          zoom,
                                          1.0,
                                        ),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Image(
                                              image: bodyImg,
                                              fit: BoxFit.cover,
                                              alignment: align,
                                            ),
                                            if (headImg != null)
                                              Image(
                                                image: headImg,
                                                fit: BoxFit.cover,
                                                alignment: align,
                                              ),
                                          ],
                                        ),
                                      );
                                    })(),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.56),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '胸像 / 头像焦点',
                                style: UiText.sans(
                                  9.5,
                                  color: Colors.white.withValues(alpha: 0.78),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),

              // 6+1 槽位九宫格 + 缩放/焦点/镜像
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.bg,
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: 14,
                  children: [
                    Column(
                      spacing: 5,
                      children: [
                        Text(
                          effectiveSlot == null
                              ? '默认 6+1 槽位 · 自动'
                              : '默认 6+1 槽位 · ${effectiveSlot.labelZh}',
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                        _SlotMatrixPicker(
                          selected: effectiveSlot,
                          onSelected: (slot) => _updateStage(
                            (s) => slot == null
                                ? s.copyWith(clearDefaultSlot: true)
                                : s.copyWith(defaultSlot: slot),
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: Column(
                        spacing: 6,
                        children: [
                          _CompactSliderRow(
                            label: '默认缩放',
                            valueText: '${effectiveScale.toStringAsFixed(2)}x',
                            value: effectiveScale.clamp(0.5, 2.0),
                            min: 0.5,
                            max: 2.0,
                            onChanged: (v) => _updateStage(
                              (s) => s.copyWith(defaultScale: v),
                            ),
                          ),
                          if (!_draft.isEntity) ...[
                            _CompactSliderRow(
                              label: '胸像焦点',
                              valueText: '${(effectiveFocusY * 100).round()}%',
                              value: effectiveFocusY.clamp(0.0, 0.75),
                              min: 0.0,
                              max: 0.75,
                              onChanged: (v) => _updateStage(
                                (s) => s.copyWith(focusY: v),
                              ),
                            ),
                            _CompactSliderRow(
                              label: '胸像放大',
                              valueText:
                                  '${effectiveFocusZoom.toStringAsFixed(2)}x',
                              value: effectiveFocusZoom.clamp(1.0, 2.8),
                              min: 1.0,
                              max: 2.8,
                              onChanged: (v) => _updateStage(
                                (s) => s.copyWith(focusZoom: v),
                              ),
                            ),
                          ],
                          Row(
                            spacing: 8,
                            children: [
                              UiChipButton(
                                height: 26,
                                primary: effectiveFlip,
                                onPressed: () => _updateStage(
                                  (s) => s.copyWith(
                                    defaultFlip: !s.defaultFlip,
                                  ),
                                ),
                                children: [
                                  Icon(
                                    Icons.flip_rounded,
                                    size: 13.5,
                                    color: effectiveFlip ? null : c.muted,
                                  ),
                                  Text(
                                    effectiveFlip ? '已水平镜像' : '水平镜像',
                                  ),
                                ],
                              ),
                              if (_draft.isEntity)
                                Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: c.control,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: c.border),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _SegPill(
                                        label: '常规实体',
                                        selected:
                                            (st?.kind ??
                                                TextStageEntityKind.prop) !=
                                            TextStageEntityKind.giant,
                                        onTap: () => _updateStage(
                                          (s) => s.copyWith(
                                            kind: TextStageEntityKind.prop,
                                          ),
                                        ),
                                      ),
                                      _SegPill(
                                        label: '宽幅实体',
                                        selected:
                                            st?.kind ==
                                            TextStageEntityKind.giant,
                                        onTap: () => _updateStage(
                                          (s) => s.copyWith(
                                            kind: TextStageEntityKind.giant,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // 差分结构与资产管理卡
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                children: [
                  Text(
                    '差分结构与素材',
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      stageCountLabel,
                      style: UiText.mono(10, color: c.muted),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SegPill(
                          label: '头身分离（身+头）',
                          selected: layered,
                          onTap: () {
                            _updateStage((s) => s.copyWith(layered: true));
                            _noteScope = _NoteScope.head;
                            _syncVariantNoteControllers();
                          },
                        ),
                        _SegPill(
                          label: '单图差分',
                          selected: !layered,
                          onTap: () {
                            _updateStage((s) => s.copyWith(layered: false));
                            _noteScope = _NoteScope.flat;
                            _syncVariantNoteControllers();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              if (layered) ...[
                // 身体姿态行
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 7,
                  children: [
                    Row(
                      children: [
                        Text(
                          '身体姿态层（pose · 1:1 叠底）',
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: c.muted,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '严格保留原画布坐标不裁边',
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in st?.poses ?? const <TextStagePoseLayer>[])
                          _AssetThumbTile(
                            label: p.displayLabel,
                            selected: activePose?.id == p.id,
                            isDefault: st?.defaultPoseId == p.id,
                            bodyImage: _resolvePersonaFile(p.bodyFileName),
                            isPropFit: _draft.isEntity,
                            onTap: () {
                              setState(() {
                                _selPoseId = p.id;
                                _noteScope = _NoteScope.pose;
                              });
                              _syncVariantNoteControllers();
                            },
                          ),
                        _AddAssetTile(
                          key: const Key('workbench-add-pose'),
                          label: '导入姿态',
                          busy: _busy,
                          onTap: () => _importSprite(_NoteScope.pose),
                        ),
                      ],
                    ),
                  ],
                ),

                // 头部表情行
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 7,
                  children: [
                    Row(
                      children: [
                        Text(
                          '头部表情层（expr · 叠于身体之上）',
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: c.muted,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '支持为特殊动作单独覆盖头图',
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final h
                            in st?.variants ?? const <TextStageSpriteVariant>[])
                          _AssetThumbTile(
                            label: h.displayLabel,
                            selected: activeHead?.id == h.id,
                            isDefault: st?.defaultExprId == h.id,
                            hasOverride:
                                activePose?.headOverrides.containsKey(h.id) ==
                                true,
                            bodyImage: _resolvePersonaFile(
                              activePose?.bodyFileName,
                            ),
                            headImage: _resolvePersonaFile(
                              activePose?.headOverrides[h.id] ?? h.fileName,
                            ),
                            isPropFit: _draft.isEntity,
                            onTap: () {
                              setState(() {
                                _selHeadId = h.id;
                                _noteScope = _NoteScope.head;
                              });
                              _syncVariantNoteControllers();
                            },
                          ),
                        _AddAssetTile(
                          key: const Key('workbench-add-head'),
                          label: '导入表情',
                          busy: _busy,
                          onTap: () => _importSprite(_NoteScope.head),
                        ),
                      ],
                    ),
                  ],
                ),
              ] else ...[
                // 单图差分行
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 7,
                  children: [
                    Row(
                      children: [
                        Text(
                          '单图差分列表（导入自动裁切透明死边）',
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: c.muted,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '点击任意图片编辑 GM 标注',
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final v
                            in st?.variants ?? const <TextStageSpriteVariant>[])
                          _AssetThumbTile(
                            label: v.displayLabel,
                            selected: activeFlat?.id == v.id,
                            isDefault: st?.defaultExprId == v.id,
                            bodyImage: _resolvePersonaFile(v.fileName),
                            isPropFit: _draft.isEntity,
                            onTap: () {
                              setState(() {
                                _selFlatId = v.id;
                                _noteScope = _NoteScope.flat;
                              });
                              _syncVariantNoteControllers();
                            },
                          ),
                        _AddAssetTile(
                          key: const Key('workbench-add-flat'),
                          label: '导入 PNG',
                          busy: _busy,
                          onTap: () => _importSprite(_NoteScope.flat),
                        ),
                      ],
                    ),
                  ],
                ),
              ],

              // 当前选中项的 GM 标注面板
              if (_hasActiveNoteTarget(st))
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: c.panel,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      Row(
                        spacing: 6,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: c.control,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: c.strong),
                            ),
                            child: Text(
                              layered
                                  ? (_noteScope == _NoteScope.pose
                                        ? '身体姿态'
                                        : '头部表情')
                                  : '单图差分',
                              style: UiText.sans(
                                10,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${_varLabelCtrl.text.trim().isEmpty ? _varKeyCtrl.text : _varLabelCtrl.text} (${_varKeyCtrl.text})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                12,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ),
                          if (layered &&
                              _noteScope == _NoteScope.head &&
                              activePose != null &&
                              activeHead != null) ...[
                            UiChipButton(
                              height: 24,
                              onPressed: _busy ? null : _importPoseHeadOverride,
                              children: [
                                Text(
                                  activePose.headOverrides.containsKey(
                                        activeHead.id,
                                      )
                                      ? '替换「${activePose.displayLabel}」专属头'
                                      : '为「${activePose.displayLabel}」配专属头',
                                ),
                              ],
                            ),
                            if (activePose.headOverrides.containsKey(
                              activeHead.id,
                            ))
                              UiChipButton(
                                height: 24,
                                onPressed: _clearPoseHeadOverride,
                                children: const [Text('清专属头')],
                              ),
                          ],
                          UiChipButton(
                            height: 24,
                            onPressed: () {
                              if (layered && _noteScope == _NoteScope.pose) {
                                final p = _activePose(st);
                                if (p != null) {
                                  _updateStage(
                                    (s) => s.copyWith(defaultPoseId: p.id),
                                  );
                                }
                              } else {
                                final v = layered
                                    ? _activeHead(st)
                                    : _activeFlat(st);
                                if (v != null) {
                                  _updateStage(
                                    (s) => s.copyWith(defaultExprId: v.id),
                                  );
                                }
                              }
                            },
                            children: const [Text('设为默认')],
                          ),
                          IconButton(
                            tooltip: '删除此项',
                            onPressed: _deleteActiveVariant,
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 15,
                              color: c.muted,
                            ),
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(
                              minWidth: 26,
                              minHeight: 26,
                            ),
                            padding: EdgeInsets.zero,
                          ),
                        ],
                      ),
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: _LabeledField(
                              label: '状态键 (key)',
                              child: TextStudioInputField(
                                controller: _varKeyCtrl,
                                hint: '例如：calm / shock / action',
                                onChanged: (v) =>
                                    _applyActiveVariantEdit(id: v),
                              ),
                            ),
                          ),
                          Expanded(
                            child: _LabeledField(
                              label: '中文标签',
                              child: TextStudioInputField(
                                controller: _varLabelCtrl,
                                hint: '例如：平静 / 惊愕',
                                onChanged: (v) =>
                                    _applyActiveVariantEdit(label: v),
                              ),
                            ),
                          ),
                        ],
                      ),
                      _LabeledField(
                        label: 'GM 演出标注（告诉模型什么时候切这张图）',
                        child: TextStudioInputField(
                          controller: _varNoteCtrl,
                          hint: '例如：被直接夸可爱而不知所措时切换；警觉压低声音时切换…',
                          onChanged: (v) => _applyActiveVariantEdit(note: v),
                        ),
                      ),
                    ],
                  ),
                ),

              // 实时 <turn_context> 单行注入预览
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.bg,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: c.border),
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '<turn_context> 注入预览：',
                        style: UiText.mono(
                          10.5,
                          weight: FontWeight.w600,
                          color: CharacterLibraryTone.castFg(c),
                        ),
                      ),
                      TextSpan(
                        text: promptPreviewLine,
                        style: UiText.mono(10.5, color: c.muted),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  bool _hasActiveNoteTarget(TextStageEntity? st) {
    if (st == null) return false;
    if (st.layered) {
      return _noteScope == _NoteScope.pose
          ? st.poses.isNotEmpty
          : st.variants.isNotEmpty;
    }
    return st.variants.isNotEmpty;
  }
}

class _StatusActionButton extends StatelessWidget {
  const _StatusActionButton({
    required this.active,
    required this.isLead,
    required this.label,
    required this.onTap,
  });

  final bool active;
  final bool isLead;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final dotColor = isLead
        ? CharacterLibraryTone.leadDot(c)
        : CharacterLibraryTone.castDot(c);
    final bg = active
        ? (isLead
              ? CharacterLibraryTone.leadBg(c)
              : CharacterLibraryTone.castBg(c))
        : c.control;
    final rim = active
        ? (isLead
              ? CharacterLibraryTone.leadRim(c)
              : CharacterLibraryTone.castRim(c))
        : c.border;
    final fg = active
        ? (isLead
              ? CharacterLibraryTone.leadFg(c)
              : CharacterLibraryTone.castFg(c))
        : c.ink;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: rim),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            if (active)
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
            Text(
              label,
              style: UiText.sans(
                11.5,
                weight: active ? FontWeight.w600 : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubTabChip extends StatelessWidget {
  const _SubTabChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? c.control : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: active ? c.border : Colors.transparent),
        ),
        child: Text(
          label,
          style: UiText.sans(
            12,
            weight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? c.ink : c.muted,
          ),
        ),
      ),
    );
  }
}

class _SegPill extends StatelessWidget {
  const _SegPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? c.raised : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: selected ? c.border : Colors.transparent),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? c.ink : c.muted,
          ),
        ),
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    this.hint,
    required this.child,
  });

  final String label;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        Row(
          children: [
            Text(
              label,
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
            if (hint != null && hint!.isNotEmpty) ...[
              const Spacer(),
              Text(hint!, style: UiText.sans(10.5, color: c.faint)),
            ],
          ],
        ),
        child,
      ],
    );
  }
}

class _SlotMatrixPicker extends StatelessWidget {
  const _SlotMatrixPicker({required this.selected, required this.onSelected});

  final TextStageSlot? selected;
  final ValueChanged<TextStageSlot?> onSelected;

  static const _matrix = <TextStageSlot?>[
    TextStageSlot.lt,
    null,
    TextStageSlot.rt,
    TextStageSlot.lm,
    TextStageSlot.center,
    TextStageSlot.rm,
    TextStageSlot.lb,
    null,
    TextStageSlot.rb,
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      width: 118,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.panel,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c.border),
      ),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _matrix.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 3,
          crossAxisSpacing: 3,
          childAspectRatio: 1.5,
        ),
        itemBuilder: (_, idx) {
          final slot = _matrix[idx];
          if (slot == null) {
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: c.border.withValues(alpha: 0.45)),
              ),
            );
          }
          final isSel = slot == selected;
          return Tooltip(
            message: isSel ? '再次点击取消默认槽位' : '设为默认 ${slot.labelZh}',
            child: InkWell(
              key: Key('workbench-slot-${slot.wireName}'),
              onTap: () => onSelected(isSel ? null : slot),
              borderRadius: BorderRadius.circular(4),
              child: Container(
                decoration: BoxDecoration(
                  color: isSel ? CharacterLibraryTone.leadBg(c) : c.control,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: isSel ? CharacterLibraryTone.leadRim(c) : c.border,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  slot == TextStageSlot.center ? '中' : slot.labelZh,
                  style: UiText.sans(
                    9.5,
                    weight: isSel ? FontWeight.w700 : FontWeight.w500,
                    color: isSel ? CharacterLibraryTone.leadFg(c) : c.muted,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CompactSliderRow extends StatelessWidget {
  const _CompactSliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Row(
      spacing: 8,
      children: [
        SizedBox(
          width: 52,
          child: Text(label, style: UiText.sans(11, color: c.muted)),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: UiText.mono(10.5, color: c.ink),
          ),
        ),
      ],
    );
  }
}

class _AssetThumbTile extends StatelessWidget {
  const _AssetThumbTile({
    required this.label,
    required this.selected,
    required this.isDefault,
    this.hasOverride = false,
    required this.bodyImage,
    this.headImage,
    required this.isPropFit,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDefault;
  final bool hasOverride;
  final ImageProvider? bodyImage;
  final ImageProvider? headImage;
  final bool isPropFit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 78,
        decoration: BoxDecoration(
          color: c.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? CharacterLibraryTone.leadRim(c) : c.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 74,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const TextStageCheckerboard(cellSize: 8),
                  if (bodyImage != null)
                    Padding(
                      padding: EdgeInsets.all(isPropFit ? 6 : 0),
                      child: Image(
                        image: bodyImage!,
                        fit: isPropFit ? BoxFit.contain : BoxFit.cover,
                        alignment: const Alignment(0, -0.82),
                        filterQuality: FilterQuality.low,
                      ),
                    ),
                  if (headImage != null)
                    Padding(
                      padding: EdgeInsets.all(isPropFit ? 6 : 0),
                      child: Image(
                        image: headImage!,
                        fit: isPropFit ? BoxFit.contain : BoxFit.cover,
                        alignment: const Alignment(0, -0.82),
                        filterQuality: FilterQuality.low,
                      ),
                    ),
                  if (isDefault)
                    Positioned(
                      left: 4,
                      top: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Text(
                          '默认',
                          style: UiText.sans(
                            8.5,
                            weight: FontWeight.w700,
                            color: CharacterLibraryTone.leadFg(c),
                          ),
                        ),
                      ),
                    ),
                  if (hasOverride)
                    Positioned(
                      right: 4,
                      top: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Text(
                          '专属',
                          style: UiText.sans(
                            8.5,
                            weight: FontWeight.w700,
                            color: CharacterLibraryTone.castFg(c),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              decoration: BoxDecoration(
                color: c.card,
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: UiText.sans(10.5, color: c.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddAssetTile extends StatelessWidget {
  const _AddAssetTile({
    super.key,
    required this.label,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 78,
        height: 98,
        decoration: BoxDecoration(
          color: c.control.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 4,
          children: [
            Icon(Icons.add_rounded, size: 18, color: c.muted),
            Text(label, style: UiText.sans(10.5, color: c.muted)),
          ],
        ),
      ),
    );
  }
}

/// 弹出式头像取景调整框（参考提示词块预览图调整框：拖动平移 + 滚轮/滑块缩放 + 实时大小头像预览）。
class _PersonaAvatarCropDialog extends StatefulWidget {
  const _PersonaAvatarCropDialog({
    required this.personaName,
    required this.image,
    required this.initialZoom,
    required this.initialOffsetX,
    required this.initialOffsetY,
  });

  final String personaName;
  final ImageProvider image;
  final double initialZoom;
  final double initialOffsetX;
  final double initialOffsetY;

  @override
  State<_PersonaAvatarCropDialog> createState() =>
      _PersonaAvatarCropDialogState();
}

class _PersonaAvatarCropDialogState extends State<_PersonaAvatarCropDialog> {
  late double _zoom;
  late double _offsetX;
  late double _offsetY;

  @override
  void initState() {
    super.initState();
    _zoom = widget.initialZoom.clamp(1.0, 3.2);
    _offsetX = widget.initialOffsetX.clamp(-1.0, 1.0);
    _offsetY = widget.initialOffsetY.clamp(-1.0, 1.0);
  }

  Widget _buildCroppedPreview(double size, double radius) {
    final c = context.ui;
    final align = Alignment(_offsetX, _offsetY);
    final img = Image(
      image: widget.image,
      fit: BoxFit.cover,
      alignment: align,
      filterQuality: FilterQuality.medium,
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: c.strong),
      ),
      clipBehavior: Clip.antiAlias,
      child: (_zoom - 1.0).abs() > 0.005
          ? Transform.scale(scale: _zoom, alignment: align, child: img)
          : img,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final align = Alignment(_offsetX, _offsetY);
    return AlertDialog(
      key: const Key('persona-avatar-crop-dialog'),
      backgroundColor: c.raised,
      titlePadding: const EdgeInsets.fromLTRB(18, 16, 14, 10),
      contentPadding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
      actionsPadding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
      title: Row(
        children: [
          Expanded(
            child: Text(
              '调整头像取景 · ${widget.personaName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
            ),
          ),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: Icon(Icons.close_rounded, size: 17, color: c.muted),
            splashRadius: 16,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Text(
              '在框内拖拽移动位置，使用滚轮或下方滑块缩放，对准脸部或主体构图后保存。',
              style: UiText.sans(11.5, color: c.muted, height: 1.45),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 20,
              children: [
                Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent) {
                      GestureBinding.instance.pointerSignalResolver.register(
                        event,
                        (_) {
                          if (!mounted) return;
                          setState(() {
                            _zoom = (_zoom - event.scrollDelta.dy / 520)
                                .clamp(1.0, 3.2);
                          });
                        },
                      );
                    }
                  },
                  child: GestureDetector(
                    key: const Key('persona-avatar-crop-canvas'),
                    onPanUpdate: (d) {
                      setState(() {
                        _offsetX = (_offsetX - d.delta.dx / (115 * _zoom))
                            .clamp(-1.0, 1.0);
                        _offsetY = (_offsetY - d.delta.dy / (115 * _zoom))
                            .clamp(-1.0, 1.0);
                      });
                    },
                    child: MouseRegion(
                      cursor: SystemMouseCursors.move,
                      child: SizedBox(
                        width: 240,
                        height: 240,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const TextStageCheckerboard(cellSize: 12),
                              Transform.scale(
                                scale: _zoom,
                                alignment: align,
                                child: Image(
                                  image: widget.image,
                                  fit: BoxFit.cover,
                                  alignment: align,
                                  filterQuality: FilterQuality.medium,
                                ),
                              ),
                              IgnorePointer(
                                child: CustomPaint(
                                  painter: _AvatarCropGuidePainter(
                                    borderColor: c.accent.withValues(
                                      alpha: 0.85,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    Column(
                      spacing: 4,
                      children: [
                        _buildCroppedPreview(68, 12),
                        Text('卡片头像', style: UiText.sans(10.5, color: c.faint)),
                      ],
                    ),
                    Column(
                      spacing: 4,
                      children: [
                        _buildCroppedPreview(38, 8),
                        Text('侧栏小像', style: UiText.sans(10.5, color: c.faint)),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Text('缩放', style: UiText.sans(11.5, color: c.muted)),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2.5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5.5,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 11,
                      ),
                      activeTrackColor: c.accent,
                      inactiveTrackColor: c.border,
                      thumbColor: c.ink,
                    ),
                    child: Slider(
                      key: const Key('persona-avatar-crop-zoom-slider'),
                      value: _zoom,
                      min: 1.0,
                      max: 3.2,
                      onChanged: (v) => setState(() => _zoom = v),
                    ),
                  ),
                ),
                SizedBox(
                  width: 38,
                  child: Text(
                    '${_zoom.toStringAsFixed(2)}x',
                    textAlign: TextAlign.right,
                    style: UiText.mono(11, color: c.muted),
                  ),
                ),
                UiChipButton(
                  height: 24,
                  onPressed: () => setState(() {
                    _zoom = 1.0;
                    _offsetX = 0.0;
                    _offsetY = 0.0;
                  }),
                  children: const [Text('复位')],
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('persona-avatar-crop-apply'),
          onPressed: () => Navigator.pop(context, (
            zoom: _zoom,
            offsetX: _offsetX,
            offsetY: _offsetY,
          )),
          child: const Text('应用取景'),
        ),
      ],
    );
  }
}

class _AvatarCropGuidePainter extends CustomPainter {
  const _AvatarCropGuidePainter({required this.borderColor});

  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final guide = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..strokeWidth = 1;
    final thirdW = size.width / 3;
    final thirdH = size.height / 3;
    canvas.drawLine(Offset(thirdW, 0), Offset(thirdW, size.height), guide);
    canvas.drawLine(
      Offset(thirdW * 2, 0),
      Offset(thirdW * 2, size.height),
      guide,
    );
    canvas.drawLine(Offset(0, thirdH), Offset(size.width, thirdH), guide);
    canvas.drawLine(
      Offset(0, thirdH * 2),
      Offset(size.width, thirdH * 2),
      guide,
    );
    final rim = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(14),
      ).deflate(1),
      rim,
    );
  }

  @override
  bool shouldRepaint(covariant _AvatarCropGuidePainter oldDelegate) =>
      oldDelegate.borderColor != borderColor;
}
