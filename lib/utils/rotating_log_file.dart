import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Appends formatted log lines to `<baseName>.log` inside [directory] and
/// keeps a bounded set of rotated backups (`<baseName>.log.1`, ...).
///
/// Writes are serialized: each [writeLine] completes only after the line was
/// handed to the operating system. Errors propagate to the caller; the
/// logging pipeline catches them so log I/O can never crash the application.
class RotatingLogFile {
  RotatingLogFile({
    required this.directory,
    this.baseName = 'setsuna',
    this.maxBytes = 5 * 1024 * 1024,
    this.maxFiles = 3,
  });

  final Directory directory;
  final String baseName;
  final int maxBytes;
  final int maxFiles;

  IOSink? _sink;
  int _bytesInCurrentFile = 0;
  Future<void> _tail = Future<void>.value();
  bool _isDisposed = false;

  File get _currentFile => File(p.join(directory.path, '$baseName.log'));

  Future<void> writeLine(String line) {
    final next = _tail.then(
      (_) => _writeLineSerialized(line),
      onError: (_, _) => _writeLineSerialized(line),
    );
    _tail = next;
    return next;
  }

  Future<void> dispose() async {
    _isDisposed = true;
    await _tail;
    final sink = _sink;
    _sink = null;
    if (sink != null) {
      await sink.flush();
      await sink.close();
    }
  }

  Future<void> _writeLineSerialized(String line) async {
    if (_isDisposed) {
      return;
    }
    await _ensureOpen();
    final data = utf8.encode('$line\n');
    if (_bytesInCurrentFile > 0 &&
        _bytesInCurrentFile + data.length > maxBytes) {
      await _rotate();
      await _ensureOpen();
    }
    final sink = _sink;
    if (sink == null) {
      throw StateError('The rotating log sink is not open');
    }
    sink.add(data);
    // Flush on every line so logs survive an engine or app crash.
    await sink.flush();
    _bytesInCurrentFile += data.length;
  }

  Future<void> _ensureOpen() async {
    final existing = _sink;
    if (existing != null) {
      return;
    }
    await directory.create(recursive: true);
    final file = _currentFile;
    if (await file.exists()) {
      _bytesInCurrentFile = await file.length();
      if (_bytesInCurrentFile >= maxBytes) {
        await _rotate();
      }
    } else {
      _bytesInCurrentFile = 0;
    }
    _sink = file.openWrite(mode: FileMode.append);
  }

  Future<void> _rotate() async {
    final sink = _sink;
    _sink = null;
    if (sink != null) {
      await sink.flush();
      await sink.close();
    }

    final currentPath = _currentFile.path;
    for (var index = maxFiles - 1; index >= 1; index--) {
      final source = File('$currentPath.$index');
      if (!await source.exists()) {
        continue;
      }
      final target = File('$currentPath.${index + 1}');
      if (await target.exists()) {
        await target.delete();
      }
      await source.rename(target.path);
    }
    final firstBackup = File('$currentPath.1');
    if (await firstBackup.exists()) {
      await firstBackup.delete();
    }
    if (await _currentFile.exists()) {
      await _currentFile.rename(firstBackup.path);
    }
    _bytesInCurrentFile = 0;
  }
}
