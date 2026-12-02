import 'dart:convert';
import 'dart:io';

import 'package:arcade/google/google_workspace.dart';
import 'package:arcade/platforms/android/certificate_crypto.dart';
import 'package:arcade/storage/csv_workspace.dart';
import 'package:arcade/storage/issued_invoice_row.dart';
import 'package:arcade/workspace.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:arcade/workspace_profiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('opens the saved default profile after an offline restart', () async {
    const owner = 'offline-owner';
    const cuit = '20100000017';
    const clientId = 'offline-test.apps.googleusercontent.com';
    const asset = 'config/google-oauth-desktop.json';
    final support = await Directory.systemTemp.createTemp('arcade-offline-');
    addTearDown(() => support.delete(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (call) async => support.path);
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final name = utf8.decode(message!.buffer.asUint8List());
      return switch (name) {
        'AssetManifest.bin' => const StandardMessageCodec().encodeMessage({
          asset: [
            {'asset': asset},
          ],
        }),
        asset => ByteData.sublistView(
          Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'installed': {'client_id': clientId},
              }),
            ),
          ),
        ),
        final font when font.startsWith('config/pdf/') => ByteData.sublistView(
          await File(font).readAsBytes(),
        ),
        _ => null,
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMessageHandler('flutter/assets', null);
      rootBundle.evict('AssetManifest.bin');
      rootBundle.evict(asset);
      FlutterSecureStorage.setMockInitialValues({});
    });
    final account = sha256.convert(utf8.encode(owner));
    final directory = Directory(
      '${support.path}/workspace/$account/profiles/$cuit',
    );
    final local = CsvWorkspace(directory);
    await local.initialize();
    await File('${directory.path}/.drive-profile')
        .writeAsString('drive-folder');
    final secure = {
      'arcade.google.desktop.v1': jsonEncode({
        'client_id': clientId,
        'owner_id': owner,
        'label': 'Cuenta local',
        'refresh_token': 'fixture',
      }),
      'arcade.profile.default.$owner': cuit,
    };
    final client = MockClient(
      (_) async => throw const SocketException('offline'),
    );
    addTearDown(client.close);
    final trace = <String>[];
    final unreadable = GoogleWorkspace(
      client,
      const _UnreadableSecureStorage(),
      certificateCrypto: const AndroidCertificateCrypto(),
      trace: trace.add,
    );
    final blocked = await unreadable.restore();
    expect(blocked.status, ConnectionStatus.blocked);
    expect(blocked.message, contains('configuración local segura'));
    expect(unreadable.isConfigured, isTrue);
    expect(trace, contains(contains('KeyringLocked')));

    FlutterSecureStorage.setMockInitialValues(secure);
    final locked = GoogleWorkspace(
      client,
      const FlutterSecureStorage(),
      certificateCrypto: const AndroidCertificateCrypto(),
    );
    expect((await locked.restore()).status, ConnectionStatus.offline);
    expect(locked.activeProfile, isNull);

    FlutterSecureStorage.setMockInitialValues({
      ...secure,
      'arcade.profile.default.$owner.localInvoices': '$cuit:drive-folder',
    });
    final reopened = GoogleWorkspace(
      client,
      const FlutterSecureStorage(),
      certificateCrypto: const AndroidCertificateCrypto(),
    );
    expect((await reopened.restore()).status, ConnectionStatus.offline);
    expect(reopened.activeProfile, cuit);
    await reopened.saveLanguage('es');
    await reopened.saveUseBillingStatistics(true);
    expect(reopened.useBillingStatistics, isTrue);
    final restarted = GoogleWorkspace(
      client,
      const FlutterSecureStorage(),
      certificateCrypto: const AndroidCertificateCrypto(),
    );
    expect((await restarted.restore()).status, ConnectionStatus.offline);
    expect(await restarted.loadLanguage('en'), 'es');
    await restarted.loadLocalStatisticsPreference();
    expect(restarted.useBillingStatistics, isTrue);
    expect(restarted.activeProfile, cuit);
    final storage = const FlutterSecureStorage();
    await storage.delete(key: 'arcade.ui.language');
    await storage.delete(key: 'arcade.ui.statistics.$account.$cuit');
    final settings = <String, dynamic>{
      'priceIncludesVat': false,
      'includeSkuOnInvoice': false,
      'useBillingStatistics': true,
    };
    const remoteLanguage = 'en';
    const added = '20100000025';
    var addedVerifier = '';
    Map<String, dynamic>? whatsappBackup;
    const whatsappKey = 'arcade.whatsapp.';
    const whatsappAddress = 'fixture-device';
    const whatsappCredentials = 'fixture-credentials';
    var verifier = await ProfilePassword.create('');
    final onlineClient = MockClient((request) async {
      http.Response response(Object body) => http.Response(
        jsonEncode(body),
        200,
        headers: {'content-type': 'application/json'},
      );
      if (request.url.host == 'oauth2.googleapis.com') {
        return response({'access_token': 'fixture', 'expires_in': 3600});
      }
      final id = request.url.pathSegments.last;
      if (request.url.path.startsWith('/upload/') &&
          request.body.contains('whatsapp.json')) {
        if (request.method == 'PATCH') {
          expect(id, 'whatsapp');
          expect(request.headers['if-match'], 'fixture-etag');
        }
        whatsappBackup = jsonDecode(
          request.body.split('\r\n\r\n').last.split('\r\n').first,
        ) as Map<String, dynamic>;
        return response({'id': 'whatsapp'});
      }
      expect(request.method, 'GET');
      if (id == 'whatsapp') {
        return http.Response(
          jsonEncode(whatsappBackup),
          200,
          headers: {'etag': 'fixture-etag'},
        );
      }
      if (id == 'about')
        return response({
          'user': {'permissionId': owner, 'displayName': 'Cuenta local'},
        });
      if (id == 'configuration') {
        return response({
          'schemaVersion': 1,
          'global': {'language': remoteLanguage},
          'projects': {cuit: settings},
        });
      }
      final query = request.url.queryParameters['q'] ?? '';
      if (query.contains('whatsapp_pairing')) {
        expect(query, contains("'drive-folder' in parents"));
        expect(request.url.queryParameters['spaces'], 'appDataFolder');
        return response({
          'files': [
            if (whatsappBackup != null)
              {
                'id': 'whatsapp',
                'mimeType': 'application/json',
                'trashed': false,
                'parents': ['drive-folder'],
                'capabilities': {'canEdit': true},
              },
          ],
        });
      }
      if (query.contains('arcade_configuration')) {
        return response({
          'files': [
            {
              'id': 'configuration',
              'mimeType': 'application/json',
              'trashed': false,
              'capabilities': {'canEdit': true},
            },
          ],
        });
      }
      if (query.contains('arcade_profile')) {
        Map<String, Object> profile(String taxId, String folder, String hash) =>
            {
              'id': folder,
              'name': taxId,
              'mimeType': 'application/vnd.google-apps.folder',
              'trashed': false,
              'capabilities': {'canEdit': true},
              'appProperties': {'profile_verifier': hash},
            };
        return response({
          'files': [
            profile(cuit, 'drive-folder', verifier),
            if (addedVerifier.isNotEmpty)
              profile(added, 'another-folder', addedVerifier),
          ],
        });
      }
      fail('Unexpected request ${request.url}');
    });
    addTearDown(onlineClient.close);
    final online = GoogleWorkspace(
      onlineClient,
      storage,
      certificateCrypto: const AndroidCertificateCrypto(),
    );
    expect((await online.restore()).status, ConnectionStatus.linked);
    await online.loadDefaultProfile();
    final pairingKey = '$whatsappKey$account.$cuit';
    await storage.write(
      key: pairingKey,
      value: jsonEncode({
        'version': 1,
        'address': whatsappAddress,
        'credentials': whatsappCredentials,
      }),
    );
    await online.switchProfile(cuit, '');
    expect(whatsappBackup?['credentials'], whatsappCredentials);
    await storage.delete(key: pairingKey);
    await online.switchProfile(cuit, '');
    expect(await online.pairedWhatsAppAddress(), whatsappAddress);
    final stalePairing = (await storage.read(key: pairingKey))!;
    await online.clearLocalWhatsAppPairing();
    expect(whatsappBackup, {'version': 1, 'unlinked': true});
    await storage.write(key: pairingKey, value: stalePairing);
    await online.switchProfile(cuit, '');
    expect(await online.pairedWhatsAppAddress(), isNull);
    await online.saveWhatsAppPairing(whatsappAddress, whatsappCredentials);
    expect(whatsappBackup?['credentials'], whatsappCredentials);
    await online.deleteWhatsAppAuthorizationBackup();
    expect(whatsappBackup, {'version': 1, 'backupRemoved': true});
    await online.switchProfile(cuit, '');
    expect(await online.pairedWhatsAppAddress(), whatsappAddress);
    await online.clearLocalWhatsAppPairing();
    await online.saveWhatsAppPairing(
      whatsappAddress,
      whatsappCredentials,
      backupToDrive: false,
    );
    await online.switchProfile(cuit, '');
    expect(await online.pairedWhatsAppAddress(), whatsappAddress);
    expect(whatsappBackup, {'version': 1, 'backupRemoved': true});
    expect(await online.loadLanguage('es'), 'en');
    await online.syncSharedSettings();
    expect(online.useBillingStatistics, isTrue);
    await online.saveLanguage('es');
    await online.saveUseBillingStatistics(false);
    settings['priceIncludesVat'] = true;
    settings['includeSkuOnInvoice'] = true;
    addedVerifier = await ProfilePassword.create('otra contraseña');
    await online.syncSharedSettings();
    expect(await online.loadLanguage('en'), 'es');
    expect(remoteLanguage, 'en');
    expect(online.useBillingStatistics, isFalse);
    expect(online.priceIncludesVat, isTrue);
    expect(online.includeSkuOnInvoice, isTrue);
    expect(online.profiles, containsAll([cuit, added]));
    expect(await online.requiresProfilePassword(added), isTrue);
    expect(online.defaultProfile, cuit);
    verifier = await ProfilePassword.create('nueva contraseña');
    await online.syncSharedSettings();
    expect(online.activeProfile, isNull);
    expect(await online.requiresProfilePassword(cuit), isTrue);
    expect(online.defaultProfile, cuit);
    await reopened.addClient(
      const Client(id: 'local', name: 'Cliente sin red', taxId: '20100000025'),
    );
    expect((await reopened.clients()).single.name, 'Cliente sin red');
    expect((await local.catalogSyncSnapshot('clients')).changes, hasLength(1));

    final invoice = [
      'invoice-id',
      'client-id',
      'Cliente de prueba',
      'authorized',
      'ARS',
      '121.00',
      '2026-11-24T03:00:00Z',
      '20100000025',
      'Calle Receptor 10',
      '',
      '',
      cuit,
      '6',
      '11',
      '9',
      '12345678901234',
      '20261204',
      'Contado',
      jsonEncode({
        'Resultado': 'A',
        'CodAutorizacion': '12345678901234',
        'PtoVta': '6',
        'CbteTipo': '11',
        'CbteDesde': '9',
        'CbteHasta': '9',
        'CbteFch': '20261124',
        'FchVto': '20261204',
        'DocTipo': '80',
        'DocNro': '20100000025',
        'ImpTotal': '121.00',
        'MonCotiz': '1',
        'MonId': 'PES',
        'CondicionIVAReceptorId': '5',
        'Concepto': '1',
        'IssuerVat': 'Responsable Monotributo',
        'IssuerName': 'Emisor de prueba',
        'IssuerAddress': 'Calle Emisor 20',
        'IssuerActivityStart': '01/01/2008',
        'IssuerGrossIncome': 'Régimen Simplificado',
      }),
    ];
    final items = [
      [
        'item-id',
        'invoice-id',
        'Producto',
        '1.000',
        '121.00',
        '121.00',
        '',
        '',
      ],
    ];
    final saved = await local.recordAuthorizedInvoice(invoice, items, [
      false,
    ], null);
    final retry = await local.recordAuthorizedInvoice(
      invoice,
      [
        [...items.single]..[0] = 'different-local-key',
      ],
      [false],
      null,
    );
    expect(retry, saved);
    final pdf = await reopened.invoicePdf(IssuedInvoiceRow(invoice).invoice);
    expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
  });
}

final class _UnreadableSecureStorage extends FlutterSecureStorage {
  const _UnreadableSecureStorage();

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(code: 'KeyringLocked');
  }
}
