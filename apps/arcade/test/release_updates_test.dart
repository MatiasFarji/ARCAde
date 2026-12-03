import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:arcade/arcade_app.dart';
import 'package:arcade/diagnostics.dart';
import 'package:arcade/release_manifest.dart';
import 'package:arcade/release_updates.dart';
import 'package:arcade/release_update_panel.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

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
    await updates.dismiss(updates.latest!);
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

  testWidgets('startup is usable until a required release is found', (
    tester,
  ) async {
    final updates = ReleaseUpdates(version: '0.1.0');
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      ArcadeApp(repository: DemoDraftRepository(), releaseUpdates: updates),
    );
    expect(find.text('Buscando actualizaciones…'), findsNothing);
    expect(find.text('Configuración'), findsOneWidget);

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
    expect(find.text('Actualizar'), findsOneWidget);
    expect(find.text('No volver a mostrar esta versión'), findsNothing);
    expect(find.text('Configuración'), findsNothing);
  });
  testWidgets('checks in the background at startup and every hour', (
    tester,
  ) async {
    var checks = 0;
    final first = Completer<http.Response>();
    final updates = ReleaseUpdates(
      version: '0.1.0',
      supportDirectory: () async => throw const FileSystemException(),
      openClient: () => MockClient((_) async {
        checks++;
        return checks == 1 ? first.future : http.Response('[]', 200);
      }),
    );
    updates.start();
    await tester.pump();
    expect(checks, 1);
    expect(updates.status, ReleaseCheckStatus.checking);
    first.complete(http.Response('[]', 200));
    await tester.pump();
    expect(updates.status, ReleaseCheckStatus.current);
    await tester.pump(const Duration(minutes: 59));
    expect(checks, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(checks, 2);
    updates.dispose();
    await tester.pump(const Duration(hours: 1));
    expect(checks, 2);
  });

  testWidgets('dismissing the live notice hides only that version', (
    tester,
  ) async {
    var version = optional;
    final updates = ReleaseUpdates(
      version: '0.1.0',
      supportDirectory: () async => throw const FileSystemException(),
      openClient: () => MockClient(
        (_) async => http.Response(
          jsonEncode([published(version, ReleaseChangeKind.feature)]),
          200,
        ),
      ),
    );
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      ArcadeApp(repository: DemoDraftRepository(), releaseUpdates: updates),
    );
    final dismiss = find.text('No volver a mostrar esta versión');
    expect(dismiss, findsNothing);
    await updates.check();
    await tester.pumpAndSettle();
    expect(dismiss, findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(dismiss, findsOneWidget);
    await tester.tap(dismiss);
    await tester.pumpAndSettle();
    expect(dismiss, findsNothing);
    await updates.check();
    await tester.pumpAndSettle();
    expect(dismiss, findsNothing);
    version = const ReleaseVersion(0, 2, 1);
    await updates.check();
    await tester.pumpAndSettle();
    expect(dismiss, findsOneWidget);
    expect(find.text('ARCAde 0.2.1'), findsOneWidget);
    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(updates.showNotice, isTrue);
    expect(updates.pendingNotice, isNull);
  });

  test(
    'selects and downloads the published installer for this device',
    () async {
      final support = await createSupport();
      final installer = utf8.encode('installer content');
      const apk = 'ARCAde-0.2.0-android-arm64.apk';
      const dmg = 'ARCAde-0.2.0-macos-universal.dmg';
      final updates = ReleaseUpdates(
        version: '0.1.0',
        supportDirectory: () async => support,
        temporaryDirectory: () async => support,
        openClient: () => MockClient(
          (_) async => http.Response(
            jsonEncode([
              {
                ...published(optional, ReleaseChangeKind.feature),
                'assets': [
                  {'name': apk, 'size': installer.length},
                  {'name': dmg, 'size': installer.length},
                ],
              },
            ]),
            200,
          ),
        ),
      );
      addTearDown(updates.dispose);
      await updates.check();
      final release = updates.latest!;
      expect(release.assetFor('macos_arm64')?.name, dmg);
      expect(release.assetFor('macos_x64')?.name, dmg);
      expect(release.assetFor('android_arm'), isNull);
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://github.com/MatiasFarji/ARCAde/releases/download/v0.2.0/$apk',
        );
        return http.Response.bytes(installer, 200);
      });
      addTearDown(client.close);
      var progress = 0.0;
      final file = await updates.download(
        release,
        client: client,
        onProgress: (value) => progress = value,
        abi: 'android_arm64',
      );
      expect(await file.readAsBytes(), installer);
      expect(progress, 1);
    },
  );

  testWidgets('the update icon opens the release notes in a partial dialog', (
    tester,
  ) async {
    final updates = ReleaseUpdates(version: '0.1.0')
      ..latest = const PublishedRelease(
        optional,
        ReleaseManifest(optional, [
          ReleaseChange(ReleaseChangeKind.feature, 'Nuevo flujo'),
        ]),
      );
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Center(child: ReleaseUpdateAction(updates))),
      ),
    );
    await tester.tap(find.byIcon(Icons.sync));
    await tester.pumpAndSettle();
    expect(find.text('• Nuevo flujo'), findsOneWidget);
    expect(find.text('Actualizar'), findsOneWidget);
    final surface = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    expect(
      tester.getSize(surface).height,
      lessThan(tester.getSize(find.byType(Scaffold)).height),
    );
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets(
    'retries a failed handoff and closes after opening the installer',
    (tester) async {
      final support = (await tester.runAsync(createSupport))!;
      const packages = [
        'android-arm.apk',
        'android-arm64.apk',
        'android-x64.apk',
        'linux-debian-arm64.deb',
        'linux-debian-x64.deb',
        'windows-arm64.exe',
        'windows-x64.exe',
      ];
      var downloads = 0;
      final updates =
          ReleaseUpdates(
              version: '0.1.0',
              temporaryDirectory: () async => support,
              openClient: () => MockClient((_) async {
                downloads++;
                return http.Response.bytes([42], 200);
              }),
            )
            ..latest = PublishedRelease(
              optional,
              null,
              assets: [
                for (final package in packages)
                  ReleaseAsset('ARCAde-0.2.0-$package', 1, null),
              ],
            );
      addTearDown(updates.dispose);
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('arcade/android_updates');
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'openInstaller');
        attempts++;
        return attempts > 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ReleaseUpdateAction(updates))),
      );
      await tester.tap(find.byIcon(Icons.sync));
      await tester.pumpAndSettle();
      final update = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Actualizar'),
      );
      await tester.runAsync(() async => update.onPressed!());
      for (var poll = 0; attempts == 0 && poll < 50; poll++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('No se pudo abrir el instalador.'), findsOneWidget);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(downloads, 1);
      expect(attempts, 2);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
    skip: Platform.isMacOS,
  );
}
