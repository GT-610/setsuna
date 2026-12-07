import 'dart:io';
import '../utils/logging.dart';

class BuiltinEngineCapabilities with Loggable {
  BuiltinEngineCapabilities({
    Future<ProcessResult> Function(String, List<String>)? runProcess,
  }) : _runProcess = runProcess ?? Process.run;
  final Future<ProcessResult> Function(String, List<String>) _runProcess;
  final Map<String, bool> _supported = {};

  /// The bundled engine is aria2-next; its detach-share-only option does not
  /// exist in vanilla aria2 (major version 1.x), which would refuse to start.
  Future<bool> supportsDetachShareOnly(String executable) async {
    final cached = _supported[executable];
    if (cached != null) {
      return cached;
    }
    try {
      final probe = _runProcess;
      final result = await probe(executable, const ['--version']);
      if (result.exitCode != 0) {
        w(
          'Bundled engine version probe exited with code ${result.exitCode}; '
          'assuming vanilla aria2 for this launch',
        );
        return false;
      }
      // Aria2 Next brands its output as "Aria2 Next version 2.5.5", while
      // vanilla aria2 prints "aria2 version 1.37.0"; both spellings and the
      // hyphenated "aria2-next" form must resolve to the same version.
      // --detach-share-only was added in Aria2 Next 2.4.2, so a bare major
      // check would make 2.4.1 fail to start with an unknown option.
      final match = RegExp(
        r'^aria2(?:\s+next|-next)?\s+(?:version\s+)?(\d+(?:\.\d+)*)',
        caseSensitive: false,
        multiLine: true,
      ).firstMatch('${result.stdout}${result.stderr}');
      final parts = match?.group(1)?.split('.').map(int.tryParse).toList();
      if (parts == null || parts.isEmpty || parts.any((part) => part == null)) {
        w(
          'Could not parse the bundled engine version; assuming vanilla '
          'aria2 for this launch',
        );
        return false;
      }
      final major = parts[0]!;
      final minor = parts.length > 1 ? parts[1]! : 0;
      final patch = parts.length > 2 ? parts[2]! : 0;
      _supported[executable] =
          major > 2 ||
          (major == 2 && (minor > 4 || (minor == 4 && patch >= 2)));
    } catch (e, stackTrace) {
      w(
        'Could not probe the bundled engine version; assuming vanilla aria2',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    }
    return _supported[executable]!;
  }
}
