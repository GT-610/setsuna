import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../generated/l10n/l10n.dart';
import '../../../models/aria2_instance.dart';
import '../../../models/builtin_engine_availability.dart';
import '../../../services/instance_manager.dart';
import '../../../utils/builtin_engine_labels.dart';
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
    final manager = context.watch<InstanceManager>();
    final connectedCount = manager.getConnectedInstances().length;

    if (connectedCount == 0 && tasks.isEmpty) {
      return _buildEngineEmptyState(context, manager);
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

    final showInstanceName = manager.getRefreshableInstances().length > 1;
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: tasks.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final task = tasks[index];
        return TaskTile(
          task: task,
          instanceNames: instanceNames,
          showInstanceName: showInstanceName,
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

  Widget _buildEngineEmptyState(BuildContext context, InstanceManager manager) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final availability = manager.builtinEngineAvailability;
    final builtin = manager.getBuiltinInstance();
    final reconnecting = builtin?.status == ConnectionStatus.reconnecting;
    final busy =
        reconnecting || availability == BuiltinEngineAvailability.starting;
    final error = builtin?.errorMessage;
    final canStart =
        builtin != null &&
        (availability == BuiltinEngineAvailability.unavailable ||
            availability == BuiltinEngineAvailability.failed);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const CircularProgressIndicator()
              else
                Icon(
                  Icons.cloud_off_outlined,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              const SizedBox(height: 16),
              Text(
                reconnecting ? l10n.connecting : availability.label(l10n),
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              if (!busy && error != null && error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(error, textAlign: TextAlign.center),
              ],
              if (canStart || onOpenInstancePage != null) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (canStart)
                      FilledButton.icon(
                        onPressed: () => manager.connectInstance(builtin),
                        icon: const Icon(Icons.play_arrow),
                        label: Text(
                          error?.isNotEmpty == true
                              ? l10n.retry
                              : l10n.builtinEngineStart,
                        ),
                      ),
                    if (onOpenInstancePage != null)
                      TextButton(
                        onPressed: onOpenInstancePage,
                        child: Text(l10n.openInstancePage),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
