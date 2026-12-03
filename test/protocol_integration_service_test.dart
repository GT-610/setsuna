import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setsuna/services/protocol_integration_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ProtocolIntegrationService', () {
    late ProtocolIntegrationService service;

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('setsuna/protocol_integration'),
            null,
          );
      service = ProtocolIntegrationService();
      while (service.hasPendingLaunchUri) {
        service.takePendingLaunchUri();
      }
    });

    group('normalizeIncomingUri', () {
      test('returns null for empty string', () {
        expect(service.normalizeIncomingUri(''), isNull);
      });

      test('returns null for whitespace-only string', () {
        expect(service.normalizeIncomingUri('   '), isNull);
      });

      test('returns null for string without scheme', () {
        expect(service.normalizeIncomingUri('not-a-uri'), isNull);
      });

      test('accepts magnet links', () {
        const uri =
            'magnet:?xt=urn:btih:abc123&dn=test&tr=udp://tracker.example.com';
        expect(service.normalizeIncomingUri(uri), uri);
      });

      test('accepts http links', () {
        const uri = 'http://example.com/file.zip';
        expect(service.normalizeIncomingUri(uri), uri);
      });

      test('accepts https links', () {
        const uri = 'https://example.com/file.zip';
        expect(service.normalizeIncomingUri(uri), uri);
      });

      test('accepts ftp links', () {
        const uri = 'ftp://example.com/file.zip';
        expect(service.normalizeIncomingUri(uri), uri);
      });

      test('accepts sftp links', () {
        const uri = 'sftp://example.com/file.zip';
        expect(service.normalizeIncomingUri(uri), uri);
      });

      test('rejects unknown schemes', () {
        expect(service.normalizeIncomingUri('unknown://example.com'), isNull);
      });

      test('handles scheme case-insensitively', () {
        const uri = 'HTTP://example.com/file.zip';
        expect(service.normalizeIncomingUri(uri), uri);
      });

      test('trims whitespace from input', () {
        const uri = '  https://example.com/file.zip  ';
        expect(
          service.normalizeIncomingUri(uri),
          'https://example.com/file.zip',
        );
      });

      test('decodes thunder links', () {
        final thunderUri =
            'thunder://${base64Encode(utf8.encode('AAhttps://example.com/file.zipZZ'))}';
        final result = service.normalizeIncomingUri(thunderUri);
        expect(result, 'https://example.com/file.zip');
      });

      test('returns null for invalid thunder link', () {
        expect(
          service.normalizeIncomingUri('thunder://not-valid-base64!!!'),
          isNull,
        );
      });

      test('returns null for thunder link with non-uri payload', () {
        final thunderUri =
            'thunder://${base64Encode(utf8.encode('not-a-uri'))}';
        expect(service.normalizeIncomingUri(thunderUri), isNull);
      });
    });

    group('captureInitialArguments', () {
      test('captures first valid URI from arguments', () {
        service.captureInitialArguments([
          'not-a-uri',
          'https://example.com/file.zip',
          'https://example.com/other.zip',
        ]);

        expect(service.hasPendingLaunchUri, isTrue);
        expect(service.takePendingLaunchUri(), 'https://example.com/file.zip');
      });

      test('queues subsequent calls in arrival order', () {
        service.captureInitialArguments(['https://first.com/file.zip']);
        service.captureInitialArguments(['https://second.com/file.zip']);

        expect(service.takePendingLaunchUri(), 'https://first.com/file.zip');
        expect(service.takePendingLaunchUri(), 'https://second.com/file.zip');
        expect(service.takePendingLaunchUri(), isNull);
      });

      test('ignores duplicate URIs and bumps the request version', () {
        final version = service.launchRequestVersion.value;
        service.captureInitialArguments([
          'https://first.com/file.zip',
          'https://first.com/file.zip',
        ]);
        service.enqueueExternalUri('https://second.com/file.zip');

        expect(service.launchRequestVersion.value, version + 2);
        expect(service.takePendingLaunchUri(), 'https://first.com/file.zip');
        expect(service.takePendingLaunchUri(), 'https://second.com/file.zip');
        expect(service.takePendingLaunchUri(), isNull);
      });

      test('exposes queued URIs without consuming them', () {
        service.enqueueExternalUri('https://first.com/file.zip');
        service.enqueueExternalUri('https://second.com/file.zip');

        expect(service.pendingLaunchUris, <String>[
          'https://first.com/file.zip',
          'https://second.com/file.zip',
        ]);
        expect(service.takePendingLaunchUri(), 'https://first.com/file.zip');
        expect(service.pendingLaunchUris, <String>[
          'https://second.com/file.zip',
        ]);
      });

      test('returns null for takePendingLaunchUri when nothing captured', () {
        service.captureInitialArguments(['not-a-uri']);
        expect(service.takePendingLaunchUri(), isNull);
      });

      test('takePendingLaunchUri clears the captured URI', () {
        service.captureInitialArguments(['https://example.com/file.zip']);
        service.takePendingLaunchUri();
        expect(service.hasPendingLaunchUri, isFalse);
        expect(service.takePendingLaunchUri(), isNull);
      });
    });

    group('protocol channel events', () {
      const channel = MethodChannel('setsuna/protocol_integration');

      tearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      Future<void> sendLaunchUrl(Object? arguments) {
        return TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              channel.codec.encodeMethodCall(
                MethodCall('onLaunchUrl', arguments),
              ),
              (_) {},
            );
      }

      test('queues external launch URLs from the platform channel', () async {
        const uri = 'magnet:?xt=urn:btih:abc123&dn=test';
        await sendLaunchUrl(uri);

        expect(service.hasPendingLaunchUri, isTrue);
        expect(service.takePendingLaunchUri(), uri);
      });

      test('ignores invalid launch URLs from the platform channel', () async {
        await sendLaunchUrl('not-a-uri');

        expect(service.hasPendingLaunchUri, isFalse);
      });

      test('decodes thunder launch URLs from the platform channel', () async {
        final thunderUri =
            'thunder://${base64Encode(utf8.encode('AAhttps://example.com/file.zipZZ'))}';
        await sendLaunchUrl(thunderUri);

        expect(service.takePendingLaunchUri(), 'https://example.com/file.zip');
      });
    });
  });
}
