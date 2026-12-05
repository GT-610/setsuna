import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/models/settings.dart';
import 'package:setsuna/pages/download_page/components/task_details_dialog.dart';
import 'package:setsuna/pages/download_page/enums.dart';
import 'package:setsuna/pages/download_page/models/download_task.dart';
import 'package:setsuna/pages/download_page/services/download_task_service.dart';
import 'package:setsuna/services/download_data_service.dart';
import 'package:setsuna/services/instance_manager.dart';
import 'package:setsuna/services/settings_service.dart';

import 'support/memory_settings_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('task details dialog lays out at 900px', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final settings = Settings(
      repository: MemorySettingsRepository(<String, dynamic>{}),
    );
    addTearDown(settings.dispose);
    await settings.loadSettings();
    final settingsService = SettingsService();
    settingsService.initialize(settings);
    final manager = InstanceManager();
    addTearDown(manager.dispose);
    final data = DownloadDataService();
    addTearDown(data.dispose);

    final task = DownloadTask(
      id: 'gid1',
      name: 'a-very-long-torrent-name-that-should-not-break-the-layout.iso',
      status: DownloadStatus.active,
      progress: 0.42,
      downloadSpeed: '1.2 MB/s',
      uploadSpeed: '12 KB/s',
      size: '2.4 GB',
      completedSize: '1.0 GB',
      isLocal: true,
      instanceId: 'builtin',
      dir: '/Users/someone/Downloads/a/deep/path/that/is/long',
      totalLengthBytes: 2400000000,
      completedLengthBytes: 1000000000,
      downloadSpeedBytes: 1200000,
      connections: 16,
      numSeeders: 3,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          ChangeNotifierProvider<InstanceManager>.value(value: manager),
          ChangeNotifierProvider<DownloadDataService>.value(value: data),
          ChangeNotifierProvider<SettingsService>.value(value: settingsService),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => TaskDetailsDialog.showTaskDetailsDialog(
                    context,
                    task,
                    () => [task],
                    const {'builtin': 'Built-in Instance'},
                    (ctx, t, colors) =>
                        DownloadTaskService.getStatusInfo(ctx, t, colors),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TabBar), findsWidgets);

    // Both tabs must lay out without overflow too.
    await tester.tap(find.text('Files').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The collapsed advanced block holds the piece map, trackers and the
    // per-task options editor; expanding it must still fit the dialog.
    await tester.tap(find.text('Overview').last);
    await tester.pumpAndSettle();
    final advanced = find.text('Show advanced options').first;
    await tester.ensureVisible(advanced);
    await tester.pumpAndSettle();
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Pop the dialog so its refresh timer is cancelled through PopScope
    // before the test framework checks for pending timers.
    Navigator.of(tester.element(find.byType(Dialog))).pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The schedule ticker belongs to the app, so stop it explicitly here.
    settingsService.dispose();
  });
}
