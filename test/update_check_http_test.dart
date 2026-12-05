import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:setsuna/services/update_check_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
