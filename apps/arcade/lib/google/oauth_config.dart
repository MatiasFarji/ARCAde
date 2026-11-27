import 'dart:convert';

import '../workspace.dart';

final class DesktopOauthConfig {
  const DesktopOauthConfig(this.clientId, this.clientSecret);

  factory DesktopOauthConfig.parse(String source) {
    try {
      final data = jsonDecode(source);
      if (data case {'installed': {'client_id': final String id}}) {
        final installed = data['installed'] as Map<String, dynamic>;
        final secret = installed['client_secret'];
        if (_clientIdPattern.hasMatch(id) &&
            (secret == null || secret is String)) {
          return DesktopOauthConfig(id, secret as String? ?? '');
        }
      }
    } on FormatException {
      // The UI reports only a generic error to keep file contents private.
    }
    throw const WorkspaceFailure(
      'Elegí el JSON del cliente OAuth de tipo Aplicación para computadoras que descargaste de Google.',
    );
  }

  static final _clientIdPattern = RegExp(
    r'^[a-zA-Z0-9_-]+\.apps\.googleusercontent\.com$',
  );
  final String clientId;
  final String clientSecret;
}
