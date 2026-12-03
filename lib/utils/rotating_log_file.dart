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
  bool _acceptingWrites = true;

  File get _currentFile => File(p.join(directory.path, '$baseName.log'));

  Future<void> writeLine(String line) {
    if (!_acceptingWrites) {
      // The sink is shutting down; already queued lines still drain.
      return Future<void>.value();
    }
    final next = _tail.then(
      (_) => _writeLineSerialized(line),
      onError: (_, _) => _writeLineSerialized(line),
    );
    _tail = next;
    return next;
  }

  Future<void> dispose() async {
    _acceptingWrites = false;
    try {
      await _tail;
    } catch (_) {
      // The failing write was already reported by the caller; disposal must
      // still close the sink instead of surfacing the same error again.
    }
    final sink = _sink;
    _sink = null;
    if (sink == null) {
      return;
    }
    try {
      await sink.flush();
    } catch (_) {
      // Best effort: the descriptor is closed below either way.
    }
    try {
      await sink.close();
    } catch (_) {
      // Closing a failed sink must not fail disposal.
    }
  }

  Future<void> _writeLineSerialized(String line) async {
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
    try {
      sink.add(data);
      // Flush on every line so logs survive an engine or app crash.
      await sink.flush();
    } catch (error) {
      // Drop the broken sink so the next record reopens the file after the
      // underlying condition (permissions, disk, rotation) is fixed.
      _sink = null;
      try {
        await sink.close();
      } catch (_) {
        // Ignore close failures; the original write error is more useful.
      }
      rethrow;
    }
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
      try {
        await sink.flush();
      } finally {
        try {
          await sink.close();
        } catch (_) {
          // Rotation continues with the rename below.
        }
      }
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
