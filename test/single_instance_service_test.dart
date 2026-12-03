import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:setsuna/services/single_instance_service.dart';

void main() {
  test('activates the primary process when a second process starts', () async {
    final primary = SingleInstanceService(port: 0);
    final secondary = SingleInstanceService();
    final activated = Completer<void>();

    addTearDown(primary.release);
    addTearDown(secondary.release);

    expect(await primary.acquire(), SingleInstanceAcquireResult.acquired);
    primary.setOnActivate((String? launchUri) async {
      if (!activated.isCompleted) {
        activated.complete();
      }
    });

    final samePortSecondary = SingleInstanceService(port: primary.port);
    addTearDown(samePortSecondary.release);
    expect(
      await samePortSecondary.acquire(),
      SingleInstanceAcquireResult.existingInstanceActivated,
    );
    await activated.future.timeout(const Duration(seconds: 2));
  });

  test('forwards a launch URI to the primary process', () async {
    final primary = SingleInstanceService(port: 0);
    addTearDown(primary.release);
    expect(await primary.acquire(), SingleInstanceAcquireResult.acquired);

    final received = Completer<String?>();
    primary.setOnActivate((String? launchUri) async {
      if (!received.isCompleted) {
        received.complete(launchUri);
      }
    });

    final secondary = SingleInstanceService(port: primary.port);
    addTearDown(secondary.release);
    expect(
      await secondary.acquire(
        launchUris: <String>['magnet:?xt=urn:btih:abc123'],
      ),
      SingleInstanceAcquireResult.existingInstanceActivated,
    );

    expect(
      await received.future.timeout(const Duration(seconds: 2)),
      'magnet:?xt=urn:btih:abc123',
    );
  });

  test(
    'replays every activation queued before a callback is installed',
    () async {
      final primary = SingleInstanceService(port: 0);
      addTearDown(primary.release);
      expect(await primary.acquire(), SingleInstanceAcquireResult.acquired);

      Future<SingleInstanceAcquireResult> activate(String uri) {
        final secondary = SingleInstanceService(port: primary.port);
        addTearDown(secondary.release);
        return secondary.acquire(launchUris: <String>[uri]);
      }

      expect(
        await activate('https://first.com/file.zip'),
        SingleInstanceAcquireResult.existingInstanceActivated,
      );
      expect(
        await activate('https://second.com/file.zip'),
        SingleInstanceAcquireResult.existingInstanceActivated,
      );

      final received = Completer<List<String?>>();
      final launchUris = <String?>[];
      primary.setOnActivate((String? launchUri) async {
        launchUris.add(launchUri);
        if (launchUris.length == 2 && !received.isCompleted) {
          received.complete(launchUris);
        }
      });

      expect(
        await received.future.timeout(const Duration(seconds: 2)),
        <String?>['https://first.com/file.zip', 'https://second.com/file.zip'],
      );
    },
  );

  test('refuses startup when a port conflict cannot be confirmed', () async {
    final conflictingServer = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(conflictingServer.close);
    conflictingServer.listen((socket) {
      socket.write('unexpected\n');
      socket.destroy();
    });

    final service = SingleInstanceService(port: conflictingServer.port);
    addTearDown(service.release);

    expect(
      await service.acquire(),
      SingleInstanceAcquireResult.unconfirmedConflict,
    );
  });
}
