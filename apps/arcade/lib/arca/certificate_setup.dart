import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:arca_client/arca_certificate.dart';
import 'package:arca_client/arca_client.dart';
import 'package:arca_client/arca_certificate_portal.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../workspace.dart';
import '../demo/demo_arca.dart';
import '../demo/demo_certificate.dart';
import 'certificate_crypto.dart';

final class ArcaCertificateSetup implements CmsSigner {
  ArcaCertificateSetup({
    required this.client,
    required this.secure,
    required this.accountRoot,
    this.backup,
    this.hasBackupFolder,
    this.download,
    this.trace,
    this.scopeId,
    this.demoAuthority,
    this.demoProfile,
    required CertificateCrypto crypto,
  }) : _tools = crypto;

  final http.Client client;
  final void Function(String)? trace;
  final FlutterSecureStorage secure;
  final Directory accountRoot;
  final Future<Uri> Function(String, Map<String, String>)? backup;
  final Stream<Map<String, String>> Function()? download;
  final Future<bool> Function()? hasBackupFolder;

  final String? scopeId;
  final DemoCertificateAuthority? demoAuthority;
  final String? demoProfile;

  String get _scope => 'arcade.arca.${scopeId ?? p.basename(accountRoot.path)}';
  String get _active => '$_scope.active';
  String get _backupPreference => '$_scope.backup-to-drive';
  Future<void> disableDriveBackup() =>
      secure.write(key: _backupPreference, value: 'false');
  Future<bool> get backupEnabled async =>
      await secure.read(key: _backupPreference) != 'false';
  String get _pointKey => '$_scope.arcade-point';
  String get _pending => '$_scope.pending-enrollment';
  String get _issuerKey => '$_scope.issuer';
  final CertificateCrypto _tools;

  Future<String?> get savedCuit async =>
      (await _read(_active))?.cuit ?? (await _read(_pending))?.cuit;

  Future<void> clearLocal({
    bool certificateOnly = false,
    bool preserveIssuerDetails = false,
  }) async {
    final keys = [
      _active,
      _pending,
      '$_scope.legacy-disabled',
      if (!certificateOnly) _pointKey,
      if (!certificateOnly && !preserveIssuerDetails) _issuerKey,
    ];

    for (final key in keys) {
      if (await secure.read(key: key) == null) continue;
      await secure.delete(key: key);
      if (await secure.read(key: key) != null) {
        throw const WorkspaceFailure(
          'No se pudo eliminar el certificado local de ARCA. Volvé a intentar.',
        );
      }
    }
  }

  @override
  Future<List<int>> sign(List<int> content) async {
    final material = await _read(_active);
    if (material == null || material.pem == null) {
      throw const WorkspaceFailure('Configurá el certificado de ARCA primero.');
    }
    return _tools.sign(
      material.key,
      material.pem!,
      material.passphrase,
      content,
    );
  }

  Future<ArcaCertificateStatus?> checkLocal() async {
    final active = await _read(_active);
    return active == null ? null : _validate(active);
  }

  Future<ArcaCertificateStatus?> check({
    String? expectedCuit,
    void Function(Future<void> Function())? deferLocalBackup,
  }) async {
    final pending = await _read(_pending);
    if (pending != null && pending.pem != null) {
      final status = await _validate(pending);
      if (status != null &&
          (expectedCuit == null || status.cuit == expectedCuit)) {
        await _publish(pending, status);
        return status;
      }
    }
    final active = await _read(_active);
    if (active != null) {
      final status = await _validate(active);
      if (status != null &&
          (expectedCuit == null || status.cuit == expectedCuit)) {
        Future<void> verifyBackup() async {
          if (hasBackupFolder != null && !await hasBackupFolder!()) return;
          trace?.call(
            'ARCA: certificado local válido, verificando respaldo en Drive.',
          );
          await _backup(active);
          trace?.call(
            'ARCA: certificado reutilizado. No se solicitaron nuevas autorizaciones de servicios.',
          );
        }

        if (!await backupEnabled) return status;
        if (deferLocalBackup == null) {
          await verifyBackup();
        } else {
          deferLocalBackup(verifyBackup);
        }
        return status;
      }
    }
    if (!await backupEnabled || download == null) return null;
    trace?.call('ARCA: buscando un certificado válido en Drive.');
    await for (final files in download!()) {
      final material = _CertificateMaterial.fromBackup(files);
      if (material == null) continue;
      final status = await _validate(material);
      if (status != null &&
          (expectedCuit == null || status.cuit == expectedCuit)) {
        await _write(_active, material.withCuit(status.cuit));
        trace?.call(
          'ARCA: certificado recuperado de Drive y guardado en el almacén seguro.',
        );
        return status;
      }
    }
    return null;
  }

  Future<ArcaCertificateStatus?> syncBackup({
    required String cuit,
    required ArcaCertificateStatus? current,
    required Stream<Map<String, String>> Function(String? fingerprint) versions,
    required bool Function() canAdopt,
    required Future<bool> Function(
      ArcaCertificateStatus status,
      Future<void> Function() store,
    )
    adopt,
  }) async {
    final active = await _read(_active);
    final local = active == null
        ? null
        : current != null && current.expiresAt.isAfter(DateTime.now())
        ? current
        : await _validate(active);
    final fingerprint = local != null && active?.pem != null
        ? sha256.convert(utf8.encode(active!.pem!)).toString()
        : null;
    await for (final files in versions(fingerprint)) {
      if (!canAdopt()) return null;
      final material = _CertificateMaterial.fromBackup(files);
      if (material == null) continue;
      final status = await _validate(material);
      if (status == null ||
          status.cuit != cuit ||
          (local != null && status.expiresAt.isBefore(local.expiresAt)))
        continue;
      if (!await adopt(
        status,
        () => _write(_active, material.withCuit(status.cuit)),
      ))
        return null;
      trace?.call('ARCA: certificado actualizado desde Drive.');
      return status;
    }
    return null;
  }

  Future<int?> configurePointOfSale(
    String cuit,
    String password,
    SelectArcaPointOfSale select,
  ) async {
    final certificate = await checkLocal();
    if (certificate?.cuit != cuit) {
      throw const WorkspaceFailure(
        'Usá el mismo CUIT que figura en el certificado de ARCAde.',
      );
    }
    if (demoAuthority != null) return _configureDemoPoint(cuit, select);
    final point = await ArcaCertificatePortal(
      client,
      trace: trace,
    ).configurePointOfSale(cuit: cuit, password: password, select: select);
    if (point != null) await _rememberPoint(cuit, point);
    return point;
  }

  Future<int?> _configureDemoPoint(
    String cuit,
    SelectArcaPointOfSale select,
  ) async {
    trace?.call('ARCA PVEL: consultando domicilios y actividades ficticios.');
    final selection = await select(
      const [(id: '1', label: 'Calle de Prueba 100, Ciudad Demo')],
      const [(id: '1', label: 'Servicios de demostración')],
    );
    if (selection == null) return null;
    final point = demoGeneralRegime(cuit) ? 2 : 1;
    trace?.call('ARCA PVEL: alta y verificación simuladas.');
    await _rememberPoint(cuit, point);
    return point;
  }

  Future<void> _rememberPoint(String cuit, int point) async {
    await secure.write(key: _pointKey, value: '$cuit/$point');
    trace?.call('ARCA PVEL: número de ARCAde guardado para emitir.');
  }

  Future<int?> verifiedPoint(String cuit) async {
    final saved = await secure.read(key: _pointKey);
    final prefix = '$cuit/';
    if (saved == null || !saved.startsWith(prefix)) return null;
    final point = int.tryParse(saved.substring(prefix.length));
    return point != null && point >= 1 && point <= 99998 ? point : null;
  }

  Future<IssuerDetails?> issuerDetails(String cuit) async {
    final saved = await secure.read(key: _issuerKey);
    if (saved == null) return null;
    final fields = jsonDecode(saved) as List<dynamic>;
    if (fields[0] != cuit) return null;
    return (
      activityStart: fields[1] as String,
      grossIncome: fields[2] as String,
    );
  }

  Future<void> editIssuerDetails(
    String cuit,
    ConfirmIssuerDetails confirm,
    RequestArcaPassword requestPassword,
  ) async {
    final saved = await issuerDetails(cuit);
    if (saved != null) {
      await _confirmIssuerDetails(cuit, confirm, saved);
      return;
    }
    if (demoAuthority != null) {
      await _confirmIssuerDetails(cuit, confirm, _demoDetails);
      return;
    }
    await requestPassword(cuit, (password) async {
      final List<ArcaIssuerTax> taxes;
      try {
        taxes = await ArcaCertificatePortal(
          client,
          trace: trace,
        ).issuerTaxes(cuit: cuit, password: password);
      } on ArcaProtocolException catch (error) {
        throw WorkspaceFailure(error.message);
      } on Exception {
        throw const WorkspaceFailure('No se pudo iniciar sesión en ARCA.');
      }
      await _confirmFromTaxes(cuit, confirm, taxes);
    });
  }

  Future<void> _confirmIssuerDetails(
    String cuit,
    ConfirmIssuerDetails confirm,
    IssuerDetails suggestion,
  ) async {
    final confirmed = await confirm(suggestion);
    if (confirmed == null) return;
    await secure.write(
      key: _issuerKey,
      value: jsonEncode([cuit, confirmed.activityStart, confirmed.grossIncome]),
    );
  }

  Future<void> _confirmFromTaxes(
    String cuit,
    ConfirmIssuerDetails confirm,
    List<ArcaIssuerTax> portalTaxes,
  ) async {
    final taxes = portalTaxes.isEmpty
        ? await _padronIssuerTaxes(cuit)
        : portalTaxes;
    final suggestion = _suggestIssuerDetails(taxes);
    await _confirmIssuerDetails(cuit, confirm, suggestion);
  }

  Future<List<ArcaIssuerTax>> _padronIssuerTaxes(String cuit) async {
    try {
      final wsaa = WsaaClient(
        ArcaSoapClient(
          httpClient: client,
          environment: ArcaEnvironment.production,
          trace: trace,
        ),
        this,
      );
      final person = (await ArcaPadronClient(wsaa, cuit).constancia(cuit))
          .requireChild('personaReturn');
      if (person.child('datosGenerales')?.fieldText('idPersona') != cuit) {
        throw const ArcaProtocolException(
          'Constancia sin identidad del emisor.',
        );
      }
      return [
        for (final section in ['datosMonotributo', 'datosRegimenGeneral'])
          if (person.child(section) case final data?)
            for (final tax in data.childElements)
              if (tax.name.local == 'impuesto')
                (
                  id: tax.fieldText('idImpuesto') ?? '',
                  period: tax.fieldText('periodo') ?? '',
                  description: tax.fieldText('descripcionImpuesto') ?? '',
                  active: tax.fieldText('estadoImpuesto') == 'AC',
                ),
      ];
    } on Exception catch (error) {
      trace?.call(
        'ARCA: datos fiscales del emisor no disponibles (${error.runtimeType}).',
      );
      return const [];
    }
  }

  IssuerDetails _suggestIssuerDetails(List<ArcaIssuerTax> taxes) {
    final period =
        taxes
            .where((tax) => tax.id == '20' && tax.active)
            .map((tax) => tax.period)
            .firstOrNull ??
        '';
    final validPeriod = RegExp(r'^[1-9][0-9]{3}(0[1-9]|1[0-2])$')
        .hasMatch(period);
    String? grossIncome;
    var simplifiedAgipListed = false;
    for (final tax in taxes) {
      final id = tax.id;
      final label = tax.description.toUpperCase();
      if (id == '5190') simplifiedAgipListed = true;
      if (!tax.active) continue;
      final isGrossIncome =
          id == '5190' ||
          label.contains('IIBB') ||
          label.contains('INGRESOS BRUTOS');
      if (!isGrossIncome) continue;
      final mapped = switch (label) {
        _ when id == '5190' || label.contains('SIMPLIFICADO') =>
          'Régimen Simplificado',
        _ when label.contains('CONVENIO MULTILATERAL') =>
          'Convenio Multilateral',
        _
            when label.contains('RÉGIMEN GENERAL') ||
                label.contains('REGIMEN GENERAL') ||
                label.contains('LOCAL') =>
          'Régimen General',
        _ => null,
      };
      if (mapped == 'Convenio Multilateral') {
        grossIncome = mapped;
        break;
      }
      grossIncome ??= mapped;
    }
    return (
      activityStart: validPeriod
          ? '01/${period.substring(4)}/${period.substring(0, 4)}'
          : '',
      grossIncome:
          grossIncome ??
          (simplifiedAgipListed && validPeriod ? 'Régimen Simplificado' : ''),
    );
  }

  static const _demoDetails = (
    activityStart: '01/01/2020',
    grossIncome: 'Régimen de demostración',
  );

  Future<Uri> enroll(
    String cuit,
    String password, {
    bool backupToDrive = true,
    SelectArcaPointOfSale? selectPointOfSale,
    ConfirmIssuerDetails? confirmIssuerDetails,
  }) async {
    if (!RegExp(r'^[0-9]{11}$').hasMatch(cuit) || password.isEmpty) {
      throw const WorkspaceFailure(
        'Ingresá un CUIT de 11 dígitos y la clave fiscal.',
      );
    }
    await secure.write(key: _backupPreference, value: backupToDrive.toString());
    if (demoAuthority case final authority?) {
      return _enrollDemo(
        cuit,
        authority,
        selectPointOfSale,
        confirmIssuerDetails,
      );
    }
    final onIssuerTaxes =
        confirmIssuerDetails == null || await issuerDetails(cuit) != null
        ? null
        : (List<ArcaIssuerTax> taxes) =>
              _confirmFromTaxes(cuit, confirmIssuerDetails, taxes);

    Future<Uri> finishWithCertificate(Uri folder) async {
      if (selectPointOfSale != null || onIssuerTaxes != null) {
        final point = await ArcaCertificatePortal(client, trace: trace)
            .configurePointOfSale(
              cuit: cuit,
              password: password,
              select: selectPointOfSale,
              authorizeServices: selectPointOfSale != null,
              onIssuerTaxes: onIssuerTaxes,
            );
        if (point != null) await _rememberPoint(cuit, point);
      }
      return folder;
    }

    trace?.call('ARCA: buscando un certificado recuperable antes del alta.');
    if (await check() case final existing?) {
      if (existing.cuit != cuit) {
        throw const WorkspaceFailure(
          'Usá el mismo CUIT que figura en el certificado de ARCAde.',
        );
      }
      return finishWithCertificate(await _backup((await _read(_active))!));
    }
    var material = await _read(_pending);
    if (material != null && material.cuit != cuit) {
      throw const WorkspaceFailure(
        'Hay un trámite pendiente para otro CUIT. Reintentá con ese CUIT.',
      );
    }
    if (material != null && material.pem != null) {
      final status = await _validate(material);
      if (status != null) {
        return finishWithCertificate(await _publish(material, status));
      }
      material = null;
    }

    final candidate = material;
    if (candidate == null) {
      final passphrase = newCertificatePassphrase();
      trace?.call('ARCA: generando clave cifrada y solicitud de certificado.');
      final generated = await _tools.generate(cuit, passphrase);
      material = _CertificateMaterial(
        cuit: cuit,
        key: generated.key,
        csr: generated.csr,
        passphrase: passphrase,
      );
    }

    final unsigned = material!;
    // Persist the key and CSR before the portal attempt so a lost response can be recovered.
    await _write(_pending, unsigned);
    trace?.call('ARCA: solicitud guardada en el almacenamiento seguro.');
    late final Uri folder;
    await ArcaCertificatePortal(client, trace: trace).issue(
      cuit: cuit,
      password: password,
      csr: unsigned.csr,
      matches: (certificate) => _tools.matches(unsigned.csr, certificate),
      resume: candidate != null,
      selectPointOfSale: selectPointOfSale,
      onIssuerTaxes: onIssuerTaxes,
      onPointOfSaleVerified: (point) => _rememberPoint(cuit, point),
      beforeServiceAuthorization: (pem) async {
        final signed = unsigned.withPem(pem);
        final status = await _validate(signed);
        if (status == null) {
          throw const WorkspaceFailure(
            'El certificado emitido no superó la validación de producción.',
          );
        }
        trace?.call(
          'ARCA: certificado emitido y validado. Preparando respaldo.',
        );
        await _write(_pending, signed);
        folder = await _publish(signed, status);
      },
    );
    return folder;
  }

  Future<Uri> _enrollDemo(
    String cuit,
    DemoCertificateAuthority authority,
    SelectArcaPointOfSale? select,
    ConfirmIssuerDetails? confirm,
  ) async {
    trace?.call(
      'ARCA: buscando un certificado demo recuperable antes del alta.',
    );
    final existing = await check(expectedCuit: cuit);
    late final Uri folder;
    if (existing != null) {
      folder = await _backup((await _read(_active))!);
    } else {
      final passphrase = newCertificatePassphrase();
      trace?.call(
        'ARCA: generando clave cifrada y solicitud de certificado demo.',
      );
      final generated = await _tools.generate(
        DemoCertificateAuthority.subjectCuit,
        passphrase,
      );
      final pending = _CertificateMaterial(
        cuit: cuit,
        key: generated.key,
        csr: generated.csr,
        passphrase: passphrase,
      );
      await _write(_pending, pending);
      trace?.call('ARCA portal: autenticación simulada aceptada.');
      trace?.call(
        'ARCA portal: acceso simulado a Administración de Certificados Digitales.',
      );
      trace?.call(
        'ARCA portal: enviando solicitud a la autoridad local de demostración.',
      );
      final signed = pending.withPem(await authority.issue(generated.csr));
      final status = await _validate(signed);
      if (status == null) {
        throw const WorkspaceFailure(
          'El certificado de demostración no superó la validación local.',
        );
      }
      trace?.call(
        'ARCA: certificado demo emitido y validado. Preparando respaldo.',
      );
      await _write(_pending, signed);
      folder = await _publish(signed, status);
    }
    if (confirm != null)
      await _confirmIssuerDetails(cuit, confirm, _demoDetails);
    if (select != null) await _configureDemoPoint(cuit, select);
    trace?.call('ARCA portal: autorización de WSFE y Padrón simulada.');
    return folder;
  }

  Future<Uri> _publish(
    _CertificateMaterial material,
    ArcaCertificateStatus status,
  ) async {
    final url = await _backup(material);
    await _write(_active, material.withCuit(status.cuit));
    await secure.delete(key: _pending);
    return url;
  }

  Future<Uri> _backup(_CertificateMaterial material) async {
    if (!await backupEnabled) return Uri(scheme: 'arcade-local', path: '/arca');
    return backup!(
      sha256.convert(utf8.encode(material.pem!)).toString(),
      _backupFiles(material),
    );
  }

  static Map<String, String> _backupFiles(_CertificateMaterial material) => {
    'arcade.key': material.key,
    'arcade.csr': material.csr,
    'arcade.pem': material.pem!,
    'passphrase.txt': '${material.passphrase}\n',
  };

  Future<Uint8List> exportCertificate() async {
    final material = await _read(_active);
    if (material == null || await _validate(material) == null) {
      throw const WorkspaceFailure(
        'No hay un certificado válido para descargar.',
      );
    }
    final archive = Archive();
    for (final entry in _backupFiles(material).entries) {
      archive.addFile(ArchiveFile.bytes(entry.key, utf8.encode(entry.value)));
    }
    return ZipEncoder().encodeBytes(archive);
  }

  Future<ArcaCertificateStatus?> _validate(
    _CertificateMaterial material,
  ) async {
    if (material.pem == null) return null;
    if (demoAuthority case final authority?) {
      final profile = demoProfile;
      if (profile == null ||
          (material.cuit != null && material.cuit != profile))
        return null;
      final verified = await _tools.validate(
        key: material.key,
        csr: material.csr,
        pem: material.pem!,
        authority: await authority.authority,
        expectedCuit: DemoCertificateAuthority.subjectCuit,
        passphrase: material.passphrase,
      );
      return verified == null
          ? null
          : (cuit: profile, expiresAt: verified.expiresAt);
    }
    return _tools.validate(
      key: material.key,
      csr: material.csr,
      pem: material.pem!,
      authority: await rootBundle.loadString('config/arca-production-ca.pem'),
      expectedCuit: material.cuit,
      passphrase: material.passphrase,
    );
  }

  Future<_CertificateMaterial?> _read(String key) async {
    try {
      final stored = await secure.read(key: key);
      if (stored == null) return null;
      final data = _decodeMaterial(stored);
      if (data
          case {
            'key': final String privateKey,
            'csr': final String csr,
            'passphrase': final String passphrase,
          }
          when privateKey.trim().isNotEmpty &&
              csr.trim().isNotEmpty &&
              passphrase.isNotEmpty &&
              (data['cuit'] == null || data['cuit'] is String) &&
              (data['pem'] == null || data['pem'] is String)) {
        return _CertificateMaterial(
          cuit: data['cuit'] as String?,
          key: privateKey,
          csr: csr,
          pem: data['pem'] as String?,
          passphrase: passphrase,
        );
      }
    } on FormatException {
      // A malformed local entry must not block recovery from Drive.
    }
    final entry = key == _pending
        ? 'solicitud pendiente'
        : 'certificado activo';
    trace?.call('ARCA: la entrada local de $entry tiene un formato inválido.');
    return null;
  }

  static const _compressedPrefix = 'gzip:';

  static Object? _decodeMaterial(String stored) => jsonDecode(
    stored.startsWith(_compressedPrefix)
        ? utf8.decode(
            gzip.decode(
              base64Decode(stored.substring(_compressedPrefix.length)),
            ),
          )
        : stored,
  );

  Future<void> _write(String key, _CertificateMaterial material) async {
    final json = jsonEncode({
      'cuit': material.cuit,
      'key': material.key,
      'csr': material.csr,
      'pem': material.pem,
      'passphrase': material.passphrase,
    });
    // Keep the PEM bundle compact in Linux Secret Service.
    final data = Platform.isLinux
        ? '$_compressedPrefix${base64Encode(gzip.encode(utf8.encode(json)))}'
        : json;
    final entry = key == _pending
        ? 'solicitud pendiente'
        : 'certificado activo';
    String? confirmed;
    final timer = Stopwatch()..start();
    trace?.call(
      'ARCA llavero: escribiendo $entry (${utf8.encode(data).length} bytes).',
    );
    var operation = 'escribir';
    try {
      await secure.write(key: key, value: data);
      trace?.call(
        'ARCA llavero: escritura respondió en ${timer.elapsedMilliseconds} ms.',
      );
      operation = 'leer';
      confirmed = await secure.read(key: key);
      trace?.call(
        'ARCA llavero: lectura en ${timer.elapsedMilliseconds} ms desde el inicio, '
        '${confirmed == null ? "ausente" : "${utf8.encode(confirmed).length} bytes"}.',
      );
    } on PlatformException catch (error) {
      final reason = switch (error.code) {
        'KeyringLocked' => 'llavero bloqueado',
        'InvalidKeyringData' => 'formato inválido en el llavero',
        'KeyringWriteFailed' => 'escritura rechazada por el llavero',
        _ => 'error del almacén seguro',
      };
      trace?.call('ARCA: error al $operation $entry ($reason).');
      throw WorkspaceFailure(
        'No se pudo guardar el certificado en el sistema: $reason.',
      );
    }
    if (confirmed != data) {
      if (confirmed != null) {
        var prefix = 0;
        while (prefix < data.length &&
            prefix < confirmed.length &&
            data.codeUnitAt(prefix) == confirmed.codeUnitAt(prefix)) {
          prefix++;
        }
        String shape;
        try {
          final decoded = _decodeMaterial(confirmed);
          shape = decoded is Map
              ? 'objeto de ${decoded.length} campos'
              : 'JSON sin objeto';
        } on FormatException {
          shape = 'JSON inválido';
        }
        trace?.call('ARCA llavero: $shape, prefijo común de $prefix unidades.');
      }
      final result = confirmed == null
          ? 'entrada ausente'
          : 'contenido distinto';
      trace?.call('ARCA: el llavero devolvió $result al confirmar $entry.');
      throw const WorkspaceFailure(
        'No se pudo confirmar el guardado en el almacén seguro del sistema.',
      );
    }
  }
}

final class _CertificateMaterial {
  const _CertificateMaterial({
    required this.cuit,
    required this.key,
    required this.csr,
    required this.passphrase,
    this.pem,
  });

  final String? cuit;
  final String key;
  final String csr;
  final String? pem;
  final String passphrase;

  static _CertificateMaterial? fromBackup(Map<String, String> files) {
    final passphrase = files['passphrase.txt']?.trim();
    final key = files['arcade.key'];
    final csr = files['arcade.csr'];
    final pem = files['arcade.pem'];
    if (passphrase == null ||
        !RegExp(r'^[a-f0-9]{16}$').hasMatch(passphrase) ||
        key == null ||
        csr == null ||
        pem == null) {
      return null;
    }
    return _CertificateMaterial(
      cuit: null,
      key: key,
      csr: csr,
      pem: pem,
      passphrase: passphrase,
    );
  }

  _CertificateMaterial withPem(String certificate) => _CertificateMaterial(
    cuit: cuit,
    key: key,
    csr: csr,
    passphrase: passphrase,
    pem: certificate,
  );

  _CertificateMaterial withCuit(String owner) => _CertificateMaterial(
    cuit: owner,
    key: key,
    csr: csr,
    passphrase: passphrase,
    pem: pem,
  );
}
