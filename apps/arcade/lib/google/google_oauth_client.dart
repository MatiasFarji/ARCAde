import 'dart:convert';

import 'package:http/http.dart' as http;

import '../workspace.dart';

const googleScopes = {'https://www.googleapis.com/auth/drive.appdata'};
const gmailScopes = {'https://www.googleapis.com/auth/gmail.send'};

final class GoogleOAuthClient {
  const GoogleOAuthClient({
    required this.clientId,
    required this.clientSecret,
    required this.httpClient,
    this.scopes = googleScopes,
    this.loginHint,
  });

  final String clientId;
  final String clientSecret;
  final http.Client httpClient;
  final Set<String> scopes;
  final String? loginHint;

  Uri authorizationUri({
    required Uri callback,
    required String state,
    required String challenge,
  }) => Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
    'client_id': clientId,
    'response_type': 'code',
    'redirect_uri': callback.toString(),
    'scope': scopes.join(' '),
    'code_challenge': challenge,
    'code_challenge_method': 'S256',
    'state': state,
    'access_type': 'offline',
    'include_granted_scopes': 'false',
    'login_hint': ?loginHint,
    'prompt': 'select_account consent',
  });

  Future<({String accessToken, String refreshToken})> exchange({
    required String code,
    required Uri callback,
    required String verifier,
  }) async {
    final json = await _token({
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': callback.toString(),
      'code_verifier': verifier,
    });
    final granted = (json['scope'] as String? ?? '').split(' ').toSet();
    if (!granted.containsAll(scopes)) {
      if (scopes.contains(gmailScopes.single)) {
        throw const WorkspaceFailure('Autorizá el envío de correo en Gmail.');
      }
      throw const WorkspaceFailure(
        'Autorizá el acceso a los datos privados de ARCAde en Google Drive para vincular la cuenta.',
      );
    }
    final refreshToken = json['refresh_token'] as String?;
    if (refreshToken == null || refreshToken.isEmpty) {
      throw const WorkspaceFailure(
        'Google no devolvió un token para reconectar. Volvé a vincular la cuenta.',
      );
    }
    return (
      accessToken: json['access_token'] as String,
      refreshToken: refreshToken,
    );
  }

  Future<({String accessToken, String? refreshToken})> refresh(
    String token,
  ) async {
    final json = await _token({
      'grant_type': 'refresh_token',
      'refresh_token': token,
    });
    return (
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String?,
    );
  }

  static Future<void> revoke(
    http.Client httpClient,
    String refreshToken,
  ) async {
    final response = await httpClient
        .post(
          Uri.https('oauth2.googleapis.com', '/revoke'),
          body: {'token': refreshToken},
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 200) return;
    if (response.statusCode == 400) {
      try {
        if (jsonDecode(response.body) case {'error': 'invalid_token'}) return;
      } on FormatException {
        // Report an unrecognized response without exposing its contents.
      }
    }
    throw const WorkspaceFailure(
      'Google no confirmó la revocación del acceso. Volvé a intentar.',
    );
  }

  Future<Map<String, dynamic>> _token(Map<String, String> parameters) async {
    final response = await httpClient
        .post(
          Uri.https('oauth2.googleapis.com', '/token'),
          body: {
            'client_id': clientId,
            if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
            ...parameters,
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode >= 500 || response.statusCode == 429) {
      throw const GoogleUnavailable();
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode == 400 &&
        parameters['grant_type'] == 'refresh_token' &&
        json['error'] == 'invalid_grant') {
      throw const WorkspaceFailure(
        'La autorización de Google venció o fue revocada. Volvé a vincular la cuenta.',
      );
    }
    if (response.statusCode != 200 || json['access_token'] is! String) {
      throw const WorkspaceFailure(
        'Google rechazó la autorización. Revisá el cliente OAuth y volvé a vincular.',
      );
    }
    return json;
  }
}

final class GoogleUnavailable implements Exception {
  const GoogleUnavailable();
}
