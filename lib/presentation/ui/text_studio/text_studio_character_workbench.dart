import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../core/utils/localization_extension.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import 'text_studio_contract.dart';
import 'text_studio_visual_stage.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_slider.dart';
import 'rp_controls.dart';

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
/// - 优先渲染本地图片 或默认立绘胸像同步（支持头身分离 1:1 叠层 + 焦点缩放）；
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
    final bodyProvider = (resolved.bodyRef != null && imageResolver != null)
        ? imageResolver!('', resolved.bodyRef!)
        : null;
    final headProvider = (resolved.headRef != null && imageResolver != null)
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
        final zoom = resolved.focusZoom.clamp(1.0, 3.0);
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
  const TextStageCheckerboard({super.key, this.cellSize = 10, this.child});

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
    this.creating = false,
    required this.activeStory,
    required this.actions,
    this.imageResolver,
    required this.onBack,
  });

  final TextPersona persona;
  final bool creating;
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
  static const _tonePresets = <(String, Color?)>[
    ('', null),
    ('#38BDF8', Color(0xFF38BDF8)),
    ('#D4B475', Color(0xFFD4B475)),
    ('#E5484D', Color(0xFFE5484D)),
    ('#3DD68C', Color(0xFF3DD68C)),
    ('#9E8CFC', Color(0xFF9E8CFC)),
  ];

  late TextPersona _draft;
  late TextEditingController _nameCtrl;
  late TextEditingController _stageIdCtrl;
  late TextEditingController _summaryCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _speechCtrl;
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
  bool _darkPreviewBg = true;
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
    _stageIdCtrl = TextEditingController(text: p.stageEntity?.id ?? '');
    _summaryCtrl = TextEditingController(text: p.summary);
    _descCtrl = TextEditingController(text: p.description);
    _speechCtrl = TextEditingController(text: p.speechStyle);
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
    _speechCtrl.dispose();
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
          defaultPoseId: s.defaultPoseId == cur.id
              ? _selPoseId
              : s.defaultPoseId,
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
    try {
      final fileName = await fn(_draft.id);
      if (!mounted || fileName == null) return;
      _uploadedSessionFiles.add(fileName);
      await _openAvatarCropper(
        _draft.copyWith(
          avatarPath: fileName,
          avatarSource: TextPersonaAvatarSource.custom,
          resetAvatarCrop: true,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAvatarCropper([TextPersona? candidate]) async {
    final person = candidate ?? _draft;
    final provider = _resolvePersonaFile(person.avatarPath);
    if (provider == null) {
      if (candidate != null) setState(() => _draft = candidate);
      return;
    }
    final crop =
        await showStudioDialog<({double zoom, double offsetX, double offsetY})>(
          context: context,
          builder: (_) => _PersonaAvatarCropDialog(
            personaName: person.name,
            image: provider,
            initialZoom: person.avatarZoom,
            initialOffsetX: person.avatarOffsetX,
            initialOffsetY: person.avatarOffsetY,
          ),
        );
    if (crop == null || !mounted) return;
    setState(
      () => _draft = person.copyWith(
        avatarZoom: crop.zoom,
        avatarOffsetX: crop.offsetX,
        avatarOffsetY: crop.offsetY,
      ),
    );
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
        final label = st.poses.isEmpty
            ? context.l10n.rolePose
            : '${context.l10n.rolePose} $nextIdx';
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
        final caption = isLayered
            ? context.l10n.roleFace
            : context.l10n.roleLook;
        final label = st.variants.isEmpty
            ? (_draft.isEntity
                  ? context.l10n.common_default
                  : context.l10n.roleCalm)
            : '$caption $nextIdx';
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
    if (pose == null ||
        head == null ||
        !pose.headOverrides.containsKey(head.id)) {
      return;
    }
    _updateStage(
      (s) => s.copyWith(
        poses: List.unmodifiable([
          for (final p in s.poses)
            p.id == pose.id
                ? p.copyWith(
                    headOverrides: Map.unmodifiable(
                      Map<String, String>.from(p.headOverrides)
                        ..remove(head.id),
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
    final hasCustomStageMeta = st != null || rawStageId.isNotEmpty;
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
    final clearAvatar = effectiveAvatarSource != TextPersonaAvatarSource.custom;
    return _draft.copyWith(
      name: cleanName,
      summary: _summaryCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      speechStyle: _speechCtrl.text.trim(),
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
    if (fileName == null ||
        fileName.trim().isEmpty ||
        widget.imageResolver == null) {
      return null;
    }
    return widget.imageResolver!(
      '',
      TextPersona.makeAssetRef(_draft.id, fileName),
    );
  }

  Widget _toolbar() {
    final c = context.ui, l = context.l10n;
    final items = [
      if (!widget.creating)
        ...castActions(context, widget.actions, _draft, widget.activeStory),
      if (!widget.creating && widget.actions.onExportPersonaBundle != null)
        UiMenuItem(
          label: l.rolePack,
          glyph: UiGlyphs.upload,
          onTap: () {
            widget.actions.onUpdatePersona?.call(_buildFinalDraft());
            widget.actions.onExportPersonaBundle!(_draft.id);
          },
        ),
    ];
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: LayoutBuilder(
        builder: (ctx, box) {
          final compact =
              box.maxWidth < 810 || MediaQuery.textScalerOf(ctx).scale(12) > 16;
          final pad = compact ? 10.0 : 18.0;
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              spacing: 8,
              children: [
                UiBtn(
                  key: const Key('character-workbench-back'),
                  tone: UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  tooltip: l.wlBack,
                  onTap: _cancelAndBack,
                  children: [
                    const UiGlyph(UiGlyphs.arrowLeft, size: 14),
                    if (!compact) Text(l.wlBack),
                  ],
                ),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: _nameCtrl,
                    builder: (_, name, _) => Text(
                      name.text.trim().isEmpty
                          ? (widget.creating
                                ? l.gwShelfCastNew
                                : widget.persona.name)
                          : name.text.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        14,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                ),
                if (!compact)
                  for (final item in items) castButton(context, item)
                else if (items.isNotEmpty)
                  UiAnchoredMenu(
                    items: items,
                    trigger: (open) => UiIconBox(
                      key: const Key('role-actions'),
                      glyph: UiGlyphs.more,
                      tooltip: l.gwShelfIcon,
                      onTap: open,
                    ),
                  ),
                UiBtn(
                  key: const Key('character-workbench-save'),
                  size: UiBtnSize.small,
                  tone: UiBtnTone.solid,
                  onTap: _busy || _nameCtrl.text.trim().isEmpty
                      ? null
                      : _saveAndClose,
                  children: [Text(l.common_save)],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      key: Key('character-workbench-${_draft.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(),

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
                          _leftPaneRatio = ((leftW + d.delta.dx) / totalW)
                              .clamp(0.28, 0.72);
                        });
                      },
                      onHorizontalDragEnd: (_) =>
                          setState(() => _splitterDragging = false),
                      onDoubleTap: () => setState(() => _leftPaneRatio = 0.46),
                      child: Tooltip(
                        message: context.l10n.roleResize,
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
    final l = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: UiSegmented<_LeftTab>(
            values: _LeftTab.values,
            selected: _leftTab,
            labelOf: (v) =>
                v == _LeftTab.profile ? l.roleIdentity : l.roleStage,
            onChanged: (v) => setState(() => _leftTab = v),
          ),
        ),

        if (_leftTab == _LeftTab.profile) ...[
          Row(
            spacing: 16,
            children: [
              TextPersonaAvatar(
                persona: _draft,
                imageResolver: widget.imageResolver,
                size: 84,
                radius: 12,
                borderColor: c.border,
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
                    Text(
                      l.rolePicture,
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w600,
                        color: c.muted,
                      ),
                    ),

                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        UiBtn(
                          key: const Key('workbench-upload-avatar'),
                          size: UiBtnSize.small,

                          onTap: _busy ? null : _pickAvatar,
                          children: [Text(l.roleChangePicture)],
                        ),
                        if (_draft.resolvedAvatarSource ==
                            TextPersonaAvatarSource.custom)
                          UiBtn(
                            key: const Key('workbench-adjust-avatar-crop'),
                            size: UiBtnSize.small,
                            onTap: _openAvatarCropper,
                            children: [Text(l.roleReframe)],
                          ),
                        if (_draft.resolvedAvatarSource !=
                                TextPersonaAvatarSource.sprite &&
                            _draft.hasStageAssets)
                          UiBtn(
                            key: const Key('workbench-crop-avatar-from-sprite'),
                            size: UiBtnSize.small,
                            onTap: () => setState(() {
                              _draft = _draft.copyWith(
                                clearAvatarPath: true,
                                resetAvatarCrop: true,
                                avatarSource: TextPersonaAvatarSource.sprite,
                              );
                            }),
                            children: [Text(l.roleFromSprite)],
                          ),
                        if (_draft.resolvedAvatarSource !=
                            TextPersonaAvatarSource.none)
                          UiBtn(
                            key: const Key('workbench-clear-avatar'),
                            size: UiBtnSize.small,
                            onTap: () => setState(() {
                              _draft = _draft.copyWith(
                                clearAvatarPath: true,
                                resetAvatarCrop: true,
                                avatarSource: TextPersonaAvatarSource.none,
                              );
                            }),
                            children: [Text(l.roleInitial)],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),

          // 名称 + 舞台 ID
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: _LabeledField(
                  label: l.rpStageLabel,
                  child: StudioTextField(
                    key: const Key('workbench-name-field'),
                    controller: _nameCtrl,
                    hint: l.roleLabel,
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
                  label: l.roleStageId,
                  child: StudioTextField(
                    key: const Key('workbench-stage-id-field'),
                    controller: _stageIdCtrl,
                    hint: l.roleAuto,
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

          _LabeledField(
            label: l.roleKind,
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                UiSegmented<TextPersonaKind>(
                  values: TextPersonaKind.values,
                  selected: _draft.kind,
                  labelOf: (v) => v == TextPersonaKind.character
                      ? l.roleCharacter
                      : l.roleProps,
                  onChanged: (kind) => setState(() {
                    final actor = kind == TextPersonaKind.character;
                    final stage = _draft.stageEntity;
                    _draft = _draft.copyWith(
                      kind: kind,
                      isDefault: actor && _draft.isDefault,
                      stageEntity: stage?.copyWith(
                        kind: actor
                            ? TextStageEntityKind.person
                            : stage.kind == TextStageEntityKind.giant
                            ? TextStageEntityKind.giant
                            : TextStageEntityKind.prop,
                      ),
                    );
                  }),
                ),
                if (!_draft.isEntity)
                  Semantics(
                    checked: _draft.isDefault,
                    child: UiBtn(
                      tone: UiBtnTone.ghost,
                      size: UiBtnSize.small,
                      onTap: () => setState(
                        () => _draft = _draft.copyWith(
                          isDefault: !_draft.isDefault,
                        ),
                      ),
                      children: [
                        UiCheckBox(value: _draft.isDefault),
                        Text(l.roleNewDefault),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          _LabeledField(
            label: l.roleShort,

            child: StudioTextField(
              controller: _summaryCtrl,
              hint: l.roleBriefHint,
            ),
          ),

          _LabeledField(
            label: l.roleProfile,
            hint: '${estimateTextTokens(_descCtrl.text)} tok',
            child: StudioTextField(
              controller: _descCtrl,
              hint: l.roleProfileHint,
              maxLines: 6,
              onChanged: (_) => setState(() {}),
            ),
          ),

          _LabeledField(
            label: context.l10n.gwRoleVoice,
            child: StudioTextField(
              controller: _speechCtrl,
              minLines: 1,
              maxLines: 4,
            ),
          ),
          if (!_draft.isEntity)
            _LabeledField(
              label: l.rolePOV,
              hint: l.rolePOVHint,
              child: StudioTextField(
                controller: _povCtrl,
                hint: l.rolePOVExample,
                maxLines: 2,
              ),
            ),
        ] else ...[
          // Tab 2: 舞台与对白
          _LabeledField(
            label: l.roleColor,

            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in _tonePresets)
                  Semantics(
                    button: true,
                    selected: _draft.sayTone == preset.$1,
                    label: preset.$1.isEmpty ? l.roleAuto : preset.$1,
                    child: UiPressable(
                      onTap: () => setState(
                        () => _draft = _draft.copyWith(sayTone: preset.$1),
                      ),
                      builder: (ctx, hover) => Container(
                        width: 30,
                        height: 30,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _draft.sayTone == preset.$1
                                ? c.ink
                                : hover
                                ? c.strong
                                : Colors.transparent,
                          ),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: preset.$2 ?? c.control,
                          ),
                          child: preset.$2 == null
                              ? UiGlyph(
                                  UiGlyphs.refresh,
                                  size: 12,
                                  color: c.muted,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          _LabeledField(
            label: l.roleNameplate,

            child: StudioTextField(
              controller: _subHintCtrl,
              hint: l.roleNameplateHint,
            ),
          ),

          _LabeledField(
            label: l.roleFixedArt,
            child: StudioTextField(
              controller: _visualPromptCtrl,
              hint: l.roleFixedHint,
              maxLines: 3,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRightStagePane(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final st = _draft.stageEntity;
    final layered = st?.layered == true;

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

    final comboLabel = layered
        ? '${activePose?.id ?? "–"} × ${activeHead?.id ?? "–"}'
        : (activeFlat?.id ?? '–');

    final effectivePreviewEntity = _buildFinalDraft().toEffectiveStageEntity();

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
                child: Wrap(
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Text(
                      l.rolePreview,
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    if (st?.hasAnyAssets == true) ...[
                      Text(
                        comboLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.mono(11, color: c.muted),
                      ),
                      UiSegmented<bool>(
                        values: const [true, false],
                        selected: _darkPreviewBg,
                        labelOf: (dark) =>
                            dark ? l.roleBackDark : l.roleBackClear,
                        onChanged: (value) =>
                            setState(() => _darkPreviewBg = value),
                      ),

                      UiBtn(
                        size: UiBtnSize.small,
                        tone: _showBustPreview
                            ? UiBtnTone.normal
                            : UiBtnTone.ghost,
                        onTap: () => setState(
                          () => _showBustPreview = !_showBustPreview,
                        ),
                        children: [Text(l.roleBust)],
                      ),
                    ],
                  ],
                ),
              ),

              // 实时叠层预览画布
              SizedBox(
                height: bodyImg == null ? 168 : 278,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (bodyImg == null)
                      ColoredBox(color: c.control)
                    else if (_darkPreviewBg)
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment(0, 0.05),
                            radius: 0.82,
                            colors: [
                              Color(0xFF3C3944),
                              Color(0xFF202029),
                              Color(0xFF101116),
                            ],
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
                          child: SizedBox(
                            width: _draft.isEntity ? 160 : 220,
                            height: _draft.isEntity ? 160 : 246,
                            child: StagePortraitPreview(
                              entity: st!,
                              body: bodyImg,
                              head: headImg,
                            ),
                          ),
                        ),
                      )
                    else
                      Center(
                        child: widget.actions.onImportPersonaStageImage == null
                            ? Text(
                                l.roleNoArt,
                                style: UiText.sans(12, color: c.muted),
                              )
                            : UiBtn(
                                key: const Key('role-import-art'),
                                onTap: _busy
                                    ? null
                                    : () => _importSprite(
                                        layered
                                            ? _NoteScope.pose
                                            : _NoteScope.flat,
                                      ),
                                children: [
                                  const UiGlyph(UiGlyphs.image, size: 14),
                                  Text(l.roleImport),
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
                                  : StagePortraitPreview(
                                      entity: st!,
                                      body: bodyImg,
                                      head: headImg,
                                      bust: true,
                                    ),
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
                                l.rolePreviewAvatar,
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
              if (st?.hasAnyAssets == true)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.bg,
                    border: Border(top: BorderSide(color: c.border)),
                  ),
                  child: StageFraming(entity: st!, update: _updateStage),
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
              Wrap(
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    l.roleVariants,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  if (st != null && st.hasAnyAssets)
                    Text(
                      layered
                          ? l.roleStacked(st.poses.length, st.variants.length)
                          : l.roleFlatCount(st.variants.length),
                      style: UiText.mono(11, color: c.muted),
                    ),
                  UiSegmented<bool>(
                    values: const [true, false],
                    selected: layered,
                    labelOf: (isLayered) =>
                        isLayered ? l.roleLayers : l.roleFlats,
                    onChanged: (value) {
                      _updateStage((s) => s.copyWith(layered: value));
                      _noteScope = value ? _NoteScope.head : _NoteScope.flat;
                      _syncVariantNoteControllers();
                    },
                  ),
                ],
              ),

              if (layered) ...[
                // 身体姿态行
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 7,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 5,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          l.roleBodyLayers,
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: c.muted,
                          ),
                        ),

                        Text(
                          l.roleKeepCanvas,
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p
                            in st?.poses ?? const <TextStagePoseLayer>[])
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
                          label: l.roleAddPose,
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
                    Wrap(
                      spacing: 10,
                      runSpacing: 5,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          l.roleFaceLayers,
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: c.muted,
                          ),
                        ),

                        Text(
                          l.roleFaceHint,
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
                          label: l.roleAddFace,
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
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 4,
                      spacing: 12,
                      children: [
                        Text(
                          l.roleTrim,
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: c.muted,
                          ),
                        ),
                        Text(
                          l.roleEditCue,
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
                          label: l.roleAddArt,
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
                        spacing: 10,
                        children: [
                          Text(
                            layered
                                ? _noteScope == _NoteScope.pose
                                      ? l.rolePose
                                      : l.roleFace
                                : l.roleFlats,
                            style: UiText.sans(11.5, color: c.muted),
                          ),
                          Expanded(
                            child: Text(
                              _varLabelCtrl.text.trim().isEmpty
                                  ? _varKeyCtrl.text
                                  : _varLabelCtrl.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                12,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ),
                          UiIconBox(
                            glyph: UiGlyphs.trash,
                            tooltip: l.common_delete,
                            size: 26,
                            color: c.muted,
                            onTap: _deleteActiveVariant,
                          ),
                        ],
                      ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (layered &&
                              _noteScope == _NoteScope.head &&
                              activePose != null &&
                              activeHead != null) ...[
                            UiBtn(
                              size: UiBtnSize.small,
                              onTap: _busy ? null : _importPoseHeadOverride,
                              children: [
                                Text(
                                  activePose.headOverrides.containsKey(
                                        activeHead.id,
                                      )
                                      ? l.roleReplaceHead
                                      : l.roleAddHead,
                                ),
                              ],
                            ),
                            if (activePose.headOverrides.containsKey(
                              activeHead.id,
                            ))
                              UiBtn(
                                size: UiBtnSize.small,
                                onTap: _clearPoseHeadOverride,
                                children: [Text(l.roleClearHead)],
                              ),
                          ],
                          UiBtn(
                            size: UiBtnSize.small,
                            onTap: () {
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
                            children: [Text(l.settings_setAsDefault)],
                          ),
                        ],
                      ),
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: _LabeledField(
                              label: l.roleStateKey,
                              child: StudioTextField(
                                controller: _varKeyCtrl,
                                hint: 'calm',
                                onChanged: (v) =>
                                    _applyActiveVariantEdit(id: v),
                              ),
                            ),
                          ),
                          Expanded(
                            child: _LabeledField(
                              label: l.roleLabel,
                              child: StudioTextField(
                                controller: _varLabelCtrl,
                                hint: l.roleCalm,
                                onChanged: (v) =>
                                    _applyActiveVariantEdit(label: v),
                              ),
                            ),
                          ),
                        ],
                      ),
                      _LabeledField(
                        label: l.roleWhen,
                        child: StudioTextField(
                          controller: _varNoteCtrl,
                          hint: l.roleWhenHint,
                          onChanged: (v) => _applyActiveVariantEdit(note: v),
                        ),
                      ),
                    ],
                  ),
                ),

              if (effectivePreviewEntity != null)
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
                          text: '${l.roleCue}   ',
                          style: UiText.mono(
                            10.5,
                            weight: FontWeight.w600,
                            color: CharacterLibraryTone.castFg(c),
                          ),
                        ),
                        TextSpan(
                          text: effectivePreviewEntity.toCompactPromptLine(),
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

/// The library and the editor toggle the same cast in the active story.
List<UiMenuItem> castActions(
  BuildContext context,
  TextStudioActions actions,
  TextPersona person,
  TextStory? story,
) {
  if (story == null || !story.isThirdPartyEngine) return const [];
  final l = context.l10n;
  final lead = story.personaId == person.id;
  final inCast = story.mountedPersonaIds.contains(person.id);
  return [
    if (!person.isEntity && actions.onBindStoryPersona != null)
      UiMenuItem(
        label: lead ? l.rpCurrentLead : l.roleSetLead,
        glyph: UiGlyphs.user,
        checked: lead,
        onTap: () =>
            actions.onBindStoryPersona!(story.id, lead ? null : person.id),
      ),
    if (!lead && actions.onToggleStoryMountedPersona != null)
      UiMenuItem(
        label: inCast
            ? (person.isEntity ? l.gwWorldLinked : l.roleJoined)
            : l.roleJoin,
        glyph: UiGlyphs.plus,
        checked: inCast,
        onTap: () => actions.onToggleStoryMountedPersona!(story.id, person.id),
      ),
  ];
}

Widget castButton(BuildContext context, UiMenuItem action) {
  final c = context.ui;
  return UiBtn(
    tone: UiBtnTone.ghost,
    size: UiBtnSize.small,
    onTap: action.onTap,
    tooltip: action.glyph == UiGlyphs.user ? "${action.label} {{user}}" : null,
    color: !action.checked
        ? c.muted
        : action.glyph == UiGlyphs.user
        ? CharacterLibraryTone.leadFg(c)
        : CharacterLibraryTone.castFg(c),
    children: [
      UiGlyph(action.checked ? UiGlyphs.check : action.glyph!, size: 13),
      Text(action.label),
    ],
  );
}

String roleSlotName(BuildContext context, TextStageSlot slot) {
  final l = context.l10n;
  return switch (slot) {
    TextStageSlot.lt => l.roleAnchorLT,
    TextStageSlot.lm => l.roleAnchorLM,
    TextStageSlot.lb => l.roleAnchorLB,
    TextStageSlot.rt => l.roleAnchorRT,
    TextStageSlot.rm => l.roleAnchorRM,
    TextStageSlot.rb => l.roleAnchorRB,
    TextStageSlot.center => l.roleAnchorMid,
  };
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({required this.label, this.hint, required this.child});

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
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  hint!,
                  textAlign: TextAlign.end,
                  style: UiText.sans(10.5, color: c.faint),
                ),
              ),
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
      width: 148,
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
            message: isSel
                ? context.l10n.roleClearSlot
                : '${context.l10n.settings_setAsDefault} · ${roleSlotName(context, slot)}',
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
                  roleSlotName(context, slot),
                  maxLines: 1,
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

/// Uses one transform for the body and the matching expression layer.
class StagePortraitPreview extends StatelessWidget {
  const StagePortraitPreview({
    super.key,
    required this.entity,
    required this.body,
    this.head,
    this.bust = false,
  });
  final TextStageEntity entity;
  final ImageProvider body;
  final ImageProvider? head;
  final bool bust;
  @override
  Widget build(BuildContext context) {
    final actor = entity.kind == TextStageEntityKind.person;
    final align = bust
        ? Alignment(0, entity.focusY.clamp(0.0, .85).toDouble() * 2 - 1)
        : actor
        ? Alignment.bottomCenter
        : Alignment.center;
    final scale = bust ? entity.focusZoom : entity.defaultScale;
    return Transform(
      alignment: align,
      transform: Matrix4.diagonal3Values(
        entity.defaultFlip ? -scale : scale,
        scale,
        1,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final image in [body, ?head])
            Image(
              image: image,
              fit: bust ? BoxFit.cover : BoxFit.contain,
              alignment: align,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => Center(
                child: UiGlyph(
                  UiGlyphs.picture,
                  color: context.ui.faint,
                  size: 20,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shared by library portraits and story-local artwork.
class StageFraming extends StatelessWidget {
  const StageFraming({super.key, required this.entity, required this.update});
  final TextStageEntity entity;
  final ValueChanged<TextStageEntity Function(TextStageEntity)> update;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final isProp = entity.kind != TextStageEntityKind.person;
    return LayoutBuilder(
      builder: (context, box) {
        final anchors = Column(
          spacing: 5,
          children: [
            Text(
              '${l.roleSlots} · ${entity.defaultSlot == null ? l.roleAuto : roleSlotName(context, entity.defaultSlot!)}',
              style: UiText.sans(10.5, color: c.faint),
            ),
            _SlotMatrixPicker(
              selected: entity.defaultSlot,
              onSelected: (slot) => update(
                (s) => slot == null
                    ? s.copyWith(clearDefaultSlot: true)
                    : s.copyWith(defaultSlot: slot),
              ),
            ),
          ],
        );
        final sliders = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            RpAdjust(
              label: l.roleArtSize,
              suffix: '${entity.defaultScale.toStringAsFixed(2)}x',
              value: entity.defaultScale,
              min: 0.4,
              max: 2.4,
              onChanged: (v) => update((s) => s.copyWith(defaultScale: v)),
            ),
            if (!isProp) ...[
              RpAdjust(
                label: l.roleBustFocus,
                suffix: '${(entity.focusY * 100).round()}%',
                value: entity.focusY,
                min: 0.0,
                max: 0.85,
                onChanged: (v) => update((s) => s.copyWith(focusY: v)),
              ),
              RpAdjust(
                label: l.roleBustZoom,
                suffix: '${entity.focusZoom.toStringAsFixed(2)}x',
                value: entity.focusZoom,
                min: 1.0,
                max: 3.0,
                onChanged: (v) => update((s) => s.copyWith(focusZoom: v)),
              ),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                UiBtn(
                  size: UiBtnSize.small,
                  tone: entity.defaultFlip ? UiBtnTone.solid : UiBtnTone.normal,
                  onTap: () =>
                      update((s) => s.copyWith(defaultFlip: !s.defaultFlip)),
                  children: [
                    UiGlyph(
                      'M12 3v18M9 5L2 18h7zM15 5l7 13h-7z',
                      size: 13.5,
                      color: entity.defaultFlip ? null : c.muted,
                    ),
                    Text(entity.defaultFlip ? l.roleFlipped : l.roleFlip),
                  ],
                ),
                if (isProp)
                  UiSegmented<TextStageEntityKind>(
                    values: const [
                      TextStageEntityKind.prop,
                      TextStageEntityKind.giant,
                    ],
                    selected: entity.kind,
                    labelOf: (kind) => kind == TextStageEntityKind.giant
                        ? l.roleGiant
                        : l.roleProp,
                    onChanged: (kind) => update((s) => s.copyWith(kind: kind)),
                  ),
              ],
            ),
          ],
        );
        return box.maxWidth < 460 ||
                MediaQuery.textScalerOf(context).scale(12) > 13.5
            ? Column(spacing: 14, children: [anchors, sliders])
            : Row(
                spacing: 22,
                children: [
                  anchors,
                  Expanded(child: sliders),
                ],
              );
      },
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
                          context.l10n.common_default,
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
                          context.l10n.roleOwn,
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
            UiGlyph(UiGlyphs.plus, size: 18, color: c.muted),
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
    return StudioDialogFrame(
      key: const Key('persona-avatar-crop-dialog'),
      width: 460,
      title: '${context.l10n.roleCrop} · ${widget.personaName}',
      subtitle: context.l10n.roleCropHint,
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 12,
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
                            _zoom = (_zoom - event.scrollDelta.dy / 520).clamp(
                              1.0,
                              3.2,
                            );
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
                        Text(
                          context.l10n.roleCardAvatar,
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      ],
                    ),
                    Column(
                      spacing: 4,
                      children: [
                        _buildCroppedPreview(38, 8),
                        Text(
                          context.l10n.roleSmallAvatar,
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Text(
                  context.l10n.imageViewer_helpZoom,
                  style: UiText.sans(11.5, color: c.muted),
                ),
                Expanded(
                  child: UiSlider(
                    key: const Key('persona-avatar-crop-zoom-slider'),
                    value: (_zoom - 1) / 2.2,
                    divisions: 220,
                    onChanged: (v) => setState(() => _zoom = 1.0 + 2.2 * v),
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
                UiBtn(
                  size: UiBtnSize.small,
                  onTap: () => setState(() {
                    _zoom = 1.0;
                    _offsetX = 0.0;
                    _offsetY = 0.0;
                  }),
                  children: [Text(context.l10n.common_reset)],
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        StudioDialogBtn(
          label: context.l10n.common_cancel,
          onPressed: () => Navigator.pop(context),
        ),
        StudioDialogBtn(
          key: const Key('persona-avatar-crop-apply'),
          label: context.l10n.roleUseCrop,
          tone: StudioDialogBtnTone.primary,
          onPressed: () => Navigator.pop(context, (
            zoom: _zoom,
            offsetX: _offsetX,
            offsetY: _offsetY,
          )),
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
