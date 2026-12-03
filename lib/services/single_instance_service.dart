import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../utils/logging.dart';

enum SingleInstanceAcquireResult {
  acquired,
  existingInstanceActivated,
  unconfirmedConflict,
}

/// Coordinates one running Setsuna process per user session.
class SingleInstanceService with Loggable {
  SingleInstanceService({int port = _DEFAULT_PORT}) : _port = port;

  static final SingleInstanceService instance = SingleInstanceService();

  // ignore: constant_identifier_names
  static const int _DEFAULT_PORT = 47621;
  // ignore: constant_identifier_names
  static const String _ACTIVATION_MESSAGE = 'setsuna.activate';
  // ignore: constant_identifier_names
  static const String _ACTIVATION_ACKNOWLEDGEMENT = 'setsuna.ack';

  final int _port;
  ServerSocket? _server;
  Future<void> Function(String? launchUri)? _onActivate;
  bool _activationPending = false;
  final List<String?> _pendingActivationUris = <String?>[];

  int get port => _server?.port ?? _port;

  Future<SingleInstanceAcquireResult> acquire({
    List<String> launchUris = const <String>[],
  }) async {
    if (_server != null) {
      return SingleInstanceAcquireResult.acquired;
    }

    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        _port,
        shared: false,
      );
      _server = server;
      server.listen(_handleConnection);
      return SingleInstanceAcquireResult.acquired;
    } on SocketException catch (error, stackTrace) {
      w(
        'Another Setsuna process may already be running',
        error: error,
        stackTrace: stackTrace,
      );
      if (await _activatePrimary(launchUris: launchUris)) {
        return SingleInstanceAcquireResult.existingInstanceActivated;
      }

      w('Could not confirm the single-instance activation request');
      return SingleInstanceAcquireResult.unconfirmedConflict;
    }
  }

  void setOnActivate(Future<void> Function(String? launchUri)? callback) {
    _onActivate = callback;
    if (callback != null && _activationPending) {
      _activationPending = false;
      final pendingUris = List<String?>.of(_pendingActivationUris);
      _pendingActivationUris.clear();
      for (final launchUri in pendingUris) {
        unawaited(_invokeActivationCallback(callback, launchUri));
      }
    }
  }

  Future<void> release() async {
    final server = _server;
    _server = null;
    await server?.close();
  }

  Future<bool> _activatePrimary({
    List<String> launchUris = const <String>[],
  }) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        _port,
        timeout: const Duration(milliseconds: 800),
      );
      final message = launchUris.isEmpty
          ? _ACTIVATION_MESSAGE
          : '$_ACTIVATION_MESSAGE\t'
                '${base64Url.encode(utf8.encode(jsonEncode(launchUris)))}';
      socket.write('$message\n');
      await socket.flush();
      final acknowledgement = await utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(milliseconds: 800));
      return acknowledgement == _ACTIVATION_ACKNOWLEDGEMENT;
    } catch (error, stackTrace) {
      w(
        'Failed to contact the running Setsuna process',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    } finally {
      socket?.destroy();
    }
  }

  Future<void> _handleConnection(Socket socket) async {
    try {
      final message = await utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 1));
      final activation = _parseActivation(message);
      if (!activation.acknowledged) {
        return;
      }
      socket.write('$_ACTIVATION_ACKNOWLEDGEMENT\n');
      await socket.flush();
      final callback = _onActivate;
      final launchUris = activation.launchUris.isEmpty
          ? const <String?>[null]
          : List<String?>.of(activation.launchUris);
      if (callback == null) {
        _activationPending = true;
        _pendingActivationUris.addAll(launchUris);
      } else {
        for (final launchUri in launchUris) {
          unawaited(_invokeActivationCallback(callback, launchUri));
        }
      }
    } catch (error, stackTrace) {
      w(
        'Failed to process a single-instance activation request',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      socket.destroy();
    }
  }

  /// Parses an activation line. A broken payload is treated as unrelated so
  /// the primary does not acknowledge a request it cannot honour.
  ({bool acknowledged, List<String> launchUris}) _parseActivation(
    String message,
  ) {
    if (message == _ACTIVATION_MESSAGE) {
      return (acknowledged: true, launchUris: const <String>[]);
    }
    final prefix = '$_ACTIVATION_MESSAGE\t';
    if (!message.startsWith(prefix)) {
      return (acknowledged: false, launchUris: const <String>[]);
    }
    try {
      final decoded = jsonDecode(
        utf8.decode(base64Url.decode(message.substring(prefix.length))),
      );
      if (decoded is! List) {
        return (acknowledged: false, launchUris: const <String>[]);
      }
      return (
        acknowledged: true,
        launchUris: decoded.whereType<String>().toList(growable: false),
      );
    } on FormatException {
      return (acknowledged: false, launchUris: const <String>[]);
    }
  }

  Future<void> _invokeActivationCallback(
    Future<void> Function(String? launchUri) callback,
    String? launchUri,
  ) async {
    try {
      await callback(launchUri);
    } catch (error, stackTrace) {
      e(
        'Failed to activate the existing Setsuna window',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
