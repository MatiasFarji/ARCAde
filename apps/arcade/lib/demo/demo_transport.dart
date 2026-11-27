import 'package:http/http.dart' as http;

import '../google/google_oauth_client.dart';
import 'demo_arca.dart';
import 'demo_drive.dart';

/// Never delegates to a socket-backed HTTP client.
final class DemoTransport extends http.BaseClient {
  DemoTransport(this.drive, this.arca);

  final DemoDrive drive;
  final DemoArca arca;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url;
    if (url.host == 'www.googleapis.com') return drive.respond(request);
    if (url.host == 'oauth2.googleapis.com' && request.method == 'POST') {
      return switch (url.path) {
        '/token' => demoJson({
          'access_token': 'demo-access',
          'refresh_token': 'demo-refresh',
          'scope': [...googleScopes, ...gmailScopes].join(' '),
        }),
        '/revoke' => demoJson({}),
        _ => demoJson({}, status: 404),
      };
    }
    if (url.host == 'gmail.googleapis.com' &&
        request.method == 'POST' &&
        url.path.endsWith('/messages/send')) {
      return demoJson({'id': 'demo-message'});
    }
    if (request.method == 'POST' && request.headers.containsKey('SOAPAction')) {
      return arca.respond(request);
    }
    return demoJson({}, status: 404);
  }
}
