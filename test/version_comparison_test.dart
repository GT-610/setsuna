import 'package:flutter_test/flutter_test.dart';
import 'package:setsuna/services/update_check_service.dart';

void main() {
  group('isNewerVersion', () {
    test('compares dotted versions numerically', () {
      expect(isNewerVersion('1.2.3', '1.2.4'), isTrue);
      expect(isNewerVersion('1.10.0', '1.9.9'), isFalse);
      expect(isNewerVersion('0.0.0+12', 'v1.0.5'), isTrue);
      expect(isNewerVersion('2.5.5', '2.5.5'), isFalse);
      // Short versions are padded with zeros.
      expect(isNewerVersion('1.2', '1.2.0'), isFalse);
      expect(isNewerVersion('1.2', '1.2.1'), isTrue);
    });

    test('ignores build metadata and a leading v', () {
      expect(isNewerVersion('1.1.0+7', 'v1.1.0'), isFalse);
      expect(isNewerVersion('v1.1.0', '1.1.0'), isFalse);
      expect(isNewerVersion('1.0.213', 'v1.1.0'), isTrue);
    });

    test('ranks a stable release above its pre-releases', () {
      expect(isNewerVersion('1.1.0-rc.1', '1.1.0'), isTrue);
      expect(isNewerVersion('1.1.0', '1.1.0-rc.1'), isFalse);
      expect(isNewerVersion('1.1.0-rc.1', '1.1.0-rc.2'), isTrue);
      expect(isNewerVersion('1.1.0-rc.2', '1.1.0-rc.1'), isFalse);
    });

    test('orders pre-release identifiers like semver', () {
      // Numeric identifiers compare numerically, not lexically.
      expect(isNewerVersion('1.1.0-rc.9', '1.1.0-rc.10'), isTrue);
      // A shorter identifier list with the same prefix ranks lower.
      expect(isNewerVersion('1.1.0-rc', '1.1.0-rc.1'), isTrue);
      // Numeric identifiers rank below alphanumeric ones.
      expect(isNewerVersion('1.1.0-1', '1.1.0-alpha'), isTrue);
      // Alphanumeric identifiers compare in ASCII order.
      expect(isNewerVersion('1.1.0-beta', '1.1.0-rc.1'), isTrue);
    });
  });
}
