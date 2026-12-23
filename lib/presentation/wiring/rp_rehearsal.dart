part of 'rp_workshop_wiring.dart';

extension _RpRehearsal on _RpWorkshopWiringState {
  Future<void> _rehearse(RpProject draft, int opening) async {
    final original = ref.read(textStudioControllerProvider.notifier);
    final state = ref.read(textStudioControllerProvider);
    if (state.generating || state.compacting) {
      throw StateError(context.l10n.wlWorldlineBusy);
    }
    final models = original.availableModels.where((m) => !m.isOfficialNai);
    if (models.isEmpty) {
      throw StateError(context.l10n.textStudio_noThirdPartyModelsHint);
    }
    final model =
        models
            .where(
              (m) =>
                  m.modelId == state.activeStory?.modelId &&
                  m.providerId == state.activeStory?.providerId,
            )
            .firstOrNull ??
        models.first;
    final parent = ProviderScope.containerOf(context, listen: false);
    final mixer = sound;
    final db = library;
    bool again = true;
    while (mounted && again) {
      final root = await Directory.systemTemp.createTemp('wof-rp-rehearsal-');
      final temp = TextStudioStorageService(rootDirProvider: () async => root);
      ProviderContainer? scope;
      String? storyId;
      try {
        final data = await db.prepareRp(
          draft,
          opening: opening,
          storage: temp,
          model: model,
          origin: (work: 'rp_trial_${draft.id}', edition: 0),
        );
        storyId = data.story.id;
        await temp.saveReadingPrefs(state.readingPrefs.newSession(data.story));
        await temp.saveStories([data.story], lastActiveStoryId: storyId);
        await temp.saveLorebooks(data.lore);
        if (temp.saveStatus.value.failed.isNotEmpty) {
          throw StateError(temp.saveStatus.value.failed);
        }
        final dir = await temp.resolveStoryAudioDir(storyId);
        if (!mounted) return;
        mixer.bindPreviewAudio(storyId, dir.path);
        final child = ProviderContainer(
          parent: parent,
          overrides: [
            textStudioStorageServiceProvider.overrideWithValue(temp),
            textStudioSubPageProvider.overrideWith(
              (_) => TextStudioSubPage.stories,
            ),
            textStudioControllerProvider.overrideWith(
              (local) => original.forRehearsal(
                temp,
                () => local.read(textStoryPiBridgeProvider),
              ),
            ),
            textStoryPiBridgeProvider.overrideWith(createStoryPiBridge),
            textSceneForgeServiceProvider.overrideWith(createSceneForgeService),
            workLibraryProvider.overrideWith((local) {
              final ephemeral = WorkLibraryService(
                Directory(p.join(root.path, 'library')),
              );
              local.onDispose(ephemeral.close);
              return ephemeral;
            }),
          ],
        );
        scope = child;
        await child.read(textStudioControllerProvider.notifier).ensureLoaded();
        if (!mounted) return;
        if (child.read(textStudioControllerProvider).activeStoryId != storyId) {
          throw StateError(context.l10n.rpGameError);
        }
        child
            .read(textStudioControllerProvider.notifier)
            .armRpOpening(data.story);
        final route = MaterialPageRoute<bool>(
          builder: (_) => UncontrolledProviderScope(
            container: child,
            child: _TrialWindow(model: model.displayName),
          ),
        );
        again = await Navigator.of(context).push(route) ?? false;
        await route.completed;
      } finally {
        scope?.dispose();
        if (storyId != null) mixer.bindPreviewAudio(storyId, null);
        mixer.setSuspended(true);
        await mixer.stopPreview();
        await mixer.stopAllAmb(fadeMs: 0);
        await mixer.stopBgm(fadeMs: 0);
        mixer.applyPreferences(
          muted: state.readingPrefs.soundscapeMuted,
          bgmVolume: state.readingPrefs.bgmVolume,
          ambVolume: state.readingPrefs.ambVolume,
          sfxVolume: state.readingPrefs.sfxVolume,
          voiceVolume: state.readingPrefs.voiceVolume,
        );
        mixer.syncGlobalSoundLibrary(state.generalAssets);
        if (mounted) original.restoreStoryAudio();
        await temp.flush();
        for (var i = 0; i < 4 && await root.exists(); i++) {
          try {
            await root.delete(recursive: true);
          } on FileSystemException {
            if (i == 3) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
      }
    }
  }
}

class _TrialWindow extends ConsumerWidget {
  const _TrialWindow({required this.model});
  final String model;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.ui, l = context.l10n;
    void leave(bool reset) {
      ref.read(textStudioControllerProvider.notifier).stopGeneration();
      Navigator.of(context).pop(reset);
    }

    final headerTint =
        Color.lerp(c.panel, c.goldInk, c.dark ? 0.07 : 0.06) ?? c.panel;
    return WindowChromePage(
      captionHeight: 46,
      child: Scaffold(
        backgroundColor: c.page,
        body: Column(
          children: [
            WindowHeader(
              key: const Key('stage-trial-header'),
              dragBackground: true,
              minimumInlineWidth: 640,
              inlineDragWidth: 16,
              decoration: BoxDecoration(
                color: headerTint,
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: LayoutBuilder(
                builder: (_, box) => Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    spacing: 8,
                    children: [
                      UiBtn(
                        key: const Key('stage-exit-trial'),
                        tone: UiBtnTone.ghost,
                        onTap: () => leave(false),
                        children: [
                          const UiGlyph(UiGlyphs.arrowLeft),
                          Text(l.stageRpBack),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: c.goldInk.withValues(
                            alpha: c.dark ? 0.14 : 0.11,
                          ),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: c.goldInk.withValues(alpha: 0.26),
                          ),
                        ),
                        child: Text(
                          l.stageRpTry,
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w500,
                            color: c.goldInk,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Tooltip(
                          message: l.stageRpModel,
                          child: Text(
                            model,
                            style: UiText.sans(12, color: c.muted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      if (box.maxWidth > 840)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 300),
                          child: Text(
                            l.stageRpModel,
                            textAlign: TextAlign.right,
                            style: UiText.sans(11, color: c.faint),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      UiIconBox(
                        key: const Key('stage-reset-trial'),
                        glyph: UiGlyphs.refresh,
                        tooltip: l.stageRpReset,
                        onTap: () => leave(true),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: WindowChromeScope(
                enabled: false,
                draggable: false,
                child: TextStudioWiring(
                  rehearsal: true,
                  onOpenImageGeneration: () => leave(false),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
