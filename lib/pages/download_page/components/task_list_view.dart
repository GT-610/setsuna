import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../generated/l10n/l10n.dart';
import '../../../services/instance_manager.dart';
import '../models/download_task.dart';
import 'task_tile.dart';

/// The unified download list. Rows are plain [ListTile]s separated by native
/// dividers; there is no per-row card or custom table.
class TaskListView extends StatelessWidget {
  const TaskListView({
    super.key,
    required this.tasks,
    required this.instanceNames,
    required this.onTaskTap,
    required this.onTaskLongPress,
    required this.onTaskSelectionToggle,
    required this.selectedTaskKeys,
    required this.onTaskUpdated,
    required this.hasActiveViewFilters,
    required this.showProgressBar,
    required this.selectionMode,
    required this.onAddTask,
    this.onOpenInstancePage,
  });

  final List<DownloadTask> tasks;
  final Map<String, String> instanceNames;
  final ValueChanged<DownloadTask> onTaskTap;
  final ValueChanged<DownloadTask> onTaskLongPress;
  final ValueChanged<DownloadTask> onTaskSelectionToggle;
  final Set<String> selectedTaskKeys;
  final VoidCallback onTaskUpdated;
  final bool hasActiveViewFilters;
  final bool showProgressBar;
  final bool selectionMode;
  final VoidCallback onAddTask;
  final VoidCallback? onOpenInstancePage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final connectedCount = context
        .read<InstanceManager>()
        .getConnectedInstances()
        .length;

    if (connectedCount == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 56,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                l10n.noConnectedInstancesTitle,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                l10n.combinedTaskListHint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (onOpenInstancePage != null) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onOpenInstancePage,
                  icon: const Icon(Icons.dns_outlined),
                  label: Text(l10n.openInstancePage),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (tasks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasActiveViewFilters
                    ? Icons.search_off_outlined
                    : Icons.inbox_outlined,
                size: 56,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(l10n.noTasksTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                l10n.noTasksHint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (!hasActiveViewFilters) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onAddTask,
                  icon: const Icon(Icons.add),
                  label: Text(l10n.addTask),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: tasks.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final task = tasks[index];
        return TaskTile(
          task: task,
          instanceNames: instanceNames,
          showInstanceName: connectedCount > 1,
          selectionMode: selectionMode,
          isSelected: selectedTaskKeys.contains(task.key),
          showProgressBar: showProgressBar,
          onTap: () => onTaskTap(task),
          onSelectionToggle: () => onTaskSelectionToggle(task),
          onLongPress: () => onTaskLongPress(task),
          onTaskUpdated: onTaskUpdated,
        );
      },
    );
  }
}
