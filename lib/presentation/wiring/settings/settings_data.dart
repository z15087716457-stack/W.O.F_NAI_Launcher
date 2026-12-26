import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_version.dart';
import '../../../core/rag/rag_settings.dart';
import '../../../core/services/system_font_service.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/upscale/local_upscale_models.dart';
import '../../../data/services/anlas_statistics_service.dart';
import '../../../data/services/anlas_usage_metrics.dart';
import '../../../data/services/danbooru_auth_service.dart';
import '../../../data/services/opus_battery_history.dart';
import '../../prompt_assistant/models/prompt_assistant_models.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../../data/providers/account_manager_provider.dart';
import '../../../data/providers/auth_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../providers/canvas_channel_provider.dart';
import '../../providers/cost_estimate_provider.dart';
import '../../providers/font_provider.dart';
import '../../providers/generation/image_workflow_controller.dart';
import '../../providers/generation/local_upscale_provider.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/online_gallery_blacklist_provider.dart';
import '../../../data/providers/proxy_settings_provider.dart';
import '../../providers/rag_model_download_provider.dart';
import '../../providers/rag_provider.dart';
import '../../providers/update_provider.dart';
import '../../ui/channel/channel_contract.dart';
import '../../ui/settings/settings_contract.dart';
import '../../ui/settings/settings_format.dart';
import '../opus_battery_mapping.dart';
import 'settings_accounts.dart';
import 'settings_agent.dart';
import 'settings_backups.dart';
import 'settings_connections.dart';
import 'settings_edits.dart';
import 'settings_inventory.dart';
import 'settings_storage_snapshot.dart';
import 'settings_caches.dart';
import 'settings_dictionary_update.dart';
import 'settings_models.dart';
import 'settings_rag.dart';
import 'settings_rag_startup.dart';
import 'settings_shortcuts.dart';
import 'settings_storage.dart';
import 'settings_system.dart';
import 'settings_upscale.dart';
import 'settings_values.dart';

SettingsValueLabel settingsValueLabels(
  BuildContext context,
  SettingsViewData data,
) {
  final labels = <SettingKey, Map<String, String>>{
    for (final key in SettingKey.values)
      key: {
        for (final choice in SettingSpec.of(key).choices)
          choice: SettingsFormat.choice(context, key, choice),
        for (final option in data.options[key] ?? const <SettingsOption>[])
          option.value: option.label,
      },
  };
  final l = context.l10n;
  return (key, value) {
    if (value == null) return l.set_defaultTag;
    if (value is bool) return value ? l.set_on : l.set_off;
    if (value is num) {
      return switch (key) {
        SettingKey.uiScale => '${(value * 100).round()}%',
        SettingKey.costThreshold => '${value.round()} Anlas',
        SettingKey.opusLowThreshold => '${value.round()}%',
        SettingKey.seedInputNoise ||
        SettingKey.seedLatentNoise => value.toStringAsFixed(2),
        _ => '${value.round()}',
      };
    }
    return labels[key]?[value] ?? value.toString();
  };
}

Map<SettingKey, List<SettingsOption>> settingsOptions(
  BuildContext context,
  WidgetRef ref,
  List<LocalUpscaleModel> upscale,
) {
  final config = ref.watch(promptAssistantConfigProvider);
  final font = ref.watch(fontNotifierProvider);
  final availableFonts = {
    ...{
      for (final item in [...bundledPresets, ...GoogleFontPresets.all, font])
        item.key: item,
    },
    for (final name in ref.watch(systemFontsProvider).valueOrNull ?? <String>[])
      'system:$name': FontConfig(
        displayName: name,
        fontFamily: name,
        source: FontSource.system,
      ),
  };
  return {
    SettingKey.fontFamily: [
      SettingsOption(
        value: 'system',
        label: FontConfig.defaultFont.displayName,
      ),
      for (final item in availableFonts.values)
        if (item != FontConfig.defaultFont)
          SettingsOption(
            value: item.key,
            label: item.displayName,
            detail: item.source.name,
          ),
    ],
    SettingKey.defaultAccount: [
      for (final account in ref.watch(accountManagerNotifierProvider).accounts)
        SettingsOption(value: account.id, label: account.displayName),
    ],
    SettingKey.agentCacheWarming: [
      SettingsOption(value: 'off', label: context.l10n.set_agCacheOff),
      SettingsOption(
        value: 'streaming',
        label: context.l10n.set_agCacheStreaming,
      ),
      SettingsOption(
        value: 'idle',
        label: context.l10n.set_agCacheIdle,
        subtitle: context.l10n.set_agCacheIdleCost,
      ),
    ],
    SettingKey.agentModel: [
      for (final provider in config.providers.where((p) => p.enabled))
        for (final model
            in config
                .modelsForProvider(providerId: provider.id)
                .where((m) => !m.isPlaceholder))
          SettingsOption(
            value: jsonEncode([provider.id, model.name]),
            label: model.displayName,
            detail: provider.name,
            // 与服务商设置页一致：预设用品牌图标，自定义 / OpenAI 兼容端点才用字母块。
            logoAsset: providerUsesMark(provider)
                ? null
                : provider.preset?.logoAsset,
            mark: providerUsesMark(provider)
                ? provider.name.characters.take(2).toString().toUpperCase()
                : null,
            color: 0xff266eff,
          ),
    ],
    SettingKey.upscaleDefault: [
      for (final model in upscale)
        SettingsOption(value: 'local:${model.id}', label: model.name),
      const SettingsOption(value: 'comfyui', label: 'ComfyUI'),
      const SettingsOption(value: 'novelai', label: 'NovelAI'),
    ],
  };
}

/// 今天（本地 0 点起）的电池消耗与回充；当前账号今天不足两次采样为 null。
OpusBatteryUsage? settingsBatteryToday(WidgetRef ref, DateTime now) {
  final account = ref.watch(authNotifierProvider.select((a) => a.accountId));
  final samples =
      ref.watch(opusBatteryHistoryProvider).valueOrNull?[account] ?? const [];
  final midnight = DateTime(now.year, now.month, now.day);
  if (samples.where((s) => !s.at.isBefore(midnight)).length < 2) return null;
  return opusBatteryUsage(samples, midnight, now);
}

SettingsViewData settingsViewData(
  BuildContext context,
  WidgetRef ref,
  SettingsPageId page,
) {
  final now = DateTime.now();
  final isOverview = page == SettingsPageId.overview;
  final needsGeneration = page == SettingsPageId.generation;
  final needsAccounts = isOverview || page == SettingsPageId.account;
  final needsTodayUsed = needsAccounts || needsGeneration;
  final activeAccountId = ref.watch(
    authNotifierProvider.select((s) => s.accountId),
  );
  final todayCost = needsTodayUsed
      ? ref.watch(
              anlasStatisticsServiceProvider.select(
                (v) => v.valueOrNull?.todayCostFor(activeAccountId),
              ),
            ) ??
            0
      : 0;
  final metrics = needsGeneration
      ? ref.watch(anlasUsageMetricsProvider).valueOrNull?.at(now)
      : null;
  final accountMetrics = needsGeneration
      ? (ref.exists(anlasUsageMetricsProvider)
            ? ref
                  .read(anlasUsageMetricsProvider.notifier)
                  .metricsFor(activeAccountId)
                  .at(now)
            : metrics)
      : null;
  final metricsTodayCost =
      accountMetrics?.hourly.fold<int>(0, (sum, value) => sum + value) ?? 0;
  final todayUsed = todayCost > metricsTodayCost ? todayCost : metricsTodayCost;
  final accounts = needsAccounts
      ? settingsAccountsData(settingsAccountFacts(ref), todayUsed: todayUsed)
      : SettingsAccountData(todayUsed: todayUsed);
  final values = ref.watch(settingsValuesProvider);
  final edits = ref.watch(settingsEditsProvider);
  final config = ref.watch(promptAssistantConfigProvider);
  final showsUpscale = page == SettingsPageId.upscale || isOverview;
  final installedModels = showsUpscale
      ? ref.watch(localUpscaleModelsProvider)
      : null;
  final gpu = showsUpscale ? ref.watch(settingsGpuProvider) : null;
  final upscaleModels = showsUpscale
      ? installedModels?.valueOrNull ?? const <LocalUpscaleModel>[]
      : [...localUpscaleCatalog, ...advancedUpscaleCatalog];
  final workflow = showsUpscale
      ? ref.watch(imageWorkflowControllerProvider.select((w) => w.upscale))
      : const UpscaleWorkflowSettings();
  final needsRag =
      page == SettingsPageId.rag ||
      isOverview ||
      page == SettingsPageId.generation;
  final ragSettings = needsRag
      ? ref.watch(ragSettingsProvider)
      : const RagSettings();
  final ragStatus = needsRag ? ref.watch(ragControllerProvider) : null;
  final runtime = page == SettingsPageId.rag
      ? ref.watch(ragRuntimeInfoProvider)
      : const AsyncLoading<Never>();
  final rag = needsRag
      ? settingsRagData(
          ragSettings,
          ragStatus!,
          runtime,
          ref.watch(ragModelDownloadProvider),
          ref.watch(settingsRagSessionProvider),
          page == SettingsPageId.rag
              ? ref.watch(settingsRagWeightsProvider).valueOrNull
              : null,
          indexBytes: page == SettingsPageId.rag
              ? ref.watch(settingsIndexBytesProvider).valueOrNull
              : null,
          preparing: ref.watch(settingsRagStartupProvider),
          downloadPartial:
              page == SettingsPageId.rag &&
              ref.watch(ragEmbeddingFilesProvider).valueOrNull?.partial == true,
        )
      : const SettingsRagData();
  final isStoragePage = page == SettingsPageId.storage || isOverview;
  final storage = isStoragePage
      ? ref.watch(settingsStorageDataProvider)
      : const AsyncLoading<SettingsStorageData>();
  final generation = needsGeneration
      ? ref.watch(generationRequestParamsProvider)
      : null;
  final battery = needsGeneration
      ? uiBatteryOf(ref.watch(subscriptionNotifierProvider).subscription)
      : null;
  final batteryToday = battery == null ? null : settingsBatteryToday(ref, now);
  final translation = config.interfaceFor(LauncherInterface.translate);
  final tagTranslation = config.interfaceFor(LauncherInterface.tagTranslate);
  final needsPrivacy = page == SettingsPageId.privacy;
  final blacklist = needsPrivacy
      ? ref.watch(onlineGalleryBlacklistNotifierProvider)
      : null;
  final danbooru = needsPrivacy ? ref.watch(danbooruAuthProvider) : null;
  final needsNetwork = page == SettingsPageId.network;
  final network = needsNetwork ? ref.watch(settingsNetworkProvider) : null;
  final update = ref.watch(updateStateProvider);
  final needsModels = page == SettingsPageId.models || isOverview;
  final models = needsModels
      ? settingsModelsData(context, ref)
      : const SettingsModelsData();
  final attention = isOverview
      ? <SettingsAttention>[
          if (update.hasNewVersion)
            SettingsAttention(
              kind: SettingsAttentionKind.update,
              tone: SettingsTone.warn,
              subject: update.versionInfo?.version ?? '',
              bytes: update.versionInfo?.primaryAsset?.size ?? 0,
            ),
          for (final source in rag.sources.where(
            (s) => s.state == SettingsRagState.paused,
          ))
            SettingsAttention(
              kind: SettingsAttentionKind.ragPaused,
              tone: SettingsTone.warn,
              subject: source.kind.name,
              done: source.done,
              total: source.total,
            ),
          for (final account in accounts.accounts.where((a) => a.expired))
            SettingsAttention(
              kind: SettingsAttentionKind.credentialExpired,
              tone: SettingsTone.error,
              subject: account.name,
            ),
          for (final provider in models.providers.where(
            (p) => p.status == SettingsTone.error,
          ))
            SettingsAttention(
              kind: SettingsAttentionKind.providerDown,
              tone: SettingsTone.error,
              subject: provider.name,
            ),
        ]
      : const <SettingsAttention>[];
  final lastScan = isStoragePage ? ref.watch(settingsLastScanProvider) : null;
  final configurationKey = isStoragePage
      ? ref.watch(settingsStorageSignatureProvider).valueOrNull
      : null;
  final previousMeasurement = storage.valueOrNull;
  final cachedMeasurement = isStoragePage
      ? ref.watch(settingsStorageCachedProvider).valueOrNull
      : null;
  final measured =
      previousMeasurement != null &&
          (previousMeasurement.configurationKey == null ||
              previousMeasurement.configurationKey == configurationKey)
      ? previousMeasurement
      : cachedMeasurement?.configurationKey == configurationKey
      ? cachedMeasurement
      : null;
  final dictionary = page == SettingsPageId.dictionaries
      ? ref.watch(settingsDictionaryDataProvider).valueOrNull
      : null;
  final cacheFootprint = page == SettingsPageId.dictionaries
      ? ref.watch(settingsCacheFootprintProvider).valueOrNull
      : null;
  final cacheStats = page == SettingsPageId.dictionaries
      ? ref.watch(settingsCacheStatsProvider).valueOrNull
      : null;
  final locations = isStoragePage
      ? ref.watch(settingsStorageLocationsProvider).valueOrNull
      : null;
  return SettingsViewData(
    page: page,
    values: values,
    now: now,
    version: AppVersion.versionName,
    options: settingsOptions(context, ref, upscaleModels),
    modified: {
      for (final key in SettingKey.values)
        if (values[key] !=
            (key == SettingKey.upscaleDefault
                ? 'local:anime'
                : SettingSpec.of(key).defaultValue))
          key,
    },
    lastChange: edits.last,
    recent: edits.entries.map((e) => e.change).take(5).toList(),
    restartPending: edits.restartPending,
    attention: attention,
    account: accounts,
    canvas: SettingsCanvasData(
      channel: page == SettingsPageId.canvas || isOverview
          ? ref.watch(canvasChannelNotifierProvider)
          : const ChannelSettings(),
    ),
    shortcuts: page == SettingsPageId.shortcuts
        ? settingsShortcutsData(context, ref)
        : const SettingsShortcutsData(),
    generation: SettingsGenerationData(
      estimate: generation == null
          ? null
          : SettingsCostEstimate(
              model: generation.model,
              width: generation.width,
              height: generation.height,
              steps: generation.steps,
              images: ref.watch(imagesPerRequestProvider),
              cost: ref.watch(estimatedCostProvider),
            ),
      hourlyUsage: accountMetrics?.hourly ?? const [],
      warningsToday: accountMetrics?.warnings ?? 0,
      maxSingleToday: accountMetrics?.maxDeduction ?? 0,
      estimatedDropsToday: accountMetrics?.estimatedDrops ?? 0,
      maxEstimatedDropToday: accountMetrics?.maxEstimatedDrop ?? 0,
      mergedDropsToday: accountMetrics?.mergedDrops ?? 0,
      battery: battery,
      batteryUsedToday: batteryToday?.used,
      batteryRechargedToday: batteryToday?.recharged ?? 0,
      exhaustedToday: accountMetrics?.exhaustedConfirms ?? 0,
      billedToday: accountMetrics?.billedCount ?? 0,
      translationModel: translation.isConfigured ? translation.model : null,
      ragTagsReady: ragSettings.enabled && (ragStatus?.available ?? false),
    ),
    storage: isStoragePage
        ? SettingsStorageData(
            slices: measured?.slices ?? const [],
            diskLabel: measured?.diskLabel ?? locations?.diskLabel ?? '',
            diskFree: measured?.diskFree,
            computing:
                storage.isLoading &&
                (measured == null ||
                    ref.watch(settingsStorageManualRefreshProvider)),
            roots:
                locations?.roots.map((root) {
                  final previous = measured?.roots.where(
                    (r) => r.id == root.id,
                  );
                  final old = previous?.firstOrNull;
                  return old == null
                      ? root
                      : SettingsGalleryRoot(
                          id: root.id,
                          path: root.path,
                          images: old.images,
                        );
                }).toList() ??
                measured?.roots ??
                const [],
            imageCount: measured?.imageCount ?? 0,
            lastScanAt: lastScan,
            scanning: ref.watch(settingsStorageBusyProvider),
            thumbnailBytes: measured?.thumbnailBytes ?? 0,
            thumbnailCount: measured?.thumbnailCount ?? 0,
            measuredAt: measured?.measuredAt,
            thumbnailLimit:
                locations?.thumbnailLimit ?? measured?.thumbnailLimit ?? 0,
            folderNames:
                locations?.folderNames ?? measured?.folderNames ?? const {},
            folderPaths: locations?.folderPaths ?? const {},
            imageSaveDirectory: locations?.imageSaveDirectory ?? '',
          )
        : const SettingsStorageData(),
    dictionaries: page == SettingsPageId.dictionaries
        ? SettingsDictionaryData(
            tagCount: dictionary?.tagCount ?? 0,
            dataVersion: dictionary?.dataVersion ?? '',
            wikiCount: dictionary?.wikiCount,
            update: ref.watch(settingsDictionaryUpdateProvider),
            cooccurrence: dictionary?.cooccurrence ?? 0,
            translationModel: tagTranslation.isConfigured
                ? tagTranslation.model
                : null,
            caches: {
              if (cacheFootprint != null)
                for (final entry in cacheFootprint.entries)
                  entry.key: (entry.value.entries, entry.value.bytes),
            },
            l1: cacheStats == null
                ? null
                : SettingsCacheStat(
                    hitRate: cacheStats.l1HitRate,
                    entries: cacheStats.l1MemorySize,
                  ),
            l2: cacheStats == null
                ? null
                : SettingsCacheStat(
                    hitRate: cacheStats.l2HitRate,
                    entries: cacheStats.l2HiveSize,
                  ),
            l3: cacheStats == null
                ? null
                : SettingsCacheStat(
                    hitRate: null,
                    entries: cacheStats.l3DatabaseImageCount,
                    images: true,
                  ),
            statsUpdatedAt: cacheStats?.lastUpdated,
          )
        : const SettingsDictionaryData(),
    models: models,
    agent: page == SettingsPageId.agent
        ? settingsAgentData(ref, context, inspect: true)
        : const SettingsAgentData(),
    rag: rag,
    upscale: showsUpscale
        ? settingsUpscaleData(
            upscaleModels,
            ref.watch(settingsUpscaleOperationProvider),
            ref.watch(advancedUpscaleInstallProvider),
            workflow,
            l10n: context.l10n,
            gpu: gpu?.valueOrNull,
            checkingGpu: gpu?.isLoading ?? false,
            modelsKnown: installedModels?.hasValue ?? false,
          )
        : const SettingsUpscaleData(),
    bridges: page == SettingsPageId.bridges || isOverview
        ? settingsBridgesData(context, ref)
        : const SettingsBridgesData(),
    network: network != null
        ? SettingsNetworkData(
            systemProxy: ref.watch(detectedSystemProxyProvider).valueOrNull,
            endpoints: network.endpoints,
            checking: network.checking,
            checkedViaProxy: network.checkedViaProxy,
            checkedAt: network.checkedAt,
          )
        : const SettingsNetworkData(),
    privacy: blacklist != null && danbooru != null
        ? SettingsPrivacyData(
            blacklist: blacklist.effectiveTags.toList()..sort(),
            danbooruUser: danbooru.isLoggedIn ? danbooru.user?.name : null,
            lastSyncAt: blacklist.lastSyncAt,
            syncing: blacklist.isSyncing,
          )
        : const SettingsPrivacyData(),
    backup: page == SettingsPageId.backup
        ? ref.watch(settingsBackupDataProvider).valueOrNull ??
              const SettingsBackupData()
        : const SettingsBackupData(),
    about: settingsAboutData(
      update,
      page == SettingsPageId.about
          ? ref.watch(settingsUpdateCheckedAtProvider).valueOrNull
          : null,
    ),
  );
}
