import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/pages/download_page/components/task_tile.dart';
import 'package:setsuna/pages/download_page/enums.dart';
import 'package:setsuna/pages/download_page/models/download_task.dart';

void main() {
  DownloadTask buildTask() {
    return DownloadTask(
      id: 'task-1',
      name: 'ubuntu-24.04.iso',
      status: DownloadStatus.active,
      progress: 0.42,
      downloadSpeed: '12.4 MB/s',
      uploadSpeed: '0 B/s',
      size: '2.4 GB',
      completedSize: '1.0 GB',
      isLocal: true,
      instanceId: 'builtin',
      dir: '/tmp/downloads',
      totalLengthBytes: 2400000000,
      completedLengthBytes: 1000000000,
      downloadSpeedBytes: 12400000,
    );
  }

  Widget buildTile({
    required DownloadTask task,
    bool selectionMode = false,
    bool isSelected = false,
    VoidCallback? onTap,
  }) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: TaskTile(
          task: task,
          instanceNames: const {'builtin': 'Built-in'},
          showInstanceName: false,
          selectionMode: selectionMode,
          isSelected: isSelected,
          showProgressBar: true,
          onTap: onTap ?? () {},
          onSelectionToggle: () {},
          onLongPress: () {},
          onTaskUpdated: () {},
        ),
      ),
    );
  }

  testWidgets('task tile renders a native list row with progress', (
    tester,
  ) async {
    await tester.pumpWidget(buildTile(task: buildTask()));

    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('ubuntu-24.04.iso'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('1.0 GB / 2.4 GB'), findsOneWidget);
  });

  testWidgets('task tile opens details on tap', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      buildTile(task: buildTask(), onTap: () => tapped = true),
    );

    await tester.tap(find.text('ubuntu-24.04.iso'));
    await tester.pump();

    expect(tapped, isTrue);
  });

  testWidgets('selection mode shows a checkbox instead of the status icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTile(task: buildTask(), selectionMode: true, isSelected: true),
    );

    expect(find.byType(Checkbox), findsOneWidget);
    expect(find.byIcon(Icons.file_download), findsNothing);
  });
}
