import 'dart:convert';
import 'dart:typed_data';

import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:arcade/email_templates.dart';
import 'package:arcade/google/gmail_mailer.dart';

import 'package:archive/archive.dart';
import 'package:arcade/storage/csv_schema.dart';
import 'package:arcade/storage/catalog_sync.dart';
import 'package:arcade/storage/catalog_record.dart';
import 'package:arcade/storage/json_backup.dart';
import 'package:arcade/storage/issued_invoice_row.dart';
import 'package:arcade/google/google_drive.dart';
import 'package:arcade/google/google_oauth_client.dart';
import 'package:arcade/google/loopback_oauth.dart';
import 'package:arcade/google/oauth_config.dart';
import 'package:arcade/workspace.dart';
import 'package:arcade/app_configuration.dart';
import 'package:arcade/workspace_profiles.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:uuid/uuid.dart';

void main() {
  test(
    'Gmail requests its own scope and sends a personalized PDF MIME message',
    () async {
      const sender = 'sender@example.com';
      const recipient = 'client@example.com';
      final pdf = Uint8List.fromList(ascii.encode('%PDF-1.4'));
      var posts = 0;
      final client = MockClient((request) async {
        if (request.url.host == 'oauth2.googleapis.com') {
          return http.Response(
            jsonEncode({
              'scope': gmailScopes.single,
              'access_token': 'gmail-access',
              'refresh_token': 'gmail-refresh',
            }),
            200,
          );
        }
        posts++;
        expect(request.url.host, 'gmail.googleapis.com');
        expect(request.url.pathSegments, [
          'gmail',
          'v1',
          'users',
          sender,
          'messages',
          'send',
        ]);
        expect(request.headers['authorization'], 'Bearer gmail-access');
        final mime = utf8.decode(
          base64Url.decode(jsonDecode(request.body)['raw'] as String),
        );
        expect(mime, contains('From: $sender\r\nTo: $recipient'));
        expect(mime, contains('filename="20100000017_011_00006_00000001.pdf"'));
        expect(mime, contains(base64Encode(pdf)));
        expect(mime, contains(base64Encode(utf8.encode('Hello Ana Pérez'))));
        return http.Response('{}', 200);
      });
      addTearDown(client.close);
      final gmail = GoogleOAuthClient(
        clientId: 'client',
        clientSecret: '',
        httpClient: client,
        scopes: gmailScopes,
        loginHint: sender,
      );
      final drive = GoogleOAuthClient(
        clientId: 'client',
        clientSecret: '',
        httpClient: client,
      );
      final callback = Uri.parse('http://127.0.0.1:3234/');
      Uri consent(GoogleOAuthClient oauth) => oauth.authorizationUri(
        callback: callback,
        state: 'state',
        challenge: 'challenge',
      );
      expect(
        consent(drive).queryParameters['scope'],
        'https://www.googleapis.com/auth/drive.appdata',
      );
      expect(
        consent(gmail).queryParameters['scope'],
        'https://www.googleapis.com/auth/gmail.send',
      );
      expect(consent(gmail).queryParameters['include_granted_scopes'], 'false');
      expect(consent(gmail).queryParameters['login_hint'], sender);
      final tokens = await gmail.exchange(
        code: 'code',
        callback: callback,
        verifier: 'verifier',
      );
      expect(tokens.refreshToken, 'gmail-refresh');

      const contact = Client(
        id: 'client',
        name: 'Pérez, Ana',
        email: recipient,
      );
      final invoice = IssuedInvoice(
        id: const FiscalRequestId(
          issuer: '20100000017',
          pointOfSale: 6,
          documentType: 11,
          number: 1,
        ),
        cae: '12345678901234',
        customer: contact.name,
        total: Money.tryParse('10')!,
      );
      final body = renderInvoiceEmail(
        'Hello {{first_name}} {{last_name}}',
        contact,
      );
      expect(
        renderInvoiceEmail('Hola {{nombre}} {{apellido}}', contact),
        'Hola Ana Pérez',
      );
      await sendGmailPdf(
        client,
        tokens.accessToken,
        invoice,
        sender: sender,
        address: recipient,
        subject: 'Your invoice',
        body: body,
        pdf: pdf,
      );
      await expectLater(
        sendGmailPdf(
          client,
          tokens.accessToken,
          invoice,
          sender: sender,
          address: '$recipient\r\nBcc: other@example.com',
          subject: '',
          body: '',
          pdf: pdf,
        ),
        throwsA(isA<WorkspaceFailure>()),
      );
      expect(posts, 1);
    },
  );

  test('imports, exports and synchronizes private UUID records', () async {
    final entries = <Map<String, dynamic>>[];
    final contents = <String, String>{};
    var sequence = 0;
    var reserved = 0;
    var rejectUpload = false;
    var recordDownloads = 0;
    var catalogLookups = 0;
    void Function()? beforeCatalogLookup;
    Map<String, dynamic> register(Map<String, dynamic> metadata) {
      final item = {
        ...metadata,
        'id': metadata['id'] ?? 'f${++sequence}',
        'trashed': false,
        'capabilities': {'canEdit': true},
      };
      entries.add(item);
      return item;
    }

    final drive = GoogleDrive(
      MockClient((request) async {
        final query = request.url.queryParameters;
        final id = request.url.pathSegments.last;
        http.Response json(Object data) => http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
        expect(request.url.host, 'www.googleapis.com');
        if (request.method == 'GET' && id == 'generateIds') {
          expect(query['space'], 'appDataFolder');
          return json({
            'ids': [
              for (var index = 0; index < int.parse(query['count']!); index++)
                'reserved${++reserved}',
            ],
          });
        }
        if (request.method == 'GET' && id == 'files') {
          final filter = query['q']!;
          if (filter.contains("key='record_key'")) {
            catalogLookups++;
            final callback = beforeCatalogLookup;
            beforeCatalogLookup = null;
            callback?.call();
          }
          final name = RegExp(r"name = '([^']+)'").firstMatch(filter)?[1];
          final role = RegExp(r"value='([^']+)'").firstMatch(filter)?[1];
          final parent = RegExp(r"'([^']+)' in parents").firstMatch(filter)?[1];
          return json({
            'files': entries
                .where(
                  (entry) =>
                      entry['trashed'] == false &&
                      (name == null || entry['name'] == name) &&
                      (filter.contains("key='arcade_profile'")
                          ? (entry['appProperties'] as Map)['arcade_profile'] ==
                                role
                          : role == null
                          ? parent != null ||
                                entry['mimeType'] == 'application/json'
                          : (entry['appProperties'] as Map)['arcade_role'] ==
                                role) &&
                      (parent == null ||
                          ((entry['parents'] as List?)?.contains(parent) ??
                              false)),
                )
                .toList(),
          });
        }
        if (request.method == 'GET') {
          if (query['alt'] == 'media') {
            final file = entries.singleWhere((entry) => entry['id'] == id);
            final role = (file['appProperties'] as Map)['arcade_role'];
            if (role == 'record_invoices') recordDownloads++;
            return http.Response.bytes(utf8.encode(contents[id]!), 200);
          }
          return json(entries.singleWhere((entry) => entry['id'] == id));
        }
        if (request.method == 'DELETE') {
          entries.removeWhere((entry) => entry['id'] == id);
          contents.remove(id);
          return http.Response('', 204);
        }
        if (request.method == 'PATCH' &&
            !request.url.path.startsWith('/upload/')) {
          final target = entries.singleWhere((entry) => entry['id'] == id);
          final patch = jsonDecode(request.body) as Map;
          if (patch['name'] != null) target['name'] = patch['name'];
          target['appProperties'] = {
            ...(target['appProperties'] as Map),
            ...(patch['appProperties'] as Map),
          };
          return json({'id': id});
        }
        if (request.url.path.startsWith('/upload/')) {
          final chunks = request.body.split('\r\n\r\n');
          final metadata = (jsonDecode(chunks[1].split('\r\n').first) as Map)
              .cast<String, dynamic>();
          if (rejectUpload) return http.Response('blocked', 403);
          if (metadata['id'] != null &&
              entries.any((entry) => entry['id'] == metadata['id'])) {
            return http.Response('exists', 409);
          }
          final updating = request.method == 'PATCH';
          final file = updating
              ? entries.singleWhere((entry) => entry['id'] == id)
              : register(metadata);
          if (updating) {
            file.addAll(metadata);
          } else {
            expect(
              (metadata['parents'] as List).single == 'appDataFolder' ||
                  entries.any(
                    (entry) =>
                        entry['id'] == (metadata['parents'] as List).single,
                  ),
              isTrue,
            );
          }
          contents[file['id'] as String] = chunks[2]
              .split('\r\n--arcade_')
              .first;
          file['md5Checksum'] = md5
              .convert(utf8.encode(contents[file['id']]!))
              .toString();
          return json(file);
        }
        final metadata = (jsonDecode(request.body) as Map)
            .cast<String, dynamic>();
        return json(register({...metadata, 'version': '1'}));
      }),
      'token',
    );

    final verifier = await ProfilePassword.create(' clave ñ ');
    expect(verifier, isNot(contains('clave')));
    expect(await ProfilePassword.matches(' clave ñ ', verifier), isTrue);
    expect(await ProfilePassword.matches('clave ñ', verifier), isFalse);
    final empty = await ProfilePassword.create('');
    expect(await ProfilePassword.matches('', empty), isTrue);
    await drive.createIssuerProfile('20100000017', verifier);
    final folderId = (await drive.listProfiles()).single.folder;
    expect(await drive.listPrivateInvoiceRecords(folderId), isEmpty);
    final imported = {
      for (final table in tableHeaders.keys) table: <List<String>>[],
    };
    imported['clients'] = [
      [
        '20100000017',
        'Cliente importado',
        '20100000017',
        '',
        'ana@example.com',
        '+5491100000000',
        '',
        'feminine',
        'Dra.',
        'Ana María',
        'García López',
        'individual',
      ],
    ];
    const invoice = {
      'id': 'invoice-one',
      'client_id': 'one',
      'client_name': 'Cliente importado',
      'status': 'authorized',
      'currency': 'ARS',
      'subtotal': '23.00',
      'cuit_emisor': '20100000017',
      'punto_venta': '3',
      'tipo_comprobante': '11',
      'numero_comprobante': '42',
      'cae': '00000000001234',
    };
    imported['invoices'] = [
      [for (final field in tableHeaders['invoices']!) invoice[field] ?? ''],
    ];
    imported['invoice_items'] = [
      [
        'invoice-one:0',
        'invoice-one',
        'Servicio',
        '1.000',
        '23.00',
        '23.00',
        '12',
        'SKU-001',
      ],
    ];
    await drive.importPrivateRecords(folderId, imported);
    final records = await drive.listPrivateInvoiceRecords(folderId);
    final entry = records.single;
    final record = entries.singleWhere((file) => file['id'] == entry.id);
    expect(record['name'], matches(r'^[0-9a-f-]{14}7[0-9a-f-]+\.json$'));
    expect(await drive.listPrivateInvoiceRecords(folderId), records);
    expect(recordDownloads, 0);
    final downloaded = await drive.readPrivateInvoiceRecord(entry);
    expect(downloaded.invoice.formattedNumber, '00003-00000042');
    expect(recordDownloads, 1);
    final invoiceDetails = await drive.readPrivateInvoiceDetails(
      folderId,
      downloaded.invoice.key,
    );
    expect(invoiceDetails?.items.single.last, 'SKU-001');
    final recordsBackup = await drive.exportPrivateRecords(folderId);
    final backup = ZipDecoder().decodeBytes(recordsBackup);
    expect(
      backup.files.where((file) => !file.isFile).map((file) => file.name),
      unorderedEquals([...catalogTables, 'invoices'].map((table) => '$table/')),
    );
    expect(
      backup.files.where((file) => file.isFile).map((file) => file.name),
      unorderedEquals(['invoices/${entry.name}', 'clients/20100000017.json']),
    );
    expect(readJsonBackup(recordsBackup), imported);
    final profileZip = await drive.exportPrivateRecords(
      folderId,
      cuit: '20100000017',
      catalog: (
        rows: {
          'clients': [
            [
              'local',
              'Cliente local',
              '20100000025',
              '',
              'local@example.com',
              '',
              '',
            ],
          ],
          'products': [
            [const Uuid().v7(), 'Producto local', '25.00', 'LOCAL', ''],
          ],
        },
        deleted: {
          'clients': {'20100000017'},
        },
      ),
    );
    final profileArchive = ZipDecoder().decodeBytes(profileZip);
    expect(
      profileArchive.files.every(
        (file) => file.name.startsWith('20100000017/'),
      ),
      isTrue,
    );
    expect(
      () => readJsonBackup(profileZip, expectedCuit: '20100000025'),
      throwsA(isA<WorkspaceFailure>()),
    );
    final catalogBackup = readJsonBackup(
      profileZip,
      expectedCuit: '20100000017',
    );
    final clients = catalogBackup['clients']!;
    expect(clients.single[1], 'Cliente local');
    expect(catalogBackup['products']!.single[1], 'Producto local');
    expect(catalogBackup['invoices'], imported['invoices']);

    final invoiceJson = jsonDecode(contents[entry.id]!) as Map;
    expect(invoiceJson['schema_version'], 3);
    expect((invoiceJson['items'] as List).single, isNot(contains('id')));

    final reservation = await drive.reserveInvoiceRecords(folderId, 1);
    final second = IssuedInvoiceRow(
      [...downloaded.values]
        ..[0] = const Uuid().v7()
        ..[14] = '43',
    );
    final secondItem = [
      const Uuid().v7(),
      second.values.first,
      'Servicio',
      '1.000',
      '23.00',
      '23.00',
      '',
      '',
    ];
    for (var attempt = 0; attempt < 2; attempt++) {
      await drive.publishAuthorizedInvoice(
        folderId,
        folder: reservation.folder,
        ids: reservation.ids,
        invoice: second,
        items: [secondItem],
      );
    }
    expect(await drive.listPrivateInvoiceRecords(folderId), hasLength(2));
    await drive.createIssuerProfile('20100000025', empty);
    final profiles = await drive.listProfiles();
    expect(profiles.first.folder, folderId);
    expect(profiles.last.folder, isNot(folderId));
    expect(
      (await drive.listPrivateInvoiceRecords(profiles.first.folder)),
      hasLength(2),
    );
    expect(
      (await drive.listPrivateInvoiceRecords(profiles.last.folder)),
      isEmpty,
    );

    expect(await drive.readConfiguration(), isNull);
    const issuerDetails = (
      activityStart: '01/01/2008',
      grossIncome: 'Régimen Simplificado',
    );
    final configuration = <String, dynamic>{
      'schemaVersion': 1,
      'global': {'language': 'en'},
      'projects': {
        profiles.first.cuit: {
          'passwordHash': verifier,
          'syncInterval': {'amount': 45, 'unit': 'seconds'},
          'priceIncludesVat': true,
          'issuerDetails': issuerDetailsConfiguration(issuerDetails),
          'includeSkuOnInvoice': true,
          'useBillingStatistics': true,
        },
      },
    };
    await drive.writeConfiguration(null, configuration);
    final saved = (await drive.readConfiguration())!;
    expect(saved.values, configuration);
    final savedProjects = saved.values['projects'] as Map;
    expect(
      configurationIssuerDetails(
        savedProjects[profiles.first.cuit]['issuerDetails'],
      ),
      issuerDetails,
    );
    expect(savedProjects[profiles.last.cuit], isNull);

    configuration['global']['language'] = 'es';
    await drive.writeConfiguration(saved.id, configuration);
    expect((await drive.readConfiguration())!.values, configuration);

    await drive.archiveProfile(profiles.last);
    expect(await drive.listProfiles(), [profiles.first]);
    final archived = entries.singleWhere(
      (file) => file['id'] == profiles.last.folder,
    );
    expect(archived['appProperties']['profile_verifier'], empty);
    expect(archived['appProperties']['arcade_role'], 'archived_profile');

    final archivedProfile = await drive.archivedProfile(profiles.last.cuit);
    expect(archivedProfile, profiles.last);
    await drive.reactivateProfile(archivedProfile!);
    expect(await drive.listProfiles(), profiles);

    contents[entry.id] = 'modified';
    await expectLater(
      drive.readPrivateInvoiceRecord(entry),
      throwsA(isA<GoogleUnavailable>()),
    );
    record['trashed'] = true;
    expect(await drive.listPrivateInvoiceRecords(folderId), hasLength(1));

    rejectUpload = true;
    await expectLater(
      drive.importPrivateRecords(folderId, {...imported, 'clients': []}),
      throwsA(isA<WorkspaceFailure>()),
    );
    expect(await drive.listPrivateInvoiceRecords(folderId), hasLength(1));
    rejectUpload = false;

    final clientRecord = entries.singleWhere(
      (file) => file['name'] == '20100000017.json',
    );
    final fromDrive = (await drive.syncCatalog(
      folderId,
      'clients',
      [],
      {},
    )).rows;
    expect(clientRecord['mimeType'], 'application/json');
    expect(jsonDecode(contents[clientRecord['id']]!), {
      'tax_id': '20100000017',
      'name': 'Cliente importado',
      'email': 'ana@example.com',
      'mobile': '+5491100000000',
      'gender': 'feminine',
      'title': 'Dra.',
      'first_name': 'Ana María',
      'last_name': 'García López',
      'person_type': 'individual',
    });
    final original = fromDrive.single;
    expect(original.first, '20100000017');
    final changed = [...original]..[1] = 'Cliente editado';
    final base = catalogChecksum('clients', original);
    final clientId = original.first;
    final conflict = await drive.syncCatalog(
      folderId,
      'clients',
      [changed],
      {clientId: (row: changed, local: changed, base: '', insert: true)},
    );
    expect(conflict.accepted, isEmpty);
    expect(conflict.conflicts.single.remote.single, original);
    final same = await drive.syncCatalog(folderId, 'clients', fromDrive, {
      clientId: (row: original, local: original, base: '', insert: true),
    });
    expect(same.accepted[clientId], base);
    // A client record written by an older app may still contain this field.
    final recordId = clientRecord['id'] as String;
    final legacyJson = jsonEncode({
      ...jsonDecode(contents[recordId]!) as Map<String, dynamic>,
      'time_zone': 'Europe/Madrid',
    });
    contents[recordId] = legacyJson;
    clientRecord['md5Checksum'] = md5
        .convert(utf8.encode(legacyJson))
        .toString();
    final updated = await drive.syncCatalog(folderId, 'clients', fromDrive, {
      clientId: (row: changed, local: changed, base: base, insert: false),
    });
    expect(updated.rows.single, changed);
    expect(jsonDecode(contents[recordId]!), isNot(contains('time_zone')));
    final remoteEdit = [...changed]..[1] = 'Cambio justo antes de guardar';
    beforeCatalogLookup = () {
      final payload = encodeCatalogRecord('clients', remoteEdit);
      contents[clientRecord['id'] as String] = payload;
      clientRecord['md5Checksum'] = catalogChecksum('clients', remoteEdit);
      clientRecord['modifiedTime'] = '2026-11-25T12:00:00Z';
    };
    final lateEdit = await drive.syncCatalog(folderId, 'clients', fromDrive, {
      clientId: (
        row: original,
        local: original,
        base: catalogChecksum('clients', changed),
        insert: false,
      ),
    });
    expect(lateEdit.conflicts.single.remote.single, remoteEdit);
    expect(lateEdit.conflicts.single.modifiedAt, ['2026-11-25T12:00:00Z']);
    final attemptedDelete = await drive.syncCatalog(folderId, 'clients', [], {
      clientId: (row: null, local: original, base: base, insert: false),
    });
    expect(attemptedDelete.conflicts.single.localDeleted, isTrue);
    expect(attemptedDelete.conflicts.single.remote.single, remoteEdit);
    expect(
      (await drive.syncCatalog(folderId, 'clients', [], {})).rows.single,
      remoteEdit,
    );

    await drive.syncCatalog(folderId, 'clients', [], {
      clientId: (
        row: null,
        local: original,
        base: attemptedDelete.conflicts.single.base,
        insert: false,
      ),
    });
    expect(
      (await drive.syncCatalog(folderId, 'clients', [], {})).rows,
      isEmpty,
    );
    final lookupsBeforeProduct = catalogLookups;
    expect(lookupsBeforeProduct, greaterThanOrEqualTo(6));
    final product = [const Uuid().v7(), 'Almohadón', '500.00', 'HOGAR', ''];
    await drive.syncCatalog(folderId, 'products', [], {
      product.first: (row: product, local: product, base: '', insert: true),
    });
    expect((await drive.syncCatalog(folderId, 'products', [], {})).rows, [
      product,
    ]);
    expect(catalogLookups, lookupsBeforeProduct);
    final remoteProduct = entries.singleWhere(
      (file) => file['appProperties']?['arcade_role'] == 'record_products',
    );
    expect(remoteProduct['name'], '${product.first}.json');
    expect(
      jsonDecode(contents[remoteProduct['id']]!),
      containsPair('currency', 'ARS'),
    );
  });

  test('rejects CSV and unknown files before restoring a ZIP', () {
    final archive = Archive();
    for (final table in [...catalogTables, 'invoices']) {
      archive.addFile(ArchiveFile.directory('$table/'));
    }
    final csvBackup = Archive();
    for (final folder in archive.files) {
      csvBackup.addFile(folder);
    }
    csvBackup.addFile(
      ArchiveFile.string(
        'clients/${const Uuid().v7()}.csv',
        'legacy-client,Cliente,20100000017,,,,',
      ),
    );
    expect(
      () => readJsonBackup(ZipEncoder().encodeBytes(csvBackup)),
      throwsA(isA<WorkspaceFailure>()),
    );
    archive.addFile(ArchiveFile.bytes('passphrase.txt', [1]));
    expect(
      () => readJsonBackup(ZipEncoder().encodeBytes(archive)),
      throwsA(isA<WorkspaceFailure>()),
    );
  });

  test('reads a Google desktop JSON and rejects a web client', () {
    const id = '123-example.apps.googleusercontent.com';
    final config = DesktopOauthConfig.parse(
      jsonEncode({
        'installed': {
          'client_id': id,
          'client_secret': 'sample',
          'redirect_uris': ['http://localhost'],
        },
      }),
    );
    expect(config.clientId, id);
    expect(config.clientSecret, 'sample');
    expect(
      () => DesktopOauthConfig.parse(
        jsonEncode({
          'web': {'client_id': id},
        }),
      ),
      throwsA(isA<WorkspaceFailure>()),
    );
  });
  for (final (completionLanguage, browserHeader, expectedLanguage) in [
    (null, null, null),
    ('es', null, 'es'),
    ('en', 'fr-FR, en-US;q=0.5, es-AR;q=0.9', 'es'),
    ('es', 'es-AR;q=0, EN-us;q=0.8', 'en'),
    ('en', 'fr-FR, de;q=0.8', 'en'),
  ]) {
    test(
      'desktop OAuth validates PKCE and callback with completion language: $completionLanguage and browser: $browserHeader',
      () async {
        late Uri authorizationUrl;
        final trace = <String>[];
        final client = MockClient((request) async {
          expect(request.url, Uri.https('oauth2.googleapis.com', '/token'));
          expect(request.bodyFields['code'], 'authorized-code');
          final verifier = request.bodyFields['code_verifier']!;
          final digest = base64Url
              .encode(sha256.convert(ascii.encode(verifier)).bytes)
              .replaceAll('=', '');
          expect(digest, authorizationUrl.queryParameters['code_challenge']);
          expect(
            request.bodyFields['redirect_uri'],
            authorizationUrl.queryParameters['redirect_uri'],
          );
          return http.Response(
            jsonEncode({
              'access_token': 'access',
              'refresh_token': 'refresh',
              'scope': googleScopes.join(' '),
            }),
            200,
          );
        });
        final oauth = LoopbackOAuth(
          trace: trace.add,
          completionLanguage: completionLanguage,
          client: GoogleOAuthClient(
            clientId: 'client',
            clientSecret: 'desktop-value',
            httpClient: client,
          ),
          launch: (url) async {
            authorizationUrl = url;
            expect(url.queryParameters['code_challenge_method'], 'S256');
            final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
            expect(redirect.host, '127.0.0.1');
            final invalid = await http.get(
              redirect.replace(
                queryParameters: {
                  'state': 'invalid',
                  'code': 'someone-elses-code',
                },
              ),
            );
            expect(invalid.statusCode, 400);
            final valid = await http.get(
              redirect.replace(
                queryParameters: {
                  'state': url.queryParameters['state']!,
                  'code': 'authorized-code',
                },
              ),
              headers: browserHeader == null
                  ? null
                  : {'Accept-Language': browserHeader},
            );
            expect(valid.statusCode, 200);
            expect(valid.headers['content-type'], startsWith('text/html'));
            if (completionLanguage != null) {
              expect(valid.body, contains('lang="$expectedLanguage"'));
              expect(valid.headers['content-language'], expectedLanguage);
              expect(
                valid.body,
                contains(
                  expectedLanguage == 'es'
                      ? 'Autenticación completada'
                      : 'Authentication complete',
                ),
              );
              expect(valid.body, isNot(contains('location.href')));
              expect(trace.join(' '), contains('canje del código completado'));
              expect(valid.body, isNot(contains('window.close()')));
            } else {
              expect(valid.body, contains('window.close()'));
              expect(valid.body, contains('Alt + Tab'));
            }
            expect(valid.body, isNot(contains('authorized-code')));
            return true;
          },
        );
        expect(await oauth.authorize(), (
          accessToken: 'access',
          refreshToken: 'refresh',
        ));
        expect(
          trace.join('\n'),
          contains('retorno local recibido y estado validado'),
        );
        expect(trace.join('\n'), contains('canje del código completado'));
        expect(trace.join('\n'), isNot(contains('authorized-code')));
        expect(
          trace.join('\n'),
          isNot(contains(authorizationUrl.queryParameters['state']!)),
        );
      },
    );
  }

  test(
    'finishes the native browser session without forwarding OAuth data',
    () async {
      final browser = http.Client();
      addTearDown(browser.close);
      final oauth = LoopbackOAuth(
        client: GoogleOAuthClient(
          clientId: 'client',
          clientSecret: 'desktop-value',
          httpClient: MockClient((request) async {
            expect(request.bodyFields['code'], 'authorized-code');
            return http.Response(
              jsonEncode({
                'access_token': 'access',
                'refresh_token': 'refresh',
                'scope': googleScopes.join(' '),
              }),
              200,
            );
          }),
        ),
        launch: (_) async => throw StateError('Unexpected external browser'),
        launchSession: (url, sessionEnd) async {
          final callback = Uri.parse(url.queryParameters['redirect_uri']!);
          expect(callback.host, '127.0.0.1');
          final response = await http.Response.fromStream(
            await browser.send(
              http.Request(
                'GET',
                callback.replace(
                  queryParameters: {
                    'state': url.queryParameters['state']!,
                    'code': 'authorized-code',
                  },
                ),
              )..followRedirects = false,
            ),
          );
          expect(response.statusCode, 302);
          expect(response.headers['location'], sessionEnd.toString());
          expect(sessionEnd.toString(), 'arcade-auth://finished');
          expect(response.body, isEmpty);
        },
      );
      expect((await oauth.authorize()).refreshToken, 'refresh');
    },
  );

  test('revokes only the refresh token and handles retries', () async {
    var status = 200;
    var body = '';
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url, Uri.https('oauth2.googleapis.com', '/revoke'));
      expect(request.bodyFields, {'token': 'desktop-refresh-token'});
      return http.Response(body, status);
    });

    await GoogleOAuthClient.revoke(client, 'desktop-refresh-token');
    status = 400;
    body = '{"error":"invalid_token"}';
    await GoogleOAuthClient.revoke(client, 'desktop-refresh-token');
    status = 503;
    body = '';
    await expectLater(
      GoogleOAuthClient.revoke(client, 'desktop-refresh-token'),
      throwsA(isA<WorkspaceFailure>()),
    );
  });

  test(
    'permanently deletes only the active profile certificate folders',
    () async {
      final deleted = <String>[];
      final listedPages = <String?>[];
      final client = MockClient((request) async {
        if (request.method == 'DELETE') {
          deleted.add(request.url.pathSegments.last);
          return http.Response('', deleted.length == 1 ? 204 : 404);
        }
        expect(request.method, 'GET');
        expect(request.url.queryParameters['spaces'], 'appDataFolder');
        final query = request.url.queryParameters['q'];
        expect(query, contains("'profile-folder' in parents"));
        expect(query, contains("value='arca_certs'"));
        final page = request.url.queryParameters['pageToken'];
        listedPages.add(page);
        return http.Response(
          jsonEncode({
            if (page == null) 'nextPageToken': 'continuation',
            'files': [
              {
                'id': page == null ? 'first-certs' : 'second-certs',
                'parents': ['profile-folder'],
                'mimeType': 'application/vnd.google-apps.folder',
                'trashed': false,
                'capabilities': {'canEdit': true},
                'appProperties': {'arcade_role': 'arca_certs'},
              },
            ],
          }),
          200,
        );
      });
      addTearDown(client.close);

      await GoogleDrive(
        client,
        'fixture-token',
      ).deleteArcaCertificateBackups('profile-folder');

      expect(listedPages, [null, 'continuation']);
      expect(deleted, ['first-certs', 'second-certs']);
    },
  );

  test(
    'lists only appDataFolder and reconstructs paths across pages',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/drive/v3/files');
        expect(request.url.queryParameters['spaces'], 'appDataFolder');
        expect(request.url.queryParameters['q'], 'trashed = false');
        final page = request.url.queryParameters['pageToken'];
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              if (page == null) 'nextPageToken': 'next',
              'files': [
                if (page == null)
                  {
                    'id': 'file',
                    'name': 'ítems.csv',
                    'parents': ['items'],
                  }
                else ...[
                  {
                    'id': 'items',
                    'name': 'invoice_items',
                    'parents': ['profile'],
                    'mimeType': 'application/vnd.google-apps.folder',
                  },
                  {
                    'id': 'profile',
                    'name': '20100000017',
                    'parents': ['hidden-root'],
                    'mimeType': 'application/vnd.google-apps.folder',
                  },
                ],
              ],
            }),
          ),
          200,
        );
      });
      addTearDown(client.close);
      expect(await GoogleDrive(client, 'token').privateInventory(), [
        (path: '/20100000017', folder: true),
        (path: '/20100000017/invoice_items', folder: true),
        (path: '/20100000017/invoice_items/ítems.csv', folder: false),
      ]);
    },
  );
}
