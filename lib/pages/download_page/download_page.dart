import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../generated/l10n/l10n.dart';
import '../../models/settings.dart';
import '../../services/aria2_rpc_client.dart';
import '../../services/download_data_service.dart';
import '../../services/instance_manager.dart';
import '../../services/protocol_integration_service.dart';
import '../../utils/file_category.dart' show categorySubdirForUris;
import '../../utils/logging.dart';
import 'components/add_task_dialog.dart';
import 'components/magnet_file_select_flow.dart';
import 'components/task_action_dialogs.dart';
import 'components/task_details_dialog.dart';
import 'components/task_list_view.dart';
import 'enums.dart';
import 'models/download_task.dart';
import 'services/download_task_service.dart';

class DownloadPage extends StatefulWidget {
  const DownloadPage({super.key, this.onOpenInstancePage});

  final VoidCallback? onOpenInstancePage;

  @override
  State<DownloadPage> createState() => DownloadPageState();
}

class DownloadPageState extends State<DownloadPage>
    with AutomaticKeepAliveClientMixin, Loggable {
  static const Duration _indeterminateRefreshDelay = Duration(
    milliseconds: 600,
  );

  TaskViewFilter _viewFilter = TaskViewFilter.all;
  TaskSortOption _sortOption = TaskSortOption.startTime;
  bool _sortDescending = true;
  Map<String, String> _instanceNames = {};

  InstanceManager? instanceManager;
  DownloadDataService? downloadDataService;
  String? _selectedInstanceId;
  String _searchQuery = '';
  final Set<String> _selectedTaskKeys = <String>{};
  String? _lastShownRefreshError;
  late final TextEditingController _searchController;
  bool _isHandlingPendingProtocolLink = false;
  bool _isDropTargetHighlighted = false;
  final FocusNode _pageFocusNode = FocusNode(debugLabel: 'downloadPage');
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'taskSearch');

  List<DownloadTask>? _cachedFilteredTasks;
  int? _cachedTasksVersion;
  TaskViewFilter? _cachedViewFilter;
  String? _cachedSelectedInstanceId;
  String? _cachedSearchQuery;
  TaskSortOption? _cachedSortOption;
  bool? _cachedSortDescending;
  Map<String, String>? _cachedInstanceNames;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    ProtocolIntegrationService().launchRequestVersion.addListener(
      _schedulePendingProtocolLinkHandling,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    var dependenciesChanged = false;

    final nextInstanceManager = Provider.of<InstanceManager>(
      context,
      listen: false,
    );
    final nextDownloadDataService = Provider.of<DownloadDataService>(
      context,
      listen: false,
    );

    if (instanceManager != nextInstanceManager) {
      instanceManager?.removeListener(_handleInstanceChanges);
      instanceManager = nextInstanceManager;
      instanceManager?.addListener(_handleInstanceChanges);
      dependenciesChanged = true;
    }

    if (downloadDataService != nextDownloadDataService) {
      downloadDataService?.removeListener(_handleDownloadDataChanges);
      downloadDataService = nextDownloadDataService;
      downloadDataService?.addListener(_handleDownloadDataChanges);
      dependenciesChanged = true;
    }

    if (dependenciesChanged) {
      _loadInstanceNames(instanceManager!);
      _schedulePendingProtocolLinkHandling();
    }
  }

  @override
  void dispose() {
    instanceManager?.removeListener(_handleInstanceChanges);
    downloadDataService?.removeListener(_handleDownloadDataChanges);
    ProtocolIntegrationService().launchRequestVersion.removeListener(
      _schedulePendingProtocolLinkHandling,
    );
    _searchController.dispose();
    _pageFocusNode.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _handleInstanceChanges() {
    if (!mounted) return;

    if (instanceManager != null) {
      _loadInstanceNames(instanceManager!);
    }
    _schedulePendingProtocolLinkHandling();
  }

  void _handleDownloadDataChanges() {
    if (!mounted || downloadDataService == null) {
      return;
    }

    _pruneSelection();

    final lastError = downloadDataService!.lastError;
    if (lastError == null) {
      _lastShownRefreshError = null;
      return;
    }

    if (lastError == _lastShownRefreshError) {
      return;
    }

    _lastShownRefreshError = lastError;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.failedToRefreshTasks(lastError),
          ),
        ),
      );
    });
  }

  void _schedulePendingProtocolLinkHandling() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      unawaited(_handlePendingProtocolLink());
    });
    // A launched link can arrive between frames; post-frame callbacks alone
    // do not request a new frame, so the dialog could wait for unrelated UI
    // activity.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _handlePendingProtocolLink() async {
    if (_isHandlingPendingProtocolLink) {
      return;
    }

    final protocolService = ProtocolIntegrationService();
    if (!protocolService.hasPendingLaunchUri || instanceManager == null) {
      return;
    }

    final targetInstances = instanceManager!.getConnectedInstances();
    if (targetInstances.isEmpty) {
      return;
    }

    _isHandlingPendingProtocolLink = true;
    try {
      while (mounted && protocolService.hasPendingLaunchUri) {
        final targetInstances = instanceManager!.getConnectedInstances();
        if (targetInstances.isEmpty) {
          return;
        }
        final pendingUri = protocolService.takePendingLaunchUri();
        if (pendingUri == null) {
          return;
        }
        await _showAddTaskDialog(context, initialUri: pendingUri);
      }
    } finally {
      _isHandlingPendingProtocolLink = false;
    }
  }

  void _showTaskDetails(BuildContext context, DownloadTask task) {
    TaskDetailsDialog.showTaskDetailsDialog(
      context,
      task,
      () => downloadDataService?.tasks ?? const [],
      _instanceNames,
      (context, task, colorScheme) =>
          DownloadTaskService.getStatusInfo(context, task, colorScheme),
      onTaskUpdated: _refreshTasks,
    );
  }

  Future<void> _loadInstanceNames(InstanceManager instanceManager) async {
    try {
      final instanceMap = <String, String>{};
      for (final instance in instanceManager.instances) {
        instanceMap[instance.id] = instance.name;
      }

      if (mounted) {
        setState(() {
          _instanceNames = instanceMap;
        });
      }
    } catch (e, stackTrace) {
      this.e('Failed to load instance names', error: e, stackTrace: stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.failedToLoadInstanceNames('$e'),
            ),
          ),
        );
      }
    }
  }

  List<String> _getAvailableInstanceIds() {
    if (instanceManager == null) return [];

    final instanceIds = instanceManager!
        .getConnectedInstances()
        .map((instance) => instance.id)
        .toSet();

    if (_selectedInstanceId != null) {
      instanceIds.add(_selectedInstanceId!);
    }

    final sortedIds = instanceIds.toList();
    sortedIds.sort((left, right) {
      final leftName = _instanceNames[left] ?? left;
      final rightName = _instanceNames[right] ?? right;
      return leftName.toLowerCase().compareTo(rightName.toLowerCase());
    });
    return sortedIds;
  }

  void _refreshTasks() {
    if (!mounted) return;
    if (instanceManager == null || downloadDataService == null) return;

    final refreshableInstances = instanceManager!.getRefreshableInstances();
    unawaited(downloadDataService!.refreshTasks(refreshableInstances));

    _pruneSelection();
  }

  bool get _isSelectionMode => _selectedTaskKeys.isNotEmpty;

  List<DownloadTask> _selectedTasksFrom(List<DownloadTask> visibleTasks) {
    return visibleTasks
        .where((task) => _selectedTaskKeys.contains(task.key))
        .toList();
  }

  Map<TaskActionType, int> _countAllActionableTasks(List<DownloadTask> tasks) {
    var pauseable = 0;
    var resumable = 0;
    var deletable = 0;
    for (final task in tasks) {
      if (TaskActionDialogs.canPerformAction(task, TaskActionType.pause)) {
        pauseable++;
      }
      if (TaskActionDialogs.canPerformAction(task, TaskActionType.resume)) {
        resumable++;
      }
      if (TaskActionDialogs.canPerformAction(task, TaskActionType.delete)) {
        deletable++;
      }
    }
    return {
      TaskActionType.pause: pauseable,
      TaskActionType.resume: resumable,
      TaskActionType.delete: deletable,
    };
  }

  void _pruneSelection() {
    if (downloadDataService == null || _selectedTaskKeys.isEmpty) return;

    final validKeys = downloadDataService!.tasks.map((t) => t.key).toSet();
    final before = _selectedTaskKeys.length;
    _selectedTaskKeys.removeWhere((key) => !validKeys.contains(key));
    if (_selectedTaskKeys.length != before) setState(() {});
  }

  List<DownloadTask> _filterTasks() {
    if (downloadDataService == null) return [];

    final tasksRef = downloadDataService!.tasks;
    final tasksVersion = downloadDataService!.tasksVersion;
    if (_cachedFilteredTasks != null &&
        _cachedTasksVersion == tasksVersion &&
        _cachedViewFilter == _viewFilter &&
        _cachedSelectedInstanceId == _selectedInstanceId &&
        _cachedSearchQuery == _searchQuery &&
        _cachedSortOption == _sortOption &&
        _cachedSortDescending == _sortDescending &&
        identical(_cachedInstanceNames, _instanceNames)) {
      return _cachedFilteredTasks!;
    }

    final tasks = List<DownloadTask>.from(tasksRef);
    final query = _searchQuery.isEmpty ? null : _searchQuery.toLowerCase();
    final lowerInstanceNames = query == null
        ? null
        : {
            for (final entry in _instanceNames.entries)
              entry.key: entry.value.toLowerCase(),
          };

    bool matchesView(DownloadTask task) {
      switch (_viewFilter) {
        case TaskViewFilter.all:
          return true;
        case TaskViewFilter.active:
          return task.status != DownloadStatus.stopped;
        case TaskViewFilter.completed:
          return task.status == DownloadStatus.stopped &&
              task.taskStatus == 'complete';
      }
    }

    bool matchesSearch(DownloadTask task) {
      if (query == null) return true;
      final instanceName = lowerInstanceNames![task.instanceId] ?? '';
      final taskDir = (task.dir ?? '').toLowerCase();
      final taskName = task.name.toLowerCase();
      return taskName.contains(query) ||
          taskDir.contains(query) ||
          instanceName.contains(query);
    }

    tasks.retainWhere(
      (task) =>
          matchesView(task) &&
          (_selectedInstanceId == null ||
              task.instanceId == _selectedInstanceId) &&
          matchesSearch(task),
    );

    if (_sortOption == TaskSortOption.name ||
        _sortOption == TaskSortOption.instance) {
      tasks.sort((left, right) {
        final leftKey = _sortOption == TaskSortOption.name
            ? left.name.toLowerCase()
            : (_instanceNames[left.instanceId] ?? left.instanceId)
                  .toLowerCase();
        final rightKey = _sortOption == TaskSortOption.name
            ? right.name.toLowerCase()
            : (_instanceNames[right.instanceId] ?? right.instanceId)
                  .toLowerCase();
        final result = leftKey.compareTo(rightKey);
        if (result != 0) return _sortDescending ? -result : result;
        final idResult = left.id.compareTo(right.id);
        return _sortDescending ? -idResult : idResult;
      });
    } else {
      tasks.sort((left, right) {
        final result = switch (_sortOption) {
          TaskSortOption.progress => left.progress.compareTo(right.progress),
          TaskSortOption.size => left.totalLengthBytes.compareTo(
            right.totalLengthBytes,
          ),
          TaskSortOption.speed => left.downloadSpeedBytes.compareTo(
            right.downloadSpeedBytes,
          ),
          TaskSortOption.startTime =>
            (left.startTime ?? DateTime.fromMillisecondsSinceEpoch(0))
                .compareTo(
                  right.startTime ?? DateTime.fromMillisecondsSinceEpoch(0),
                ),
          _ => 0,
        };
        if (result != 0) return _sortDescending ? -result : result;
        final idResult = left.id.compareTo(right.id);
        return _sortDescending ? -idResult : idResult;
      });
    }

    _cachedTasksVersion = tasksVersion;
    _cachedFilteredTasks = tasks;
    _cachedViewFilter = _viewFilter;
    _cachedSelectedInstanceId = _selectedInstanceId;
    _cachedSearchQuery = _searchQuery;
    _cachedSortOption = _sortOption;
    _cachedSortDescending = _sortDescending;
    _cachedInstanceNames = _instanceNames;
    return tasks;
  }

  ({int all, int active, int completed}) _viewCounts() {
    final tasks = downloadDataService?.tasks ?? const <DownloadTask>[];
    final query = _searchQuery.isEmpty ? null : _searchQuery.toLowerCase();
    var all = 0;
    var active = 0;
    var completed = 0;
    for (final task in tasks) {
      if (_selectedInstanceId != null &&
          task.instanceId != _selectedInstanceId) {
        continue;
      }
      if (query != null) {
        final instanceName = (_instanceNames[task.instanceId] ?? '')
            .toLowerCase();
        final dir = (task.dir ?? '').toLowerCase();
        if (!task.name.toLowerCase().contains(query) &&
            !dir.contains(query) &&
            !instanceName.contains(query)) {
          continue;
        }
      }
      all++;
      if (task.status != DownloadStatus.stopped) {
        active++;
      } else if (task.taskStatus == 'complete') {
        completed++;
      }
    }
    return (all: all, active: active, completed: completed);
  }

  void _handleSearchChanged(String value) {
    setState(() {
      _searchQuery = value.trim();
      _pruneSelectionToVisible();
    });
  }

  void _handleSortChanged(TaskSortOption option) {
    setState(() {
      _sortOption = option;
    });
  }

  void _handleSortDirectionChanged(bool descending) {
    setState(() {
      _sortDescending = descending;
    });
  }

  void _handleViewFilterChanged(TaskViewFilter filter) {
    setState(() {
      _viewFilter = filter;
      _pruneSelectionToVisible();
    });
  }

  void _handleInstanceSelected(String? instanceId) {
    setState(() {
      _selectedInstanceId = instanceId;
      _pruneSelectionToVisible();
    });
  }

  void _toggleTaskSelection(DownloadTask task) {
    final key = task.key;
    setState(() {
      if (_selectedTaskKeys.contains(key)) {
        _selectedTaskKeys.remove(key);
      } else {
        _selectedTaskKeys.add(key);
      }
    });
  }

  void _startTaskSelection(DownloadTask task) {
    final key = task.key;
    setState(() {
      _selectedTaskKeys.add(key);
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedTaskKeys.clear();
    });
  }

  void _focusDownloadingView() {
    setState(() {
      _viewFilter = TaskViewFilter.active;
      _selectedInstanceId = null;
      _searchQuery = '';
      _searchController.clear();
      _selectedTaskKeys.clear();
    });
  }

  void _selectAllVisibleTasks(List<DownloadTask> tasks) {
    setState(() {
      final visibleKeys = tasks.map((t) => t.key).toSet();
      final allVisibleSelected =
          visibleKeys.isNotEmpty &&
          visibleKeys.every(_selectedTaskKeys.contains);

      if (allVisibleSelected) {
        _selectedTaskKeys.removeAll(visibleKeys);
      } else {
        _selectedTaskKeys
          ..clear()
          ..addAll(visibleKeys);
      }
    });
  }

  void _focusSearch() {
    _searchFocusNode.requestFocus();
    _searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchController.text.length,
    );
  }

  void _handleSelectAllShortcut() {
    if (_searchFocusNode.hasFocus) {
      _searchController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _searchController.text.length,
      );
      return;
    }
    _selectAllVisibleTasks(_filterTasks());
  }

  void _handleEscapeShortcut() {
    if (_isSelectionMode) {
      _clearSelection();
      return;
    }
    if (_searchQuery.isNotEmpty) {
      _searchController.clear();
      _handleSearchChanged('');
      return;
    }
    _pageFocusNode.requestFocus();
  }

  void _pruneSelectionToVisible() {
    final visibleKeys = _filterTasks().map((t) => t.key).toSet();
    _selectedTaskKeys.removeWhere((key) => !visibleKeys.contains(key));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    context.watch<InstanceManager>();
    context.watch<DownloadDataService>();
    final showProgressBar = context.watch<Settings>().showProgressBar;
    final filteredTasks = _filterTasks();
    final selectedTasks = _selectedTasksFrom(filteredTasks);
    final hasActiveViewFilters =
        _searchQuery.isNotEmpty ||
        _viewFilter != TaskViewFilter.all ||
        _selectedInstanceId != null;
    final selectedCounts = _countAllActionableTasks(selectedTasks);
    final pauseableSelectedCount = selectedCounts[TaskActionType.pause]!;
    final resumableSelectedCount = selectedCounts[TaskActionType.resume]!;
    final deletableSelectedCount = selectedCounts[TaskActionType.delete]!;
    final counts = _viewCounts();
    final instanceIds = _getAvailableInstanceIds();
    final appBar = _isSelectionMode
        ? _buildSelectionAppBar(
            context,
            l10n,
            selectedTasks,
            pauseableSelectedCount,
            resumableSelectedCount,
            deletableSelectedCount,
          )
        : _buildAppBar(context, l10n, counts, instanceIds);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            _showAddTaskDialog(context),
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () =>
            _showAddTaskDialog(context),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyA, control: true):
            _handleSelectAllShortcut,
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true):
            _handleSelectAllShortcut,
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscapeShortcut,
      },
      child: Focus(
        autofocus: true,
        focusNode: _pageFocusNode,
        child: DropTarget(
          onDragEntered: (_) {
            if (!mounted) {
              return;
            }
            setState(() {
              _isDropTargetHighlighted = true;
            });
          },
          onDragExited: (_) {
            if (!mounted) {
              return;
            }
            setState(() {
              _isDropTargetHighlighted = false;
            });
          },
          onDragDone: (detail) {
            if (!mounted) {
              return;
            }
            setState(() {
              _isDropTargetHighlighted = false;
            });
            unawaited(
              _handleDroppedFiles(
                detail.files.map((file) => file.path).toList(),
              ),
            );
          },
          child: Stack(
            children: [
              Scaffold(
                appBar: appBar,
                body: TaskListView(
                  tasks: filteredTasks,
                  instanceNames: _instanceNames,
                  hasActiveViewFilters: hasActiveViewFilters,
                  showProgressBar: showProgressBar,
                  selectionMode: _isSelectionMode,
                  onTaskTap: (task) => _showTaskDetails(context, task),
                  onTaskLongPress: _startTaskSelection,
                  onTaskSelectionToggle: _toggleTaskSelection,
                  selectedTaskKeys: _selectedTaskKeys,
                  onTaskUpdated: _refreshTasks,
                  onAddTask: () => _showAddTaskDialog(context),
                  onOpenInstancePage: widget.onOpenInstancePage,
                ),
              ),
              if (_isDropTargetHighlighted)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.primaryContainer.withValues(alpha: 0.82),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.primary,
                          width: 3,
                        ),
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.file_upload_outlined,
                              size: 56,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              l10n.dragDropFilesHere,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              l10n.dragDropSupportedHint,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    AppLocalizations l10n,
    ({int all, int active, int completed}) counts,
    List<String> instanceIds,
  ) {
    final theme = Theme.of(context);
    final selectedInstanceName = _selectedInstanceId == null
        ? l10n.allInstances
        : _instanceNames[_selectedInstanceId] ?? _selectedInstanceId!;

    return AppBar(
      title: Text(l10n.download),
      actions: [
        SizedBox(
          width: 300,
          child: SearchBar(
            controller: _searchController,
            focusNode: _searchFocusNode,
            hintText: l10n.searchTasksHint,
            leading: const Icon(Icons.search, size: 19),
            trailing: _searchController.text.isEmpty
                ? null
                : [
                    IconButton(
                      tooltip: l10n.clear,
                      onPressed: () {
                        _searchController.clear();
                        _handleSearchChanged('');
                        _searchFocusNode.requestFocus();
                      },
                      icon: const Icon(Icons.close, size: 17),
                    ),
                  ],
            elevation: const WidgetStatePropertyAll(0),
            shape: const WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(8)),
              ),
            ),
            constraints: const BoxConstraints(minHeight: 40, maxHeight: 40),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 12),
            ),
            onChanged: _handleSearchChanged,
          ),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<TaskSortOption>(
          tooltip: '${l10n.sortTasks}: ${_sortLabel(l10n, _sortOption)}',
          icon: const Icon(Icons.sort),
          onSelected: _handleSortChanged,
          itemBuilder: (context) => TaskSortOption.values
              .map(
                (option) => PopupMenuItem<TaskSortOption>(
                  value: option,
                  child: Row(
                    children: [
                      Icon(
                        option == _sortOption ? Icons.check : null,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(_sortLabel(l10n, option)),
                    ],
                  ),
                ),
              )
              .toList(growable: false),
        ),
        IconButton(
          tooltip: _sortDescending ? l10n.descending : l10n.ascending,
          onPressed: () => _handleSortDirectionChanged(!_sortDescending),
          icon: Icon(
            _sortDescending
                ? Icons.arrow_downward_rounded
                : Icons.arrow_upward_rounded,
          ),
        ),
        const SizedBox(width: 4),
        FilledButton.icon(
          onPressed: () => _showAddTaskDialog(context),
          icon: const Icon(Icons.add, size: 18),
          label: Text(l10n.addTask),
        ),
        const SizedBox(width: 8),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(52),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Row(
            children: [
              SegmentedButton<TaskViewFilter>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: TaskViewFilter.all,
                    label: Text('${l10n.filterAll} ${counts.all}'),
                  ),
                  ButtonSegment(
                    value: TaskViewFilter.active,
                    label: Text('${l10n.inProgress} ${counts.active}'),
                  ),
                  ButtonSegment(
                    value: TaskViewFilter.completed,
                    label: Text('${l10n.completed} ${counts.completed}'),
                  ),
                ],
                selected: {_viewFilter},
                onSelectionChanged: (values) =>
                    _handleViewFilterChanged(values.first),
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: WidgetStatePropertyAll(theme.textTheme.labelLarge),
                ),
              ),
              const Spacer(),
              if (instanceIds.length > 1)
                PopupMenuButton<String?>(
                  tooltip: l10n.instance,
                  onSelected: _handleInstanceSelected,
                  itemBuilder: (context) => [
                    PopupMenuItem<String?>(
                      value: null,
                      child: Text(l10n.allInstances),
                    ),
                    for (final id in instanceIds)
                      PopupMenuItem<String?>(
                        value: id,
                        child: Text(_instanceNames[id] ?? id),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.dns_outlined, size: 16),
                        const SizedBox(width: 6),
                        Text(selectedInstanceName),
                        const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildSelectionAppBar(
    BuildContext context,
    AppLocalizations l10n,
    List<DownloadTask> selectedTasks,
    int pauseableCount,
    int resumableCount,
    int deletableCount,
  ) {
    return AppBar(
      leading: IconButton(
        tooltip: l10n.clear,
        onPressed: _clearSelection,
        icon: const Icon(Icons.close),
      ),
      title: Text(l10n.selectedCount('${selectedTasks.length}')),
      actions: [
        IconButton(
          tooltip: l10n.pause,
          onPressed: pauseableCount > 0
              ? () => _showPauseDialog(context, tasks: selectedTasks)
              : null,
          icon: const Icon(Icons.pause_outlined),
        ),
        IconButton(
          tooltip: l10n.resume,
          onPressed: resumableCount > 0
              ? () => _showResumeDialog(context, tasks: selectedTasks)
              : null,
          icon: const Icon(Icons.play_arrow_outlined),
        ),
        IconButton(
          tooltip: l10n.delete,
          onPressed: deletableCount > 0
              ? () => _showDeleteDialog(context, tasks: selectedTasks)
              : null,
          icon: const Icon(Icons.delete_outline),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  String _sortLabel(AppLocalizations l10n, TaskSortOption option) {
    return switch (option) {
      TaskSortOption.startTime => l10n.startTime,
      TaskSortOption.name => l10n.name,
      TaskSortOption.progress => l10n.progress,
      TaskSortOption.size => l10n.size,
      TaskSortOption.speed => l10n.speed,
      TaskSortOption.instance => l10n.instance,
    };
  }

  void _showResumeDialog(BuildContext context, {List<DownloadTask>? tasks}) {
    TaskActionDialogs.showTaskActionDialog(
      context,
      TaskActionType.resume,
      tasks: tasks,
      onActionCompleted: () {
        _clearSelection();
        _refreshTasks();
      },
    );
  }

  void _showPauseDialog(BuildContext context, {List<DownloadTask>? tasks}) {
    TaskActionDialogs.showTaskActionDialog(
      context,
      TaskActionType.pause,
      tasks: tasks,
      onActionCompleted: () {
        _clearSelection();
        _refreshTasks();
      },
    );
  }

  void _showDeleteDialog(BuildContext context, {List<DownloadTask>? tasks}) {
    TaskActionDialogs.showTaskActionDialog(
      context,
      TaskActionType.delete,
      tasks: tasks,
      onActionCompleted: () {
        _clearSelection();
        _refreshTasks();
      },
    );
  }

  Future<void> _showAddTaskDialog(BuildContext context, {String? initialUri}) {
    return _showAddTaskDialogWithSeed(context, initialUri: initialUri);
  }

  void showAddTaskDialogFromExternalTrigger({String? initialUri}) {
    if (!mounted) {
      return;
    }
    unawaited(_showAddTaskDialog(context, initialUri: initialUri));
  }

  Future<void> _handleDroppedFiles(List<String> paths) async {
    if (!mounted) {
      return;
    }

    final supportedPaths = paths
        .map((path) => path.trim())
        .where((path) => path.isNotEmpty)
        .where((path) => File(path).existsSync())
        .where((path) {
          final lowercasePath = path.toLowerCase();
          return lowercasePath.endsWith('.torrent') ||
              lowercasePath.endsWith('.metalink') ||
              lowercasePath.endsWith('.meta4');
        })
        .toList();

    final l10n = AppLocalizations.of(context)!;
    if (supportedPaths.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.dragDropUnsupportedFiles)));
      return;
    }

    if (supportedPaths.length > 1) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.dragDropOnlyFirstFileUsed)));
    }

    final selectedPath = supportedPaths.first;
    final lowercasePath = selectedPath.toLowerCase();
    _showAddTaskDialogWithSeed(
      context,
      initialTorrentFilePath: lowercasePath.endsWith('.torrent')
          ? selectedPath
          : null,
      initialMetalinkFilePath:
          lowercasePath.endsWith('.metalink') ||
              lowercasePath.endsWith('.meta4')
          ? selectedPath
          : null,
      initialTabIndex: lowercasePath.endsWith('.torrent') ? 1 : 2,
    );
  }

  Future<void> _showAddTaskDialogWithSeed(
    BuildContext context, {
    String? initialUri,
    String? initialTorrentFilePath,
    String? initialMetalinkFilePath,
    int initialTabIndex = 0,
  }) async {
    final pageContext = context;
    final l10n = AppLocalizations.of(context)!;
    final settings = Provider.of<Settings>(context, listen: false);
    final instanceManager = Provider.of<InstanceManager>(
      context,
      listen: false,
    );
    final targetInstances = instanceManager.getConnectedInstances();
    final defaultTarget = instanceManager.getPreferredTargetInstance();

    if (targetInstances.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            initialUri == null
                ? l10n.connectBeforeAddingTasks
                : l10n.connectBeforeHandlingExternalLink,
          ),
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (context) {
        return AddTaskDialog(
          targetInstances: targetInstances,
          defaultTargetInstanceId: defaultTarget?.id,
          initialUri: initialUri,
          initialTorrentFilePath: initialTorrentFilePath,
          initialMetalinkFilePath: initialMetalinkFilePath,
          initialTabIndex: initialTabIndex,
          initialShowDownloadsAfterAdd: settings.showDownloadsAfterAdd,
          onAddTask:
              (
                taskType,
                uri,
                downloadDir,
                fileContent,
                targetInstanceId,
                taskOptions,
                showDownloadsAfterAdd,
              ) async {
                try {
                  final targetInstance = instanceManager.getInstanceById(
                    targetInstanceId,
                  );

                  if (targetInstance == null) {
                    if (pageContext.mounted) {
                      ScaffoldMessenger.of(pageContext).showSnackBar(
                        SnackBar(content: Text(l10n.noConnectedInstance)),
                      );
                    }
                    return false;
                  }

                  final downloadDataService = pageContext
                      .read<DownloadDataService>();
                  final client = downloadDataService.clientFor(targetInstance);
                  final options = <String, dynamic>{...taskOptions};
                  if (downloadDir.trim().isNotEmpty) {
                    options['dir'] = downloadDir.trim();
                    if (taskType == 'uri' &&
                        settings.fileCategoryRoutingEnabled) {
                      final subdir = categorySubdirForUris(
                        uri,
                        settings.fileCategoryRules,
                      );
                      if (subdir != null) {
                        final base = '${options['dir']}';
                        final pathContext = base.contains('\\')
                            ? p.Context(style: p.Style.windows)
                            : p.Context(style: p.Style.posix);
                        options['dir'] = pathContext.join(base, subdir);
                      }
                    }
                  }

                  switch (taskType) {
                    case 'uri':
                      if (uri.trim().isEmpty) return false;
                      final gid = await client.addUri([uri.trim()], options);
                      if (options[pauseMetadataOptionKey] == 'true' &&
                          pageContext.mounted) {
                        unawaited(
                          MagnetFileSelectionFlow.watchAndPrompt(
                            pageContext,
                            targetInstance,
                            gid,
                          ),
                        );
                      }
                      break;
                    case 'torrent':
                      if (fileContent == null) {
                        return false;
                      }
                      await client.addTorrent(fileContent, options);
                      break;
                    case 'metalink':
                      if (fileContent == null) {
                        return false;
                      }
                      await client.addMetalink(fileContent, options);
                      break;
                  }

                  _refreshTasks();
                  if (showDownloadsAfterAdd && mounted) {
                    _focusDownloadingView();
                  }

                  if (pageContext.mounted) {
                    ScaffoldMessenger.of(pageContext).showSnackBar(
                      SnackBar(
                        content: Text(
                          l10n.taskAddedToInstanceSuccess(targetInstance.name),
                        ),
                      ),
                    );
                  }
                  return true;
                } on RpcResultIndeterminateException catch (e, stackTrace) {
                  w(
                    'Task add result could not be confirmed',
                    error: e,
                    stackTrace: stackTrace,
                  );
                  _refreshTasks();
                  unawaited(
                    Future<void>.delayed(
                      _indeterminateRefreshDelay,
                      _refreshTasks,
                    ),
                  );
                  if (showDownloadsAfterAdd && mounted) {
                    _focusDownloadingView();
                  }
                  if (pageContext.mounted) {
                    ScaffoldMessenger.of(pageContext).showSnackBar(
                      SnackBar(content: Text(l10n.rpcOperationResultUnknown)),
                    );
                  }
                  // Close the dialog so users do not accidentally submit the
                  // same task again before the refreshed state is available.
                  return true;
                } catch (e, stackTrace) {
                  this.e(
                    'Failed to add task',
                    error: e,
                    stackTrace: stackTrace,
                  );
                  if (pageContext.mounted) {
                    ScaffoldMessenger.of(pageContext).showSnackBar(
                      SnackBar(content: Text(l10n.addTaskFailed('$e'))),
                    );
                  }
                  return false;
                }
              },
        );
      },
    );
  }

  @override
  bool get wantKeepAlive => true;
}
