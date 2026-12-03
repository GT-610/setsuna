import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setsuna/pages/download_page/enums.dart';
import 'package:setsuna/pages/download_page/models/download_task.dart';
import 'package:setsuna/services/desktop_progress_service.dart';

DownloadTask _task({
  required String id,
  required DownloadStatus status,
  String? taskStatus,
  int totalBytes = 0,
  int completedBytes = 0,
  bool isSeeder = false,
}) {
  return DownloadTask(
    id: id,
    name: id,
    status: status,
    taskStatus: taskStatus,
    progress: 0,
    downloadSpeed: '0 B/s',
    uploadSpeed: '0 B/s',
    size: '0 B',
    completedSize: '0 B',
    isLocal: true,
    instanceId: 'builtin',
    totalLengthBytes: totalBytes,
    completedLengthBytes: completedBytes,
    isSeeder: isSeeder,
  );
}

void main() {
  test('aggregates progress across active downloads', () {
    final progress = calculateDesktopProgress(
      enabled: true,
      tasks: <DownloadTask>[
        _task(
          id: 'one',
          status: DownloadStatus.active,
          taskStatus: 'active',
          totalBytes: 100,
          completedBytes: 25,
        ),
        _task(
          id: 'two',
          status: DownloadStatus.active,
          taskStatus: 'active',
          totalBytes: 300,
          completedBytes: 175,
        ),
        _task(
          id: 'paused',
          status: DownloadStatus.waiting,
          taskStatus: 'paused',
          totalBytes: 100,
          completedBytes: 90,
        ),
      ],
    );

    expect(progress, 0.5);
  });

  test('ignores seeding tasks and clears when no download is active', () {
    final progress = calculateDesktopProgress(
      enabled: true,
      tasks: <DownloadTask>[
        _task(
          id: 'seed',
          status: DownloadStatus.active,
          taskStatus: 'active',
          totalBytes: 100,
          completedBytes: 100,
          isSeeder: true,
        ),
      ],
    );

    expect(progress, desktopProgressCleared);
  });

  test('uses indeterminate progress when active size is unknown', () {
    final progress = calculateDesktopProgress(
      enabled: true,
      tasks: <DownloadTask>[
        _task(
          id: 'metadata',
          status: DownloadStatus.active,
          taskStatus: 'active',
        ),
      ],
    );

    expect(progress, desktopProgressIndeterminate);
  });

  test(
    'serializes updates and applies the latest requested progress',
    () async {
      final firstCall = Completer<void>();
      final releaseFirstCall = Completer<void>();
      final applied = <double>[];
      final service = DesktopProgressService(
        isSupported: true,
        setProgress: (progress) async {
          applied.add(progress);
          if (!firstCall.isCompleted) {
            firstCall.complete();
            await releaseFirstCall.future;
          }
        },
      );

      final first = service.synchronize(
        enabled: true,
        tasks: <DownloadTask>[
          _task(
            id: 'one',
            status: DownloadStatus.active,
            taskStatus: 'active',
            totalBytes: 100,
            completedBytes: 25,
          ),
        ],
      );
      await firstCall.future;
      final latest = service.synchronize(
        enabled: true,
        tasks: <DownloadTask>[
          _task(
            id: 'one',
            status: DownloadStatus.active,
            taskStatus: 'active',
            totalBytes: 100,
            completedBytes: 75,
          ),
        ],
      );
      releaseFirstCall.complete();
      await Future.wait(<Future<void>>[first, latest]);

      expect(applied, <double>[0.25, 0.75]);
    },
  );

  test('continues updating after an unchanged synchronization', () async {
    final applied = <double>[];
    final service = DesktopProgressService(
      isSupported: true,
      setProgress: (progress) async => applied.add(progress),
    );

    final firstTasks = <DownloadTask>[
      _task(
        id: 'one',
        status: DownloadStatus.active,
        taskStatus: 'active',
        totalBytes: 100,
        completedBytes: 25,
      ),
    ];
    await service.synchronize(enabled: true, tasks: firstTasks);
    await service.synchronize(enabled: true, tasks: firstTasks);
    await service.synchronize(
      enabled: true,
      tasks: <DownloadTask>[
        _task(
          id: 'one',
          status: DownloadStatus.active,
          taskStatus: 'active',
          totalBytes: 100,
          completedBytes: 75,
        ),
      ],
    );

    expect(applied, <double>[0.25, 0.75]);
  });

  test('does not call unsupported desktop integrations', () async {
    var called = false;
    final service = DesktopProgressService(
      isSupported: false,
      setProgress: (progress) async => called = true,
    );

    await service.clear();

    expect(called, isFalse);
  });

  test('applies the clear progress value on supported platforms', () async {
    final applied = <double>[];
    final service = DesktopProgressService(
      isSupported: true,
      setProgress: (progress) async => applied.add(progress),
    );

    await service.clear();

    expect(applied, <double>[desktopProgressCleared]);
  });

  test('processes a newer progress after the in-flight one fails', () async {
    final firstStarted = Completer<void>();
    final releaseFirst = Completer<void>();
    var calls = 0;
    final applied = <double>[];
    final service = DesktopProgressService(
      isSupported: true,
      setProgress: (progress) async {
        calls++;
        if (calls == 1) {
          firstStarted.complete();
          await releaseFirst.future;
          throw PlatformException(code: 'taskbar_failure');
        }
        applied.add(progress);
      },
    );

    final first = service.synchronize(
      enabled: true,
      tasks: <DownloadTask>[
        _task(
          id: 'one',
          status: DownloadStatus.active,
          taskStatus: 'active',
          totalBytes: 100,
          completedBytes: 25,
        ),
      ],
    );
    await firstStarted.future;
    final second = service.synchronize(
      enabled: true,
      tasks: <DownloadTask>[
        _task(
          id: 'one',
          status: DownloadStatus.active,
          taskStatus: 'active',
          totalBytes: 100,
          completedBytes: 75,
        ),
      ],
    );
    releaseFirst.complete();
    await Future.wait(<Future<void>>[first, second]);

    expect(applied, <double>[0.75]);
  });

  test('retries the same progress after a platform failure', () async {
    var attempts = 0;
    final applied = <double>[];
    final service = DesktopProgressService(
      isSupported: true,
      setProgress: (progress) async {
        attempts++;
        if (attempts == 1) {
          throw PlatformException(code: 'taskbar_failure');
        }
        applied.add(progress);
      },
    );

    final tasks = <DownloadTask>[
      _task(
        id: 'one',
        status: DownloadStatus.active,
        taskStatus: 'active',
        totalBytes: 100,
        completedBytes: 40,
      ),
    ];
    await service.synchronize(enabled: true, tasks: tasks);
    // The first synchronization failed, so nothing is applied yet.
    expect(applied, isEmpty);
    await service.synchronize(enabled: true, tasks: tasks);
    // The unchanged desired state is retried because the failure did not
    // count as applied.
    expect(applied, <double>[0.4]);
    expect(attempts, 2);
  });
}
