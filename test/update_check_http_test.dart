import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:setsuna/services/update_check_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // UpdateCheckService reads the package version before the request; without
    // this the metadata lookup fails and every case "passes" without touching
    // the mocked HTTP client.
    PackageInfo.setMockInitialValues(
      appName: 'Setsuna',
      packageName: 'setsuna',
      version: '1.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  for (final body in ['not json', '[]', '{}', '{"tag_name":123}']) {
    test('rejects malformed release response $body', () async {
      final httpClient = MockClient((_) async => http.Response(body, 200));
      addTearDown(httpClient.close);

      final result = await UpdateCheckService(
        httpClient: httpClient,
      ).checkForUpdate();

      expect(result.isFailed, isTrue);
    });
  }
}
