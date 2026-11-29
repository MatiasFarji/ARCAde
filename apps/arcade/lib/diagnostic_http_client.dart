import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'arca_request_progress.dart';
import 'diagnostics.dart';

final class CertificateDownloadRequest extends http.Request {
  CertificateDownloadRequest(super.method, super.url);
}

final class WhatsAppBackupRequest extends http.Request {
  WhatsAppBackupRequest(super.method, super.url);
}

final class DiagnosticHttpClient extends http.BaseClient {
  DiagnosticHttpClient(this._client, this._diagnostics);

  final http.Client _client;
  final Diagnostics _diagnostics;
  int _sequence = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final progress = ArcaRequestProgress.current;
    final host = request.url.host;
    if (progress == null ||
        !(host.endsWith('.afip.gov.ar') ||
            host.endsWith('.afip.gob.ar') ||
            host.endsWith('.arca.gob.ar'))) {
      return _send(request);
    }
    final elapsed = progress.requestStarted();
    try {
      return await _send(request);
    } finally {
      progress.requestFinished(elapsed);
    }
  }

  Future<http.StreamedResponse> _send(http.BaseRequest request) async {
    if (!_diagnostics.enabled) return _client.send(request);

    final id = ++_sequence;
    final operation = _operation(request);
    final timer = Stopwatch()..start();
    _diagnostics.record('HTTP #$id $operation: solicitud.');
    try {
      final response = await _client.send(request);
      _diagnostics.record(
        'HTTP #$id $operation: estado ${response.statusCode} '
        '(${timer.elapsedMilliseconds} ms).',
      );
      return http.StreamedResponse(
        _observeBody(
          response,
          id,
          operation,
          timer,
          omittedBody: switch (request) {
            CertificateDownloadRequest() =>
              '[Contenido del respaldo ARCA omitido]',
            WhatsAppBackupRequest() =>
              '[Contenido del respaldo de WhatsApp omitido]',
            _ => null,
          },
        ),
        response.statusCode,
        contentLength: response.contentLength,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    } catch (error) {
      final reason = switch (error) {
        TimeoutException() => 'tiempo agotado',
        http.ClientException() => 'fallo de transporte',
        _ => 'fallo al enviar',
      };
      _diagnostics.record(
        'HTTP #$id $operation: $reason (${timer.elapsedMilliseconds} ms).',
      );
      rethrow;
    }
  }

  Stream<List<int>> _observeBody(
    http.StreamedResponse response,
    int id,
    String operation,
    Stopwatch timer, {
    required String? omittedBody,
  }) {
    var bytes = 0;
    var failed = false;
    final body = BytesBuilder();
    final headers = response.headers.entries
        .map((entry) => '${entry.key}: ${entry.value}')
        .join('\n');
    void recordResponse({required bool complete}) {
      final data = body.takeBytes();
      final contentType = response.headers['content-type'] ?? '';
      final encoding = RegExp(
        r'charset\s*=\s*["\x27]?([^\s;"\x27]+)',
        caseSensitive: false,
      ).firstMatch(contentType)?[1];
      final isText = RegExp(
        r'^text/|(?:json|xml|javascript|csv)(?:[;\s]|$)',
        caseSensitive: false,
      ).hasMatch(contentType);
      String rendered;
      try {
        rendered =
            omittedBody ??
            (data.isEmpty
                ? ''
                : isText
                ? (Encoding.getByName(encoding) ?? utf8).decode(data)
                : 'Base64\n${base64Encode(data)}');
      } on FormatException {
        rendered = 'Base64\n${base64Encode(data)}';
      }
      _diagnostics.record(
        'HTTP #$id $operation: respuesta ${complete ? 'completa' : 'parcial'} '
        '(${response.statusCode}).\n$headers\n\n$rendered',
        localOnly: true,
      );
    }

    return response.stream.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          bytes += chunk.length;
          if (_diagnostics.enabled && omittedBody == null) body.add(chunk);
          sink.add(chunk);
        },
        handleError: (error, stack, sink) {
          failed = true;
          _diagnostics.record(
            'HTTP #$id $operation: error al leer la respuesta '
            'tras $bytes bytes (${timer.elapsedMilliseconds} ms).',
          );
          recordResponse(complete: false);
          sink.addError(error, stack);
        },
        handleDone: (sink) {
          if (failed) {
            sink.close();
            return;
          }
          _diagnostics.record(
            'HTTP #$id $operation: lectura finalizada, $bytes bytes '
            '(${timer.elapsedMilliseconds} ms).',
          );
          recordResponse(complete: true);
          sink.close();
        },
      ),
    );
  }

  // Match fixed endpoint shapes. IDs, query values, headers and bodies stay private.
  static String _operation(http.BaseRequest request) {
    final path = request.url.path;
    final method = request.method;
    return switch (request.url.host) {
      'oauth2.googleapis.com' when path == '/revoke' =>
        'Google OAuth revocar acceso',
      'oauth2.googleapis.com' => 'Google OAuth token',
      'www.googleapis.com' when path.startsWith('/upload/drive/') =>
        method == 'POST' ? 'Drive subir archivo' : 'Drive actualizar contenido',
      'www.googleapis.com' when path == '/drive/v3/about' =>
        'Drive verificar cuenta',
      'www.googleapis.com' when path.startsWith('/drive/v3/files') =>
        switch (method) {
          'POST' => 'Drive crear archivo o carpeta',
          'PATCH' => 'Drive actualizar metadatos',
          'DELETE' => 'Drive eliminar archivo',
          _ when request.url.queryParameters['alt'] == 'media' =>
            'Drive descargar contenido',
          _ when path == '/drive/v3/files' => 'Drive listar archivos',
          _ => 'Drive verificar archivo',
        },
      'auth.afip.gob.ar' => 'ARCA portal de autenticación $method',
      'portalcf.cloud.afip.gob.ar' => 'ARCA portal de clave fiscal $method',
      _
          when request.url.host.endsWith('.afip.gov.ar') ||
              request.url.host.endsWith('.afip.gob.ar') ||
              request.url.host.endsWith('.arca.gob.ar') =>
        'ARCA servicio $method',
      _ => 'servicio externo',
    };
  }

  @override
  void close() => _client.close();
}
