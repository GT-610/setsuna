import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:uuid/uuid.dart';
import '../models/aria2_instance.dart';
import '../models/builtin_engine_availability.dart';
import '../repositories/instance_repository.dart';
import 'aria2_rpc_client.dart';
import '../utils/logging.dart';
import '../utils/serial_executor.dart';
import 'builtin_instance_service.dart';

/// Unified instance management service class, combining the functionality of InstanceManager and NotifiableInstanceManager
class InstanceManager extends ChangeNotifier with Loggable {
  static const Duration _builtinConnectionWindow = Duration(seconds: 10);
  static const Duration _builtinProbeTimeout = Duration(seconds: 1);

  InstanceManager({
    InstanceRepository? repository,
    BuiltinInstanceService? builtinInstanceService,
  }) : _repository = repository ?? InstanceRepository(),
       _builtinInstanceService =
           builtinInstanceService ?? BuiltinInstanceService();

  final _mutations = SerialExecutor();
  List<Aria2Instance> _instances = [];
  BuiltinEngineAvailability _builtinEngineAvailability =
      BuiltinEngineAvailability.unavailable;
  final InstanceRepository _repository;
  final Uuid _uuid = const Uuid();
  final BuiltinInstanceService _builtinInstanceService;
  List<Aria2Instance>? _cachedConnectedInstances;
  bool _credentialsBlocked = false;
  bool _isDisposed = false;
  bool _isShuttingDown = false;
  final Map<String, Future<bool>> _connectionOperations = {};

  List<Aria2Instance> get instances => List.unmodifiable(_instances);

  BuiltinEngineAvailability get builtinEngineAvailability =>
      _builtinEngineAvailability;

  void _invalidateConnectedCache() {
    _cachedConnectedInstances = null;
  }

  /// Get all connected instances
  List<Aria2Instance> getConnectedInstances() {
    return _cachedConnectedInstances ??= _instances
        .where((instance) => instance.status == ConnectionStatus.connected)
        .toList(growable: false);
  }

  List<Aria2Instance> getRefreshableInstances() {
    return _instances
        .where(
          (instance) =>
              instance.status == ConnectionStatus.connected ||
              instance.status == ConnectionStatus.reconnecting,
        )
        .toList(growable: false);
  }

  /// Get the built-in instance if it exists
  Aria2Instance? getBuiltinInstance() {
    for (final instance in _instances) {
      if (instance.type == InstanceType.builtin) return instance;
    }
    return null;
  }

  /// Prefer the connected built-in instance, otherwise use the first connected instance.
  Aria2Instance? getPreferredTargetInstance() {
    final connectedInstances = getConnectedInstances();
    for (final instance in connectedInstances) {
      if (instance.type == InstanceType.builtin) {
        return instance;
      }
    }
    return connectedInstances.isNotEmpty ? connectedInstances.first : null;
  }

  /// Initialize instance manager
  Future<void> initialize() async {
    try {
      await _loadInstances();

      // Ensure built-in instance always exists
      final hasBuiltinInstance = _instances.any(
        (instance) => instance.id == 'builtin',
      );
      if (!hasBuiltinInstance) {
        // Add built-in instance
        _instances.insert(
          0,
          Aria2Instance(
            id: 'builtin',
            name: 'Built-in',
            type: InstanceType.builtin,
            protocol: 'ws',
            host: '127.0.0.1',
            port: 16800,
            secret: '',
            status: ConnectionStatus.disconnected,
          ),
        );
        _invalidateConnectedCache();
        await _saveInstances();
        i('Added missing built-in instance record');
      }

      // Migrate builtin instance protocol from http to ws
      final builtinIndex = _instances.indexWhere((i) => i.id == 'builtin');
      if (builtinIndex != -1 &&
          _instances[builtinIndex].protocol == 'http' &&
          _instances[builtinIndex].type == InstanceType.builtin) {
        _instances[builtinIndex] = _instances[builtinIndex].copyWith(
          protocol: 'ws',
        );
        _invalidateConnectedCache();
        await _saveInstances();
        i('Migrated built-in instance protocol from http to ws');
      }

      await refreshBuiltinInstanceConfig();

      final builtinInstance = getBuiltinInstance();
      if (builtinInstance != null && !_isDisposed) {
        unawaited(_connectBuiltinAtLaunch(builtinInstance));
      }

      i(
        'Instance manager initialization completed, loaded ${_instances.length} instances',
      );
    } catch (e, stackTrace) {
      this.e(
        'Failed to initialize instance manager',
        error: e,
        stackTrace: stackTrace,
      );
    }
    _notifyAfterBuild();
  }

  Future<void> _connectBuiltinAtLaunch(Aria2Instance instance) async {
    try {
      final connected = await connectInstance(instance);
      if (!connected) {
        w('Built-in engine did not connect during startup');
      }
    } catch (error, stackTrace) {
      e('Built-in engine startup failed', error: error, stackTrace: stackTrace);
    }
  }

  /// Notifies listeners without depending on a frame being scheduled, so
  /// state changes propagate while the window is hidden in the tray. When
  /// called during frame building the notification is deferred to after the
  /// current frame completes.
  void _notifyAfterBuild() {
    if (_isDisposed) {
      return;
    }
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) {
        if (!_isDisposed) {
          notifyListeners();
        }
      });
    } else {
      notifyListeners();
    }
  }

  /// Load instance data
  Future<void> _loadInstances() async {
    try {
      final result = await _repository.load();
      _credentialsBlocked = result.credentialsBlocked;
      if (result.instances.isNotEmpty) {
        _instances = result.instances;
        _invalidateConnectedCache();
        i('Loaded ${_instances.length} instance records');
      } else {
        await _createDefaultInstance();
      }
    } catch (e, stackTrace) {
      this.e('Failed to load instance data', error: e, stackTrace: stackTrace);
      await _createDefaultInstance();
    }
  }

  /// Create default instance
  Future<void> _createDefaultInstance() async {
    _instances = [
      Aria2Instance(
        id: 'builtin',
        name: 'Built-in',
        type: InstanceType.builtin,
        protocol: 'ws',
        host: '127.0.0.1',
        port: 16800,
        secret: '',
        status: ConnectionStatus.disconnected,
      ),
    ];
    _invalidateConnectedCache();
    await _saveInstances();
    i('Created default built-in instance record');
  }

  /// Save instance data to file
  Future<void> _saveInstances() async {
    try {
      await _repository.save(
        _instances,
        credentialsBlocked: _credentialsBlocked,
      );
    } catch (e, stackTrace) {
      this.e('Failed to save instance data', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  Future<void> _persistAndPublish(List<Aria2Instance> next) async {
    await _repository.save(next, credentialsBlocked: _credentialsBlocked);
    if (_isDisposed) return;
    final latest = {for (final instance in _instances) instance.id: instance};
    _instances = next.map((instance) {
      final current = latest[instance.id];
      if (current == null ||
          current.connectionFingerprint != instance.connectionFingerprint) {
        return instance;
      }
      return instance.copyWith(
        status: current.status,
        version: current.version,
        errorMessage: current.errorMessage,
      );
    }).toList();
    _invalidateConnectedCache();
    _notifyAfterBuild();
  }

  Future<void> addInstance(Aria2Instance instance) => _mutations.run(() async {
    if (_isDisposed) throw StateError('Instance manager is disposed');
    if (instance.type != InstanceType.remote) {
      throw ArgumentError('Only remote instances can be added');
    }
    final id = instance.id.isEmpty || _instances.any((i) => i.id == instance.id)
        ? _uuid.v4()
        : instance.id;
    final added = instance.copyWith(
      id: id,
      status: ConnectionStatus.disconnected,
    );
    await _persistAndPublish([..._instances, added]);
    i('Added instance ${added.name}');
  });

  Future<void> updateInstance(Aria2Instance updated) =>
      _mutations.run(() async {
        if (_isDisposed) throw StateError('Instance manager is disposed');
        if (updated.id == 'builtin')
          throw ArgumentError('Cannot edit the built-in instance');
        final index = _instances.indexWhere((i) => i.id == updated.id);
        if (index < 0) throw StateError('Cannot find instance to update');
        final next = List<Aria2Instance>.of(_instances)..[index] = updated;
        await _persistAndPublish(next);
        i('Updated instance ${updated.name}');
      });

  Future<void> deleteInstance(String instanceId) => _mutations.run(() async {
    if (_isDisposed) throw StateError('Instance manager is disposed');
    if (instanceId == 'builtin')
      throw ArgumentError('Cannot delete the built-in instance');
    if (_instances.length <= 1)
      throw StateError('Cannot delete the only instance');
    if (!_instances.any((instance) => instance.id == instanceId))
      throw StateError('Cannot find instance to delete');
    await _persistAndPublish(
      _instances.where((i) => i.id != instanceId).toList(),
    );
    try {
      await _repository.deleteCredentials(instanceId);
    } catch (error, stackTrace) {
      w(
        'Instance $instanceId was deleted, but credential cleanup failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  });

  /// Check instance connection status
  Future<bool> checkConnection(Aria2Instance instance) async {
    final client = Aria2RpcClient(instance);
    try {
      return await client.testConnection();
    } catch (e, stackTrace) {
      w(
        'Connection test failed for instance ${instance.name}',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    } finally {
      await client.close();
    }
  }

  /// Connect to instance
  Future<bool> connectInstance(Aria2Instance instance) async {
    if (_isDisposed || _isShuttingDown) return false;
    final existing = _connectionOperations[instance.id];
    if (existing != null) {
      return existing;
    }
    final operation = Future.microtask(() => _connectInstance(instance));
    _connectionOperations[instance.id] = operation;
    try {
      updateInstanceInList(
        instance.id,
        ConnectionStatus.connecting,
        version: instance.version,
        errorMessage: '',
      );
      return await operation;
    } finally {
      if (identical(_connectionOperations[instance.id], operation)) {
        _connectionOperations.remove(instance.id);
      }
    }
  }

  Future<bool> _connectInstance(Aria2Instance instance) async {
    if (_isDisposed || _isShuttingDown) return false;

    try {
      var resolvedInstance = instance;

      // If it's a built-in instance, start the process first
      if (instance.type == InstanceType.builtin) {
        await refreshBuiltinInstanceConfig(
          preserveStatus: ConnectionStatus.connecting,
          preserveVersion: instance.version,
        );
        resolvedInstance = getBuiltinInstance() ?? instance;
        final validationError = _builtinInstanceService.validateBuiltinFiles();
        if (validationError != null) {
          e('Built-in instance validation failed: $validationError');
          updateInstanceInList(
            instance.id,
            ConnectionStatus.failed,
            errorMessage: validationError,
            builtinFilesUnavailable: true,
          );
          return false;
        }
        if (_isDisposed || _isShuttingDown) return false;
        i('Starting built-in Aria2 process before connecting');
        final isStarted = await _builtinInstanceService.startInstance();
        if (_isDisposed || _isShuttingDown) return false;
        if (!isStarted) {
          e('Failed to start built-in Aria2 instance');
          final validationError = _builtinInstanceService
              .validateBuiltinFiles();
          final startFailureMessage =
              _builtinInstanceService.lastStartError ??
              validationError ??
              'Failed to start built-in Aria2 instance';
          updateInstanceInList(
            instance.id,
            ConnectionStatus.failed,
            errorMessage: startFailureMessage,
            builtinFilesUnavailable: validationError != null,
          );
          return false;
        }
        await refreshBuiltinInstanceConfig(
          preserveStatus: ConnectionStatus.connecting,
          preserveVersion: instance.version,
        );
        resolvedInstance = getBuiltinInstance() ?? resolvedInstance;
      }

      final canConnect = instance.type == InstanceType.builtin
          ? await _waitForConnection(resolvedInstance)
          : await checkConnection(resolvedInstance);
      if (_isDisposed || _isShuttingDown) return false;
      if (!canConnect) {
        w(
          'Connection test failed, so instance ${resolvedInstance.name} was not connected',
        );

        // If it's a built-in instance, stop the process if it was started
        if (instance.type == InstanceType.builtin) {
          await _builtinInstanceService.stopInstance();
        }

        updateInstanceInList(
          instance.id,
          ConnectionStatus.failed,
          errorMessage: instance.type == InstanceType.builtin
              ? 'Built-in instance is offline or unreachable'
              : null,
        );
        return false;
      }

      // Create RPC client to get version information
      final client = Aria2RpcClient(resolvedInstance);
      String? version;
      try {
        version = await client.getVersion();
        i(
          'Retrieved aria2 version $version for instance ${resolvedInstance.name}',
        );
      } catch (e, stackTrace) {
        w(
          'Failed to get Aria2 version for instance ${resolvedInstance.name}',
          error: e,
          stackTrace: stackTrace,
        );
      } finally {
        await client.close();
      }

      if (_isDisposed || _isShuttingDown) return false;
      if (instance.type == InstanceType.builtin) {
        if (!_builtinInstanceService.isRunning()) {
          updateInstanceInList(
            instance.id,
            ConnectionStatus.failed,
            errorMessage: 'Built-in aria2 exited before startup completed',
          );
          return false;
        }
        _builtinInstanceService.onConnected();
      }

      updateInstanceInList(
        instance.id,
        ConnectionStatus.connected,
        version: version,
        errorMessage: '',
      );

      i('Connected to instance ${resolvedInstance.name}');

      return true;
    } catch (e, stackTrace) {
      this.e('Failed to connect to instance', error: e, stackTrace: stackTrace);
      if (_isDisposed || _isShuttingDown) return false;

      // If it's a built-in instance, stop the process if it was started
      if (instance.type == InstanceType.builtin) {
        await _builtinInstanceService.stopInstance();
      }

      // Update instance status to failed
      updateInstanceInList(
        instance.id,
        ConnectionStatus.failed,
        version: instance.version,
        errorMessage: instance.type == InstanceType.builtin ? '$e' : null,
      );
      return false;
    }
  }

  Future<bool> _waitForConnection(Aria2Instance instance) async {
    final deadline = DateTime.now().add(_builtinConnectionWindow);
    var delay = const Duration(milliseconds: 150);
    while (true) {
      final remaining = deadline.difference(DateTime.now());
      if (_isDisposed || _isShuttingDown || remaining <= Duration.zero) {
        return false;
      }
      final probeTimeout = remaining < _builtinProbeTimeout
          ? remaining
          : _builtinProbeTimeout;
      if (await _probeConnectionOnce(instance, timeout: probeTimeout)) {
        return true;
      }

      final remainingAfterProbe = deadline.difference(DateTime.now());
      if (remainingAfterProbe <= Duration.zero) {
        return false;
      }
      await Future<void>.delayed(
        delay < remainingAfterProbe ? delay : remainingAfterProbe,
      );
      final nextMilliseconds = (delay.inMilliseconds * 1.6).round();
      delay = Duration(milliseconds: nextMilliseconds.clamp(150, 1000));
    }
  }

  Future<bool> _probeConnectionOnce(
    Aria2Instance instance, {
    required Duration timeout,
  }) async {
    final client = Aria2RpcClient(
      instance,
      requestTimeout: timeout,
      maximumAttempts: 1,
    );
    try {
      await client.getVersion();
      return true;
    } on ConnectionFailedException {
      return false;
    } catch (error, stackTrace) {
      w(
        'Built-in startup RPC probe failed',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    } finally {
      await client.close();
    }
  }

  /// Disconnect instance
  ///
  /// When [fast] is true the built-in engine is stopped with the fast-exit
  /// path (save session best-effort, then terminate immediately) so
  /// application shutdown is not blocked by a graceful engine drain.
  Future<void> disconnectInstance(
    Aria2Instance instance, {
    bool fast = false,
  }) async {
    // A pending connect can take seconds (engine start, RPC probes); during a
    // fast exit we do not wait for it, so quitting is not delayed. The engine
    // is still terminated below and reaped by the OS Job Object on exit.
    if (fast && instance.type == InstanceType.builtin) {
      _isShuttingDown = true;
    }
    final connectionOperation = _connectionOperations[instance.id];
    if (connectionOperation != null && !fast) {
      await connectionOperation;
    }
    // For built-in instances, stop the Aria2 process
    if (instance.type == InstanceType.builtin) {
      i(
        'Stopping built-in Aria2 process while disconnecting the built-in instance',
      );
      final stopped = await _builtinInstanceService.stopInstance(fast: fast);
      if (!stopped && !fast) {
        updateInstanceInList(
          instance.id,
          ConnectionStatus.failed,
          errorMessage: 'Failed to stop the built-in aria2 engine',
        );
        return;
      }
    }

    // Update instance status to disconnected
    updateInstanceInList(
      instance.id,
      ConnectionStatus.disconnected,
      version: instance.version,
      errorMessage: '',
    );
  }

  /// Update instance status in instance list
  void updateInstanceInList(
    String instanceId,
    ConnectionStatus status, {
    String? version,
    String? errorMessage,
    bool builtinFilesUnavailable = false,
  }) {
    final index = _instances.indexWhere((i) => i.id == instanceId);
    if (index != -1) {
      if (_instances[index].type == InstanceType.builtin) {
        _builtinEngineAvailability = switch (status) {
          ConnectionStatus.disconnected =>
            BuiltinEngineAvailability.unavailable,
          ConnectionStatus.connecting => BuiltinEngineAvailability.starting,
          ConnectionStatus.connected ||
          ConnectionStatus.reconnecting => BuiltinEngineAvailability.running,
          ConnectionStatus.failed =>
            builtinFilesUnavailable
                ? BuiltinEngineAvailability.unavailable
                : BuiltinEngineAvailability.failed,
        };
      }
      _instances[index] = _instances[index].copyWith(
        status: status,
        version: version,
        errorMessage: errorMessage,
      );
      _invalidateConnectedCache();
      _notifyAfterBuild();
    }
  }

  void updateConnectionHealth(
    String instanceId, {
    required bool isStale,
    required int consecutiveFailures,
    String? errorMessage,
  }) {
    final instance = getInstanceById(instanceId);
    if (instance == null) {
      return;
    }
    if (isStale &&
        consecutiveFailures >= 2 &&
        instance.type == InstanceType.builtin &&
        builtinEngineAvailability == BuiltinEngineAvailability.running &&
        !_builtinInstanceService.isRunning()) {
      updateInstanceInList(
        instanceId,
        ConnectionStatus.failed,
        errorMessage: 'The built-in aria2 engine exited unexpectedly',
      );
      return;
    }
    if (isStale &&
        consecutiveFailures >= 2 &&
        instance.status == ConnectionStatus.connected) {
      updateInstanceInList(
        instanceId,
        ConnectionStatus.reconnecting,
        version: instance.version,
        errorMessage: errorMessage,
      );
      return;
    }
    if (!isStale && instance.status == ConnectionStatus.reconnecting) {
      updateInstanceInList(
        instanceId,
        ConnectionStatus.connected,
        version: instance.version,
        errorMessage: '',
      );
    }
  }

  /// Get instance by ID
  Aria2Instance? getInstanceById(String instanceId) {
    for (final instance in _instances) {
      if (instance.id == instanceId) return instance;
    }
    return null;
  }

  Future<void> refreshBuiltinInstanceConfig({
    ConnectionStatus? preserveStatus,
    String? preserveVersion,
  }) async {
    final builtinIndex = _instances.indexWhere(
      (instance) => instance.id == 'builtin',
    );
    if (builtinIndex == -1) {
      return;
    }

    final current = _instances[builtinIndex];
    final refreshed = _builtinInstanceService
        .getBuiltinInstanceConfig()
        .copyWith(
          status: preserveStatus ?? current.status,
          version: preserveVersion ?? current.version,
          errorMessage: current.errorMessage,
        );

    _instances[builtinIndex] = refreshed;
    _invalidateConnectedCache();
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _builtinInstanceService.dispose();
    super.dispose();
  }
}
