import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../pages/download_page/enums.dart';
import '../pages/download_page/models/download_task.dart';
import '../utils/logging.dart';

const double desktopProgressCleared = -1;
const double desktopProgressIndeterminate = 2;

double calculateDesktopProgress({
  required bool enabled,
  required List<DownloadTask> tasks,
}) {
  if (!enabled) {
    return desktopProgressCleared;
  }

  final activeDownloads = tasks.where(
    (task) =>
        task.status == DownloadStatus.active &&
        task.taskStatus == 'active' &&
        !task.isSeeder,
  );
  var totalBytes = 0;
  var completedBytes = 0;
  var hasActiveDownloads = false;
  for (final task in activeDownloads) {
    hasActiveDownloads = true;
    totalBytes += task.totalLengthBytes;
    completedBytes += task.completedLengthBytes;
  }

  if (!hasActiveDownloads) {
    return desktopProgressCleared;
  }
  if (totalBytes <= 0) {
    return desktopProgressIndeterminate;
  }
  return (completedBytes / totalBytes).clamp(0.0, 1.0);
}

class DesktopProgressService with Loggable {
  DesktopProgressService({
    Future<void> Function(double progress)? setProgress,
    @visibleForTesting bool? isSupported,
  }) : _setProgress = setProgress ?? _platformSetProgress,
       _isSupported = isSupported ?? (Platform.isWindows || Platform.isMacOS);

  static const MethodChannel _windowsChannel = MethodChannel(
    'setsuna/desktop_progress',
  );
  static const MethodChannel _macosChannel = MethodChannel(
    'setsuna/desktop_progress',
  );

  static Future<void> _platformSetProgress(double progress) {
    if (Platform.isWindows) {
      return _windowsChannel.invokeMethod<void>('setProgress', <String, Object>{
        'progress': progress,
      });
    }
    return _macosChannel.invokeMethod<void>('setProgress', <String, Object>{
      'progress': progress < 0 || progress > 1
          ? progress
          : progress.clamp(0.0, 1.0),
    });
  }

  final Future<void> Function(double progress) _setProgress;
  final bool _isSupported;
  double? _desiredProgress;
  double? _appliedProgress;
  Future<void>? _syncLoop;

  Future<void> synchronize({
    required bool enabled,
    required List<DownloadTask> tasks,
  }) {
    if (!_isSupported) {
      return Future<void>.value();
    }

    _desiredProgress = calculateDesktopProgress(enabled: enabled, tasks: tasks);
    final activeLoop = _syncLoop;
    if (activeLoop != null) {
      return activeLoop;
    }

    final loop = Future<void>.microtask(_runSyncLoop);
    _syncLoop = loop;
    return loop;
  }

  Future<void> clear() {
    return synchronize(enabled: false, tasks: const <DownloadTask>[]);
  }

  Future<void> _runSyncLoop() async {
    try {
      while (_desiredProgress != _appliedProgress) {
        final progress = _desiredProgress!;
        try {
          await _setProgress(progress);
        } on MissingPluginException {
          // The integration is genuinely absent on this build; stop
          // retrying so the loop does not spin forever.
          w('Desktop progress integration is unavailable');
          _appliedProgress = progress;
          continue;
        } on PlatformException catch (error, stackTrace) {
          // Keep the desired/applied gap so the next synchronization
          // retries instead of silently treating the failure as applied.
          w(
            'Failed to update desktop download progress',
            error: error,
            stackTrace: stackTrace,
          );
          // The platform state no longer matches what we last recorded, so
          // force a reconciliation even if the next desired value equals it.
          _appliedProgress = null;
          // A newer progress value may have replaced the failed request
          // while it was in flight; process that instead of dropping it.
          if (_desiredProgress == progress) {
            break;
          }
          continue;
        } catch (error, stackTrace) {
          w(
            'Failed to update desktop download progress',
            error: error,
            stackTrace: stackTrace,
          );
          _appliedProgress = null;
          if (_desiredProgress == progress) {
            break;
          }
          continue;
        }
        _appliedProgress = progress;
      }
    } finally {
      _syncLoop = null;
    }
  }
}
