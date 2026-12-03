import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';

import '../services/debug_log_store.dart';
import 'rotating_log_file.dart';

Level get defaultLogLevel => Level.INFO;

StreamSubscription<LogRecord>? _rootLogSubscription;
RotatingLogFile? _rotatingFileLog;
bool _rotatingFileLogFailureReported = false;

String _formatRecord(LogRecord record) {
  final message = _redactSensitiveText(
    '[${record.loggerName}][${record.level.name}] ${record.message}',
  );
  if (record.error == null) {
    return message;
  }
  return '$message\nError: ${_redactSensitiveText(record.error.toString())}';
}

String _redactSensitiveText(String value) {
  var redacted = value.replaceAll(
    RegExp(r'''token:[^\s,\]"']+''', caseSensitive: false),
    'token:[REDACTED]',
  );
  redacted = redacted.replaceAllMapped(
    RegExp(
      r'(--(?:rpc-secret|rpc-user|rpc-passwd|all-proxy|http-proxy|https-proxy|ftp-proxy)=)([^\s]+)',
      caseSensitive: false,
    ),
    (match) => '${match.group(1)}[REDACTED]',
  );
  redacted = redacted.replaceAllMapped(
    RegExp(
      r'''((?:authorization|proxy-authorization|cookie|set-cookie|x-api-key)["']?\s*[:=]\s*)([^\r\n}]+)''',
      caseSensitive: false,
    ),
    (match) => '${match.group(1)}[REDACTED]',
  );
  redacted = redacted.replaceAllMapped(
    RegExp(
      r'("(?:secret|rpcSecret|password)"\s*:\s*")([^"]*)(")',
      caseSensitive: false,
    ),
    (match) => '${match.group(1)}[REDACTED]${match.group(3)}',
  );
  return redacted.replaceAllMapped(
    RegExp(r'([a-z][a-z0-9+.-]*://)([^\s/@]+@)', caseSensitive: false),
    (match) => '${match.group(1)}[REDACTED]@',
  );
}

void initializeAppLogging({Level? level}) {
  final nextLevel = level ?? defaultLogLevel;
  Logger.root.level = nextLevel;
  _rootLogSubscription?.cancel();
  _rootLogSubscription = Logger.root.onRecord.listen((record) {
    final displayMessage = record.error == null
        ? _redactSensitiveText(record.message)
        : '${_redactSensitiveText(record.message)}: '
              '${_redactSensitiveText(record.error.toString())}';
    final displayStackTrace = record.stackTrace == null
        ? null
        : _redactSensitiveText(record.stackTrace.toString());
    DebugLogStore.add(
      record,
      message: displayMessage,
      stackTrace: displayStackTrace,
    );
    // ignore: avoid_print
    print(_formatRecord(record));
    if (displayStackTrace != null) {
      // ignore: avoid_print
      print(displayStackTrace);
    }
    _writeToFile(record, displayMessage, displayStackTrace);
  });
}

/// Appends every subsequent log record to rotating files inside
/// [logDirectory]. Creation is deferred to the first write, so an
/// unwritable location surfaces as a one-time warning instead of blocking
/// application startup.
void attachRotatingFileLog(
  Directory logDirectory, {
  String baseName = 'setsuna',
}) {
  detachRotatingFileLog();
  final sink = RotatingLogFile(directory: logDirectory, baseName: baseName);
  _rotatingFileLog = sink;
  _rotatingFileLogFailureReported = false;
  taggedLogger('Logging').i('Appending log records to ${sink.directory.path}');
}

/// Stops file logging; buffered lines are flushed asynchronously.
void detachRotatingFileLog() {
  final sink = _rotatingFileLog;
  _rotatingFileLog = null;
  if (sink == null) {
    return;
  }
  unawaited(
    sink.dispose().catchError((Object error) {
      // Report without going back through the file sink being torn down.
      // ignore: avoid_print
      print('[Logging][WARNING] Failed to close the log file: $error');
    }),
  );
}

void _writeToFile(LogRecord record, String message, String? stackTrace) {
  final sink = _rotatingFileLog;
  if (sink == null) {
    return;
  }
  final time = record.time.toIso8601String();
  var line = '[$time][${record.loggerName}][${record.level.name}] $message';
  if (stackTrace != null) {
    line = '$line\n$stackTrace';
  }
  unawaited(
    sink.writeLine(line).catchError((Object error) {
      if (_rotatingFileLogFailureReported) {
        return;
      }
      _rotatingFileLogFailureReported = true;
      // ignore: avoid_print
      print('[Logging][WARNING] Failed to persist a log record: $error');
    }),
  );
}

Logger taggedLogger(String tag) => Logger(tag);

extension LoggerLevelX on Logger {
  void i(String message, {Object? error, StackTrace? stackTrace}) =>
      log(Level.INFO, message, error, stackTrace);

  void w(String message, {Object? error, StackTrace? stackTrace}) =>
      log(Level.WARNING, message, error, stackTrace);

  void e(String message, {Object? error, StackTrace? stackTrace}) =>
      log(Level.SEVERE, message, error, stackTrace);
}

mixin Loggable {
  Logger get logger => taggedLogger(runtimeType.toString());

  void i(String message, {Object? error, StackTrace? stackTrace}) =>
      logger.i(message, error: error, stackTrace: stackTrace);

  void w(String message, {Object? error, StackTrace? stackTrace}) =>
      logger.w(message, error: error, stackTrace: stackTrace);

  void e(String message, {Object? error, StackTrace? stackTrace}) =>
      logger.e(message, error: error, stackTrace: stackTrace);
}
