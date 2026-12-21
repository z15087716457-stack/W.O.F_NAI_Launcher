import 'dart:math' as math;

import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';
import 'package:nai_launcher/presentation/themes/studio_typography.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';
import '../../../core/shortcuts/shortcut_config.dart';
import '../../../core/shortcuts/shortcut_manager.dart';
import '../../../presentation/router/app_router.dart';
import '../../../presentation/screens/settings/widgets/shortcut_settings_panel.dart';
import '../../providers/shortcuts_provider.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/kit/ui_studio_controls.dart';
import '../../ui/kit/ui_studio_dialog.dart';
import '../../ui/settings/settings_contract.dart';
import '../../utils/shortcut_guide.dart';

/// 快捷键帮助对话框
/// 显示所有可用的快捷键
class ShortcutHelpDialog extends ConsumerStatefulWidget {
  const ShortcutHelpDialog({super.key});

  static Future<void> show(BuildContext context) async {
    await showStudioDialog<void>(
      context: context,
      builder: (context) => const ShortcutHelpDialog(),
    );
  }

  @override
  ConsumerState<ShortcutHelpDialog> createState() => _ShortcutHelpDialogState();
}

class _ShortcutHelpDialogState extends ConsumerState<ShortcutHelpDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedContext;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final data = shortcutGuide(
      context.l10n,
      ref.watch(shortcutConfigNotifierProvider).valueOrNull ??
          const ShortcutConfig(),
    );
    return LayoutBuilder(
      builder: (context, outer) {
        final availableW = outer.hasBoundedWidth
            ? outer.maxWidth
            : MediaQuery.sizeOf(context).width;
        final inlineSearch = availableW >= 560;

        return StudioDialogFrame(
          title: context.l10n.shortcut_help_title,
          icon: Icons.keyboard_outlined,
          width: 720,
          maxHeight: 620,
          showCloseButton: false,
          showHeaderDivider: false,
          bodyPadding: EdgeInsets.zero,
          headerTrailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (inlineSearch) ...[
                SizedBox(width: 200, child: _buildSearchField()),
                const SizedBox(width: 8),
              ],
              IconButton(
                key: const Key('shortcut-help-customize'),
                tooltip: context.l10n.shortcuts_customize,
                onPressed: _openCustomization,
                style: IconButton.styleFrom(
                  minimumSize: const Size(30, 30),
                  padding: const EdgeInsets.all(5),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(StudioIcons.settings, size: 17, color: c.muted),
              ),
              const SizedBox(width: 2),
              IconButton(
                key: const Key('shortcut-help-close'),
                tooltip: context.l10n.common_close,
                onPressed: () => Navigator.pop(context),
                style: IconButton.styleFrom(
                  minimumSize: const Size(30, 30),
                  padding: const EdgeInsets.all(5),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: UiGlyph(UiGlyphs.close, size: 14, color: c.muted),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              height: constraints.hasBoundedHeight
                  ? math.min(500.0, constraints.maxHeight)
                  : 500.0,
              child: Column(
                children: [
                  if (!inlineSearch)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: _buildSearchField(),
                    )
                  else
                    const SizedBox(height: 6),
                  _buildContextFilters(data.contexts),
                  Divider(
                    height: 1,
                    indent: 20,
                    endIndent: 20,
                    color: c.border,
                  ),
                  Expanded(child: _buildShortcutsList(data)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSearchField() {
    final c = context.ui;
    return StudioTextField(
      key: const Key('shortcut-help-search'),
      controller: _searchController,
      height: 32,
      hint: context.l10n.shortcut_help_search,
      prefix: Icon(Icons.search, size: 16, color: c.faint),
      suffix: _searchQuery.isEmpty
          ? null
          : Tooltip(
              message: context.l10n.common_clear,
              child: GestureDetector(
                key: const Key('shortcut-help-clear-search'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _searchController.clear();
                  _searchQuery = '';
                }),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: UiGlyph(UiGlyphs.close, size: 12, color: c.muted),
                ),
              ),
            ),
      onChanged: (value) =>
          setState(() => _searchQuery = value.trim().toLowerCase()),
    );
  }

  Widget _buildContextFilters(List<SettingsShortcutContext> contexts) {
    Widget filter(String? value, String label) {
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: StudioFilterTab(
          key: Key('shortcut-context-${value ?? 'all'}'),
          label: label,
          selected: _selectedContext == value,
          onTap: () => setState(() => _selectedContext = value),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              filter(null, context.l10n.shortcut_help_all),
              for (final value in contexts) filter(value.id, value.label),
            ],
          ),
        ),
      ),
    );
  }

  void _openCustomization() {
    final router = GoRouter.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.pop();
    router.go(AppRoutes.settings);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator.mounted) ShortcutSettingsPanel.show(navigator.context);
    });
  }

  Widget _buildShortcutsList(SettingsShortcutsData data) {
    final groups = {
      for (final value in data.contexts)
        if (_selectedContext == null || value.id == _selectedContext)
          value:
              data.shortcuts
                  .where(
                    (row) => row.context == value.id && row.keys.isNotEmpty,
                  )
                  .toList()
                ..sort((a, b) => a.id.compareTo(b.id)),
    };
    if (_searchQuery.isNotEmpty) {
      final results = [
        for (final group in groups.entries)
          for (final row in group.value)
            if ('${row.label} ${group.key.label} ${row.id} ${row.keys.join('+')} ${_keyLabel(row)}'
                .toLowerCase()
                .contains(_searchQuery))
              row,
      ];
      return _buildSearchResults(results);
    }
    final visible = groups.entries
        .where((entry) => entry.value.isNotEmpty)
        .toList();
    return ListView.builder(
      key: const Key('shortcut-help-list'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      itemCount: visible.length,
      itemBuilder: (context, index) =>
          _buildContextSection(visible[index].key.label, visible[index].value),
    );
  }

  Widget _buildContextSection(
    String contextLabel,
    List<SettingsShortcut> bindings,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
          child: Row(
            children: [
              Text(
                contextLabel,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${bindings.length}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        for (final binding in bindings) _buildShortcutItem(binding),
        const SizedBox(height: 14),
      ],
    );
  }

  String _keyLabel(SettingsShortcut row) =>
      AppShortcutManager.getDisplayLabel(row.keys.join('+'));

  Widget _buildShortcutItem(SettingsShortcut row) {
    final theme = Theme.of(context);
    final label = _keyLabel(row);
    return Padding(
      key: Key('shortcut-help-item-${row.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.label,
                    style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
                  ),
                  if (row.fixed)
                    Text(
                      context.l10n.set_scFixed,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * .46),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: .6,
                    ),
                  ),
                ),
                child: Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: StudioTypography.mono,
                    fontFamilyFallback: StudioTypography.fallback,
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResults(List<SettingsShortcut> results) {
    if (results.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off,
              size: 32,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              context.l10n.shortcut_settings_no_matches,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      key: const Key('shortcut-help-list'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      itemCount: results.length,
      itemBuilder: (context, index) => _buildShortcutItem(results[index]),
    );
  }
}

/// 快捷键帮助悬浮按钮
/// 可以放置在页面角落快速打开帮助
class ShortcutHelpFab extends ConsumerWidget {
  const ShortcutHelpFab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FloatingActionButton.small(
      heroTag: 'shortcut_help',
      onPressed: () => ShortcutHelpDialog.show(context),
      tooltip: context.l10n.shortcut_help_fabTooltip,
      child: const Icon(Icons.keyboard),
    );
  }
}
