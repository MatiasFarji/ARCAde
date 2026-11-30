import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'google_oauth_client.dart';
import '../demo/demo_browser.dart';
import '../workspace.dart';

final class LoopbackOAuth {
  LoopbackOAuth({
    required this.client,
    required this.launch,
    this.launchSession,
    this.completionLanguage,
    this.trace,
    this.demo = false,
  });

  final GoogleOAuthClient client;
  final bool demo;
  final Future<bool> Function(Uri) launch;
  final Future<void> Function(Uri, Uri)? launchSession;
  final String? completionLanguage;
  final void Function(String)? trace;

  Future<({String accessToken, String refreshToken})> authorize() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    trace?.call(
      'Google OAuth: escucha local activa en 127.0.0.1:${server.port}.',
    );
    final callback = Uri(scheme: 'http', host: '127.0.0.1', port: server.port);
    final state = _nonce();
    final demoPath = '/demo/$state';
    final demoCode = demo ? _nonce() : null;
    final verifier = _nonce();
    final challenge = _base64(sha256.convert(ascii.encode(verifier)).bytes);
    final result = Completer<String?>();
    final sessionEnd = Uri(scheme: 'arcade-auth', host: 'finished');
    final openSession = launchSession;
    final demoLanguage = completionLanguage == 'en' ? 'en' : 'es';
    var callbackClaimed = false;
    Future<({String accessToken, String refreshToken})>? browserExchange;

    Future<({String accessToken, String refreshToken})> exchange(
      String code,
    ) async {
      trace?.call('Google OAuth: iniciando canje del código con Google.');
      final tokens = await client.exchange(
        code: code,
        callback: callback,
        verifier: verifier,
      );
      trace?.call('Google OAuth: canje del código completado.');
      return tokens;
    }

    final requests = server.listen((request) async {
      if (demo && request.uri.path == demoPath) {
        final response = request.response;
        setDemoBrowserHeaders(response);
        response.headers.set(HttpHeaders.contentLanguageHeader, demoLanguage);
        if (request.method == 'GET') {
          response.headers.contentType = ContentType(
            'text',
            'html',
            charset: 'utf-8',
          );
          response.write(
            demoAuthorizationPage(
              action: demoPath,
              gmail: client.scopes.contains(gmailScopes.single),
              consent: request.uri.queryParameters['step'] == 'permissions',
              language: demoLanguage,
            ),
          );
        } else if (request.method == 'POST') {
          final bytes = await request
              .expand((chunk) => chunk)
              .take(64)
              .toList();
          final allowed =
              utf8.decode(bytes, allowMalformed: true) == 'decision=allow';
          response
            ..statusCode = HttpStatus.seeOther
            ..headers.set(
              HttpHeaders.locationHeader,
              callback
                  .replace(
                    path: '/',
                    queryParameters: {
                      'state': state,
                      if (allowed)
                        'code': demoCode
                      else
                        'error': 'access_denied',
                    },
                  )
                  .toString(),
            );
        } else {
          response.statusCode = HttpStatus.methodNotAllowed;
        }
        await response.close();
        return;
      }
      final params = request.uri.queryParameters;
      final valid =
          !callbackClaimed &&
          request.method == 'GET' &&
          request.uri.path == '/' &&
          params['state'] == state &&
          (!demo ||
              params.containsKey('error') ||
              params['code'] == demoCode) &&
          (params.containsKey('error') ||
              (params['code']?.isNotEmpty ?? false));
      final response = request.response;
      if (valid && !result.isCompleted) {
        callbackClaimed = true;
        trace?.call(
          params.containsKey('error')
              ? 'Google OAuth: retorno local recibido con rechazo de Google.'
              : 'Google OAuth: retorno local recibido y estado validado.',
        );
      }
      if (demo) {
        setDemoBrowserHeaders(response);
      } else {
        response
          ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
          ..headers.set('Referrer-Policy', 'no-referrer');
      }
      if (valid && openSession != null) {
        response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader, sessionEnd.toString());
      } else if (valid && (demo || completionLanguage != null)) {
        var success = false;
        if (!params.containsKey('error')) {
          final pending = exchange(params['code']!);
          browserExchange = pending;
          try {
            await pending;
            success = true;
          } catch (_) {
            // authorize propagates the exchange error to the app.
          }
        }
        final language = _preferredLanguage(
          request.headers[HttpHeaders.acceptLanguageHeader]?.join(','),
          completionLanguage ?? 'es',
        );
        response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType('text', 'html', charset: 'utf-8')
          ..headers.set(
            HttpHeaders.contentLanguageHeader,
            demo ? demoLanguage : language,
          )
          ..write(
            demo
                ? demoCompletionPage(success, language: demoLanguage)
                : _completionPage(language, success),
          );
      } else {
        response
          ..statusCode = valid ? HttpStatus.ok : HttpStatus.badRequest
          ..headers.contentType = valid ? ContentType.html : ContentType.text
          ..write(valid ? _callbackPage() : 'Solicitud inválida.');
      }
      try {
        await request.response.close();
      } finally {
        if (valid && !result.isCompleted) {
          result.complete(params.containsKey('error') ? null : params['code']);
        }
      }
    });
    String? code;
    Timer? waiting;
    try {
      final url = demo
          ? callback.replace(path: demoPath)
          : client.authorizationUri(
              callback: callback,
              state: state,
              challenge: challenge,
            );
      if (openSession != null) {
        await openSession(url, sessionEnd);
      } else if (!await launch(url)) {
        throw const WorkspaceFailure('No se pudo abrir el navegador.');
      }
      if (!result.isCompleted && trace != null) {
        trace?.call('Google OAuth: esperando el retorno local del navegador.');
        waiting = Timer(const Duration(seconds: 15), () {
          if (!result.isCompleted) {
            trace?.call('Google OAuth: sin retorno local después de 15 s.');
          }
        });
      }
      code = await result.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () {
          trace?.call('Google OAuth: venció el plazo sin retorno local.');
          return null;
        },
      );
    } finally {
      waiting?.cancel();
      await requests.cancel();
      await server.close(force: true);
    }
    if (code == null) {
      throw const WorkspaceFailure(
        'Google no completó la autorización. Volvé a intentar.',
      );
    }
    return browserExchange ?? exchange(code);
  }
}

String _callbackPage() => '''
<!doctype html>
<html lang="es">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Volvé a ARCAde</title>
<h1>Volvé a ARCAde</h1>
<p role="status">Si esta pestaña sigue abierta, cerrala y volvé a ARCAde para ver el resultado.</p>
<p>Si ARCAde queda detrás del navegador, volvé con Alt + Tab.</p>
<script>
  history.replaceState(null, '', '/');
  window.close();
</script>
</html>
''';

String _preferredLanguage(String? header, String fallback) {
  var selected = fallback;
  var highestQuality = 0.0;
  for (final range in (header ?? '').split(',')) {
    final parts = range.trim().toLowerCase().split(';');
    final language = parts.first.trim().split('-').first;
    if (language != 'es' && language != 'en') continue;
    final quality = switch (parts) {
      [_] => 1.0,
      [_, final weight] when weight.trim().startsWith('q=') => double.tryParse(
        weight.trim().substring(2),
      ),
      _ => null,
    };
    if (quality != null && quality <= 1 && quality > highestQuality) {
      selected = language;
      highestQuality = quality;
    }
  }
  return selected;
}

String _completionPage(String language, bool success) {
  final spanish = language == 'es';
  final pageLanguage = spanish ? 'es' : 'en';
  final title = switch ((spanish, success)) {
    (true, true) => 'Autenticación completada',
    (false, true) => 'Authentication complete',
    (true, false) => 'Autenticación incompleta',
    (false, false) => 'Authentication incomplete',
  };
  final message = switch ((spanish, success)) {
    (true, true) => 'Ya podés cerrar esta ventana.',
    (false, true) => 'You may now close this window.',
    (true, false) => 'Volvé a ARCAde para reintentar.',
    (false, false) => 'Return to ARCAde to try again.',
  };
  return '''
<!doctype html>
<html lang="$pageLanguage">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title · ARCAde</title>
<style>
  :root { color-scheme: light; font-family: system-ui, sans-serif; }
  body { margin: 0; min-height: 100vh; display: grid; place-items: center;
    background: #f3f7f4; color: #172b22; }
  main { box-sizing: border-box; width: min(90vw, 30rem); padding: 2.5rem 1.5rem;
    text-align: center; background: white; border: 1px solid #dde7e0;
    border-radius: 1.25rem; box-shadow: 0 12px 40px #172b2210; }
  .brand { color: #146746; font-weight: 750; }
  h1 { margin: .8rem 0 .5rem; font-size: clamp(1.35rem, 5vw, 1.85rem); }
  p { margin: 0; color: #456157; }
</style>
<main>
  <div class="brand">ARCAde</div>
  <h1>$title</h1>
  <p>$message</p>
</main>
<script>history.replaceState(null, '', '/');</script>
</html>
''';
}

String _nonce() {
  final random = Random.secure();
  return _base64(List.generate(32, (_) => random.nextInt(256)));
}

String _base64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
