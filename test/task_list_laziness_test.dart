import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/models/aria2_instance.dart';
import 'package:setsuna/pages/download_page/components/task_list_view.dart';
import 'package:setsuna/pages/download_page/components/task_tile.dart';
import 'package:setsuna/pages/download_page/enums.dart';
import 'package:setsuna/pages/download_page/models/download_task.dart';
import 'package:setsuna/repositories/instance_repository.dart';
import 'package:setsuna/services/builtin_instance_service.dart';
import 'package:setsuna/services/instance_manager.dart';

class _EmptyRepository extends InstanceRepository {
  @override
  Future<InstanceLoadResult> load() async =>
      const InstanceLoadResult(instances: [], credentialsBlocked: false);
}

class _IdleEngine implements BuiltinInstanceService {
  @override
  bool isRunning() => false;

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DownloadTask _task(int index) {
  return DownloadTask(
    id: 'task-$index',
    name: 'archive-$index.iso',
    status: DownloadStatus.stopped,
    progress: 1,
    downloadSpeed: '0 B/s',
    uploadSpeed: '0 B/s',
    size: '1.0 GB',
    completedSize: '1.0 GB',
    isLocal: true,
    instanceId: 'builtin',
    dir: '/tmp/downloads',
    totalLengthBytes: 1000000000,
    completedLengthBytes: 1000000000,
    downloadSpeedBytes: 0,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a 1000-task list only builds the visible rows', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final manager = InstanceManager(
      repository: _EmptyRepository(),
      builtinInstanceService: _IdleEngine(),
    );
    addTearDown(manager.dispose);
    // A connected built-in row keeps the list in its normal state instead of
    // the empty state.
    manager.updateInstanceInList(
      'builtin',
      ConnectionStatus.connected,
      version: '2.5.5',
    );

    final tasks = List<DownloadTask>.generate(1000, _task);
    await tester.pumpWidget(
      ChangeNotifierProvider<InstanceManager>.value(
        value: manager,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: TaskListView(
              tasks: tasks,
              instanceNames: const {'builtin': 'Built-in'},
              selectedTaskKeys: const {},
              hasActiveViewFilters: false,
              showProgressBar: true,
              selectionMode: false,
              onTaskTap: (_) {},
              onTaskLongPress: (_) {},
              onTaskSelectionToggle: (_) {},
              onTaskUpdated: () {},
              onAddTask: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Only the rows that fit (plus the small cache extent) are built; a
    // non-lazy column would build all 1000.
    final builtRows = tester.widgetList<TaskTile>(find.byType(TaskTile)).length;
    expect(builtRows, greaterThan(0));
    expect(builtRows, lessThan(40));
    expect(tester.takeException(), isNull);

    // Scrolling to the end still resolves the last task.
    await tester.scrollUntilVisible(
      find.text('archive-999.iso'),
      600,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 200,
    );
    expect(find.text('archive-999.iso'), findsOneWidget);
  });
}
