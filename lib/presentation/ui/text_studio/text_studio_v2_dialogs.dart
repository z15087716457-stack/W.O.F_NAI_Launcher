import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_text.dart';
import 'text_studio_widgets.dart';

String lorebookCategoryLabel(String cat) {
  final norm = LorebookCategories.normalize(cat);
  return norm.isEmpty ? '未分类' : norm;
}

String lorebookTriggerModeLabel(LorebookTriggerMode mode) => switch (mode) {
  LorebookTriggerMode.keyword => '关键词',
  LorebookTriggerMode.constant => '常驻',
  LorebookTriggerMode.manual => '手动',
};

String lorebookSelectiveLogicLabel(LorebookSelectiveLogic logic) =>
    switch (logic) {
      LorebookSelectiveLogic.andAny => '次级任一命中 (AND ANY)',
      LorebookSelectiveLogic.andAll => '次级全部命中 (AND ALL)',
      LorebookSelectiveLogic.notAny => '次级均不命中 (NOT ANY)',
      LorebookSelectiveLogic.notAll => '次级非全命中 (NOT ALL)',
    };

String lorebookHitReasonLabel(LorebookTriggeredItem item) =>
    switch (item.reason) {
      LorebookHitReason.constant => '常驻',
      LorebookHitReason.keyword =>
        item.matchedKey != null && item.matchedKey!.isNotEmpty
            ? '关键词 · ${item.matchedKey}'
            : '关键词',
      LorebookHitReason.sticky => '黏性 · 剩${item.stickyRemaining}轮',
      LorebookHitReason.recursion =>
        item.sourceEntryName != null && item.sourceEntryName!.isNotEmpty
            ? '递归 ← ${item.sourceEntryName}'
            : '递归 L${item.recursionDepth}',
    };

String lorebookSkipReasonLabel(LorebookSkippedItem item) =>
    switch (item.reason) {
      LorebookSkipReason.manual => '手动词条',
      LorebookSkipReason.delayed => '延迟 · 需${item.remainingTurns}段',
      LorebookSkipReason.cooldown => '冷却 · 剩${item.remainingTurns}轮',
      LorebookSkipReason.budget => '超预算跳过',
    };

Color lorebookStatusDotColor(
  UiColors c,
  TextLorebookEntry entry, {
  LorebookTriggeredItem? hit,
  LorebookSkippedItem? skipped,
}) {
  if (!entry.enabled || entry.triggerMode == LorebookTriggerMode.manual) {
    return c.faint;
  }
  if (skipped != null) {
    return skipped.reason == LorebookSkipReason.budget ? c.warn : c.faint;
  }
  if (entry.triggerMode == LorebookTriggerMode.constant) {
    return c.accent;
  }
  if (hit != null) {
    return switch (hit.reason) {
      LorebookHitReason.constant => c.accent,
      LorebookHitReason.keyword => c.ok,
      LorebookHitReason.sticky => c.warn,
      LorebookHitReason.recursion => c.evo,
    };
  }
  return c.strong;
}

/// 独立 StatefulWidget：世界书词条编辑器（支持自由自定义分类；官方 NAI 故事自动收敛为原生字段）。
class TextStudioLorebookEditorDialog extends StatefulWidget {
  const TextStudioLorebookEditorDialog({
    super.key,
    this.initialEntry,
    this.defaultStoryId,
    this.defaultGroupId,
    this.availableCategories = LorebookCategories.defaultCategories,
    this.isOfficialNai = false,
    this.onConvertToPersona,
  });

  final TextLorebookEntry? initialEntry;
  final String? defaultStoryId;
  final String? defaultGroupId;
  final List<String> availableCategories;
  final bool isOfficialNai;
  final VoidCallback? onConvertToPersona;

  @override
  State<TextStudioLorebookEditorDialog> createState() =>
      _TextStudioLorebookEditorDialogState();
}

class _TextStudioLorebookEditorDialogState
    extends State<TextStudioLorebookEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _keysCtrl;
  late final TextEditingController _secondaryKeysCtrl;
  late final TextEditingController _contentCtrl;
  late final TextEditingController _priorityCtrl;
  late final TextEditingController _stickyCtrl;
  late final TextEditingController _cooldownCtrl;
  late final TextEditingController _delayCtrl;
  late final TextEditingController _newCategoryCtrl;

  late String _category;
  late List<String> _categories;
  bool _addingCategory = false;
  late LorebookTriggerMode _triggerMode;
  late LorebookSelectiveLogic _selectiveLogic;
  late bool _enabled;
  late bool _caseSensitive;
  late bool _matchWholeWords;
  late bool _useRegex;
  late bool _excludeRecursion;
  late bool _preventRecursion;
  late bool _delayUntilRecursion;
  bool? _highlightInProse;
  late bool _advancedExpanded;

  @override
  void initState() {
    super.initState();
    final e = widget.initialEntry;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _keysCtrl = TextEditingController(text: e?.keys.join(', ') ?? '');
    _secondaryKeysCtrl = TextEditingController(
      text: e?.secondaryKeys.join(', ') ?? '',
    );
    _contentCtrl = TextEditingController(text: e?.content ?? '');
    _priorityCtrl = TextEditingController(text: '${e?.priority ?? 100}');
    _stickyCtrl = TextEditingController(text: '${e?.sticky ?? 0}');
    _cooldownCtrl = TextEditingController(text: '${e?.cooldown ?? 0}');
    _delayCtrl = TextEditingController(text: '${e?.delay ?? 0}');
    _newCategoryCtrl = TextEditingController();

    _category = LorebookCategories.normalize(e?.category);
    _categories = [
      ...LorebookCategories.normalizeList(widget.availableCategories),
      if (_category.isNotEmpty &&
          !widget.availableCategories.contains(_category))
        _category,
    ];
    final initialMode = e?.triggerMode ?? LorebookTriggerMode.keyword;
    _triggerMode =
        widget.isOfficialNai && initialMode == LorebookTriggerMode.manual
        ? LorebookTriggerMode.keyword
        : initialMode;
    _selectiveLogic = e?.selectiveLogic ?? LorebookSelectiveLogic.andAny;
    _enabled = e?.enabled ?? true;
    _caseSensitive = e?.caseSensitive ?? false;
    _matchWholeWords = e?.matchWholeWords ?? false;
    _useRegex = e?.useRegex ?? false;
    _excludeRecursion = e?.excludeRecursion ?? false;
    _preventRecursion = e?.preventRecursion ?? false;
    _delayUntilRecursion = e?.delayUntilRecursion ?? false;
    _highlightInProse = e?.highlightInProse;
    _advancedExpanded = e?.hasAdvancedTriggers ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _keysCtrl.dispose();
    _secondaryKeysCtrl.dispose();
    _contentCtrl.dispose();
    _priorityCtrl.dispose();
    _stickyCtrl.dispose();
    _cooldownCtrl.dispose();
    _delayCtrl.dispose();
    _newCategoryCtrl.dispose();
    super.dispose();
  }

  void _commitNewCategory() {
    final norm = LorebookCategories.normalize(_newCategoryCtrl.text);
    if (norm.isEmpty) {
      setState(() {
        _addingCategory = false;
        _newCategoryCtrl.clear();
      });
      return;
    }
    setState(() {
      if (!_categories.contains(norm)) {
        _categories = [..._categories, norm];
      }
      _category = norm;
      _addingCategory = false;
      _newCategoryCtrl.clear();
    });
  }

  List<String> _splitKeys(String raw) => raw
      .split(RegExp(r'[,，\n]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList(growable: false);

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final e = widget.initialEntry;
    final result = TextLorebookEntry(
      id: e?.id ?? '',
      name: name,
      keys: List.unmodifiable(_splitKeys(_keysCtrl.text)),
      content: _contentCtrl.text.trim(),
      enabled: _enabled,
      storyId: e != null ? e.storyId : widget.defaultStoryId,
      groupId: e != null ? e.groupId : widget.defaultGroupId,
      category: _category,
      triggerMode: _triggerMode,
      secondaryKeys: List.unmodifiable(_splitKeys(_secondaryKeysCtrl.text)),
      selectiveLogic: _selectiveLogic,
      caseSensitive: _caseSensitive,
      matchWholeWords: _matchWholeWords,
      useRegex: _useRegex,
      priority: int.tryParse(_priorityCtrl.text.trim()) ?? 100,
      sticky: (int.tryParse(_stickyCtrl.text.trim()) ?? 0).clamp(0, 99),
      cooldown: (int.tryParse(_cooldownCtrl.text.trim()) ?? 0).clamp(0, 99),
      delay: (int.tryParse(_delayCtrl.text.trim()) ?? 0).clamp(0, 999),
      excludeRecursion: _excludeRecursion,
      preventRecursion: _preventRecursion,
      delayUntilRecursion: _delayUntilRecursion,
      highlightInProse: _highlightInProse,
    );
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final isEdit = widget.initialEntry != null;
    final contentTok = estimateTextTokens(_contentCtrl.text);

    return Dialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      isEdit ? l.textStudio_edit : l.textStudio_addEntry,
                      style: UiText.sans(
                        14.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                  Text('$contentTok tok', style: UiText.mono(11, color: c.faint)),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () => setState(() => _enabled = !_enabled),
                    child: UiSwitch(value: _enabled),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, size: 17, color: c.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 11,
                  children: [
                    // 名称 + 触发模式
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 10,
                      children: [
                        Expanded(
                          flex: 3,
                          child: _DialogFieldBlock(
                            label: l.textStudio_loreName,
                            child: TextStudioInputField(
                              controller: _nameCtrl,
                              autofocus: !isEdit,
                              hint: '例如：苍羽澪 / 汐见町 / 钟楼异象',
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: _DialogFieldBlock(
                            label: '触发模式',
                            child: _InlineSegment<LorebookTriggerMode>(
                              value: _triggerMode,
                              items: widget.isOfficialNai
                                  ? const [
                                      (LorebookTriggerMode.keyword, '关键词'),
                                      (LorebookTriggerMode.constant, '常驻'),
                                    ]
                                  : const [
                                      (LorebookTriggerMode.keyword, '关键词'),
                                      (LorebookTriggerMode.constant, '常驻'),
                                      (LorebookTriggerMode.manual, '手动'),
                                    ],
                              onChanged: (v) =>
                                  setState(() => _triggerMode = v),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // 自由自定义分类标签
                    _DialogFieldBlock(
                      label: '设定分类',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _SelectablePill(
                                label: '未分类',
                                selected: _category.isEmpty,
                                onTap: () => setState(
                                  () => _category =
                                      LorebookCategories.uncategorized,
                                ),
                              ),
                              for (final cat in _categories)
                                _SelectablePill(
                                  label: cat,
                                  selected: _category == cat,
                                  onTap: () => setState(() => _category = cat),
                                ),
                              _SelectablePill(
                                label: '+ 新分类',
                                selected: _addingCategory,
                                onTap: () => setState(
                                  () => _addingCategory = !_addingCategory,
                                ),
                              ),
                            ],
                          ),
                          if (_addingCategory)
                            Row(
                              spacing: 6,
                              children: [
                                Expanded(
                                  child: TextStudioInputField(
                                    key: const Key(
                                      'lore-editor-new-category-input',
                                    ),
                                    controller: _newCategoryCtrl,
                                    hint: '例如：PTQ特殊异常 / 宗门功法',
                                    autofocus: true,
                                    onSubmitted: (_) => _commitNewCategory(),
                                  ),
                                ),
                                UiChipButton(
                                  height: 30,
                                  primary: true,
                                  onPressed: _commitNewCategory,
                                  children: const [Text('添加')],
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),

                    // 主触发关键词（修复重复「（逗号分隔）」后缀）
                    if (_triggerMode == LorebookTriggerMode.keyword)
                      _DialogFieldBlock(
                        label: l.textStudio_loreKeys,
                        child: TextStudioInputField(
                          controller: _keysCtrl,
                          hint: _useRegex
                              ? '支持 /pattern/i 正则，如 /钟楼|17:47/i'
                              : '例如：汐见町, 坡道, 商店街',
                        ),
                      ),

                    // 设定正文
                    _DialogFieldBlock(
                      label: widget.isOfficialNai
                          ? l.textStudio_loreContent
                          : '${l.textStudio_loreContent}（支持 {{user}} / {{char}}）',
                      child: TextStudioInputField(
                        controller: _contentCtrl,
                        minLines: 4,
                        maxLines: 9,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),

                    // 高级触发选项（折叠抽屉；官方 NAI 仅展示原生 Lorebook 字段）
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            onTap: () => setState(
                              () => _advancedExpanded = !_advancedExpanded,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _advancedExpanded
                                      ? Icons.keyboard_arrow_down
                                      : Icons.keyboard_arrow_right,
                                  size: 16,
                                  color: c.muted,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    widget.isOfficialNai
                                        ? '高级选项（正则 · 优先级 · 级联激活 · 正文高亮）'
                                        : '高级触发选项（次级词 · 正则 · 递归 · 黏性/冷却/延迟）',
                                    style: UiText.sans(
                                      11.5,
                                      weight: FontWeight.w600,
                                      color: c.ink,
                                    ),
                                  ),
                                ),
                                if (!_advancedExpanded)
                                  Text(
                                    '优先级 ${_priorityCtrl.text}',
                                    style: UiText.mono(10.5, color: c.faint),
                                  ),
                              ],
                            ),
                          ),
                          if (_advancedExpanded) ...[
                            const SizedBox(height: 10),
                            if (!widget.isOfficialNai) ...[
                              _DialogFieldBlock(
                                label: '次级关键词（可选，与主词组合过滤）',
                                child: TextStudioInputField(
                                  controller: _secondaryKeysCtrl,
                                  hint: '留空则仅按主关键词触发',
                                ),
                              ),
                              const SizedBox(height: 8),
                              _DialogFieldBlock(
                                label: '次级词逻辑',
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final logic
                                        in LorebookSelectiveLogic.values)
                                      _SelectablePill(
                                        label: lorebookSelectiveLogicLabel(
                                          logic,
                                        ),
                                        selected: _selectiveLogic == logic,
                                        onTap: () => setState(
                                          () => _selectiveLogic = logic,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _SelectablePill(
                                  label: '正则匹配 (Regex)',
                                  selected: _useRegex,
                                  onTap: () =>
                                      setState(() => _useRegex = !_useRegex),
                                ),
                                _SelectablePill(
                                  label: '英文全词边界',
                                  selected: _matchWholeWords,
                                  onTap: () => setState(
                                    () => _matchWholeWords = !_matchWholeWords,
                                  ),
                                ),
                                _SelectablePill(
                                  label: '区分大小写',
                                  selected: _caseSensitive,
                                  onTap: () => setState(
                                    () => _caseSensitive = !_caseSensitive,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              spacing: 8,
                              children: [
                                Expanded(
                                  child: _DialogFieldBlock(
                                    label: '优先级 (大优先)',
                                    child: TextStudioInputField(
                                      controller: _priorityCtrl,
                                      mono: true,
                                    ),
                                  ),
                                ),
                                if (!widget.isOfficialNai) ...[
                                  Expanded(
                                    child: _DialogFieldBlock(
                                      label: '黏性 (轮)',
                                      child: TextStudioInputField(
                                        controller: _stickyCtrl,
                                        mono: true,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _DialogFieldBlock(
                                      label: '冷却 (轮)',
                                      child: TextStudioInputField(
                                        controller: _cooldownCtrl,
                                        mono: true,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _DialogFieldBlock(
                                      label: '开局延迟 (段)',
                                      child: TextStudioInputField(
                                        controller: _delayCtrl,
                                        mono: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _SelectablePill(
                                  label: '不被递归拉出',
                                  selected: _excludeRecursion,
                                  onTap: () => setState(
                                    () =>
                                        _excludeRecursion = !_excludeRecursion,
                                  ),
                                ),
                                _SelectablePill(
                                  label: '不触发下层递归',
                                  selected: _preventRecursion,
                                  onTap: () => setState(
                                    () =>
                                        _preventRecursion = !_preventRecursion,
                                  ),
                                ),
                                _SelectablePill(
                                  label: '仅限递归触发',
                                  selected: _delayUntilRecursion,
                                  onTap: () => setState(
                                    () => _delayUntilRecursion =
                                        !_delayUntilRecursion,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            _DialogFieldBlock(
                              label: '正文绿线高亮显示',
                              child: _InlineSegment<bool?>(
                                value: _highlightInProse,
                                items: const [
                                  (null, '自动（仅非规则关键词）'),
                                  (true, '始终高亮'),
                                  (false, '隐藏绿线'),
                                ],
                                onChanged: (v) =>
                                    setState(() => _highlightInProse = v),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: c.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Row(
                children: [
                  if (isEdit &&
                      !widget.isOfficialNai &&
                      widget.onConvertToPersona != null)
                    UiChipButton(
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onConvertToPersona!();
                      },
                      children: const [
                        Icon(Icons.person_add_alt_1_outlined, size: 13),
                        Text('转为人设'),
                      ],
                    ),
                  const Spacer(),
                  UiChipButton(
                    onPressed: () => Navigator.pop(context),
                    children: [Text(l.common_cancel)],
                  ),
                  const SizedBox(width: 8),
                  UiChipButton(
                    primary: true,
                    onPressed: _submit,
                    children: [Text(l.common_confirm)],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 独立 StatefulWidget：玩家人设编辑器（Persona）。
class TextStudioPersonaEditorDialog extends StatefulWidget {
  const TextStudioPersonaEditorDialog({super.key, this.initial});

  final TextPersona? initial;

  @override
  State<TextStudioPersonaEditorDialog> createState() =>
      _TextStudioPersonaEditorDialogState();
}

class _TextStudioPersonaEditorDialogState
    extends State<TextStudioPersonaEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _summaryCtrl;
  late final TextEditingController _povCtrl;
  late final TextEditingController _descCtrl;
  late bool _isDefault;

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _summaryCtrl = TextEditingController(text: p?.summary ?? '');
    _povCtrl = TextEditingController(text: p?.povHint ?? '');
    _descCtrl = TextEditingController(text: p?.description ?? '');
    _isDefault = p?.isDefault ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _summaryCtrl.dispose();
    _povCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final now = DateTime.now();
    final p = widget.initial;
    Navigator.pop(
      context,
      TextPersona(
        id: p?.id ?? '',
        name: name,
        summary: _summaryCtrl.text.trim(),
        povHint: _povCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        avatarPath: p?.avatarPath,
        isDefault: _isDefault,
        createdAt: p?.createdAt ?? now,
        updatedAt: now,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final isEdit = widget.initial != null;

    return Dialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 11,
            children: [
              Row(
                children: [
                  Icon(Icons.person_outline_rounded, size: 17, color: c.accent),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      isEdit ? '编辑玩家人设' : '新建玩家人设',
                      style: UiText.sans(
                        14.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, size: 17, color: c.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              _DialogFieldBlock(
                label: '人设名称（同时作为 {{user}} 替换名）',
                child: TextStudioInputField(
                  controller: _nameCtrl,
                  autofocus: !isEdit,
                  hint: '例如：苍羽澪',
                ),
              ),
              _DialogFieldBlock(
                label: '一句话定位 / 身份标签',
                child: TextStudioInputField(
                  controller: _summaryCtrl,
                  hint: '例如：银发漂泊少女 · 寻找归宿的旅人',
                ),
              ),
              _DialogFieldBlock(
                label: '视角提示（可选）',
                child: TextStudioInputField(
                  controller: _povCtrl,
                  hint: '例如：第二人称「你」= 苍羽澪',
                ),
              ),
              _DialogFieldBlock(
                label: '完整人设描述（外貌、性格、偏好、忌讳，自动注入每轮上下文）',
                child: TextStudioInputField(
                  controller: _descCtrl,
                  minLines: 4,
                  maxLines: 8,
                  hint: '描述你的主角设定，随时可在任意故事中切换且不破坏前缀缓存…',
                ),
              ),
              InkWell(
                onTap: () => setState(() => _isDefault = !_isDefault),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '设为默认人设（新建故事 / 剧本开局时自动绑定）',
                          style: UiText.sans(11.5, color: c.muted),
                        ),
                      ),
                      UiSwitch(value: _isDefault),
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  UiChipButton(
                    onPressed: () => Navigator.pop(context),
                    children: [Text(l.common_cancel)],
                  ),
                  UiChipButton(
                    primary: true,
                    onPressed: _submit,
                    children: [Text(l.common_confirm)],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 独立 StatefulWidget：第三方模块化 Pi 静态系统提示词编辑器（开关、排序、增删与静态 Token 预估）。
class TextStudioPromptModulesDialog extends StatefulWidget {
  const TextStudioPromptModulesDialog({
    super.key,
    required this.title,
    required this.initialModules,
  });

  final String title;
  final List<TextPromptModule> initialModules;

  @override
  State<TextStudioPromptModulesDialog> createState() =>
      _TextStudioPromptModulesDialogState();
}

class _TextStudioPromptModulesDialogState
    extends State<TextStudioPromptModulesDialog> {
  late List<TextPromptModule> _modules;
  int _selectedIndex = 0;
  final _modNameCtrl = TextEditingController();
  final _modContentCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _modules = List<TextPromptModule>.of(widget.initialModules);
    if (_modules.isEmpty) {
      _modules.addAll(TextGenerationParams.piBalanced.promptModules);
    }
    _syncSelection(0);
  }

  @override
  void dispose() {
    _modNameCtrl.dispose();
    _modContentCtrl.dispose();
    super.dispose();
  }

  void _syncSelection(int index) {
    if (_modules.isEmpty) {
      _selectedIndex = -1;
      _modNameCtrl.text = '';
      _modContentCtrl.text = '';
      return;
    }
    _selectedIndex = index.clamp(0, _modules.length - 1);
    final cur = _modules[_selectedIndex];
    _modNameCtrl.text = cur.name;
    _modContentCtrl.text = cur.content;
  }

  void _updateSelected({String? name, String? content, bool? enabled}) {
    if (_selectedIndex < 0 || _selectedIndex >= _modules.length) return;
    setState(() {
      final cur = _modules[_selectedIndex];
      _modules[_selectedIndex] = cur.copyWith(
        name: name ?? cur.name,
        content: content ?? cur.content,
        enabled: enabled ?? cur.enabled,
      );
    });
  }

  void _moveModule(int idx, int delta) {
    final nextIdx = idx + delta;
    if (nextIdx < 0 || nextIdx >= _modules.length) return;
    setState(() {
      final item = _modules.removeAt(idx);
      _modules.insert(nextIdx, item);
      if (_selectedIndex == idx) {
        _selectedIndex = nextIdx;
      } else if (_selectedIndex == nextIdx) {
        _selectedIndex = idx;
      }
    });
  }

  void _addModule() {
    final created = TextPromptModule(
      id: 'mod_${DateTime.now().millisecondsSinceEpoch}',
      name: '自定义文风模块',
      content: '',
      enabled: true,
      category: 'custom',
    );
    setState(() {
      _modules.add(created);
      _syncSelection(_modules.length - 1);
    });
  }

  void _deleteModule(int idx) {
    if (idx < 0 || idx >= _modules.length) return;
    setState(() {
      _modules.removeAt(idx);
      _syncSelection(_modules.isEmpty ? -1 : idx.clamp(0, _modules.length - 1));
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final enabledCount = _modules.where((m) => m.enabled).length;
    final totalTokens = _modules
        .where((m) => m.enabled && m.content.trim().isNotEmpty)
        .fold<int>(0, (sum, m) => sum + estimateTextTokens(m.content));

    return Dialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 580),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          '${widget.title} · 模块化静态预设',
                          style: UiText.sans(
                            14.5,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        Text(
                          '所有启用模块按顺序固定拼装在顶部静态 System，绝不插入历史消息中破坏 KV 前缀缓存',
                          style: UiText.sans(11, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.ok.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: c.ok.withValues(alpha: .3)),
                    ),
                    child: Text(
                      '$enabledCount/${_modules.length} 启用 · $totalTokens tok',
                      style: UiText.mono(10.5, color: c.ok),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, size: 17, color: c.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.border),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 左侧模块顺序列表
                  Container(
                    width: 268,
                    decoration: BoxDecoration(
                      color: c.panel,
                      border: Border(right: BorderSide(color: c.border)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: ListView.separated(
                            padding: const EdgeInsets.all(10),
                            itemCount: _modules.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, idx) {
                              final m = _modules[idx];
                              final selected = idx == _selectedIndex;
                              return InkWell(
                                onTap: () => setState(() => _syncSelection(idx)),
                                borderRadius: BorderRadius.circular(7),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    9,
                                    7,
                                    7,
                                    7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected ? c.raised : c.card,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: selected ? c.accent : c.border,
                                    ),
                                  ),
                                  child: Row(
                                    spacing: 6,
                                    children: [
                                      GestureDetector(
                                        onTap: () => setState(() {
                                          _modules[idx] = m.copyWith(
                                            enabled: !m.enabled,
                                          );
                                        }),
                                        child: UiSwitch(value: m.enabled),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              m.name.isEmpty ? '未命名模块' : m.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: UiText.sans(
                                                12,
                                                weight: FontWeight.w600,
                                                color: m.enabled
                                                    ? c.ink
                                                    : c.faint,
                                              ),
                                            ),
                                            Text(
                                              '${estimateTextTokens(m.content)} tok',
                                              style: UiText.mono(
                                                10,
                                                color: c.faint,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          InkWell(
                                            onTap: idx > 0
                                                ? () => _moveModule(idx, -1)
                                                : null,
                                            child: Icon(
                                              Icons.keyboard_arrow_up,
                                              size: 14,
                                              color: idx > 0
                                                  ? c.muted
                                                  : c.border,
                                            ),
                                          ),
                                          InkWell(
                                            onTap: idx < _modules.length - 1
                                                ? () => _moveModule(idx, 1)
                                                : null,
                                            child: Icon(
                                              Icons.keyboard_arrow_down,
                                              size: 14,
                                              color: idx < _modules.length - 1
                                                  ? c.muted
                                                  : c.border,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: UiChipButton(
                            onPressed: _addModule,
                            children: const [
                              Icon(Icons.add, size: 14),
                              Text('新增模块'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 右侧选中模块编辑区
                  Expanded(
                    child: _selectedIndex < 0 || _selectedIndex >= _modules.length
                        ? Center(
                            child: Text(
                              '点击左侧模块进行编辑，或新增一个自定义模块',
                              style: UiText.sans(12, color: c.faint),
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 10,
                              children: [
                                Row(
                                  spacing: 10,
                                  children: [
                                    Expanded(
                                      child: _DialogFieldBlock(
                                        label: '模块名称',
                                        child: TextStudioInputField(
                                          controller: _modNameCtrl,
                                          onChanged: (v) =>
                                              _updateSelected(name: v),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.only(top: 18),
                                      child: UiChipButton(
                                        onPressed: () =>
                                            _deleteModule(_selectedIndex),
                                        children: [
                                          Icon(
                                            Icons.delete_outline,
                                            size: 13.5,
                                            color: c.muted,
                                          ),
                                          Text(l.common_delete),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                Expanded(
                                  child: _DialogFieldBlock(
                                    label: '模块指令内容（静态拼接至 System 顶层）',
                                    expandChild: true,
                                    child: TextStudioInputField(
                                      controller: _modContentCtrl,
                                      minLines: 8,
                                      maxLines: 16,
                                      onChanged: (v) =>
                                          _updateSelected(content: v),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  UiChipButton(
                    onPressed: () => Navigator.pop(context),
                    children: [Text(l.common_cancel)],
                  ),
                  UiChipButton(
                    primary: true,
                    onPressed: () => Navigator.pop(
                      context,
                      List<TextPromptModule>.unmodifiable(_modules),
                    ),
                    children: [Text(l.common_confirm)],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 独立 StatefulWidget：轻量文本正则清洗规则编辑器。
class TextStudioRegexRuleDialog extends StatefulWidget {
  const TextStudioRegexRuleDialog({
    super.key,
    this.initial,
    this.activeStoryId,
  });

  final TextRegexRule? initial;
  final String? activeStoryId;

  @override
  State<TextStudioRegexRuleDialog> createState() =>
      _TextStudioRegexRuleDialogState();
}

class _TextStudioRegexRuleDialogState extends State<TextStudioRegexRuleDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _patternCtrl;
  late final TextEditingController _replaceCtrl;
  late TextRegexStage _stage;
  late bool _caseInsensitive;
  late bool _scopeCurrentStoryOnly;
  String? _regexError;

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    _nameCtrl = TextEditingController(text: r?.name ?? '');
    _patternCtrl = TextEditingController(text: r?.pattern ?? '');
    _replaceCtrl = TextEditingController(text: r?.replacement ?? '');
    _stage = r?.stage ?? TextRegexStage.displayOnly;
    _caseInsensitive = r?.caseInsensitive ?? true;
    _scopeCurrentStoryOnly = r?.storyId != null && r!.storyId!.isNotEmpty;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _patternCtrl.dispose();
    _replaceCtrl.dispose();
    super.dispose();
  }

  void _validatePattern(String value) {
    if (value.isEmpty) {
      setState(() => _regexError = null);
      return;
    }
    try {
      RegExp(value, caseSensitive: !_caseInsensitive);
      setState(() => _regexError = null);
    } catch (e) {
      setState(() => _regexError = e.toString());
    }
  }

  void _submit() {
    final pattern = _patternCtrl.text;
    if (pattern.isEmpty) return;
    try {
      RegExp(pattern, caseSensitive: !_caseInsensitive);
    } catch (e) {
      setState(() => _regexError = e.toString());
      return;
    }
    final r = widget.initial;
    Navigator.pop(
      context,
      TextRegexRule(
        id: r?.id ?? '',
        name: _nameCtrl.text.trim().isEmpty ? '正则清洗' : _nameCtrl.text.trim(),
        pattern: pattern,
        replacement: _replaceCtrl.text,
        caseInsensitive: _caseInsensitive,
        stage: _stage,
        enabled: r?.enabled ?? true,
        storyId: _scopeCurrentStoryOnly ? widget.activeStoryId : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Dialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                widget.initial == null ? '新增正则清洗规则' : '编辑正则清洗规则',
                style: UiText.sans(14.5, weight: FontWeight.w600, color: c.ink),
              ),
              _DialogFieldBlock(
                label: '规则名称',
                child: TextStudioInputField(
                  controller: _nameCtrl,
                  autofocus: widget.initial == null,
                  hint: '例如：隐藏残余 <status> 标签',
                ),
              ),
              _DialogFieldBlock(
                label: '正则表达式 (Pattern)',
                child: TextStudioInputField(
                  controller: _patternCtrl,
                  mono: true,
                  hint: r'<status>[\s\S]*?</status>',
                  onChanged: _validatePattern,
                ),
              ),
              if (_regexError != null)
                Text(
                  _regexError!,
                  style: UiText.mono(10.5, color: c.error),
                ),
              _DialogFieldBlock(
                label: '替换为（留空表示删除/隐藏）',
                child: TextStudioInputField(
                  controller: _replaceCtrl,
                  mono: true,
                ),
              ),
              _DialogFieldBlock(
                label: '作用阶段',
                child: _InlineSegment<TextRegexStage>(
                  value: _stage,
                  items: const [
                    (TextRegexStage.displayOnly, '仅渲染层隐藏（不改原文）'),
                    (TextRegexStage.onCommit, 'AI 落盘前清洗'),
                  ],
                  onChanged: (v) => setState(() => _stage = v),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _SelectablePill(
                    label: '忽略大小写',
                    selected: _caseInsensitive,
                    onTap: () =>
                        setState(() => _caseInsensitive = !_caseInsensitive),
                  ),
                  if (widget.activeStoryId != null)
                    _SelectablePill(
                      label: '仅限当前故事',
                      selected: _scopeCurrentStoryOnly,
                      onTap: () => setState(
                        () => _scopeCurrentStoryOnly = !_scopeCurrentStoryOnly,
                      ),
                    ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  UiChipButton(
                    onPressed: () => Navigator.pop(context),
                    children: [Text(l.common_cancel)],
                  ),
                  UiChipButton(
                    primary: true,
                    onPressed: _submit,
                    children: [Text(l.common_confirm)],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 独立 StatefulWidget：快捷导演宏编辑器。
class TextStudioDirectorMacroDialog extends StatefulWidget {
  const TextStudioDirectorMacroDialog({super.key, this.initial});

  final TextDirectorMacro? initial;

  @override
  State<TextStudioDirectorMacroDialog> createState() =>
      _TextStudioDirectorMacroDialogState();
}

class _TextStudioDirectorMacroDialogState
    extends State<TextStudioDirectorMacroDialog> {
  late final TextEditingController _labelCtrl;
  late final TextEditingController _instCtrl;
  late bool _autoSubmit;

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: widget.initial?.label ?? '');
    _instCtrl = TextEditingController(text: widget.initial?.instruction ?? '');
    _autoSubmit = widget.initial?.autoSubmit ?? false;
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _instCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final label = _labelCtrl.text.trim();
    final inst = _instCtrl.text.trim();
    if (label.isEmpty || inst.isEmpty) return;
    Navigator.pop(
      context,
      TextDirectorMacro(
        id: widget.initial?.id ?? '',
        label: label,
        instruction: inst,
        autoSubmit: _autoSubmit,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Dialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                widget.initial == null ? '新增快捷导演宏' : '编辑快捷导演宏',
                style: UiText.sans(14.5, weight: FontWeight.w600, color: c.ink),
              ),
              _DialogFieldBlock(
                label: '胶囊短标题',
                child: TextStudioInputField(
                  controller: _labelCtrl,
                  autofocus: widget.initial == null,
                  hint: '例如：放慢节奏细写',
                ),
              ),
              _DialogFieldBlock(
                label: '幕后指令内容',
                child: TextStudioInputField(
                  controller: _instCtrl,
                  minLines: 3,
                  maxLines: 6,
                  hint: '例如：下一段放慢叙事节奏，重点描写光线、气味与人物微表情。',
                ),
              ),
              InkWell(
                onTap: () => setState(() => _autoSubmit = !_autoSubmit),
                borderRadius: BorderRadius.circular(6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '点击胶囊直接发送（关闭则先填入输入框供微调）',
                        style: UiText.sans(11.5, color: c.muted),
                      ),
                    ),
                    UiSwitch(value: _autoSubmit),
                  ],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  UiChipButton(
                    onPressed: () => Navigator.pop(context),
                    children: [Text(l.common_cancel)],
                  ),
                  UiChipButton(
                    primary: true,
                    onPressed: _submit,
                    children: [Text(l.common_confirm)],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 独立 StatefulWidget：平行世界线分叉确认弹窗。
class TextStudioForkConfirmDialog extends StatefulWidget {
  const TextStudioForkConfirmDialog({
    super.key,
    required this.sourceTitle,
    required this.blockNumber,
    required this.isThirdParty,
  });

  final String sourceTitle;
  final int blockNumber;
  final bool isThirdParty;

  @override
  State<TextStudioForkConfirmDialog> createState() =>
      _TextStudioForkConfirmDialogState();
}

class _TextStudioForkConfirmDialogState
    extends State<TextStudioForkConfirmDialog> {
  late final TextEditingController _titleCtrl;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(
      text: '${widget.sourceTitle} · 分支 #${widget.blockNumber}',
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Dialog(
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                spacing: 7,
                children: [
                  Icon(Icons.call_split_rounded, size: 17, color: c.accent),
                  Text(
                    '从第 #${widget.blockNumber} 段创建平行分支',
                    style: UiText.sans(
                      14.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ],
              ),
              Text(
                widget.isThirdParty
                    ? '将完整保留第 1–${widget.blockNumber} 段剧情、专属世界书与动态面板，并独立复制一份 Pi 会话树精准对齐到当前节点。原故事不会被修改。'
                    : '将完整保留第 1–${widget.blockNumber} 段剧情与专属世界书，生成独立平行存档。原故事不会被修改。',
                style: UiText.sans(12, color: c.muted, height: 1.5),
              ),
              _DialogFieldBlock(
                label: '新分支故事标题',
                child: TextStudioInputField(
                  controller: _titleCtrl,
                  autofocus: true,
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) Navigator.pop(context, v.trim());
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  UiChipButton(
                    onPressed: () => Navigator.pop(context),
                    children: [Text(l.common_cancel)],
                  ),
                  UiChipButton(
                    primary: true,
                    onPressed: () {
                      final t = _titleCtrl.text.trim();
                      if (t.isNotEmpty) Navigator.pop(context, t);
                    },
                    children: const [
                      Icon(Icons.call_split_rounded, size: 13.5),
                      Text('创建分支'),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialogFieldBlock extends StatelessWidget {
  const _DialogFieldBlock({
    required this.label,
    required this.child,
    this.expandChild = false,
  });

  final String label;
  final Widget child;
  final bool expandChild;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: expandChild ? MainAxisSize.max : MainAxisSize.min,
      spacing: 4,
      children: [
        Text(label, style: UiText.sans(11, color: c.faint)),
        if (expandChild) Expanded(child: child) else child,
      ],
    );
  }
}

class _SelectablePill extends StatelessWidget {
  const _SelectablePill({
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? c.accent.withValues(alpha: .16) : c.control,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: selected ? c.accent : c.border),
        ),
        child: Text(
          label,
          style: UiText.sans(
            11,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? c.accent : c.muted,
          ),
        ),
      ),
    );
  }
}

class _InlineSegment<T> extends StatelessWidget {
  const _InlineSegment({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.control,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.border),
      ),
      child: Row(
        spacing: 2,
        children: [
          for (final item in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(item.$1),
                child: Container(
                  height: 26,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: value == item.$1 ? c.raised : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    item.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      11,
                      weight: value == item.$1
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: value == item.$1 ? c.ink : c.muted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

typedef LoreCategoriesEditResult = ({
  List<String> categories,
  Map<String, String> renames,
  Set<String> deleted,
});

/// 独立 StatefulWidget：管理故事或共享世界观组的自由自定义世界书分类（增删改名与排序）。
class TextStudioLoreCategoriesDialog extends StatefulWidget {
  const TextStudioLoreCategoriesDialog({
    super.key,
    required this.scopeTitle,
    required this.initialCategories,
    this.entryCounts = const {},
  });

  final String scopeTitle;
  final List<String> initialCategories;
  final Map<String, int> entryCounts;

  @override
  State<TextStudioLoreCategoriesDialog> createState() =>
      _TextStudioLoreCategoriesDialogState();
}

class _TextStudioLoreCategoriesDialogState
    extends State<TextStudioLoreCategoriesDialog> {
  late List<String> _items;
  // 记录每个当前分类名对应的原始名称（用于准确追踪链式重命名与删除）。
  late Map<String, String> _originByCurrent;
  final Set<String> _deletedOrigins = {};
  late final TextEditingController _addCtrl;
  late final TextEditingController _renameCtrl;
  int? _editingIndex;

  @override
  void initState() {
    super.initState();
    _items = List<String>.from(
      LorebookCategories.normalizeList(widget.initialCategories),
    );
    _originByCurrent = {for (final c in _items) c: c};
    _addCtrl = TextEditingController();
    _renameCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _addCtrl.dispose();
    _renameCtrl.dispose();
    super.dispose();
  }

  void _addCategory() {
    final norm = LorebookCategories.normalize(_addCtrl.text);
    if (norm.isEmpty) return;
    if (_items.contains(norm)) {
      _addCtrl.clear();
      return;
    }
    setState(() {
      _items.add(norm);
      _deletedOrigins.remove(norm);
      _addCtrl.clear();
    });
  }

  void _startRename(int index) {
    setState(() {
      _editingIndex = index;
      _renameCtrl.text = _items[index];
    });
  }

  void _commitRename(int index) {
    final oldName = _items[index];
    final nextName = LorebookCategories.normalize(_renameCtrl.text);
    setState(() {
      _editingIndex = null;
      if (nextName.isEmpty || nextName == oldName) return;
      if (_items.contains(nextName)) return;
      final origin = _originByCurrent.remove(oldName);
      _items[index] = nextName;
      if (origin != null) {
        _originByCurrent[nextName] = origin;
      }
      _deletedOrigins.remove(nextName);
    });
  }

  void _deleteAt(int index) {
    final name = _items[index];
    setState(() {
      if (_editingIndex == index) {
        _editingIndex = null;
      } else if (_editingIndex != null && _editingIndex! > index) {
        _editingIndex = _editingIndex! - 1;
      }
      _items.removeAt(index);
      final origin = _originByCurrent.remove(name);
      if (origin != null) {
        _deletedOrigins.add(origin);
      }
    });
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _items.length) return;
    setState(() {
      final item = _items.removeAt(index);
      _items.insert(target, item);
      if (_editingIndex == index) {
        _editingIndex = target;
      } else if (_editingIndex == target) {
        _editingIndex = index;
      }
    });
  }

  void _restoreDefaults() {
    setState(() {
      for (final d in LorebookCategories.defaultCategories) {
        if (!_items.contains(d)) {
          _items.add(d);
          _deletedOrigins.remove(d);
        }
      }
    });
  }

  void _save() {
    if (_editingIndex != null) {
      _commitRename(_editingIndex!);
    }
    final renames = <String, String>{};
    for (final entry in _originByCurrent.entries) {
      final currentName = entry.key;
      final originName = entry.value;
      if (currentName != originName) {
        renames[originName] = currentName;
      }
    }
    Navigator.pop<LoreCategoriesEditResult>(context, (
      categories: List<String>.unmodifiable(_items),
      renames: renames,
      deleted: Set<String>.unmodifiable(_deletedOrigins),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Dialog(
      key: const Key('text-studio-lore-categories-dialog'),
      backgroundColor: c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          '管理世界书分类',
                          style: UiText.sans(
                            14.5,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        Text(
                          widget.scopeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(11, color: c.faint),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, size: 16, color: c.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              child: Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: TextStudioInputField(
                      key: const Key('lore-categories-add-input'),
                      controller: _addCtrl,
                      hint: '新建分类，如：PTQ特殊异常 / 收容协议',
                      onSubmitted: (_) => _addCategory(),
                    ),
                  ),
                  UiChipButton(
                    height: 30,
                    primary: true,
                    onPressed: _addCategory,
                    children: const [Icon(Icons.add, size: 13), Text('添加')],
                  ),
                ],
              ),
            ),
            Flexible(
              child: _items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 26,
                      ),
                      child: Text(
                        '当前未设置任何分类，所有词条将归入「未分类」。',
                        textAlign: TextAlign.center,
                        style: UiText.sans(12, color: c.faint),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                      itemCount: _items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        final name = _items[idx];
                        final origin = _originByCurrent[name] ?? name;
                        final count = widget.entryCounts[origin] ?? 0;
                        final isEditing = _editingIndex == idx;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: c.card,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: isEditing ? c.strong : c.border,
                            ),
                          ),
                          child: Row(
                            spacing: 6,
                            children: [
                              if (isEditing)
                                Expanded(
                                  child: TextStudioInputField(
                                    controller: _renameCtrl,
                                    autofocus: true,
                                    onSubmitted: (_) => _commitRename(idx),
                                  ),
                                )
                              else
                                Expanded(
                                  child: Row(
                                    spacing: 6,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            12.5,
                                            weight: FontWeight.w500,
                                            color: c.ink,
                                          ),
                                        ),
                                      ),
                                      if (count > 0)
                                        Text(
                                          '$count 条',
                                          style: UiText.mono(
                                            10.5,
                                            color: c.faint,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              if (isEditing)
                                InkWell(
                                  onTap: () => _commitRename(idx),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.check_rounded,
                                      size: 15,
                                      color: c.ink,
                                    ),
                                  ),
                                )
                              else ...[
                                InkWell(
                                  onTap: idx > 0 ? () => _move(idx, -1) : null,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(
                                      Icons.keyboard_arrow_up_rounded,
                                      size: 15,
                                      color: idx > 0 ? c.muted : c.faint,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: idx < _items.length - 1
                                      ? () => _move(idx, 1)
                                      : null,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 15,
                                      color: idx < _items.length - 1
                                          ? c.muted
                                          : c.faint,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => _startRename(idx),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(
                                      Icons.edit_outlined,
                                      size: 13.5,
                                      color: c.muted,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => _deleteAt(idx),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(
                                      Icons.delete_outline,
                                      size: 14,
                                      color: c.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
              child: Text(
                '删除分类不会删除词条，原词条将自动归入「未分类」。',
                style: UiText.sans(10.5, color: c.faint),
              ),
            ),
            Divider(height: 1, color: c.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Row(
                children: [
                  UiChipButton(
                    onPressed: _restoreDefaults,
                    children: const [Text('补回默认分类')],
                  ),
                  const Spacer(),
                  UiChipButton(
                    onPressed: () => Navigator.pop(context),
                    children: [Text(l.common_cancel)],
                  ),
                  const SizedBox(width: 8),
                  UiChipButton(
                    primary: true,
                    onPressed: _save,
                    children: [Text(l.common_confirm)],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
