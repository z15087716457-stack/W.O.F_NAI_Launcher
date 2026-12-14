import 'package:flutter/widgets.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';

String defaultSoundLabel(BuildContext context, TextSoundAssetSpec spec) =>
    context.l10n.localeName.startsWith('zh') ? spec.labelZh : spec.labelEn;

String studioSoundName(
  BuildContext context,
  String id, {
  List<TextCustomAudioEntry> customEntries = const [],
  Map<String, TextBaseSoundOverride> builtinOverrides = const {},
}) {
  final spec =
      TextSoundscapeCatalog.findAmb(id) ?? TextSoundscapeCatalog.findSfx(id);
  if (spec == null) {
    return TextSoundscapeCatalog.labelFor(id, customEntries: customEntries);
  }
  final label = builtinOverrides[id]?.customLabelZh?.trim() ?? '';
  return label.isNotEmpty ? label : defaultSoundLabel(context, spec);
}

String soundGroupName(BuildContext context, TextSoundCategory group) {
  final l = context.l10n;
  return switch (group) {
    TextSoundCategory.nature => l.rpAmbNature,
    TextSoundCategory.indoor => l.rpAmbIndoor,
    TextSoundCategory.urban => l.rpAmbCity,
    TextSoundCategory.tension => l.rpAmbTension,
    TextSoundCategory.room => l.rpFxRoom,
    TextSoundCategory.props => l.rpFxItems,
    TextSoundCategory.horror => l.rpFxHaunt,
    TextSoundCategory.action => l.rpFxAction,
    TextSoundCategory.tech => l.rpFxTech,
    TextSoundCategory.check => l.rpFxCheck,
  };
}
