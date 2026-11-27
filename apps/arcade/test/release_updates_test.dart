import 'dart:convert';
import 'dart:io';

import 'package:arcade/arcade_app.dart';
import 'package:arcade/diagnostics.dart';
import 'package:arcade/release_manifest.dart';
import 'package:arcade/release_updates.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const security = ReleaseVersion(0, 1, 1);
  const optional = ReleaseVersion(0, 2, 0);

  Future<Directory> createSupport() async {
    final support = await Directory.systemTemp.createTemp(
      'arcade-release-test-',
    );
    addTearDown(() => support.delete(recursive: true));
    return support;
  }

  Map<String, Object> published(
    ReleaseVersion version,
    ReleaseChangeKind kind,
  ) {
    final manifest = ReleaseManifest(version, [ReleaseChange(kind, 'Cambio')]);
    return {
      'draft': false,
      'prerelease': false,
      'tag_name': 'v$version',
      'body': '## Cambios\n\n${manifest.marker}\n',
    };
  }

  ReleaseUpdates open(
    Directory support,
    String installed,
    Future<http.Response> Function(http.Request) respond,
  ) {
    final updates = ReleaseUpdates(
      version: installed,
      supportDirectory: () async => support,
      openClient: () => MockClient(respond),
    );
    addTearDown(updates.dispose);
    return updates;
  }

  test('an optional notice stays hidden for that version only', () async {
    final support = await createSupport();
    final updates = open(
      support,
      '0.1.0',
      (_) async => http.Response(
        jsonEncode([published(optional, ReleaseChangeKind.feature)]),
        200,
      ),
    );
    await updates.check();
    expect(updates.showNotice, isTrue);
    await updates.dismissLatest();
    expect(updates.showNotice, isFalse);

    final restarted = open(
      support,
      '0.1.0',
      (_) async => http.Response(
        jsonEncode([published(optional, ReleaseChangeKind.feature)]),
        200,
      ),
    );
    await restarted.check();
    expect(restarted.latest?.version.toString(), '0.2.0');
    expect(restarted.showNotice, isFalse);

    final newer = open(
      support,
      '0.1.0',
      (_) async => http.Response(
        jsonEncode([
          published(const ReleaseVersion(0, 2, 1), ReleaseChangeKind.fix),
        ]),
        200,
      ),
    );
    await newer.check();
    expect(newer.showNotice, isTrue);
  });

  test(
    'an earlier mandatory release blocks even offline until installed',
    () async {
      final support = await createSupport();
      final updates = open(support, '0.1.0', (request) async {
        final entries = request.url.queryParameters['page'] == '1'
            ? [
                published(optional, ReleaseChangeKind.feature),
                ...List.filled(
                  99,
                  published(
                    const ReleaseVersion(0, 1, 0),
                    ReleaseChangeKind.maintenance,
                  ),
                ),
              ]
            : [published(security, ReleaseChangeKind.integrity)];
        return http.Response(jsonEncode(entries), 200);
      });
      await updates.check();
      expect(updates.latest?.version.toString(), '0.2.0');
      expect(updates.requiredRelease?.version.toString(), '0.1.1');
      expect(updates.showNotice, isFalse);

      final offline = open(
        support,
        '0.1.0',
        (_) async => http.Response('', 503),
      );
      await offline.check();
      expect(offline.requiredRelease?.version.toString(), '0.1.1');

      final patched = open(
        support,
        '0.1.1',
        (_) async => http.Response('', 503),
      );
      await patched.check();
      expect(patched.requiredRelease, isNull);
    },
  );

  test(
    'records the status of a failed check only with diagnostics enabled',
    () async {
      final support = await createSupport();
      final diagnostics = Diagnostics();
      final updates = ReleaseUpdates(
        version: '0.1.0',
        supportDirectory: () async => support,
        openClient: () => MockClient(
          (_) async => http.Response('private response body', 429),
        ),
        trace: diagnostics.record,
      );
      addTearDown(updates.dispose);

      await updates.check();
      expect(diagnostics.text, isEmpty);
      expect(updates.lastFailure, contains('HTTP 429'));

      diagnostics.enable();
      await updates.check();
      expect(diagnostics.text, contains('HTTP 429'));
      expect(diagnostics.text, isNot(contains('private response body')));
    },
  );

  testWidgets('a required release replaces the workspace at startup', (
    tester,
  ) async {
    final updates = ReleaseUpdates(version: '0.1.0');
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      ArcadeApp(repository: DemoDraftRepository(), releaseUpdates: updates),
    );
    expect(find.text('Buscando actualizaciones…'), findsOneWidget);

    updates.starting = false;
    updates.requiredRelease = const PublishedRelease(
      security,
      ReleaseManifest(security, [
        ReleaseChange(ReleaseChangeKind.security, 'Parche'),
      ]),
    );
    await tester.pumpWidget(
      ArcadeApp(repository: DemoDraftRepository(), releaseUpdates: updates),
    );

    expect(find.text('Actualización obligatoria'), findsOneWidget);
    expect(find.text('Descargar desde GitHub'), findsOneWidget);
    expect(find.text('No volver a mostrar esta versión'), findsNothing);
    expect(find.text('Configuración'), findsNothing);
  });
}
