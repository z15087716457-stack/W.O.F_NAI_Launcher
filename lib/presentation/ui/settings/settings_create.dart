import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_battery.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_new_badge.dart';
import '../kit/ui_svg_icon.dart';
import '../kit/ui_text.dart';
import 'settings_contract.dart';
import 'settings_controls.dart';
import 'settings_format.dart';
import 'settings_kit.dart';
import 'settings_overview.dart';
import 'settings_scope.dart';

// ───────────────────────────── 生成与额度 ─────────────────────────────

class SettingsGenerationPage extends StatelessWidget {
  const SettingsGenerationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    final s = SettingsScope.of(context);
    final d = s.data;
    final v = d.values;
    final warnOn = v.flag(SettingKey.costWarning);
    final threshold = v.number(SettingKey.costThreshold);
    final est = d.generation.estimate;
    final lowOn = v.flag(SettingKey.opusLowWarning);
    final lowThreshold = v.number(SettingKey.opusLowThreshold);
    return SettingsPageFrame(
      title: SettingsPageTitle(
        eyebrow: SettingsFormat.eyebrow(SettingsPageId.generation),
        title: l.set_pageGeneration,
        description: l.set_gnDesc,
      ),
      aside: [
        SettingsAsideCard(
          title: l.set_gnToday,
          trailing: l.set_readOnly,
          child: _TodayUsage(data: d),
        ),
        const _FreeRules(),
      ],
      children: [
        SettingsSection(
          title: l.set_gnBattery,
          subtitle: l.set_gnBatterySub,
          children: [
            SettingKeyRow(
              SettingKey.opusExhaustConfirm,
              title: l.set_gnExhaustConfirm,
              subtitle: l.set_gnExhaustConfirmSub,
              control: const SetSwitch(SettingKey.opusExhaustConfirm),
            ),
            SettingKeyRow(
              SettingKey.opusLowWarning,
              title: l.set_gnLowWarn,
              subtitle: l.set_gnLowWarnSub,
              control: const SetSwitch(SettingKey.opusLowWarning),
            ),
            SettingKeyRow(
              SettingKey.opusLowThreshold,
              title: l.set_gnLowThreshold,
              sub: true,
              disabled: !lowOn,
              control: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  for (final p in const [5, 10, 20, 30])
                    SettingsChip(
                      key: Key('battery-threshold-$p'),
                      label: '$p%',
                      mono: true,
                      selected: lowThreshold == p,
                      onTap: () => s.actions.onChanged(
                        SettingKey.opusLowThreshold,
                        p.toDouble(),
                      ),
                    ),
                ],
              ),
            ),
            SettingKeyRow(
              SettingKey.opusCapsule,
              title: l.set_gnCapsule,
              subtitle: l.set_gnCapsuleSub,
              control: const SetSeg(SettingKey.opusCapsule),
            ),
          ],
        ),
        SettingsSection(
          title: l.set_gnCost,
          subtitle: l.set_gnCostSub,
          children: [
            SettingKeyRow(
              SettingKey.costWarning,
              title: l.set_gnWarn,
              subtitle: l.set_gnWarnSub,
              control: const SetSwitch(SettingKey.costWarning),
            ),
            SettingKeyRow(
              SettingKey.costThreshold,
              title: l.set_gnThreshold,
              sub: true,
              disabled: !warnOn,
              control: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  for (final p in const [20, 50, 100, 200])
                    SettingsChip(
                      key: Key('threshold-$p'),
                      label: '$p',
                      selected: threshold == p,
                      onTap: () => s.actions.onChanged(
                        SettingKey.costThreshold,
                        p.toDouble(),
                      ),
                    ),
                  const SetStepper(SettingKey.costThreshold, unit: 'Anlas'),
                ],
              ),
            ),
            if (est != null)
              SettingsBlock(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                child: Container(
                  key: const Key('cost-estimate'),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: c.sunk,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      SizedBox.square(
                        key: const Key('settings-cost-anlas-icon'),
                        dimension: 14,
                        child: Center(
                          child: UiSvgIcon.asset(
                            'assets/icons/nai-icon-anlas.svg',
                            size: 13,
                            colorFilter: ColorFilter.mode(
                              c.ink,
                              BlendMode.srcIn,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          l.set_gnEstimate(
                            est.model,
                            '${est.width}',
                            '${est.height}',
                            '${est.steps}',
                            '${est.images}',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(12, color: c.ink),
                        ),
                      ),
                      Text(
                        est.cost == 0
                            ? l.set_gnFree
                            : '${SettingsFormat.count(est.cost)} Anlas',
                        style: UiText.mono(
                          12,
                          weight: FontWeight.w500,
                          color: c.ink,
                        ),
                      ),
                      if (warnOn && est.cost >= threshold)
                        UiMini(l.set_gnWillWarn, tone: UiMiniTone.warn)
                      else
                        UiMini(l.set_gnNoWarn, tone: UiMiniTone.ok),
                    ],
                  ),
                ),
              ),
          ],
        ),
        SettingsSection(
          title: l.set_gnInput,
          children: [
            SettingKeyRow(
              SettingKey.wheelWeight,
              title: l.set_gnWheel,
              subtitle: l.set_gnWheelSub,
              control: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (v.flag(SettingKey.wheelWeight))
                    const SetSeg(SettingKey.wheelModifier),
                  const SetSwitch(SettingKey.wheelWeight),
                ],
              ),
            ),
            SettingKeyRow(
              SettingKey.promptAutocomplete,
              title: l.set_promptAutocomplete,
              subtitle: l.set_promptAutocompleteSub,
              badges: [
                if (uiNewBadge(
                      context,
                      'settings.promptAutocomplete',
                      l.gen_menuNew,
                    )
                    case final b?)
                  UiMini(b, tone: UiMiniTone.accent),
              ],
              control: const SetSwitch(SettingKey.promptAutocomplete),
            ),
            SettingKeyRow(
              SettingKey.relatedTags,
              title: l.set_gnRelated,
              subtitle: l.set_gnRelatedSub,
              control: const SetSwitch(SettingKey.relatedTags),
            ),
            SettingsRow(
              title: l.set_gnRag,
              subtitle: l.set_gnRagSub,
              control: SettingsJump(
                page: SettingsPageId.rag,
                label: l.set_gnGoSettings,
                value: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    SettingsDot(
                      d.generation.ragTagsReady
                          ? SettingsTone.ok
                          : SettingsTone.idle,
                    ),
                    Text(
                      d.generation.ragTagsReady
                          ? l.set_gnReady
                          : l.set_gnNotReady,
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ],
                ),
              ),
            ),
            SettingsRow(
              title: l.set_gnTranslate,
              subtitle: l.set_gnTranslateSub,
              control: SettingsJump(
                page: SettingsPageId.models,
                value: Text(
                  d.generation.translationModel ?? l.set_tileNoModel,
                  style: UiText.sans(12, color: c.muted),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _TodayUsage extends StatelessWidget {
  const _TodayUsage({required this.data});
  final SettingsViewData data;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    final g = data.generation;
    final bars = g.hourlyUsage;
    final peak = bars.fold<int>(1, math.max);
    final isCalendarDay = bars.length == 24;
    final currentHour = data.now.hour;
    final battery = g.battery;
    final used = g.batteryUsedToday;
    Widget tile({
      required Key key,
      required String label,
      required Widget value,
      String? sub,
    }) => Expanded(
      child: Container(
        key: key,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: c.control,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(11, color: c.faint),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: value,
            ),
            if (sub != null) ...[
              const SizedBox(height: 2),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(10.5, color: c.faint),
              ),
            ],
          ],
        ),
      ),
    );
    final anlas = Text(
      SettingsFormat.count(data.account.todayUsed),
      style: settingsBig(context, size: battery == null ? 26 : 18),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (battery == null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 6,
            children: [
              anlas,
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  l.set_gnUsed,
                  style: UiText.sans(12, color: c.muted),
                ),
              ),
            ],
          )
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                tile(
                  key: const Key('today-battery'),
                  label: l.set_gnBatteryUsed,
                  value: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: used == null
                              ? '—'
                              : '−${UiBatteryFormat.number(used)}',
                        ),
                        if (used != null)
                          TextSpan(
                            text: '%',
                            style: UiText.mono(11, color: c.faint),
                          ),
                      ],
                    ),
                    style: settingsBig(context, size: 18),
                  ),
                  sub: used == null
                      ? l.set_gnBatteryNoData
                      : l.set_gnBatteryUsedSub(
                          SettingsFormat.count(
                            (used * UiBattery.imagesPerPercent).round(),
                          ),
                          UiBatteryFormat.number(g.batteryRechargedToday),
                        ),
                ),
                tile(
                  key: const Key('today-anlas'),
                  label: l.set_gnUsed,
                  value: anlas,
                  sub: g.billedToday == 0 && g.estimatedDropsToday > 0
                      ? l.set_gnAnlasEstimatedSub(g.estimatedDropsToday)
                      : l.set_gnAnlasBilled(g.billedToday),
                ),
              ],
            ),
          ),
        if (bars.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 38,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 4,
              children: [
                for (var i = 0; i < bars.length; i++)
                  Expanded(
                    child: Container(
                      height: 4 + 34 * bars[i] / peak,
                      decoration: BoxDecoration(
                        color: c.accent.withValues(
                          alpha: isCalendarDay && i > currentHour
                              ? .12
                              : bars[i] / peak > .7
                              ? .8
                              : i == currentHour
                              ? .55
                              : .35,
                        ),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('00:00', style: UiText.sans(11, color: c.faint)),
              const Spacer(),
              Text(
                isCalendarDay && currentHour < 23
                    ? '23:00'
                    : isCalendarDay
                    ? l.set_gnNow
                    : '${SettingsFormat.two(math.max(0, bars.length - 1))}:00',
                style: UiText.sans(11, color: c.faint),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        SettingsAsideList(
          rows: [
            if (battery != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l.set_gnExhaustTimes,
                      style: UiText.sans(12, color: c.ink),
                    ),
                  ),
                  Text(
                    l.set_gnTimes('${g.exhaustedToday}'),
                    style: UiText.mono(12, color: c.ink),
                  ),
                ],
              ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.set_gnWarned,
                    style: UiText.sans(12, color: c.ink),
                  ),
                ),
                Text(
                  l.set_gnTimes('${g.warningsToday}'),
                  style: UiText.mono(12, color: c.ink),
                ),
              ],
            ),
            Row(
              key: const Key('today-max-single'),
              children: [
                Expanded(
                  child: Text(
                    l.set_gnMaxSingle,
                    style: UiText.sans(12, color: c.ink),
                  ),
                ),
                Text(
                  g.maxSingleToday > 0 || g.estimatedDropsToday == 0
                      ? '${g.maxSingleToday}'
                      : '—',
                  style: UiText.mono(12, color: c.ink),
                ),
              ],
            ),
            if (g.estimatedDropsToday > 0)
              Row(
                key: const Key('today-estimated-drops'),
                children: [
                  Expanded(
                    child: Text(
                      l.set_gnEstimatedDrops,
                      style: UiText.sans(12, color: c.ink),
                    ),
                  ),
                  Flexible(
                    flex: 2,
                    child: Text(
                      g.mergedDropsToday > 0
                          ? l.set_gnEstimatedDropsMergedDetail(
                              g.estimatedDropsToday,
                              g.mergedDropsToday,
                              g.maxEstimatedDropToday,
                            )
                          : l.set_gnEstimatedDropsDetail(
                              g.estimatedDropsToday,
                              g.maxEstimatedDropToday,
                            ),
                      style: UiText.mono(12, color: c.ink),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// 免费规则：首行加粗作标题，其余每条一行。
class _FreeRules extends StatelessWidget {
  const _FreeRules();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final lines = context.l10n.set_gnFreeTip.split('\n');
    final body = UiText.sans(12, color: c.muted, height: 1.6);
    return SettingsHint(
      key: const Key('generation-free-rules'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, line) in lines.indexed)
            Text(
              line,
              style: i == 0 && lines.length > 1
                  ? body.copyWith(color: c.ink, fontWeight: FontWeight.w500)
                  : i == lines.length - 1 && lines.length > 2
                  ? body.copyWith(color: c.faint)
                  : body,
            ),
        ],
      ),
    );
  }
}
// ───────────────────────────── 存储与图库 ─────────────────────────────

class SettingsStoragePage extends StatelessWidget {
  const SettingsStoragePage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    final s = SettingsScope.of(context);
    final d = s.data;
    final st = d.storage;
    final total = st.totalBytes;
    String kindName(SettingsStorageKind k) => switch (k) {
      SettingsStorageKind.images => l.set_stImages,
      SettingsStorageKind.draftBackups => l.set_stDraftBackups,
      SettingsStorageKind.upscaleModels => l.set_stUpscaleModels,
      SettingsStorageKind.vibes => l.set_stVibes,
      SettingsStorageKind.preciseRefs => l.set_stPr,
      SettingsStorageKind.thumbnails => l.set_stThumbs,
      SettingsStorageKind.ragIndex => l.set_stRag,
      SettingsStorageKind.dictionaries => l.set_stDict,
      SettingsStorageKind.agent => l.set_stAgent,
      SettingsStorageKind.other => l.set_stOther,
    };
    String folderName(SettingsFolder f) => switch (f) {
      SettingsFolder.images => l.set_stImages,
      SettingsFolder.vibes => l.set_stVibes,
      SettingsFolder.preciseRefs => l.set_stPr,
      SettingsFolder.thumbnails => l.set_stThumbs,
      SettingsFolder.appData => l.set_stAppDataShort,
      SettingsFolder.logs => l.set_stLogs,
      SettingsFolder.agent => l.set_stAgent,
    };
    return _StaleStorageRefresh(
      measuredAt: st.measuredAt,
      computing: st.computing,
      onRefresh:
          s.actions.onRefreshStorageSilently ?? s.actions.onRecomputeStorage,
      child: SettingsPageFrame(
        title: SettingsPageTitle(
          eyebrow: SettingsFormat.eyebrow(SettingsPageId.storage),
          title: l.set_pageStorage,
          description: l.set_stDesc,
        ),
        top: [if (d.restartPending) const SettingsRestartBanner()],
        aside: [
          SettingsAsideCard(
            title: l.set_stOpenFolders,
            child: SettingsAsideList(
              rows: [
                for (final f in [
                  SettingsFolder.images,
                  SettingsFolder.vibes,
                  SettingsFolder.preciseRefs,
                  SettingsFolder.thumbnails,
                  SettingsFolder.appData,
                  SettingsFolder.logs,
                ])
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Text(
                          folderName(f),
                          style: UiText.sans(12, color: c.ink),
                        ),
                      ),
                      Text(
                        st.folderNames[f] ?? '',
                        style: UiText.mono(11, color: c.faint),
                      ),
                      SettingsIconBtn(
                        key: Key('open-folder-${f.name}'),
                        glyph: SettingsGlyphs.external,
                        glyphSize: 13,
                        tooltip: l.set_open,
                        onTap: () => s.actions.onOpenFolder(f),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          SettingsHint.text(context, l.set_stDeleteTip),
        ],
        children: [
          SettingsSection(
            title: l.set_stUsage,
            children: [
              SettingsBlock(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      spacing: 8,
                      children: [
                        Text(
                          st.slices.isEmpty ? '—' : SettingsFormat.gb(total),
                          style: settingsBig(context, size: 28),
                        ),
                        Text('GB', style: UiText.sans(12, color: c.muted)),
                        const Spacer(),
                        if (st.diskFree != null)
                          Text(
                            l.set_stFree(
                              st.diskLabel,
                              SettingsFormat.bytes(st.diskFree!),
                            ),
                            style: UiText.sans(12, color: c.faint),
                          ),
                        SettingsBtn(
                          label: st.computing
                              ? l.set_stCounting
                              : l.set_stRecount,
                          glyph: UiGlyphs.refresh,
                          small: true,
                          tone: SettingsBtnTone.ghost,
                          onTap: st.computing
                              ? null
                              : s.actions.onRecomputeStorage,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 10,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final n = st.slices.length;
                          final room =
                              constraints.maxWidth - 2 * math.max(0, n - 1);
                          return Row(
                            spacing: 2,
                            children: [
                              for (final p in st.slices)
                                Container(
                                  width:
                                      3 +
                                      math.max(0, room - 3 * n) *
                                          p.bytes /
                                          (total == 0 ? 1 : total),
                                  decoration: BoxDecoration(
                                    color: c.storage(p.kind),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 600 ? 4 : 2;
                        final w =
                            (constraints.maxWidth - 16 * (cols - 1)) / cols;
                        return Wrap(
                          spacing: 16,
                          runSpacing: 8,
                          children: [
                            for (final p in st.slices)
                              SizedBox(
                                width: w,
                                child: Tooltip(
                                  key: Key('storage-slice-${p.kind.name}'),
                                  message: [
                                    if (p.incomplete) l.set_stSliceIncomplete,
                                    ...p.paths,
                                  ].join('\n'),
                                  waitDuration: const Duration(
                                    milliseconds: 400,
                                  ),
                                  child: Row(
                                    spacing: 8,
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: c.storage(p.kind),
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          kindName(p.kind),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            12,
                                            color: c.muted,
                                          ),
                                        ),
                                      ),
                                      if (p.incomplete)
                                        UiGlyph(
                                          UiGlyphs.alert,
                                          key: Key(
                                            'storage-incomplete-${p.kind.name}',
                                          ),
                                          size: 12,
                                          color: c.warn,
                                        ),
                                      Text(
                                        SettingsFormat.bytes(p.bytes),
                                        style: UiText.mono(12, color: c.ink),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    if (st.incomplete) ...[
                      const SizedBox(height: 10),
                      Text(
                        l.set_stIncomplete,
                        key: const Key('storage-incomplete'),
                        style: UiText.sans(11.5, color: c.warn),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          SettingsSection(
            title: l.set_stSave,
            children: [
              SettingKeyRow(
                SettingKey.imageSavePath,
                title: l.set_stSavePath,
                subtitle: l.set_stSavePathSub(
                  st.imageSaveDirectory.isEmpty
                      ? l.common_loading
                      : st.imageSaveDirectory,
                ),
                control: SetPath(
                  SettingKey.imageSavePath,
                  defaultPath: st.folderPaths[SettingsFolder.images],
                ),
              ),
              SettingKeyRow(
                SettingKey.autoSave,
                title: l.set_stAutoSave,
                subtitle: l.set_stAutoSaveSub,
                control: const SetSwitch(SettingKey.autoSave),
              ),
            ],
          ),
          SettingsSection(
            title: l.set_stAssets,
            children: [
              SettingKeyRow(
                SettingKey.vibePath,
                title: l.set_stVibePath,
                subtitle: l.set_stVibePathSub,
                control: SetPath(
                  SettingKey.vibePath,
                  defaultPath: st.folderPaths[SettingsFolder.vibes],
                ),
              ),
              SettingKeyRow(
                SettingKey.preciseRefPath,
                title: l.set_stPrPath,
                subtitle: l.set_stPrPathSub,
                control: SetPath(
                  SettingKey.preciseRefPath,
                  defaultPath: st.folderPaths[SettingsFolder.preciseRefs],
                ),
              ),
              SettingKeyRow(
                SettingKey.galleryQuality,
                title: l.set_stQuality,
                subtitle: l.set_stQualitySub,
                control: const SetSeg(SettingKey.galleryQuality),
              ),
            ],
          ),
          SettingsSection(
            title: l.set_stRoots,
            subtitle: l.set_stRootsSub,
            children: [
              for (final r in st.roots)
                SettingsRow(
                  key: Key('root-${r.id}'),
                  minHeight: 50,
                  leading: UiGlyph(
                    SettingsGlyphs.folder,
                    size: 16,
                    color: c.faint,
                  ),
                  title: r.path,
                  titleStyle: UiText.mono(12.5, color: c.ink),
                  control: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: Text(
                          st.slices.isEmpty
                              ? '—'
                              : l.set_stCount(SettingsFormat.count(r.images)),
                          style: UiText.mono(12, color: c.muted),
                        ),
                      ),
                      SettingsIconBtn(
                        glyph: SettingsGlyphs.external,
                        tooltip: l.set_open,
                        onTap: () => s.actions.onOpenGalleryRoot(r.id),
                      ),
                      SettingsIconBtn(
                        key: Key('root-remove-${r.id}'),
                        glyph: UiGlyphs.close,
                        tooltip: l.set_stRemoveRoot,
                        onTap: () => s.actions.onRemoveGalleryRoot(r.id),
                      ),
                    ],
                  ),
                ),
              SettingsBlock(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SettingsBtn(
                      label: l.set_stAddFolder,
                      glyph: UiGlyphs.plus,
                      onTap: s.actions.onAddGalleryRoot,
                    ),
                    SettingsBtn(
                      label: l.set_stImportIndex,
                      glyph: SettingsGlyphs.file,
                      onTap: s.actions.onImportTagIndex,
                    ),
                    if (st.lastScanAt != null)
                      Text(
                        l.set_stLastScan(
                          SettingsFormat.ago(context, st.lastScanAt!, d.now),
                          SettingsFormat.count(st.imageCount),
                        ),
                        style: UiText.sans(11, color: c.faint),
                      ),
                  ],
                ),
              ),
            ],
          ),
          SettingsSection(
            title: l.set_stMaintain,
            children: [
              SettingsRow(
                anchor: 'rescan',
                title: l.set_stRescan,
                subtitle: l.set_stRescanSub,
                control: SettingsBtn(
                  key: const Key('rescan'),
                  label: st.scanning ? l.set_stScanning : l.set_stScan,
                  glyph: UiGlyphs.refresh,
                  small: true,
                  onTap: st.scanning ? null : s.actions.onRescanGallery,
                ),
              ),
              SettingsRow(
                title: l.set_stCleanThumbs,
                subtitle: l.set_stCleanThumbsSub,
                control: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    _ThumbQuota(st),
                    SettingsBtn(
                      key: const Key('clean-thumbs'),
                      label: l.set_stClean,
                      small: true,
                      onTap: () => s.confirm(
                        title: l.set_stCleanTitle,
                        body: l.set_stCleanBody,
                        confirm: l.set_stClean,
                        onConfirm: s.actions.onCleanThumbnails,
                      ),
                    ),
                  ],
                ),
              ),
              SettingKeyRow(
                SettingKey.thumbnailCacheLimitGb,
                title: l.set_stThumbnailCacheLimit,
                subtitle: l.set_stThumbnailCacheLimitSub,
                control: SetSlider(
                  SettingKey.thumbnailCacheLimitGb,
                  width: 200,
                  label: (x) => '${x.round()} GB',
                ),
              ),
              SettingsRow(
                anchor: 'clean-draft-backups',
                title: l.set_stCleanDraftBackups,
                subtitle: l.set_stCleanDraftBackupsSub,
                control: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    Text(
                      st.slices.isEmpty
                          ? '—'
                          : SettingsFormat.bytes(st.draftBackupBytes),
                      key: const Key('draft-backups-size'),
                      style: UiText.mono(12, color: c.muted),
                    ),
                    SettingsBtn(
                      key: const Key('clean-draft-backups'),
                      label: l.set_stClean,
                      small: true,
                      onTap: st.slices.isNotEmpty && st.draftBackupBytes == 0
                          ? null
                          : () => s.confirm(
                              title: l.set_stCleanDraftBackupsTitle,
                              body: l.set_stCleanDraftBackupsBody,
                              confirm: l.set_stClean,
                              danger: true,
                              onConfirm: s.actions.onCleanDraftBackups,
                            ),
                    ),
                  ],
                ),
              ),
              SettingKeyRow(
                SettingKey.appDataPath,
                title: l.set_stAppData,
                subtitle: l.set_stAppDataSub,
                control: const SetPath(
                  SettingKey.appDataPath,
                  width: 300,
                  open: false,
                  defaultPath: './user-data/hive',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────── 词库与缓存 ─────────────────────────────

class SettingsDictionaryPage extends StatelessWidget {
  const SettingsDictionaryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    final s = SettingsScope.of(context);
    final d = s.data;
    final dc = d.dictionaries;
    Widget cache(SettingsCacheKind k, String title, String sub) {
      final retained = dc.caches[k];
      final (n, b) = retained ?? (0, 0);
      return SettingsRow(
        anchor: 'cache-${k.name}',
        title: title,
        subtitle: sub,
        control: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text(
              retained == null
                  ? '—'
                  : l.set_dcCacheSize(
                      SettingsFormat.count(n),
                      SettingsFormat.bytes(b),
                    ),
              style: UiText.mono(12, color: c.muted),
            ),
            SettingsBtn(
              key: Key('clear-${k.name}'),
              label: l.set_clear,
              glyph: SettingsGlyphs.trash,
              small: true,
              onTap: n == 0
                  ? null
                  : () => s.confirm(
                      title: l.set_dcClearTitle(title),
                      body: l.set_dcClearBody,
                      confirm: l.set_clear,
                      danger: true,
                      onConfirm: () => s.actions.onClearCache(k),
                    ),
            ),
          ],
        ),
      );
    }

    Widget hit(String title, SettingsCacheStat? x) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: UiText.sans(12, color: c.muted)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  if (x?.hitRate != null && !x!.images)
                    Text(
                      l.settings_hitRate,
                      key: const Key('cache-hit-rate-label'),
                      style: UiText.sans(10.5, color: c.faint),
                    ),
                  Text(
                    x?.hitRate == null
                        ? '—'
                        : SettingsFormat.percent(x!.hitRate!),
                    style: UiText.mono(
                      12,
                      weight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                ],
              ),
            ],
          ),
          SettingsBar(value: x?.hitRate ?? 0),
          Text(
            x == null
                ? ''
                : x.images
                ? l.set_dcImagesUnit(SettingsFormat.count(x.entries))
                : l.set_dcEntries(SettingsFormat.count(x.entries)),
            style: UiText.mono(11, color: c.faint),
          ),
        ],
      ),
    );

    return SettingsPageFrame(
      title: SettingsPageTitle(
        eyebrow: SettingsFormat.eyebrow(SettingsPageId.dictionaries),
        title: l.set_pageDictionaries,
        description: l.set_dcDesc,
      ),
      aside: [SettingsHint.text(context, l.set_dcTip)],
      children: [
        SettingsSection(
          title: l.set_dcTags,
          subtitle: l.set_dcTagsSub,
          children: [
            SettingsRow(
              key: const Key('dictionary-base-row'),
              title: l.set_dcBase,
              control: Tooltip(
                message: 'Tag · ${dc.dataVersion}',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    SettingsDot(
                      dc.tagCount > 0 ? SettingsTone.ok : SettingsTone.idle,
                    ),
                    Text(
                      l.set_dcBaseValue(
                        SettingsFormat.count(dc.tagCount),
                        dc.wikiCount == null
                            ? '—'
                            : SettingsFormat.count(dc.wikiCount!),
                      ),
                      style: UiText.sans(12, color: c.ink),
                    ),
                  ],
                ),
              ),
            ),
            if (dc.update case final update?)
              SettingsRow(
                key: const Key('dictionary-supplement-row'),
                title: l.set_dcSupplement,
                belowSpacing: update.busy ? 10 : 0,
                subtitle: [
                  l.set_dcSources(update.tagDate, update.wikiDate),
                  if (update.checking)
                    l.set_dcCheckingUpdates
                  else if (update.checkFailed)
                    '${l.set_dcCheckFailed}${update.checkedAt == null ? '' : ' · ${l.set_dcLastChecked('${SettingsFormat.date(update.checkedAt!.toLocal())} ${SettingsFormat.time(update.checkedAt!.toLocal())}')}'}'
                  else if (update.checkedAt != null)
                    '${update.tagInstalled && update.wikiInstalled ? (update.wikiNeedsRefresh ? l.set_dcWikiRefreshAvailable : l.set_dcLatest) : l.set_dcUpdatesAvailable} · ${l.set_dcLastChecked('${SettingsFormat.date(update.checkedAt!.toLocal())} ${SettingsFormat.time(update.checkedAt!.toLocal())}')}',
                ].join('\n'),
                control: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    SettingsBtn(
                      key: const Key('dictionary-check-updates'),
                      label: update.checking
                          ? l.set_dcCheckingUpdates
                          : l.set_dcCheckUpdates,
                      small: true,
                      onTap: update.busy || update.checking
                          ? null
                          : s.actions.onCheckDictionaryUpdates,
                    ),
                    Tooltip(
                      message:
                          '${update.tagSource} · ${update.tagDate} · ${SettingsFormat.bytes(update.tagBytes)}${update.tagInstalledDate.isEmpty ? '' : '\n${l.set_dcInstalled} ${update.tagInstalledDate}'}',
                      child: SettingsBtn(
                        key: const Key('dictionary-update-tags'),
                        label: update.tagInstalled
                            ? 'Tag · ${l.set_dcInstalled}'
                            : l.set_dcUpdateTags,
                        small: true,
                        onTap:
                            update.busy ||
                                update.checking ||
                                update.tagInstalled
                            ? null
                            : () => s.actions.onUpdateDictionary(
                                SettingsDictionaryKind.tags,
                              ),
                      ),
                    ),
                    Tooltip(
                      message:
                          '${update.wikiSource} · ${update.wikiDate} · ${SettingsFormat.bytes(update.wikiBytes)}${update.wikiInstalledDate.isEmpty ? '' : '\n${l.set_dcInstalled} ${update.wikiInstalledDate}'}${update.wikiNeedsRefresh ? '\n${l.set_dcRefreshWikiTip}' : ''}',
                      child: SettingsBtn(
                        key: const Key('dictionary-update-wiki'),
                        label: update.wikiNeedsRefresh
                            ? l.set_dcRefreshWiki
                            : update.wikiInstalled
                            ? 'Wiki · ${l.set_dcInstalled}'
                            : l.set_dcUpdateWiki,
                        small: true,
                        onTap:
                            update.busy ||
                                update.checking ||
                                (update.wikiInstalled &&
                                    !update.wikiNeedsRefresh)
                            ? null
                            : () => s.actions.onUpdateDictionary(
                                SettingsDictionaryKind.wiki,
                              ),
                      ),
                    ),
                  ],
                ),
                below: update.phase == SettingsDictionaryPhase.idle
                    ? null
                    : Padding(
                        padding: EdgeInsets.only(top: update.busy ? 10 : 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (update.busy) ...[
                              LinearProgressIndicator(
                                value:
                                    update.phase ==
                                            SettingsDictionaryPhase
                                                .downloading &&
                                        update.total > 0
                                    ? (update.received / update.total).clamp(
                                        0,
                                        1,
                                      )
                                    : MediaQuery.disableAnimationsOf(context)
                                    ? 0
                                    : null,
                                minHeight: 3,
                              ),
                              const SizedBox(height: 8),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    update.cancelling
                                        ? l.set_dcCancelling
                                        : switch (update.phase) {
                                            SettingsDictionaryPhase
                                                .downloading =>
                                              l.set_dcDownloading(
                                                SettingsFormat.bytes(
                                                  update.received,
                                                ),
                                                SettingsFormat.bytes(
                                                  update.total,
                                                ),
                                              ),
                                            SettingsDictionaryPhase.verifying =>
                                              l.set_dcVerifying,
                                            SettingsDictionaryPhase.importing =>
                                              l.set_dcImporting(
                                                SettingsFormat.count(
                                                  update.rows,
                                                ),
                                              ),
                                            SettingsDictionaryPhase
                                                .publishing =>
                                              l.set_dcPublishing,
                                            SettingsDictionaryPhase.done =>
                                              l.set_dcChanged(
                                                SettingsFormat.count(
                                                  update.added,
                                                ),
                                                SettingsFormat.count(
                                                  update.updated,
                                                ),
                                              ),
                                            SettingsDictionaryPhase.failed =>
                                              l.set_dcUpdateFailed,
                                            SettingsDictionaryPhase.cancelled =>
                                              l.set_dcUpdateCancelled,
                                            _ => '',
                                          },
                                    style: UiText.sans(
                                      11,
                                      color:
                                          update.phase ==
                                              SettingsDictionaryPhase.failed
                                          ? c.error
                                          : c.muted,
                                    ),
                                  ),
                                ),
                                if (update.busy &&
                                    update.phase !=
                                        SettingsDictionaryPhase.publishing)
                                  SettingsBtn(
                                    key: const Key('dictionary-update-cancel'),
                                    label: l.set_cancel,
                                    small: true,
                                    onTap: update.cancelling
                                        ? null
                                        : s.actions.onCancelDictionaryUpdate,
                                  ),
                              ],
                            ),
                            if (update.phase == SettingsDictionaryPhase.done &&
                                update.added + update.updated > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  l.set_dcRagSyncTip,
                                  style: UiText.sans(11, color: c.muted),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            SettingsRow(
              title: l.set_dcCooc,
              subtitle: l.set_dcCoocSub,
              control: Text(
                l.set_dcEntries(SettingsFormat.count(dc.cooccurrence)),
                style: UiText.mono(12, color: c.ink),
              ),
            ),
            SettingsRow(
              title: l.set_dcTranslate,
              subtitle: l.set_dcTranslateSub,
              control: SettingsJump(
                page: SettingsPageId.models,
                value: Text(
                  dc.translationModel ?? l.set_tileNoModel,
                  style: UiText.sans(12, color: c.muted),
                ),
              ),
            ),
          ],
        ),
        SettingsSection(
          title: l.set_dcCaches,
          subtitle: l.set_dcCachesSub,
          children: [
            cache(
              SettingsCacheKind.danbooru,
              l.set_dcDanbooru,
              l.set_dcDanbooruSub,
            ),
            cache(
              SettingsCacheKind.translation,
              l.set_dcTranslation,
              l.set_dcTranslationSub,
            ),
          ],
        ),
        SettingsSection(
          title: l.set_dcStats,
          children: [
            SettingsBlock(
              child: Row(
                spacing: 16,
                children: [
                  hit(l.set_dcL1, dc.l1),
                  hit(l.set_dcL2, dc.l2),
                  hit(l.set_dcL3, dc.l3),
                ],
              ),
            ),
            SettingKeyRow(
              SettingKey.cacheStatsAutoRefresh,
              title: l.set_dcAutoRefresh,
              subtitle: dc.statsUpdatedAt == null
                  ? null
                  : l.set_dcUpdated(
                      SettingsFormat.ago(
                        context,
                        dc.statsUpdatedAt!,
                        d.now,
                        seconds: true,
                      ),
                    ),
              control: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  const SetSwitch(SettingKey.cacheStatsAutoRefresh),
                  SettingsBtn(
                    label: l.set_dcResetStats,
                    small: true,
                    tone: SettingsBtnTone.ghost,
                    onTap: s.actions.onResetCacheStats,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 进存储页时，上次占用统计已超过 [maxAge] 就在后台重算（10-27）；正在算或还没算过不重复触发。
class _StaleStorageRefresh extends StatefulWidget {
  const _StaleStorageRefresh({
    required this.measuredAt,
    required this.computing,
    required this.onRefresh,
    required this.child,
  });
  final DateTime? measuredAt;
  final bool computing;
  final VoidCallback onRefresh;
  final Widget child;
  static const maxAge = Duration(minutes: 5);

  @override
  State<_StaleStorageRefresh> createState() => _StaleStorageRefreshState();
}

class _StaleStorageRefreshState extends State<_StaleStorageRefresh> {
  @override
  void initState() {
    super.initState();
    final at = widget.measuredAt;
    if (!widget.computing &&
        at != null &&
        DateTime.now().difference(at) > _StaleStorageRefresh.maxAge) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onRefresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 缩略图配额：「2.26 / 20 GB」+ 一条细比例条；悬停显示张数与统计时间。
class _ThumbQuota extends StatelessWidget {
  const _ThumbQuota(this.st);
  final SettingsStorageData st;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final ready = st.slices.isNotEmpty;
    final limit = st.thumbnailLimit;
    final ratio = ready && limit > 0
        ? (st.thumbnailBytes / limit).clamp(0.0, 1.0)
        : 0.0;
    final tone = ratio >= .9
        ? c.warn
        : ratio >= .75
        ? c.amber
        : c.accent;
    final at = st.measuredAt;
    return Tooltip(
      key: const Key('thumb-quota'),
      message: ready && at != null
          ? l.set_stThumbQuotaTip(
              st.thumbnailCount,
              SettingsFormat.ago(context, at, DateTime.now()),
            )
          : '',
      waitDuration: const Duration(milliseconds: 400),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 5,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: ready ? SettingsFormat.gbFine(st.thumbnailBytes) : '—',
                  style: UiText.mono(12, color: c.ink),
                ),
                TextSpan(
                  // 上限总是整数 GB，和下面滑杆的「20 GB」写法一致。
                  text: ' / ${(limit / (1024 * 1024 * 1024)).round()} GB',
                  style: UiText.mono(12, color: c.faint),
                ),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              key: const Key('thumb-quota-bar'),
              width: 96,
              height: 3,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: c.control)),
                  FractionallySizedBox(
                    widthFactor: ratio,
                    heightFactor: 1,
                    child: ColoredBox(color: tone),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
