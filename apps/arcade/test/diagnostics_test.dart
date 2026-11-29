import 'package:arcade/arca_request_progress.dart';
import 'package:arcade/diagnostic_http_client.dart';
import 'package:arcade/diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final (backup, request) in [
    ('certificate', CertificateDownloadRequest.new),
    ('WhatsApp', WhatsAppBackupRequest.new),
  ]) {
    test('$backup downloads keep response bytes out of diagnostics', () async {
      final diagnostics = Diagnostics()..enable();
      final client = DiagnosticHttpClient(
        MockClient(
          (_) async => http.Response(
            'fixture-passphrase',
            200,
            headers: {'content-type': 'text/plain'},
          ),
        ),
        diagnostics,
      );
      addTearDown(client.close);
      final response = await client.send(
        request(
          'GET',
          Uri.https('www.googleapis.com', '/drive/v3/files/fixture', {
            'alt': 'media',
          }),
        ),
      );
      expect(await response.stream.bytesToString(), 'fixture-passphrase');
      expect(diagnostics.text, contains('lectura finalizada, 18 bytes'));
      expect(diagnostics.text, isNot(contains('fixture-passphrase')));
    });
  }

  test(
    'setup estimates progress from ARCA responses with diagnostics off',
    () async {
      final diagnostics = Diagnostics();
      final progress = ArcaRequestProgress(4);
      final client = DiagnosticHttpClient(
        MockClient((_) async => http.Response('', 200)),
        diagnostics,
      );
      addTearDown(client.close);
      addTearDown(progress.dispose);
      final arca = Uri.https('auth.afip.gob.ar', '/');
      final drive = Uri.https('www.googleapis.com', '/drive/v3/files');

      await client.get(arca);
      expect(progress.fraction, isNull);
      await progress.run(() async {
        await client.get(drive);
        expect(progress.fraction, isNull);
        await client.get(arca);
        expect(progress.fraction, 0.25);
        expect(progress.remainingSeconds, greaterThan(0));
        await client.get(arca);
        expect(progress.fraction, 0.5);
      });
      expect(diagnostics.text, isEmpty);
    },
  );

  test('HTTP diagnostics capture full responses when enabled', () async {
    final diagnostics = Diagnostics();
    final client = DiagnosticHttpClient(
      MockClient((request) async {
        if (request.method == 'DELETE') {
          throw http.ClientException('sensitive-error', request.url);
        }
        return http.Response(
          'sensitive-response',
          403,
          headers: {
            'content-type': 'text/plain; charset=utf-8',
            'set-cookie': 'sensitive-cookie',
          },
        );
      }),
      diagnostics,
    );
    addTearDown(client.close);
    final target = Uri.parse(
      'https://www.googleapis.com/drive/v3/files/sensitive-file?q=sensitive-query',
    );
    await client.get(target);
    expect(diagnostics.text, isEmpty);
    diagnostics.enable();
    await client.patch(
      target,
      headers: {'Authorization': 'sensitive-token'},
      body: 'sensitive-body',
    );
    await expectLater(
      client.delete(target),
      throwsA(isA<http.ClientException>()),
    );
    expect(
      diagnostics.text,
      contains('Drive actualizar metadatos: estado 403'),
    );
    expect(
      diagnostics.text,
      contains('Drive eliminar archivo: fallo de transporte'),
    );
    expect(diagnostics.text, contains('lectura finalizada, 18 bytes'));
    expect(diagnostics.text, contains('set-cookie: sensitive-cookie'));
    expect(diagnostics.text, contains('sensitive-response'));
    for (final privateRequestValue in [
      'sensitive-token',
      'sensitive-body',
      'sensitive-query',
      'sensitive-error',
    ]) {
      expect(diagnostics.text, isNot(contains(privateRequestValue)));
    }
    diagnostics.disable();
    expect(diagnostics.text, isEmpty);
  });
}
