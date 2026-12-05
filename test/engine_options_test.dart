import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/models/engine_options.dart';
import 'package:setsuna/pages/components/engine_options_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EngineOptions', () {
    test('reads aria2 global options and round-trips to the same map', () {
      final options = EngineOptions.fromGlobalOptions({
        'dir': '/downloads',
        'max-concurrent-downloads': '8',
        'max-connection-per-server': '4',
        'split': '6',
        'continue': 'false',
        'max-overall-download-limit': '2M',
        'max-overall-upload-limit': '512K',
        'bt-save-metadata': 'false',
        'bt-require-crypto': 'true',
        'seed-time': '30',
        'seed-ratio': '2.5',
        'listen-port': '6881-6999',
        'dht-listen-port': '26701',
        'all-proxy': 'http://127.0.0.1:8080',
        'no-proxy': 'localhost',
        'user-agent': 'agent/1',
      });

      expect(options.downloadDir, '/downloads');
      expect(options.maxConcurrentDownloads, 8);
      expect(options.continueDownloads, isFalse);
      expect(options.maxOverallDownloadLimitKbps, 2048);
      expect(options.maxOverallUploadLimitKbps, 512);
      expect(options.btRequireCrypto, isTrue);
      expect(options.proxyEnabled, isTrue);

      // The canonical map is stable, so an untouched form produces no diff.
      final canonical = EngineOptions.fromGlobalOptions(
        options.toGlobalOptions(),
      );
      expect(canonical.diffFrom(options), isEmpty);
    });

    test('an unchanged remote draft produces no option changes', () {
      final loaded = EngineOptions.fromGlobalOptions({
        'dir': '/downloads',
        'max-overall-download-limit': '1024K',
        'listen-port': '6881',
        'dht-listen-port': '26701',
      });

      expect(loaded.diffFrom(loaded), isEmpty);
      expect(loaded.copyWith(maxConcurrentDownloads: 12).diffFrom(loaded), {
        'max-concurrent-downloads': '12',
      });
    });

    test('disabling the proxy clears the proxy options', () {
      const options = EngineOptions(
        downloadDir: '/downloads',
        proxyEnabled: false,
        allProxy: 'http://127.0.0.1:8080',
        noProxy: 'localhost',
      );

      expect(options.toGlobalOptions()['all-proxy'], '');
      expect(options.toGlobalOptions()['no-proxy'], '');
    });

    test('keep seeding maps to aria2 indefinite seed time', () {
      const options = EngineOptions(
        downloadDir: '/downloads',
        keepSeeding: true,
      );
      final map = options.toGlobalOptions();

      expect(
        map['seed-time'],
        EngineOptions.indefiniteSeedTimeMinutes.toString(),
      );
      expect(map['seed-ratio'], '0');
      expect(EngineOptions.fromGlobalOptions(map).keepSeeding, isTrue);
    });

    test('validates directories, seed ratio and port ranges', () {
      const valid = EngineOptions(downloadDir: '/downloads');
      expect(valid.validate(), isNull);

      expect(
        const EngineOptions().validate(),
        EngineOptionsValidationError.downloadDirRequired,
      );
      expect(
        const EngineOptions(downloadDir: '/d', seedRatio: 'abc').validate(),
        EngineOptionsValidationError.seedRatioInvalid,
      );
      // A NaN ratio cannot be JSON-encoded, so it must never be accepted.
      expect(
        const EngineOptions(downloadDir: '/d', seedRatio: 'NaN').validate(),
        EngineOptionsValidationError.seedRatioInvalid,
      );
      expect(
        const EngineOptions(
          downloadDir: '/d',
          seedRatio: 'Infinity',
        ).validate(),
        EngineOptionsValidationError.seedRatioInvalid,
      );
      expect(
        const EngineOptions(downloadDir: '/d', btListenPort: '').validate(),
        EngineOptionsValidationError.btListenPortRequired,
      );
      expect(
        const EngineOptions(
          downloadDir: '/d',
          btListenPort: '6999-6881',
        ).validate(),
        EngineOptionsValidationError.btListenPortInvalid,
      );
      expect(
        const EngineOptions(downloadDir: '/d', dhtListenPort: '').validate(),
        EngineOptionsValidationError.dhtListenPortRequired,
      );
      // Remote engines keep aria2's own specification (documented default is
      // a range); only the built-in engine requires a single port.
      expect(
        const EngineOptions(
          downloadDir: '/d',
          dhtListenPort: '6881-6999',
        ).validate(),
        isNull,
      );
      expect(
        const EngineOptions(
          downloadDir: '/d',
          dhtListenPort: '26701,26702',
        ).validate(),
        isNull,
      );
      expect(
        const EngineOptions(
          downloadDir: '/d',
          dhtListenPort: '6881-6999',
        ).validate(allowDhtPortRange: false),
        EngineOptionsValidationError.dhtListenPortRangeNotSupported,
      );
      // The built-in loader stores DHT ports 1024-65535, so validation has to
      // reject lower ports instead of silently resetting them on next launch.
      expect(
        const EngineOptions(downloadDir: '/d', dhtListenPort: '50').validate(),
        EngineOptionsValidationError.dhtListenPortInvalid,
      );
      expect(
        const EngineOptions(
          downloadDir: '/d',
          dhtListenPort: '1024',
        ).validate(allowDhtPortRange: false),
        isNull,
      );
      // A BT port range is a valid single field value.
      expect(
        const EngineOptions(
          downloadDir: '/d',
          btListenPort: '6881-6999',
        ).validate(),
        isNull,
      );
    });
  });

  testWidgets('editor exposes the engine tabs and emits changed options', (
    tester,
  ) async {
    EngineOptions? latest;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: EngineOptionsEditor(
            options: const EngineOptions(downloadDir: '/downloads'),
            onChanged: (value) => latest = value,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(Tab, 'Connection & Transfer'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'BT / Network'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Files & Maintenance'), findsOneWidget);
    expect(find.text('Default Download Directory'), findsOneWidget);

    await tester.tap(find.widgetWithText(Tab, 'BT / Network'));
    await tester.pumpAndSettle();
    final proxySwitch = find.widgetWithText(SwitchListTile, 'Enable proxy');
    await tester.ensureVisible(proxySwitch);
    await tester.pumpAndSettle();
    await tester.tap(proxySwitch);
    await tester.pumpAndSettle();

    expect(latest?.proxyEnabled, isTrue);
  });
}
