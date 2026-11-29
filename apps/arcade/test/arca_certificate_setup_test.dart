import 'dart:convert';
import 'dart:io';

import 'package:arca_client/arca_certificate.dart';
import 'package:arca_client/arca_certificate_portal.dart';
import 'package:arca_client/arca_client.dart';
import 'package:arcade/google/google_drive.dart';
import 'package:arcade/arca/certificate_setup.dart';
import 'package:arcade/arca/certificate_crypto.dart';
import 'package:arcade/workspace.dart';
import 'package:arcade/platforms/linux/certificate_crypto.dart';
import 'package:arcade/platforms/android/certificate_crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _cuit = '23100000016';
const _testPassword = 'fixture-only';
const _portal = 'portalcf.cloud.afip.gob.ar';
const _auth = 'auth.afip.gob.ar';
const _view = '<input type="hidden" name="__VIEWSTATE" value="state">';
const _jsf =
    '<input type="hidden" name="javax.faces.ViewState" value="login-state">';
const _alias =
    '<table><tr><td>arcade</td><th><a href="javascript:__doPostBack(\'_ctl8\',\'\')">Ver</a></th></tr></table>';
const _pem =
    '-----BEGIN CERTIFICATE-----\nNEWFIXTURE\n-----END CERTIFICATE-----\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'recovers the Drive certificate when both local entries are malformed',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'arcade-recover-cert-',
      );
      addTearDown(() => root.delete(recursive: true));
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final scope = 'arcade.arca.${p.basename(root.path)}';
      FlutterSecureStorage.setMockInitialValues({
        '$scope.active':
            '{"pem":42,"key":"local-key","csr":"local-csr","passphrase":"abc"}',
        '$scope.pending-enrollment': '{truncated',
      });
      final client = MockClient((_) async => fail('No HTTP expected'));
      addTearDown(client.close);
      final trace = <String>[];
      const secure = FlutterSecureStorage();
      final setup = ArcaCertificateSetup(
        client: client,
        secure: secure,
        accountRoot: root,
        trace: trace.add,
        crypto: _RecoveryCrypto(),
        download: () async* {
          yield {
            'arcade.key': 'backup-key',
            'arcade.csr': 'backup-csr',
            'arcade.pem': 'other-profile',
            'passphrase.txt': '0123456789abcdef',
          };
          yield {
            'arcade.key': 'backup-key',
            'arcade.csr': 'backup-csr',
            'arcade.pem': 'correct-profile',
            'passphrase.txt': '0123456789abcdef',
          };
        },
      );
      expect(await setup.checkLocal(), isNull);
      expect((await setup.check(expectedCuit: _cuit))?.cuit, _cuit);
      expect((await setup.checkLocal())?.cuit, _cuit);
      final stored = (await secure.read(key: '$scope.active'))!;
      final material = Platform.isLinux
          ? utf8.decode(
              gzip.decode(base64Decode(stored.substring('gzip:'.length))),
            )
          : stored;
      if (Platform.isLinux) expect(stored, startsWith('gzip:'));
      expect(jsonDecode(material)['pem'], 'correct-profile');
      expect(
        trace,
        contains(
          'ARCA: la entrada local de solicitud pendiente tiene un formato inválido.',
        ),
      );
      expect(trace.join(' '), isNot(contains('local-key')));
    },
  );

  test(
    'returns no certificate status when Android rejects validation',
    () async {
      const channel = MethodChannel('arcade/android_crypto');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var validations = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        validations++;
        expect(call.method, 'validate');
        expect(call.arguments, {
          'key': 'clave de prueba',
          'csr': 'solicitud de prueba',
          'pem': 'certificado de prueba',
          'authority': 'autoridad de prueba',
          'cuit': _cuit,
          'passphrase': _testPassword,
        });
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const crypto = AndroidCertificateCrypto();
      expect(
        await crypto.validate(
          key: 'clave de prueba',
          csr: 'solicitud de prueba',
          pem: 'certificado de prueba',
          authority: 'autoridad de prueba',
          expectedCuit: _cuit,
          passphrase: _testPassword,
        ),
        isNull,
      );
      expect(validations, 1);
    },
  );

  test(
    'preserves confirmed issuer details when Google is reconnected',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-issuer-');
      addTearDown(() => root.delete(recursive: true));
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final scope = 'arcade.arca.${p.basename(root.path)}';
      FlutterSecureStorage.setMockInitialValues({
        '$scope.active': 'fixture',
        '$scope.arcade-point': '$_cuit/6',
        '$scope.issuer': '["$_cuit","01/01/2008","Régimen Simplificado"]',
      });
      final client = MockClient(
        (_) async => throw StateError('No request expected'),
      );
      addTearDown(client.close);
      const secure = FlutterSecureStorage();
      final setup = ArcaCertificateSetup(
        client: client,
        secure: secure,
        accountRoot: root,
        crypto: _RecoveryCrypto(),
      );
      await setup.clearLocal(preserveIssuerDetails: true);
      expect(await secure.read(key: '$scope.active'), isNull);
      expect(await secure.read(key: '$scope.arcade-point'), isNull);
      expect(await setup.issuerDetails(_cuit), (
        activityStart: '01/01/2008',
        grossIncome: 'Régimen Simplificado',
      ));
      await setup.clearLocal();
      expect(await setup.issuerDetails(_cuit), isNull);
    },
  );

  test(
    'clears only the local ARCA material for the linked Drive account',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-clear-');
      addTearDown(() => root.delete(recursive: true));
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final scope = 'arcade.arca.${p.basename(root.path)}';
      FlutterSecureStorage.setMockInitialValues({
        '$scope.active': 'fixture',
        '$scope.pending-enrollment': 'fixture',
        'arcade.arca.other.active': 'other',
        'arcade.google.desktop.v1': 'session',
      });
      final csv = await File(p.join(root.path, 'clients.csv'))
          .writeAsString('local');
      final client = MockClient(
        (_) async => throw StateError('No remote request expected'),
      );
      addTearDown(client.close);
      const secure = FlutterSecureStorage();
      final setup = ArcaCertificateSetup(
        client: client,
        secure: secure,
        accountRoot: root,
        crypto: _RecoveryCrypto(),
      );

      await setup.clearLocal();
      await setup.clearLocal();
      expect(await secure.readAll(), {
        'arcade.arca.other.active': 'other',
        'arcade.google.desktop.v1': 'session',
      });
      expect(await csv.readAsString(), 'local');
    },
  );

  test(
    'removes the active certificate even if the keychain refuses bulk reads',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-keychain-');
      addTearDown(() => root.delete(recursive: true));
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final scope = 'arcade.arca.${p.basename(root.path)}';
      FlutterSecureStorage.setMockInitialValues({
        '$scope.active': 'fixture',
        '$scope.pending-enrollment': 'fixture',
      });
      final client = MockClient(
        (_) async => throw StateError('No remote request expected'),
      );
      addTearDown(client.close);
      const secure = _NoBulkKeychain();
      await ArcaCertificateSetup(
        client: client,
        secure: secure,
        accountRoot: root,
        crypto: _RecoveryCrypto(),
      ).clearLocal();
      expect(await secure.read(key: '$scope.active'), isNull);
      expect(await secure.read(key: '$scope.pending-enrollment'), isNull);
    },
  );

  test(
    'validates a signed certificate and rejects the wrong CUIT or key password',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'arcade-test-ca-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final files = CertificateFiles(directory);
      final authority = File('${directory.path}/authority.pem');
      final authorityKey = '${directory.path}/authority.key';
      final executable = Platform.environment['ARCADE_OPENSSL'] ?? 'openssl';
      Future<void> run(List<String> arguments) async {
        final result = await Process.run(executable, arguments);
        expect(result.exitCode, 0, reason: result.stderr.toString());
      }

      final tools = OpenSslCertificateTools(executable: executable);
      await tools.generate(files, _cuit, _testPassword);
      await run([
        'req',
        '-x509',
        '-newkey',
        'rsa:2048',
        '-nodes',
        '-days',
        '2',
        '-subj',
        '/CN=Test CA',
        '-keyout',
        authorityKey,
        '-out',
        authority.path,
      ]);
      await run([
        'x509',
        '-req',
        '-in',
        files.csr.path,
        '-CA',
        authority.path,
        '-CAkey',
        authorityKey,
        '-CAcreateserial',
        '-days',
        '1',
        '-out',
        files.pem.path,
      ]);
      final valid = await tools.validate(
        files,
        authority,
        _cuit,
        _testPassword,
      );
      expect(valid?.cuit, _cuit);
      expect(valid?.expiresAt.isAfter(DateTime.now()), isTrue);
      expect(
        await tools.validate(files, authority, '20000000000', _testPassword),
        isNull,
      );
      expect(
        await tools.validate(files, authority, _cuit, 'incorrect'),
        isNull,
      );
      if (Platform.isLinux) {
        const linux = LinuxCertificateCrypto();
        final oldKey = await files.key.readAsString();
        final oldCsr = await files.csr.readAsString();
        final oldCertificate = await files.pem.readAsString();
        final trusted = await authority.readAsString();
        Future<({String cuit, DateTime expiresAt})?> validate({
          String? key,
          String? csr,
          String? pem,
          String? ca,
          String cuit = _cuit,
          String password = _testPassword,
        }) => linux.validate(
          key: key ?? oldKey,
          csr: csr ?? oldCsr,
          pem: pem ?? oldCertificate,
          authority: ca ?? trusted,
          expectedCuit: cuit,
          passphrase: password,
        );
        expect(await validate(), valid);
        expect(await validate(cuit: '20000000000'), isNull);
        expect(await validate(password: 'incorrect'), isNull);
        expect(await validate(ca: oldCertificate), isNull);
        expect(await linux.matches(oldCsr, oldCertificate), isTrue);

        final generated = await linux.generate(_cuit, _testPassword);
        expect(
          generated.key,
          startsWith('-----BEGIN ENCRYPTED PRIVATE KEY-----'),
        );
        expect(await linux.matches(generated.csr, oldCertificate), isFalse);
        await files.csr.writeAsString(generated.csr);
        await run([
          'x509',
          '-req',
          '-in',
          files.csr.path,
          '-CA',
          authority.path,
          '-CAkey',
          authorityKey,
          '-CAcreateserial',
          '-days',
          '1',
          '-out',
          files.pem.path,
        ]);
        final certificate = await files.pem.readAsString();
        expect(
          await validate(
            key: generated.key,
            csr: generated.csr,
            pem: certificate,
          ),
          isNotNull,
        );
        final payload = utf8.encode('WSAA test request');
        final cms = File(p.join(directory.path, 'ticket.der'));
        await cms.writeAsBytes(
          await linux.sign(generated.key, certificate, _testPassword, payload),
        );
        final verified = await Process.run(executable, [
          'cms',
          '-verify',
          '-binary',
          '-inform',
          'DER',
          '-in',
          cms.path,
          '-CAfile',
          authority.path,
        ], stdoutEncoding: null);
        expect(verified.exitCode, 0, reason: verified.stderr.toString());
        expect(verified.stdout, payload);
      }
    },
  );

  test('generates 16 hexadecimal characters for the key passphrase', () {
    final passwords = List.generate(10, (_) => newCertificatePassphrase());
    expect(passwords, everyElement(matches(r'^[0-9a-f]{16}$')));
    expect(passwords.toSet(), hasLength(10));
  });

  for (final existing in [false, true]) {
    test(
      'portal ${existing ? 'renews' : 'creates'} arcade and downloads its matching PEM',
      () async {
        final server = _Portal(existing: existing);
        final certificate =
            await ArcaCertificatePortal(MockClient(server.respond)).issue(
              cuit: _cuit,
              password: _testPassword,
              csr: 'fixture-csr',
              matches: (candidate) async => candidate == _pem,
            );
        expect(certificate, _pem);
        expect(server.uploads, 1);
        expect(server.downloaded, ['old.x', 'new.x']);
      },
    );
  }

  const authorizationOutcomes = {
    'confirmed': 'autorización confirmada mediante constancia F.3283/E',
    'duplicate': 'ARCA respondió «La autorización ya existe»',
    'rejected': 'El dador de la autorización no debe ser igual al autorizado',
    'invalid computer': 'ARCA no mostró el computador fiscal arcade',
    'constancia rejected':
        'El dador de la autorización no debe ser igual al autorizado',
  };
  for (final (outcome, expectedLog) in authorizationOutcomes.entries.map(
    (entry) => (entry.key, entry.value),
  )) {
    test('reports service authorizations: $outcome', () async {
      final portal = _Portal(existing: true);
      final requests = <String>[];
      final trace = <String>[];
      final expectedComputer = outcome != 'invalid computer';
      var saved = false;
      var passwordPosts = 0;
      var service = '';
      final submittedServices = <String>[];
      final computer = base64.encode(utf8.encode('$_cuit:arcade'));
      final list =
          '<select name="cboComputadoresAdministrados">'
          '<option selected value="$computer">arcade</option></select>';
      final selected =
          '<select id="cboRepresentado"><option value="$_cuit">Example</option></select>';
      const prefix = '/ClaveFiscal/AdminRel/';
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('loginClave.xhtml')) passwordPosts++;
        if (!path.startsWith(prefix)) return portal.respond(request);
        expect(saved, isTrue);
        final page = path.split('/').last;
        final query = request.url.queryParameters;
        service = query['servicename'] ?? query['serviceName'] ?? service;
        requests.add('${request.method} $page');
        http.Response html(String content) => http.Response(content, 200);
        http.Response redirect(String target) =>
            http.Response('', 302, headers: {'location': target});
        if (page == 'default.aspx') return redirect('selectAuthority.aspx');
        if (page == 'selectAuthority.aspx') return redirect('main.aspx');
        if (page == 'main.aspx') {
          if (request.method == 'POST') return redirect('relationAdd.aspx');
          return html('$_view<input name="cmdNuevaRelacion">');
        }
        if (page == 'serviceSearch2.aspx') return html(_view);
        if (page == 'userSearch.aspx') {
          if (request.method == 'GET') {
            return html(
              _view +
                  (expectedComputer
                      ? list
                      : '<select name="cboComputadoresAdministrados"><option value="other">arcade</option></select>'),
            );
          }
          expect(request.bodyFields['cboComputadoresAdministrados'], computer);
          if (request.bodyFields['__EVENTTARGET'] ==
              'cboComputadoresAdministrados') {
            return html(_view + list);
          }
          expect(request.bodyFields, contains('cmdSeleccionarServicio.x'));
          return redirect(
            'relationAdd.aspx?representado=$_cuit&serviceName=$service&representante=${Uri.encodeQueryComponent(computer)}',
          );
        }
        if (page == 'tx.error.aspx') {
          return html(
            outcome == 'duplicate'
                ? '<span id="lblMensaje">La autorizacion: ($_cuit-arcade)-$_cuit-$service-$_cuit ya existe.</span>'
                : '<span id="lblMensaje">El dador de la autorizacion no debe ser igual al autorizado.</span>',
          );
        }
        if (page == 'goMain.aspx') {
          return html(
            '<script>window.open("formularioF3283E.aspx?relation=$computer|$service|123&aceptada=True")</script>',
          );
        }
        if (request.method == 'POST') {
          final fields = request.bodyFields;
          if (fields.containsKey('cmdBuscarServicio.x')) {
            return redirect('serviceSearch2.aspx');
          }
          if (fields.containsKey('cmdBuscarUsuario.x')) {
            return redirect('userSearch.aspx');
          }
          expect(fields, contains('cmdGenerarRelacion.x'));
          expect(request.url.queryParameters['representante'], computer);
          submittedServices.add(service);
          final confirmed =
              outcome == 'confirmed' ||
              (outcome == 'constancia rejected' &&
                  service != 'ws://ws_sr_constancia_inscripcion');
          return redirect(confirmed ? 'goMain.aspx' : 'tx.error.aspx');
        }
        final action = request.url.query.isEmpty
            ? ''
            : '?${request.url.query.replaceAll('&', '&amp;')}';
        return html(
          '<form id="_ctl0" action="relationAdd.aspx$action">$_view$selected'
          '<span id="lblRepresentante">Computador Fiscal identificado como arcade relacionado con $_cuit</span></form>',
        );
      });
      final result = ArcaCertificatePortal(client, trace: trace.add).issue(
        cuit: _cuit,
        password: _testPassword,
        csr: 'fixture',
        matches: (candidate) async => candidate == _pem,
        beforeServiceAuthorization: (pem) async {
          expect(pem, _pem);
          saved = true;
        },
      );
      if (outcome == 'confirmed' ||
          outcome == 'duplicate' ||
          outcome == 'constancia rejected') {
        expect(await result, _pem);
      } else {
        await expectLater(result, throwsA(isA<ArcaProtocolException>()));
      }
      expect(
        requests.where((entry) => entry == 'POST userSearch.aspx'),
        hasLength(expectedComputer ? 6 : 0),
      );
      expect(
        submittedServices,
        expectedComputer
            ? [
                'ws://ws_sr_padron_a13',
                'ws://wsfe',
                'ws://ws_sr_constancia_inscripcion',
              ]
            : isEmpty,
      );
      expect(trace.join(' '), contains('Padrón A13,'));
      expect(trace.join(' '), contains('Facturación Electrónica (WSFE),'));
      expect(trace.join(' '), contains('Constancia de Inscripción,'));
      expect(
        trace.where((entry) => entry.contains(expectedLog)),
        hasLength(outcome == 'constancia rejected' ? 1 : 3),
      );
      expect(
        requests.where((entry) => entry == 'POST default.aspx'),
        hasLength(1),
      );
      expect(trace.join(' '), isNot(contains(_cuit)));
      expect(passwordPosts, 1);
      expect(portal.uploads, 1);
    });
  }

  for (final mode in [
    'existing',
    'existing without page count',
    'create',
    'empty',
    'incomplete',
    'cancel',
    'wrong account',
  ]) {
    test('configures an ARCAde point of sale through PVEL: $mode', () async {
      final login = _Portal(existing: true);
      final requests = <String>[];
      final owner = mode == 'wrong account' ? '20000000000' : _cuit;
      final header =
          '<table id="encabezado_usuario"><tr>'
          '<th>Representando a:</th><td>$owner - Test</td></tr></table>';
      var hasArcade = mode.startsWith('existing');
      final createdNumber = mode == 'empty' ? 1 : 2;
      final creates = mode == 'create' || mode == 'empty';
      var prompted = 0;
      Map<String, Object> row(int number, String name) => {
        'pveNro': number,
        'cuit': _cuit,
        'nombreFantasia': name,
        'sisCodigo': 'MAW',
        'esBaja': 'N',
        'estaBloqueado': 'N',
      };
      final portal = ArcaCertificatePortal(
        MockClient((request) async {
          final endpoint = request.url.pathSegments.last;
          if (request.url.host != 'fes.afip.gob.ar') {
            if (request.url.path.endsWith('/pvel/autorizacion')) {
              requests.add('token pvel');
              return http.Response(
                '{"token":"fixture-pvel","sign":"fixture-sign"}',
                200,
              );
            }
            return login.respond(request);
          }

          requests.add(endpoint);
          http.Response redirect(String path) =>
              http.Response('', 302, headers: {'location': path});
          switch (endpoint) {
            case 'index.jsp':
              expect(request.bodyFields['token'], 'fixture-pvel');
              return redirect('index_bis.jsp');
            case 'index_bis.jsp':
              return http.Response(
                "<form name='seleccionaEmpresaForm'><input class='btn_empresa' "
                "onclick=\"document.getElementById('idcontribuyente').value='0';\"></form>",
                200,
              );
            case 'setearContribuyente.do':
              expect(request.url.queryParameters['idContribuyente'], '0');
              return redirect('mostrarMenu.do');
            case 'mostrarMenu.do':
              return http.Response(header, 200);
            case 'abmPuntosVenta.do':
              return http.Response(
                '$header<script>var sistemasAltaPV = [{"clave":"MAW"}];</script>'
                '<table><form id="frmAlta"><tr><td>'
                '<select class="formData" name="codTipoDomicilio"><option value="">-- Seleccionar --</option><option value="1-1">Domicilio de prueba</option></select>'
                '<select class="formData" name="idActividad"><option value="">-- Seleccionar --</option><option value="111111">Actividad de prueba</option></select>'
                '</td></tr></form></table>'
                '<select name="idActividad"><option value="999999">Filtro</option></select>',
                200,
              );
            case 'consultaPuntosVenta.do':
              return http.Response(
                jsonEncode({
                  'rta': 'ok',
                  'data':
                      (mode == 'empty' || mode == 'incomplete') && !hasArcade
                      ? {
                          'maxRecords': mode == 'empty' ? 0 : 2,
                          'pageList': null,
                        }
                      : {
                          if (mode == 'existing without page count')
                            'maxRecords': 2
                          else
                            'maxPages': 1,
                          'pageNumber': 1,
                          'pageList': [
                            if (mode != 'empty') row(1, 'Otro'),
                            if (hasArcade)
                              row(createdNumber, creates ? 'ARCAde' : 'Arcade'),
                          ],
                        },
                }),
                200,
              );
            case 'altaPuntoVenta.do':
              expect(request.bodyFields['pveNro'], '$createdNumber');
              expect(request.bodyFields['pveNombreFantasia'], 'ARCAde');
              expect(request.bodyFields['pveDominio'], '');
              expect(request.bodyFields['sisCodigo'], 'MAW');
              expect(request.bodyFields['idActividad'], '111111');
              expect(request.bodyFields['codTipoDomicilio'], '1-1');
              hasArcade = true;
              return http.Response('{"rta":"ok","data":""}', 200);
          }
          fail('Unexpected PVEL request: $endpoint');
        }),
      );

      final pending = portal.configurePointOfSale(
        cuit: _cuit,
        password: _testPassword,
        select: (addresses, activities) async {
          prompted++;
          return mode == 'cancel'
              ? null
              : (address: addresses.single.id, activity: activities.single.id);
        },
      );
      if (mode == 'wrong account' || mode == 'incomplete') {
        await expectLater(pending, throwsA(isA<ArcaProtocolException>()));
      } else {
        expect(await pending, mode == 'cancel' ? isNull : createdNumber);
      }
      expect(prompted, creates || mode == 'cancel' ? 1 : 0);
      expect(
        requests.where((entry) => entry == 'altaPuntoVenta.do'),
        hasLength(creates ? 1 : 0),
      );
      expect(requests.first, 'token pvel');
    });
  }

  for (final matchingRelation in [true, false]) {
    test(
      'adheres the certificate service and validates the returned relation ($matchingRelation)',
      () async {
        final server = _Portal(existing: false);
        final events = <String>[];
        const service = {'serviceName': 'arfe_certificado', 'pedible': true};
        final portal = ArcaCertificatePortal(
          MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/arfe_certificado')) {
              events.add(request.method);
              if (request.method == 'GET') {
                return http.Response(
                  jsonEncode({'adherido': false, 'servicio': service}),
                  200,
                );
              }
              expect(request.body, isEmpty);
              expect(
                request.headers['origin'],
                'https://portalcf.cloud.afip.gob.ar',
              );
              return http.Response(
                jsonEncode({
                  'servicio': service,
                  'cuitRepresentado': _cuit,
                  'cuitRepresentante': matchingRelation ? _cuit : '20000000000',
                  'cuitDador': _cuit,
                }),
                200,
              );
            }
            if (path.endsWith('/arfe_certificado/autorizacionAdherido')) {
              events.add('autorizacionAdherido');
              return http.Response(
                '{"token":"sso-token","sign":"sso-sign"}',
                200,
              );
            }
            return server.respond(request);
          }),
        );
        final result = portal.issue(
          cuit: _cuit,
          password: _testPassword,
          csr: 'fixture',
          matches: (value) async => value == _pem,
        );
        if (matchingRelation) {
          expect(await result, _pem);
          expect(events, ['GET', 'POST', 'autorizacionAdherido']);
        } else {
          await expectLater(result, throwsA(isA<ArcaProtocolException>()));
          expect(events, ['GET', 'POST']);
          expect(server.uploads, 0);
        }
      },
    );
  }

  test('identifies a 555 when requesting the certificate service', () async {
    final server = _Portal(existing: false);
    final trace = <String>[];
    final portal = ArcaCertificatePortal(
      MockClient((request) async {
        if (request.url.path.endsWith('/arfe_certificado/autorizacion')) {
          return http.Response('private fixture', 555);
        }
        return server.respond(request);
      }),
      trace: trace.add,
    );
    await expectLater(
      portal.issue(
        cuit: _cuit,
        password: _testPassword,
        csr: 'fixture',
        matches: (_) async => false,
      ),
      throwsA(
        isA<ArcaProtocolException>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('Administrador de Certificados Digitales'),
            contains('555'),
          ),
        ),
      ),
    );
    expect(server.uploads, 0);
    expect(trace.join(' '), isNot(contains('private fixture')));
  });

  test(
    'consults issuer taxes once and reopens the confirmed local details',
    () async {
      final root = await Directory.systemTemp.createTemp('arcade-issuer-');
      addTearDown(() => root.delete(recursive: true));
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      FlutterSecureStorage.setMockInitialValues({});
      final server = _Portal(existing: true);
      final client = MockClient(server.respond);
      addTearDown(client.close);
      final setup = ArcaCertificateSetup(
        client: client,
        secure: const FlutterSecureStorage(),
        accountRoot: root,
        crypto: _RecoveryCrypto(),
      );

      await setup.editIssuerDetails(
        _cuit,
        (suggestion) async {
          expect(suggestion.activityStart, '01/01/2008');
          expect(suggestion.grossIncome, 'Régimen Simplificado');
          return (
            activityStart: '15/01/2008',
            grossIncome: suggestion.grossIncome,
          );
        },
        (cuit, signIn) async {
          expect(cuit, _cuit);
          await signIn(_testPassword);
        },
      );

      await setup.editIssuerDetails(_cuit, (saved) async {
        expect(saved.activityStart, '15/01/2008');
        expect(saved.grossIncome, 'Régimen Simplificado');
        return null;
      }, (_, _) async => fail('No se debe pedir la clave fiscal nuevamente'));
      expect(server.passwordPosts, 1);
      expect(server.taxRequests, 1);
    },
  );

  test('resumes an existing CSR without uploading again', () async {
    final server = _Portal(existing: true, issued: true);
    final result = await ArcaCertificatePortal(MockClient(server.respond))
        .issue(
          cuit: _cuit,
          password: _testPassword,
          csr: 'pending-csr',
          resume: true,
          matches: (candidate) async => candidate == _pem,
          onIssuerTaxes: (taxes) async {
            expect(taxes.first.period, '200801');
          },
        );
    expect(result, _pem);
    expect(server.uploads, 0);
    expect(server.passwordPosts, 1);
    expect(server.taxRequests, 1);
  });

  test(
    'reports an interrupted upload and reuses the issued certificate',
    () async {
      final server = _Portal(existing: true);
      final trace = <String>[];
      final portal = ArcaCertificatePortal(
        MockClient((request) async {
          final response = await server.respond(request);
          if (request.url.path.endsWith('/agregarNuevoCertificado.aspx')) {
            throw http.ClientException('transport interrupted');
          }
          return response;
        }),
        trace: trace.add,
      );
      Future<String> issue({bool resume = false}) => portal.issue(
        cuit: _cuit,
        password: _testPassword,
        csr: 'pending-csr',
        matches: (pem) async => pem == _pem,
        resume: resume,
      );

      await expectLater(
        issue(),
        throwsA(
          isA<ArcaProtocolException>().having(
            (error) => error.message,
            'message',
            contains('La solicitud local quedó guardada'),
          ),
        ),
      );
      expect(trace.join('\n'), contains('interrumpido (ClientException)'));
      expect(await issue(resume: true), _pem);
      expect(server.uploads, 1);
    },
  );

  test(
    'stops before submitting the password when the portal presents a CAPTCHA',
    () async {
      final server = _Portal(existing: false, challenge: true);
      final portal = ArcaCertificatePortal(MockClient(server.respond));
      await expectLater(
        portal.issue(
          cuit: _cuit,
          password: _testPassword,
          csr: 'fixture',
          matches: (_) async => false,
        ),
        throwsA(
          isA<ArcaProtocolException>().having(
            (error) => error.message,
            'mensaje',
            contains('verificación adicional'),
          ),
        ),
      );
      expect(server.passwordPosts, 0);
      expect(server.uploads, 0);
    },
  );

  test('Drive restores four files, resumes without duplicates and skips corruption', () async {
    final files = <Map<String, dynamic>>[];
    var corrupt = false;
    const backup = {
      'arcade.key': 'encrypted fixture',
      'arcade.pem': 'certificate fixture',
      'arcade.csr': 'request fixture',
      'passphrase.txt': '1111111111111111\n',
    };
    final drive = GoogleDrive(
      MockClient((request) async {
        expect(request.url.host, 'www.googleapis.com');
        if (request.method == 'GET') {
          if (request.url.queryParameters['alt'] == 'media') {
            final id = request.url.pathSegments.last;
            final name = files.singleWhere((file) => file['id'] == id)['name'];
            return http.Response(
              corrupt && name == 'arcade.pem' ? 'corrupt' : backup[name]!,
              200,
            );
          }
          final query = request.url.queryParameters['q']!;
          final parent = RegExp(r"^'([^']+)' in parents").firstMatch(query)![1];
          final role = RegExp(r"value='([^']+)'").firstMatch(query)?[1];
          return http.Response(
            jsonEncode({
              'files': files
                  .where(
                    (file) =>
                        (file['parents'] as List).contains(parent) &&
                        (role == null ||
                            (file['appProperties'] as Map)['arcade_role'] ==
                                role),
                  )
                  .toList(),
            }),
            200,
          );
        }
        final isUpload = request.url.path.startsWith('/upload/');
        final segments = request.body.split('\r\n\r\n');
        final metadata = (jsonDecode(
          isUpload ? segments[1].split('\r\n').first : request.body,
        ) as Map).cast<String, dynamic>();
        if (isUpload) {
          final name = metadata['name'] as String;
          expect(request.body, contains(backup[name]!));
          metadata['md5Checksum'] = md5
              .convert(utf8.encode(backup[name]!))
              .toString();
        }
        final item = {
          ...metadata,
          'id': 'file-${files.length + 1}',
          'trashed': false,
          'capabilities': {'canEdit': true},
        };
        files.add(item);
        return http.Response(jsonEncode(item), 200);
      }),
      'fixture-token',
    );

    final version = sha256
        .convert(utf8.encode(backup['arcade.pem']!))
        .toString();
    final link = await drive.backupArcaCertificate('root', version, backup);
    expect(await drive.backupArcaCertificate('root', version, backup), link);
    expect(files.map((file) => file['name']), [
      'certs',
      version,
      ...backup.keys,
    ]);
    expect(
      files.skip(2).map((file) => (file['parents'] as List).single).toSet(),
      {'file-2'},
    );
    expect(await drive.arcaCertificateBackups('root').toList(), [backup]);
    expect(
      await drive
          .arcaCertificateBackups('root', stopAtFingerprint: version)
          .toList(),
      isEmpty,
    );
    corrupt = true;
    expect(await drive.arcaCertificateBackups('root').toList(), isEmpty);
  });
}

class _Portal {
  _Portal({
    required this.existing,
    this.issued = false,
    this.challenge = false,
  });
  bool existing;
  bool issued;
  final bool challenge;
  int uploads = 0;
  int passwordPosts = 0;
  int taxRequests = 0;
  final downloaded = <String>[];

  Future<http.Response> respond(http.Request request) async {
    final path = request.url.path;
    final method = request.method;
    http.Response page(String data) => http.Response(data, 200);
    http.Response redirect(String location) =>
        http.Response('', 302, headers: {'location': location});

    if (request.url.host == _auth && path.endsWith('login.xhtml')) {
      return http.Response(
        _jsf,
        200,
        headers: {'set-cookie': 'JSESSIONID=fixture; Path=/; Secure'},
      );
    }
    if (path.contains('login.xhtml;jsessionid=')) {
      expect(request.headers['cookie'], 'JSESSIONID=fixture');
      return page(
        '$_jsf<input name="F1:captcha" type="${challenge ? 'text' : 'hidden'}">',
      );
    }
    if (path.endsWith('loginClave.xhtml')) {
      passwordPosts++;
      expect(request.bodyFields['F1:password'], _testPassword);
      return page('<input type="hidden" name="jwt" value="fixture-jwt">');
    }
    if (request.url.host == _portal && path == '/portal/login') {
      return http.Response(
        '',
        200,
        headers: {'set-cookie': 'PortalSession=fixture; Path=/portal; Secure'},
      );
    }
    if (request.url.host == _portal && path == '/portal/api/impuestos/$_cuit') {
      expect(method, 'GET');
      expect(request.headers['cookie'], 'PortalSession=fixture');
      taxRequests++;
      return page(
        '{"data":['
        '{"id":20,"periodo":200801,"descripcion":"MONOTRIBUTO","activo":true},'
        '{"id":5190,"descripcion":"REG. SIMPLIFICADO IIBB AGIP","activo":false}'
        '],"errorId":null}',
      );
    }
    if (request.url.host == _portal && path.endsWith('/arfe_certificado')) {
      expect(method, 'GET');
      return page(
        '{"adherido":true,"servicio":{"serviceName":"arfe_certificado"}}',
      );
    }
    if (request.url.host == _portal && path.endsWith('/autorizacion')) {
      return page('{"token":"sso-token","sign":"sso-sign"}');
    }
    if (path.endsWith('/default.aspx')) return redirect('selectAuthority.aspx');
    if (path.endsWith('/selectAuthority.aspx')) {
      return redirect('verCertificado.aspx');
    }
    if (path.endsWith('/verCertificado.aspx')) {
      if (method == 'POST') {
        expect(request.bodyFields['__EVENTTARGET'], '_ctl8');
        return page(_view);
      }
      return page(_view + (existing ? _alias : ''));
    }
    if (path.endsWith('/agregarCertificado.aspx')) {
      if (method == 'GET') return page(_view);
      expect(existing, isFalse);
      expect(request.body, contains('arcade.csr'));
      expect(request.body, contains('txtAliasCertificado'));
      uploads++;
      existing = true;
      issued = true;
      return redirect('verCertificado.aspx');
    }
    if (path.endsWith('/agregarNuevoCertificado.aspx')) {
      expect(existing, isTrue);
      expect(request.body, contains('arcade.csr'));
      uploads++;
      issued = true;
      return redirect('detalleCertificado.aspx');
    }
    if (path.endsWith('/detalleCertificado.aspx')) {
      if (method == 'POST') {
        final field = request.bodyFields;
        if (field.containsKey('cmdIngresar.x')) return page(_view);
        final name = field.keys.singleWhere((key) => key.endsWith('.x'));
        downloaded.add(name);
        if (name == 'new.x') return page(_pem);
        return page(_pem.replaceAll('NEWFIXTURE', 'OLDFIXTURE'));
      }
      return page(
        '$_view<input name="new" alt="Descargar">'
        '${issued ? '<input name="old" alt="Descargar">' : ''}',
      );
    }
    fail('Unexpected portal request: $method $path');
  }
}

class _NoBulkKeychain extends FlutterSecureStorage {
  const _NoBulkKeychain();

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw PlatformException(code: 'Unexpected security result code');
}

final class _RecoveryCrypto implements CertificateCrypto {
  @override
  Future<ArcaCertificateStatus?> validate({
    required String key,
    required String csr,
    required String pem,
    required String authority,
    required String? expectedCuit,
    required String passphrase,
  }) async => (
    cuit: pem == 'correct-profile' ? _cuit : '20100000017',
    expiresAt: DateTime.utc(2030),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
