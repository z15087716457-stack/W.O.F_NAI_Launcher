import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/storage_keys.dart';
import '../../core/storage/local_storage_service.dart';

class ShareImageSettings {
  const ShareImageSettings({
    this.protectionMode = false,
    this.stripMetadataForCopyAndDrag = false,
    this.confirmDangerousActions = true,
    this.warnExternalImageSend = true,
    this.preventOverwrite = true,
    this.warnHighAnlasCost = false,
    this.highAnlasCostThreshold = 50,
    this.confirmOpusExhausted = true,
    this.warnLowOpusBattery = true,
    this.lowOpusBatteryThreshold = 10,
    this.opusCapsuleStyle = OpusCapsuleStyle.cell,
  });

  final bool protectionMode;
  final bool stripMetadataForCopyAndDrag;
  final bool confirmDangerousActions;
  final bool warnExternalImageSend;
  final bool preventOverwrite;
  final bool warnHighAnlasCost;
  final int highAnlasCostThreshold;

  /// V5 电池（常规与备用）耗尽后，第一次按 Anlas 生成前先确认；每个会话确认一次。
  final bool confirmOpusExhausted;

  /// 常规电池降到 [lowOpusBatteryThreshold] 以下时在顶栏胶囊旁提示一次。
  final bool warnLowOpusBattery;
  final int lowOpusBatteryThreshold;
  final OpusCapsuleStyle opusCapsuleStyle;

  bool get effectiveStripMetadataForCopyAndDrag => stripMetadataForCopyAndDrag;

  bool get effectiveConfirmDangerousActions => confirmDangerousActions;

  bool get effectiveWarnExternalImageSend => warnExternalImageSend;

  bool get effectivePreventOverwrite => preventOverwrite;

  bool get effectiveWarnHighAnlasCost =>
      warnHighAnlasCost && highAnlasCostThreshold > 0;

  @Deprecated('Use protectionMode instead.')
  bool get assetProtectionMode => protectionMode;

  ShareImageSettings copyWith({
    bool? protectionMode,
    bool? stripMetadataForCopyAndDrag,
    bool? confirmDangerousActions,
    bool? warnExternalImageSend,
    bool? preventOverwrite,
    bool? warnHighAnlasCost,
    int? highAnlasCostThreshold,
    bool? confirmOpusExhausted,
    bool? warnLowOpusBattery,
    int? lowOpusBatteryThreshold,
    OpusCapsuleStyle? opusCapsuleStyle,
  }) {
    return ShareImageSettings(
      protectionMode: protectionMode ?? this.protectionMode,
      stripMetadataForCopyAndDrag:
          stripMetadataForCopyAndDrag ?? this.stripMetadataForCopyAndDrag,
      confirmDangerousActions:
          confirmDangerousActions ?? this.confirmDangerousActions,
      warnExternalImageSend:
          warnExternalImageSend ?? this.warnExternalImageSend,
      preventOverwrite: preventOverwrite ?? this.preventOverwrite,
      warnHighAnlasCost: warnHighAnlasCost ?? this.warnHighAnlasCost,
      highAnlasCostThreshold:
          highAnlasCostThreshold ?? this.highAnlasCostThreshold,
      confirmOpusExhausted: confirmOpusExhausted ?? this.confirmOpusExhausted,
      warnLowOpusBattery: warnLowOpusBattery ?? this.warnLowOpusBattery,
      lowOpusBatteryThreshold:
          lowOpusBatteryThreshold ?? this.lowOpusBatteryThreshold,
      opusCapsuleStyle: opusCapsuleStyle ?? this.opusCapsuleStyle,
    );
  }
}

/// 生图页顶栏额度胶囊里 V5 电池格的样式。
enum OpusCapsuleStyle {
  cell,
  percent,
  hidden;

  static OpusCapsuleStyle parse(String? value) => values.firstWhere(
    (style) => style.name == value,
    orElse: () => OpusCapsuleStyle.cell,
  );
}

final shareImageSettingsProvider =
    NotifierProvider<ShareImageSettingsNotifier, ShareImageSettings>(
      ShareImageSettingsNotifier.new,
    );

class ShareImageSettingsNotifier extends Notifier<ShareImageSettings> {
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  @override
  ShareImageSettings build() {
    final protectionMode =
        _storage.getSetting<bool>(StorageKeys.protectionMode) ??
        _storage.getSetting<bool>(
          StorageKeys.assetProtectionMode,
          defaultValue: false,
        ) ??
        false;
    return ShareImageSettings(
      protectionMode: protectionMode,
      stripMetadataForCopyAndDrag:
          _storage.getSetting<bool>(
            StorageKeys.shareStripMetadata,
            defaultValue: false,
          ) ??
          false,
      confirmDangerousActions:
          _storage.getSetting<bool>(
            StorageKeys.protectionConfirmDangerousActions,
            defaultValue: true,
          ) ??
          true,
      warnExternalImageSend:
          _storage.getSetting<bool>(
            StorageKeys.protectionWarnExternalImageSend,
            defaultValue: true,
          ) ??
          true,
      preventOverwrite:
          _storage.getSetting<bool>(
            StorageKeys.protectionPreventOverwrite,
            defaultValue: true,
          ) ??
          true,
      warnHighAnlasCost:
          _storage.getSetting<bool>(
            StorageKeys.protectionWarnHighAnlasCost,
            defaultValue: false,
          ) ??
          false,
      highAnlasCostThreshold:
          _storage.getSetting<int>(
            StorageKeys.protectionHighAnlasCostThreshold,
            defaultValue: 50,
          ) ??
          50,
      confirmOpusExhausted:
          _storage.getSetting<bool>(
            StorageKeys.protectionConfirmOpusExhausted,
            defaultValue: true,
          ) ??
          true,
      warnLowOpusBattery:
          _storage.getSetting<bool>(
            StorageKeys.protectionWarnLowOpusBattery,
            defaultValue: true,
          ) ??
          true,
      lowOpusBatteryThreshold:
          (_storage.getSetting<int>(
                    StorageKeys.protectionLowOpusBatteryThreshold,
                    defaultValue: 10,
                  ) ??
                  10)
              .clamp(1, 99)
              .toInt(),
      opusCapsuleStyle: OpusCapsuleStyle.parse(
        _storage.getSetting<String>(StorageKeys.opusBatteryCapsuleStyle),
      ),
    );
  }

  Future<void> setProtectionMode(bool value) async {
    state = state.copyWith(protectionMode: value);
    await _storage.setSetting(StorageKeys.protectionMode, value);
    await _storage.setSetting(StorageKeys.assetProtectionMode, value);
  }

  Future<void> setStripMetadataForCopyAndDrag(bool value) async {
    state = state.copyWith(stripMetadataForCopyAndDrag: value);
    await _storage.setSetting(StorageKeys.shareStripMetadata, value);
  }

  Future<void> setConfirmDangerousActions(bool value) async {
    state = state.copyWith(confirmDangerousActions: value);
    await _storage.setSetting(
      StorageKeys.protectionConfirmDangerousActions,
      value,
    );
  }

  Future<void> setWarnExternalImageSend(bool value) async {
    state = state.copyWith(warnExternalImageSend: value);
    await _storage.setSetting(
      StorageKeys.protectionWarnExternalImageSend,
      value,
    );
  }

  Future<void> setPreventOverwrite(bool value) async {
    state = state.copyWith(preventOverwrite: value);
    await _storage.setSetting(StorageKeys.protectionPreventOverwrite, value);
  }

  Future<void> setWarnHighAnlasCost(bool value) async {
    state = state.copyWith(warnHighAnlasCost: value);
    await _storage.setSetting(StorageKeys.protectionWarnHighAnlasCost, value);
  }

  Future<void> setHighAnlasCostThreshold(int value) async {
    final clamped = value.clamp(1, 9999).toInt();
    state = state.copyWith(highAnlasCostThreshold: clamped);
    await _storage.setSetting(
      StorageKeys.protectionHighAnlasCostThreshold,
      clamped,
    );
  }

  Future<void> setConfirmOpusExhausted(bool value) async {
    state = state.copyWith(confirmOpusExhausted: value);
    await _storage.setSetting(
      StorageKeys.protectionConfirmOpusExhausted,
      value,
    );
  }

  Future<void> setWarnLowOpusBattery(bool value) async {
    state = state.copyWith(warnLowOpusBattery: value);
    await _storage.setSetting(StorageKeys.protectionWarnLowOpusBattery, value);
  }

  Future<void> setLowOpusBatteryThreshold(int value) async {
    final clamped = value.clamp(1, 99).toInt();
    state = state.copyWith(lowOpusBatteryThreshold: clamped);
    await _storage.setSetting(
      StorageKeys.protectionLowOpusBatteryThreshold,
      clamped,
    );
  }

  Future<void> setOpusCapsuleStyle(OpusCapsuleStyle value) async {
    state = state.copyWith(opusCapsuleStyle: value);
    await _storage.setSetting(StorageKeys.opusBatteryCapsuleStyle, value.name);
  }

  @Deprecated('Use setProtectionMode instead.')
  Future<void> setAssetProtectionMode(bool value) async {
    await setProtectionMode(value);
  }
}
