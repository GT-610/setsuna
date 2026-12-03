import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setsuna/pages/download_page/enums.dart';
import 'package:setsuna/pages/download_page/models/download_task.dart';
import 'package:setsuna/services/power_management_service.dart';

DownloadTask _task({
  required DownloadStatus status,
  String? taskStatus,
  bool isSeeder = false,
}) {
  return DownloadTask(
    id: 'task',
    name: 'task',
    status: status,
    taskStatus: taskStatus,
    progress: 0,
    downloadSpeed: '0 B/s',
    uploadSpeed: '0 B/s',
    size: '0 B',
    completedSize: '0 B',
    isLocal: true,
    instanceId: 'builtin',
    isSeeder: isSeeder,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('setsuna/power_management_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('only prevents sleep for active non-seeding downloads', () {
    expect(
      shouldPreventSystemSleep(
        enabled: true,
        tasks: <DownloadTask>[
          _task(status: DownloadStatus.active, taskStatus: 'active'),
        ],
      ),
      isTrue,
    );
    expect(
      shouldPreventSystemSleep(
        enabled: true,
        tasks: <DownloadTask>[
          _task(
            status: DownloadStatus.active,
            taskStatus: 'active',
            isSeeder: true,
          ),
          _task(status: DownloadStatus.waiting, taskStatus: 'paused'),
        ],
      ),
      isFalse,
    );
    expect(
      shouldPreventSystemSleep(
        enabled: false,
        tasks: <DownloadTask>[
          _task(status: DownloadStatus.active, taskStatus: 'active'),
        ],
      ),
      isFalse,
    );
  });

  test('serializes platform calls and applies the latest state', () async {
    final firstCall = Completer<void>();
    final releaseFirstCall = Completer<void>();
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (!firstCall.isCompleted) {
        firstCall.complete();
        await releaseFirstCall.future;
      }
      return null;
    });
    final service = PowerManagementService(
      channel: channel,
      isSupported: true,
      isLinux: false,
    );

    final acquire = service.synchronize(
      enabled: true,
      tasks: <DownloadTask>[
        _task(status: DownloadStatus.active, taskStatus: 'active'),
      ],
    );
    await firstCall.future;
    final release = service.release();
    releaseFirstCall.complete();
    await Future.wait(<Future<void>>[acquire, release]);

    expect(calls.map((call) => call.arguments), <Object?>[
      <String, Object>{'enabled': true},
      <String, Object>{'enabled': false},
    ]);
  });

  test('continues updating after an unchanged synchronization', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    final service = PowerManagementService(
      channel: channel,
      isSupported: true,
      isLinux: false,
    );
    final activeTasks = <DownloadTask>[
      _task(status: DownloadStatus.active, taskStatus: 'active'),
    ];

    await service.synchronize(enabled: true, tasks: activeTasks);
    await service.synchronize(enabled: true, tasks: activeTasks);
    await service.release();

    expect(calls.map((call) => call.arguments), <Object?>[
      <String, Object>{'enabled': true},
      <String, Object>{'enabled': false},
    ]);
  });

  test('uses the Linux inhibitor for enable and disable updates', () async {
    final applied = <bool>[];
    var disposed = false;
    final service = PowerManagementService(
      isSupported: true,
      isLinux: true,
      setLinuxInhibitor: (enabled) async => applied.add(enabled),
      disposeLinuxInhibitor: () async => disposed = true,
    );

    await service.synchronize(
      enabled: true,
      tasks: <DownloadTask>[
        _task(status: DownloadStatus.active, taskStatus: 'active'),
      ],
    );
    await service.dispose();

    expect(applied, <bool>[true, false]);
    expect(disposed, isTrue);
  });

  test('reacquires the Linux inhibitor after a failed release', () async {
    final calls = <bool>[];
    final service = PowerManagementService(
      isSupported: true,
      isLinux: true,
      setLinuxInhibitor: (enabled) async {
        calls.add(enabled);
        if (!enabled && calls.length == 2) {
          throw StateError('close failed');
        }
      },
      disposeLinuxInhibitor: () async {},
    );

    await service.synchronize(
      enabled: true,
      tasks: <DownloadTask>[
        _task(status: DownloadStatus.active, taskStatus: 'active'),
      ],
    );
    await service.release();
    // The failed release must not be recorded as applied; enabling again
    // has to reacquire the inhibitor.
    await service.synchronize(
      enabled: true,
      tasks: <DownloadTask>[
        _task(status: DownloadStatus.active, taskStatus: 'active'),
      ],
    );

    expect(calls, <bool>[true, false, true]);
  });

  test('does not call unsupported platform integrations', () async {
    var called = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      called = true;
      return null;
    });
    final service = PowerManagementService(
      channel: channel,
      isSupported: false,
      isLinux: false,
    );

    await service.release();

    expect(called, isFalse);
  });

  test(
    'processes a newer sleep request after the in-flight one fails',
    () async {
      final firstStarted = Completer<void>();
      final releaseFirst = Completer<void>();
      final calls = <bool>[];
      final service = PowerManagementService(
        channel: channel,
        isSupported: true,
        isLinux: false,
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add((call.arguments! as Map)['enabled']! as bool);
        if (calls.length == 1) {
          firstStarted.complete();
          await releaseFirst.future;
          throw PlatformException(code: 'assertion_failed');
        }
        return null;
      });

      final first = service.release();
      await firstStarted.future;
      final second = service.synchronize(
        enabled: true,
        tasks: <DownloadTask>[
          _task(status: DownloadStatus.active, taskStatus: 'active'),
        ],
      );
      releaseFirst.complete();
      await Future.wait(<Future<void>>[first, second]);

      expect(calls, <bool>[false, true]);
    },
  );

  test('retries the same inhibitor state after a platform failure', () async {
    var attempts = 0;
    final service = PowerManagementService(
      channel: channel,
      isSupported: true,
      isLinux: false,
    );
    final activeTasks = <DownloadTask>[
      _task(status: DownloadStatus.active, taskStatus: 'active'),
    ];

    messenger.setMockMethodCallHandler(channel, (call) async {
      attempts++;
      if (attempts == 1) {
        throw PlatformException(code: 'assertion_failed');
      }
      return null;
    });

    await service.synchronize(enabled: true, tasks: activeTasks);
    // The first attempt failed, so the inhibitor is still released.
    await service.synchronize(enabled: true, tasks: activeTasks);
    // The unchanged desired state is retried because the failure did not
    // count as applied.
    expect(attempts, 2);
    await service.release();
  });
}
