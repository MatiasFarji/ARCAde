import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'src/soap_client.dart';

const arcadeCertificateAlias = 'arcade';

/// Generates a 64-bit passphrase, rendered as 16 hexadecimal characters.
String newCertificatePassphrase() {
  final random = Random.secure();
  return List.generate(
    8,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

final class CertificateFiles {
  CertificateFiles(this.directory);

  final Directory directory;
  File get key => File(p.join(directory.path, 'arcade.key'));
  File get csr => File(p.join(directory.path, 'arcade.csr'));
  File get pem => File(p.join(directory.path, 'arcade.pem'));
}

final class OpenSslCertificateTools {
  const OpenSslCertificateTools({this.executable = 'openssl'});

  final String executable;
  static const _passEnv = 'ARCADE_OPENSSL_CERT_PASSWORD';

  Future<void> generate(
    CertificateFiles files,
    String cuit,
    String passphrase,
  ) async {
    if (!RegExp(r'^[0-9]{11}$').hasMatch(cuit)) {
      throw ArgumentError('Ingresá un CUIT de 11 dígitos.');
    }
    await _run([
      'genpkey',
      '-algorithm',
      'RSA',
      '-pkeyopt',
      'rsa_keygen_bits:2048',
      '-aes-256-cbc',
      '-pass',
      'env:$_passEnv',
      '-out',
      files.key.path,
    ], passphrase: passphrase);
    await _run([
      'req',
      '-new',
      '-key',
      files.key.path,
      '-passin',
      'env:$_passEnv',
      '-out',
      files.csr.path,
      '-subj',
      '/C=AR/O=ARCAde/CN=arcade/serialNumber=CUIT $cuit',
    ], passphrase: passphrase);
  }

  Future<bool> matches(CertificateFiles files, String pem) async {
    final candidate = File(p.join(files.directory.path, '.candidate.pem'));
    await candidate.writeAsString(pem);
    try {
      final issued = await _run([
        'x509',
        '-in',
        candidate.path,
        '-pubkey',
        '-noout',
      ]);
      final requested = await _run([
        'req',
        '-in',
        files.csr.path,
        '-pubkey',
        '-noout',
      ]);
      return issued.trim() == requested.trim();
    } on ArcaProtocolException {
      return false;
    } finally {
      await candidate.delete();
    }
  }

  /// Validates the production trust chain, validity dates and key material.
  Future<({String cuit, DateTime expiresAt})?> validate(
    CertificateFiles files,
    File authority,
    String? expectedCuit,
    String passphrase,
  ) async {
    if (await _tryRun(['verify', '-CAfile', authority.path, files.pem.path]) ==
        null) {
      return null;
    }
    final subject = await _tryRun([
      'x509',
      '-in',
      files.pem.path,
      '-noout',
      '-subject',
      '-nameopt',
      'RFC2253',
    ]);
    final identity = subject == null
        ? null
        : RegExp(
            r'(?:subject=\s*|,)(?:serialNumber|2\.5\.4\.5)=CUIT\s+([0-9]{11})(?:,|$)',
            caseSensitive: false,
          ).firstMatch(subject.trim())?[1];
    if (identity == null ||
        (expectedCuit != null && identity != expectedCuit) ||
        !RegExp(
          r'(?:subject=\s*|,)CN=arcade(?:,|$)',
          caseSensitive: false,
        ).hasMatch(subject!.trim())) {
      return null;
    }
    final certificateKey = await _tryRun([
      'x509',
      '-in',
      files.pem.path,
      '-pubkey',
      '-noout',
    ]);
    final privateKey = await _tryRun([
      'pkey',
      '-in',
      files.key.path,
      '-passin',
      'env:$_passEnv',
      '-pubout',
    ], passphrase: passphrase);
    final requestKey = await _tryRun([
      'req',
      '-in',
      files.csr.path,
      '-pubkey',
      '-noout',
    ]);
    if (certificateKey == null ||
        privateKey == null ||
        requestKey == null ||
        certificateKey.trim() != privateKey.trim() ||
        certificateKey.trim() != requestKey.trim()) {
      return null;
    }
    final expiration = await _tryRun([
      'x509',
      '-in',
      files.pem.path,
      '-noout',
      '-enddate',
    ]);
    final expiresAt = _parseExpiry(expiration ?? '');
    return expiresAt == null ? null : (cuit: identity, expiresAt: expiresAt);
  }

  Future<String> _run(List<String> arguments, {String? passphrase}) async {
    return await _tryRun(arguments, passphrase: passphrase) ??
        (throw const ArcaProtocolException(
          'OpenSSL no pudo preparar o verificar el certificado.',
        ));
  }

  Future<String?> _tryRun(List<String> arguments, {String? passphrase}) async {
    final ProcessResult result;
    try {
      result = await Process.run(
        executable,
        arguments,
        environment: {if (passphrase != null) _passEnv: passphrase},
        stdoutEncoding: utf8,
      );
    } on ProcessException {
      throw const ArcaProtocolException(
        'Se necesita OpenSSL para generar y verificar el certificado.',
      );
    }
    return result.exitCode == 0 ? result.stdout as String : null;
  }
}

DateTime? _parseExpiry(String value) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final match = RegExp(
    r'notAfter=([A-Z][a-z]{2})\s+(\d+) (\d+):(\d+):(\d+) (\d{4}) GMT',
  ).firstMatch(value);
  if (match == null) return null;
  final month = months.indexOf(match[1]!);
  if (month < 0) return null;
  int at(int index) => int.parse(match[index]!);
  return DateTime.utc(at(6), month + 1, at(2), at(3), at(4), at(5));
}
