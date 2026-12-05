import 'package:flutter/material.dart';
import 'package:provider/provider.dart' as p;

import '../../../generated/l10n/l10n.dart';
import '../../../models/aria2_instance.dart';
import '../../../models/settings.dart';
import '../../../services/download_data_service.dart';
import '../../../services/instance_manager.dart';
import '../../../services/task_bulk_action_service.dart';
import '../../../utils/logging.dart';
import '../enums.dart';
import '../models/download_task.dart';
import '../services/download_task_service.dart';

final _logger = taggedLogger('TaskActionDialogs');

enum TaskActionType { resume, pause, delete }

class _TaskActionOutcome {
  const _TaskActionOutcome({
    this.successCount = 0,
    this.failCount = 0,
    this.indeterminateCount = 0,
    this.skippedCount = 0,
    this.fileDeletionWarningCount = 0,
  });

  factory _TaskActionOutcome.fromBulkResult(TaskBulkActionResult result) {
    return _TaskActionOutcome(
      successCount: result.successCount,
      failCount: result.failureCount,
      indeterminateCount: result.indeterminateCount,
      skippedCount: result.skippedCount,
      fileDeletionWarningCount: result.warningCount,
    );
  }

  final int successCount;
  final int failCount;
  final int indeterminateCount;
  final int skippedCount;
  final int fileDeletionWarningCount;

  _TaskActionOutcome operator +(_TaskActionOutcome other) {
    return _TaskActionOutcome(
      successCount: successCount + other.successCount,
      failCount: failCount + other.failCount,
      indeterminateCount: indeterminateCount + other.indeterminateCount,
      skippedCount: skippedCount + other.skippedCount,
      fileDeletionWarningCount:
          fileDeletionWarningCount + other.fileDeletionWarningCount,
    );
  }

  bool get hasAnyWork =>
      successCount > 0 ||
      failCount > 0 ||
      indeterminateCount > 0 ||
      fileDeletionWarningCount > 0;
}

class TaskActionDialogs {
  static bool canPerformAction(DownloadTask task, TaskActionType actionType) {
    switch (actionType) {
      case TaskActionType.resume:
        return task.status == DownloadStatus.waiting &&
            task.taskStatus == 'paused';
      case TaskActionType.pause:
        return (task.status == DownloadStatus.active ||
                task.status == DownloadStatus.waiting) &&
            task.taskStatus != 'paused';
      case TaskActionType.delete:
        return true;
    }
  }

  static List<DownloadTask> actionableTasks(
    List<DownloadTask> tasks,
    TaskActionType actionType,
  ) {
    return tasks.where((task) => canPerformAction(task, actionType)).toList();
  }

  static Future<void> showTaskActionDialog(
    BuildContext context,
    TaskActionType actionType, {
    VoidCallback? onActionCompleted,
    List<DownloadTask>? tasks,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final instanceManager = p.Provider.of<InstanceManager>(
      context,
      listen: false,
    );
    final settings = p.Provider.of<Settings>(context, listen: false);
    final downloadDataService = p.Provider.of<DownloadDataService>(
      context,
      listen: false,
    );

    final allTasks = tasks ?? downloadDataService.tasks;
    final actionableAllTasks = actionableTasks(allTasks, actionType);

    if (instanceManager.getConnectedInstances().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.noConnectedInstancesForAction)),
      );
      return;
    }

    if (actionableAllTasks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.taskActionNoMatchingTasks(_actionLabel(l10n, actionType)),
          ),
        ),
      );
      return;
    }

    var deleteDownloadedFiles = false;
    if (actionType == TaskActionType.delete) {
      // With the preference enabled the user asked not to be prompted; the
      // batch then removes task records only.
      if (!settings.skipDeleteConfirm) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.deleteTasks),
            content: Text(l10n.confirmRemoveSelectedTasks),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(l10n.removeTask),
              ),
            ],
          ),
        );
        if (confirmed != true || !context.mounted) {
          return;
        }
        final choice = await DownloadTaskService.promptDeleteDownloadedFiles(
          context,
          actionableAllTasks,
        );
        if (choice == null) {
          return;
        }
        deleteDownloadedFiles = choice;
      }
    }

    if (!context.mounted) {
      return;
    }
    final outcome = await _performActionForAllInstances(
      actionType,
      actionableAllTasks,
      instanceManager,
      downloadDataService,
      deleteDownloadedFiles: deleteDownloadedFiles,
    );
    if (!context.mounted) {
      return;
    }
    _showActionOutcome(context, actionType, outcome);
    onActionCompleted?.call();
  }

  static Future<_TaskActionOutcome> _performActionForAllInstances(
    TaskActionType actionType,
    List<DownloadTask> allTasks,
    InstanceManager instanceManager,
    DownloadDataService downloadDataService, {
    bool deleteDownloadedFiles = false,
  }) async {
    final connectedInstances = instanceManager.getConnectedInstances();
    var totalOutcome = const _TaskActionOutcome();

    for (final instance in connectedInstances) {
      final instanceTasks = allTasks
          .where((task) => task.instanceId == instance.id)
          .toList();
      totalOutcome += await _performActionForInstance(
        instance,
        actionType,
        instanceTasks,
        downloadDataService,
        deleteDownloadedFiles: deleteDownloadedFiles,
      );
    }

    return totalOutcome;
  }

  static Future<_TaskActionOutcome> _performActionForInstance(
    Aria2Instance instance,
    TaskActionType actionType,
    List<DownloadTask> tasks,
    DownloadDataService downloadDataService, {
    bool deleteDownloadedFiles = false,
  }) async {
    if (tasks.isEmpty) {
      _logger.w('No tasks to process for instance ${instance.name}');
      return const _TaskActionOutcome();
    }

    final result = await TaskBulkActionService().run(
      instances: <Aria2Instance>[instance],
      tasks: tasks,
      clientFactory: (targetInstance) =>
          downloadDataService.clientFor(targetInstance),
      perform: (client, task) async {
        switch (actionType) {
          case TaskActionType.resume:
            if (task.status == DownloadStatus.waiting &&
                task.taskStatus == 'paused') {
              await client.unpauseTask(task.id);
              return const BulkActionItemResult();
            }
            return const BulkActionItemResult.skipped();
          case TaskActionType.pause:
            if ((task.status == DownloadStatus.active ||
                    task.status == DownloadStatus.waiting) &&
                task.taskStatus != 'paused') {
              if (task.bittorrentInfo != null &&
                  task.bittorrentInfo!.isNotEmpty) {
                await client.forcePauseTask(task.id);
              } else {
                await client.pauseTask(task.id);
              }
              return const BulkActionItemResult();
            }
            return const BulkActionItemResult.skipped();
          case TaskActionType.delete:
            final deleteResult = await DownloadTaskService.deleteTaskWithClient(
              client,
              task,
              deleteDownloadedFiles: deleteDownloadedFiles,
            );
            if (deleteResult.hasFileDeletionErrors) {
              _logger.w(
                'Task ${task.id} removed with file cleanup warnings: '
                '${deleteResult.fileDeletionErrors.join(', ')}',
              );
              return BulkActionItemResult(
                warning: deleteResult.fileDeletionErrors.join(', '),
              );
            }
            return const BulkActionItemResult();
        }
      },
    );

    _logger.i(
      'Action ${actionType.name} completed for instance ${instance.name}: '
      '${result.successCount} success, ${result.failureCount} failed, '
      '${result.skippedCount} skipped',
    );

    return _TaskActionOutcome.fromBulkResult(result);
  }

  static void _showActionOutcome(
    BuildContext context,
    TaskActionType actionType,
    _TaskActionOutcome outcome,
  ) {
    if (!context.mounted) {
      return;
    }

    final l10n = AppLocalizations.of(context)!;
    final actionLabel = _actionLabel(l10n, actionType);

    String message;
    if (!outcome.hasAnyWork && outcome.skippedCount > 0) {
      message = l10n.taskActionNoMatchingTasks(actionLabel);
    } else if (outcome.indeterminateCount > 0) {
      message = l10n.taskActionSummaryIndeterminate(
        actionLabel,
        outcome.successCount,
        outcome.failCount,
        outcome.indeterminateCount,
        outcome.skippedCount,
      );
    } else if (outcome.failCount == 0 && outcome.skippedCount == 0) {
      message = l10n.taskActionSummarySuccess(
        actionLabel,
        outcome.successCount,
      );
    } else {
      message = l10n.taskActionSummaryDetailed(
        actionLabel,
        outcome.successCount,
        outcome.failCount,
        outcome.skippedCount,
      );
    }

    if (outcome.fileDeletionWarningCount > 0) {
      message =
          '$message ${l10n.fileDeletionWarningsSummary(outcome.fileDeletionWarningCount)}';
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  static String _actionLabel(AppLocalizations l10n, TaskActionType actionType) {
    switch (actionType) {
      case TaskActionType.resume:
        return l10n.resumeTasks;
      case TaskActionType.pause:
        return l10n.pauseTasks;
      case TaskActionType.delete:
        return l10n.deleteTasks;
    }
  }
}
