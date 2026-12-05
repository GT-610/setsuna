import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../generated/l10n/l10n.dart';
import '../enums.dart';
import '../models/download_task.dart';
import '../services/download_task_service.dart';
import '../utils/task_utils.dart';

enum _TaskMenuAction {
  details,
  pause,
  resume,
  stopSeeding,
  retry,
  openFile,
  openDirectory,
  remove,
  removeWithFiles,
}

class TaskTile extends StatelessWidget {
  const TaskTile({
    super.key,
    required this.task,
    required this.instanceNames,
    required this.showInstanceName,
    required this.selectionMode,
    required this.isSelected,
    required this.showProgressBar,
    required this.onTap,
    required this.onSelectionToggle,
    required this.onLongPress,
    required this.onTaskUpdated,
  });

  final DownloadTask task;
  final Map<String, String> instanceNames;
  final bool showInstanceName;
  final bool selectionMode;
  final bool isSelected;
  final bool showProgressBar;
  final VoidCallback onTap;
  final VoidCallback onSelectionToggle;
  final VoidCallback onLongPress;
  final VoidCallback onTaskUpdated;

  bool get _isSeeding => DownloadTaskService.isSeedingTask(task);

  bool get _isPaused =>
      task.status == DownloadStatus.waiting && task.taskStatus == 'paused';

  bool get _canRetry =>
      (task.uris ?? const <String>[]).any((uri) => uri.trim().isNotEmpty);

  bool get _isBtTask =>
      task.bittorrentInfo != null && task.bittorrentInfo!.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final (_, statusColor) = DownloadTaskService.getStatusInfo(
      context,
      task,
      colorScheme,
    );
    final primaryAction = _buildPrimaryAction(context);
    final showBar =
        showProgressBar &&
        (task.progress > 0 || task.status == DownloadStatus.active);

    return GestureDetector(
      onSecondaryTapDown: (details) =>
          _showContextMenu(context, details.globalPosition),
      child: ListTile(
        key: ValueKey(task.key),
        selected: isSelected,
        selectedTileColor: colorScheme.secondaryContainer.withValues(
          alpha: 0.35,
        ),
        leading: selectionMode
            ? Checkbox(
                value: isSelected,
                onChanged: (_) => onSelectionToggle(),
                visualDensity: VisualDensity.compact,
              )
            : Icon(
                DownloadTaskService.statusIconFor(task),
                color: statusColor,
                size: 22,
              ),
        title: Text(
          task.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showBar) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: task.progress,
                minHeight: 3,
                borderRadius: BorderRadius.circular(2),
                backgroundColor: colorScheme.surfaceContainerHighest,
                color: statusColor,
              ),
            ],
            const SizedBox(height: 4),
            Text(
              _buildMetadata(context),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        isThreeLine: showBar,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            primaryAction ?? const SizedBox.shrink(),
            PopupMenuButton<_TaskMenuAction>(
              tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.more_horiz, size: 20),
              onSelected: (action) => _handleMenuAction(context, action),
              itemBuilder: _buildMenuItems,
            ),
          ],
        ),
        onTap: () {
          final keyboard = HardwareKeyboard.instance;
          if (selectionMode ||
              keyboard.isControlPressed ||
              keyboard.isMetaPressed) {
            onSelectionToggle();
          } else {
            onTap();
          }
        },
        onLongPress: onLongPress,
      ),
    );
  }

  String _buildMetadata(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final parts = <String>[];

    if (showInstanceName) {
      parts.add(instanceNames[task.instanceId] ?? l10n.unknownInstance);
    }

    if (_isSeeding) {
      parts.add(l10n.seeding);
    } else if (_isPaused) {
      parts.add(l10n.paused);
    } else if (task.status == DownloadStatus.waiting) {
      parts.add(l10n.waiting);
    } else if (task.status == DownloadStatus.stopped &&
        task.taskStatus != 'complete') {
      parts.add(l10n.failed);
    }

    parts.add('${task.completedSize} / ${task.size}');

    if (task.status == DownloadStatus.active) {
      if (!_isSeeding) {
        parts.add(TaskUtils.calculateRemainingTime(task));
      }
      if (task.downloadSpeedBytes > 0) {
        parts.add('↓ ${task.downloadSpeed}');
      }
      if (task.uploadSpeedBytes > 0) {
        parts.add('↑ ${task.uploadSpeed}');
      }
    }

    if (_isBtTask) {
      parts.add('${task.numSeeders ?? 0} / ${task.connections ?? 0}');
    }

    return parts.join(' · ');
  }

  Widget? _buildPrimaryAction(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (task.status == DownloadStatus.active) {
      return IconButton(
        tooltip: _isSeeding ? l10n.stop : l10n.pause,
        onPressed: () => _isSeeding
            ? DownloadTaskService.stopSeedingTask(context, task, onTaskUpdated)
            : DownloadTaskService.pauseTask(context, task, onTaskUpdated),
        icon: Icon(
          _isSeeding ? Icons.stop_outlined : Icons.pause_outlined,
          size: 20,
        ),
      );
    }
    if (_isPaused) {
      return IconButton(
        tooltip: l10n.resume,
        onPressed: () =>
            DownloadTaskService.resumeTask(context, task, onTaskUpdated),
        icon: const Icon(Icons.play_arrow_outlined, size: 20),
      );
    }
    if (task.status == DownloadStatus.stopped &&
        task.taskStatus != 'complete' &&
        _canRetry) {
      return IconButton(
        tooltip: l10n.retry,
        onPressed: () =>
            DownloadTaskService.retryTask(context, task, onTaskUpdated),
        icon: const Icon(Icons.refresh, size: 19),
      );
    }
    return null;
  }

  List<PopupMenuEntry<_TaskMenuAction>> _buildMenuItems(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return [
      PopupMenuItem(
        value: _TaskMenuAction.details,
        child: _MenuLabel(icon: Icons.info_outline, label: l10n.taskDetails),
      ),
      if (task.status == DownloadStatus.active && !_isSeeding)
        PopupMenuItem(
          value: _TaskMenuAction.pause,
          child: _MenuLabel(icon: Icons.pause_outlined, label: l10n.pause),
        ),
      if (_isPaused)
        PopupMenuItem(
          value: _TaskMenuAction.resume,
          child: _MenuLabel(
            icon: Icons.play_arrow_outlined,
            label: l10n.resume,
          ),
        ),
      if (_isSeeding)
        PopupMenuItem(
          value: _TaskMenuAction.stopSeeding,
          child: _MenuLabel(icon: Icons.stop_outlined, label: l10n.stop),
        ),
      if (task.status == DownloadStatus.stopped &&
          task.taskStatus != 'complete' &&
          _canRetry)
        PopupMenuItem(
          value: _TaskMenuAction.retry,
          child: _MenuLabel(icon: Icons.refresh, label: l10n.retry),
        ),
      if (task.isLocal &&
          task.status == DownloadStatus.stopped &&
          task.taskStatus == 'complete')
        PopupMenuItem(
          value: _TaskMenuAction.openFile,
          child: _MenuLabel(
            icon: Icons.open_in_new_outlined,
            label: l10n.openFile,
          ),
        ),
      PopupMenuItem(
        value: _TaskMenuAction.openDirectory,
        child: _MenuLabel(
          icon: Icons.folder_open_outlined,
          label: l10n.openDownloadDir,
        ),
      ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: _TaskMenuAction.remove,
        child: _MenuLabel(icon: Icons.delete_outline, label: l10n.removeTask),
      ),
      if (task.isLocal)
        PopupMenuItem(
          value: _TaskMenuAction.removeWithFiles,
          child: _MenuLabel(
            icon: Icons.delete_forever_outlined,
            label: l10n.removeAndDeleteFiles,
          ),
        ),
    ];
  }

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final action = await showMenu<_TaskMenuAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromPoints(globalPosition, globalPosition),
        Offset.zero & overlay.size,
      ),
      items: _buildMenuItems(context),
    );
    if (action != null && context.mounted) {
      await _handleMenuAction(context, action);
    }
  }

  Future<void> _handleMenuAction(
    BuildContext context,
    _TaskMenuAction action,
  ) async {
    switch (action) {
      case _TaskMenuAction.details:
        onTap();
        return;
      case _TaskMenuAction.pause:
        await DownloadTaskService.pauseTask(context, task, onTaskUpdated);
        return;
      case _TaskMenuAction.resume:
        await DownloadTaskService.resumeTask(context, task, onTaskUpdated);
        return;
      case _TaskMenuAction.stopSeeding:
        await DownloadTaskService.stopSeedingTask(context, task, onTaskUpdated);
        return;
      case _TaskMenuAction.retry:
        await DownloadTaskService.retryTask(context, task, onTaskUpdated);
        return;
      case _TaskMenuAction.openFile:
        await TaskUtils.openDownloadedFile(context, task);
        return;
      case _TaskMenuAction.openDirectory:
        await TaskUtils.openDownloadDirectory(context, task);
        return;
      case _TaskMenuAction.remove:
        await DownloadTaskService.removeTask(context, task, onTaskUpdated);
        return;
      case _TaskMenuAction.removeWithFiles:
        await DownloadTaskService.removeTask(
          context,
          task,
          onTaskUpdated,
          deleteDownloadedFiles: true,
        );
        return;
    }
  }
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 18), const SizedBox(width: 10), Text(label)],
    );
  }
}
