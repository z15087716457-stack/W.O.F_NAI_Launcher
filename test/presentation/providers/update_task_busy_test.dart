import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_system.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/bulk_operation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_text_agent_provider.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/game_designer_wiring.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/rp_designer_wiring.dart';
import 'package:nai_launcher/presentation/providers/nav_activity_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_runner.dart';
import 'package:nai_launcher/presentation/widgets/common/update_check_dialog.dart';

class _Rag extends RagController {
  @override
  RagStatus build() => const RagStatus();
}

class _Generation extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();
  void emit(bool running) => state = ImageGenerationState(
    status: running ? GenerationStatus.generating : GenerationStatus.idle,
  );
}

class _Explore extends ExploreRunRunner {
  @override
  ExploreRunRunnerState build() => const ExploreRunRunnerState();
  void emit(bool running) => state = ExploreRunRunnerState(isRunning: running);
}

class _Bulk extends BulkOperationNotifier {
  @override
  BulkOperationState build() => const BulkOperationState();
  void editingStack(bool value) =>
      state = BulkOperationState(isOperationInProgress: value);
}

class _Activity extends NavActivityNotifier {
  @override
  NavActivityState build() => const NavActivityState();
  void emit(List<NavBackgroundTask> tasks) =>
      state = NavActivityState(tasks: tasks);
}

class _Agent extends NaiAgentWorkspaceController {
  _Agent()
    : super(
        store: AgentWorkspaceStore(Directory('unused-test-store')),
        startClient: (a, b, c, d, e) =>
            throw StateError('No host should start'),
        initialWorkspaceName: 'test',
        initialChatName: 'test',
      );
  final runtimes = <AgentChatRuntime>[];
  @override
  Iterable<AgentChatRuntime> get heldRuntimes => runtimes;
  void changed() => notifyListeners();
  @override
  Future<void> close() async {}
}

void main() {
  late ProviderContainer container;
  var restarts = 0;
  setUp(() {
    restarts = 0;
    container = ProviderContainer(
      overrides: [
        ragControllerProvider.overrideWith(_Rag.new),
        settingsRestartProvider.overrideWithValue(() async {
          restarts++;
        }),
        imageGenerationNotifierProvider.overrideWith(_Generation.new),
        styleGenerationProvider.overrideWith(_Generation.new),
        textAgentControllerProvider.overrideWith((ref) => _Agent()),
        rpDesignerControllerProvider('rp').overrideWith((ref) => _Agent()),
        gameDesignerControllerProvider('game').overrideWith((ref) => _Agent()),
        exploreRunRunnerProvider.overrideWith(_Explore.new),
        navActivityProvider.overrideWith(_Activity.new),
        bulkOperationNotifierProvider.overrideWith(_Bulk.new),
        naiAgentControllerProvider.overrideWith((ref) => _Agent()),
      ],
    );
  });
  tearDown(() => container.dispose());
  void observe() {
    container.listen(updateTaskBusyProvider, (_, __) {});
  }

  test('late agents and both designers block until the last task stops', () {
    observe();
    final agents = [
      naiAgentControllerProvider,
      textAgentControllerProvider,
      rpDesignerControllerProvider('rp'),
      gameDesignerControllerProvider('game'),
    ];
    for (final provider in agents) {
      expect(container.exists(provider), isFalse);
    }
    final running = <_Agent>[];
    for (final provider in agents) {
      final agent = container.read(provider) as _Agent;
      running.add(agent);
      final runtime = AgentChatRuntime(
        AgentWorkspace(
          id: 'w',
          name: 'w',
          directory: Directory('unused'),
          createdAt: DateTime(2026),
        ),
        AgentChat(
          id: 'chat',
          workspaceId: 'w',
          title: 'test',
          createdAt: DateTime(2026),
        ),
        const AgentComposerState(),
      );
      agent.runtimes.add(runtime);
      runtime.running = true;
      agent.changed();
      expect(container.read(updateTaskBusyProvider), isTrue);
      runtime.running = false;
      agent.changed();
      expect(container.read(updateTaskBusyProvider), isFalse);
    }
    for (final agent in running) {
      agent.runtimes.single.pendingSends = 1;
      agent.changed();
    }
    for (final agent in running) {
      expect(container.read(updateTaskBusyProvider), isTrue);
      agent.runtimes.single.pendingSends = 0;
      agent.changed();
    }
    expect(container.read(updateTaskBusyProvider), isFalse);
  });

  testWidgets('restart checks again after pending settings writes', (
    tester,
  ) async {
    late SettingsSystemActions actions;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            actions = SettingsSystemActions(context, ref);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final style =
        container.read(styleGenerationProvider.notifier) as _Generation;
    final restart = actions.restart();
    style.emit(true);
    await expectLater(restart, throwsStateError);
    expect(restarts, 0);
    style.emit(false);
    await actions.restart();
    expect(restarts, 1);
  });

  test('inline gallery writes block installation without a rail task', () {
    observe();
    final bulk =
        container.read(bulkOperationNotifierProvider.notifier) as _Bulk;
    bulk.editingStack(true);
    expect(container.read(navActivityProvider).tasks, isEmpty);
    expect(container.read(updateTaskBusyProvider), isTrue);
    bulk.editingStack(false);
    expect(container.read(updateTaskBusyProvider), isFalse);
  });

  test('opening update protection never initializes a closed Agent', () {
    observe();
    expect(container.read(updateTaskBusyProvider), isFalse);
    expect(container.exists(naiAgentControllerProvider), isFalse);
  });
  test(
    'generation, exploration and unfinished background tasks block installation',
    () {
      observe();
      final generation =
          container.read(imageGenerationNotifierProvider.notifier)
              as _Generation;
      generation.emit(true);
      expect(container.read(updateTaskBusyProvider), isTrue);
      generation.emit(false);
      expect(container.read(updateTaskBusyProvider), isFalse);
      final style =
          container.read(styleGenerationProvider.notifier) as _Generation;
      style.emit(true);
      expect(container.read(updateTaskBusyProvider), isTrue);
      style.emit(false);
      expect(container.read(updateTaskBusyProvider), isFalse);
      final explore =
          container.read(exploreRunRunnerProvider.notifier) as _Explore;
      explore.emit(true);
      expect(container.read(updateTaskBusyProvider), isTrue);
      explore.emit(false);
      final activity =
          container.read(navActivityProvider.notifier) as _Activity;
      for (final source in NavTaskSource.values) {
        activity.emit([NavBackgroundTask(id: 'task', source: source)]);
        expect(container.read(updateTaskBusyProvider), isTrue);
        activity.emit([
          NavBackgroundTask(id: 'task', source: source, finished: true),
        ]);
        expect(container.read(updateTaskBusyProvider), isFalse);
      }
    },
  );
  test(
    'all retained Agent chats block while starting, queued, running or compacting',
    () {
      final agent = container.read(naiAgentControllerProvider) as _Agent;
      final workspace = AgentWorkspace(
        id: 'w',
        name: 'w',
        directory: Directory('unused'),
        createdAt: DateTime(2026),
      );
      final runtime = AgentChatRuntime(
        workspace,
        AgentChat(
          id: 'background-chat',
          workspaceId: 'w',
          title: 'test',
          createdAt: DateTime(2026),
        ),
        const AgentComposerState(),
      );
      agent.runtimes.add(runtime);
      observe();
      expect(container.read(updateTaskBusyProvider), isFalse);
      for (final set in <void Function(bool)>[
        (v) => runtime.running = v,
        (v) => runtime.starting = v,
        (v) => runtime.compacting = v,
        (v) => runtime.waitingForSlot = v,
        (v) => runtime.pendingSends = v ? 1 : 0,
      ]) {
        set(true);
        agent.changed();
        expect(container.read(updateTaskBusyProvider), isTrue);
        set(false);
        agent.changed();
        expect(container.read(updateTaskBusyProvider), isFalse);
      }
    },
  );
  test(
    'a new dialog checks an Agent created after the earlier dialog closed',
    () async {
      final first = container.listen(updateTaskBusyProvider, (_, __) {});
      expect(container.read(updateTaskBusyProvider), isFalse);
      first.close();
      await container.pump();
      final agent = container.read(naiAgentControllerProvider) as _Agent;
      final workspace = AgentWorkspace(
        id: 'w',
        name: 'w',
        directory: Directory('unused'),
        createdAt: DateTime(2026),
      );
      agent.runtimes.add(
        AgentChatRuntime(
          workspace,
          AgentChat(
            id: 'later-chat',
            workspaceId: 'w',
            title: 'test',
            createdAt: DateTime(2026),
          ),
          const AgentComposerState(),
        )..running = true,
      );
      observe();
      expect(container.read(updateTaskBusyProvider), isTrue);
      expect(container.exists(naiAgentControllerProvider), isTrue);
    },
  );
}
