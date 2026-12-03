import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:setsuna/utils/rotating_log_file.dart';

void main() {
  late Directory temporaryDirectory;
  late Directory logDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'setsuna_rotating_log_test',
    );
    logDirectory = Directory('${temporaryDirectory.path}/logs');
  });

  tearDown(() async {
    await temporaryDirectory.delete(recursive: true);
  });

  RotatingLogFile newSink({int maxBytes = 32, int maxFiles = 3}) {
    return RotatingLogFile(
      directory: logDirectory,
      baseName: 'app',
      maxBytes: maxBytes,
      maxFiles: maxFiles,
    );
  }

  test('appends lines to the current log file', () async {
    final sink = newSink();
    await sink.writeLine('first');
    await sink.writeLine('second');
    await sink.dispose();

    final contents = await File('${logDirectory.path}/app.log').readAsString();
    expect(contents, 'first\nsecond\n');
  });

  test('rotates when the current file exceeds the size limit', () async {
    final sink = newSink(maxBytes: 12);
    await sink.writeLine('0123456789ab'); // 12 bytes + newline = 13
    await sink.writeLine('second-line');
    await sink.dispose();

    final first = await File('${logDirectory.path}/app.log.1').readAsString();
    expect(first, '0123456789ab\n');
    final current = await File('${logDirectory.path}/app.log').readAsString();
    expect(current, 'second-line\n');
  });

  test('keeps at most maxFiles rotated backups', () async {
    final sink = newSink(maxBytes: 4, maxFiles: 2);
    for (var index = 0; index < 6; index++) {
      await sink.writeLine('line-$index');
    }
    await sink.dispose();

    expect(await File('${logDirectory.path}/app.log.1').exists(), isTrue);
    expect(await File('${logDirectory.path}/app.log.2').exists(), isTrue);
    expect(await File('${logDirectory.path}/app.log.3').exists(), isFalse);
  });

  test('serializes concurrent writes in submission order', () async {
    final sink = newSink(maxBytes: 1000);
    final futures = <Future<void>>[
      for (var index = 0; index < 20; index++) sink.writeLine('line-$index'),
    ];
    await Future.wait(futures);
    await sink.dispose();

    final contents = await File('${logDirectory.path}/app.log').readAsString();
    final lines = contents.trim().split('\n');
    expect(lines, hasLength(20));
    for (var index = 0; index < lines.length; index++) {
      expect(lines[index], 'line-$index');
    }
  });

  test('resume after reopen continues an existing file', () async {
    final first = newSink();
    await first.writeLine('existing');
    await first.dispose();

    final second = newSink();
    await second.writeLine('appended');
    await second.dispose();

    final contents = await File('${logDirectory.path}/app.log').readAsString();
    expect(contents, 'existing\nappended\n');
  });

  test(
    'rotates on open when an existing file already exceeds the limit',
    () async {
      final seed = File('${logDirectory.path}/app.log');
      await seed.create(recursive: true);
      await seed.writeAsString('a-very-long-existing-line\n');

      final sink = newSink(maxBytes: 4);
      await sink.writeLine('fresh');
      await sink.dispose();

      final backup = await File(
        '${logDirectory.path}/app.log.1',
      ).readAsString();
      expect(backup, 'a-very-long-existing-line\n');
      final current = await File('${logDirectory.path}/app.log').readAsString();
      expect(current, 'fresh\n');
    },
  );

  test('drains writes accepted before dispose', () async {
    final sink = newSink();
    final pending = sink.writeLine('last');
    await sink.dispose();
    await pending;

    final contents = await File('${logDirectory.path}/app.log').readAsString();
    expect(contents, 'last\n');
  });

  test('rejects writes submitted after dispose', () async {
    final sink = newSink();
    await sink.writeLine('first');
    await sink.dispose();

    await sink.writeLine('second');
    final contents = await File('${logDirectory.path}/app.log').readAsString();
    expect(contents, 'first\n');
  });
}
