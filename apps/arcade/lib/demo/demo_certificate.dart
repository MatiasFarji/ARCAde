import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

/// The distributed CA can only attest to demo certificates. Its key is public
/// and its trust anchor is used exclusively by the simulated ARCA workspace.
final class DemoCertificateAuthority {
  static const subjectCuit = '00000000000';

  Future<String> get authority => rootBundle.loadString('config/demo-ca.pem');

  Future<String> issue(String csr) async {
    final request = _Der.sequenceFields(_decodePem(csr)).first.children;
    final issuerKey = _Der.sequenceFields(
      _decodePem(await rootBundle.loadString('config/demo-ca-key.pem')),
    );
    final modulus = issuerKey[1].integer;
    final privateExponent = issuerKey[3].integer;
    final now = DateTime.now().toUtc();
    final algorithm = _Der.sequence([
      // sha256WithRSAEncryption
      [6, 9, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1, 11],
      [5, 0],
    ]);
    final root = _Der.sequenceFields(_decodePem(await authority))
        .first
        .children;
    final serial = Random.secure();
    final signed = _Der.sequence([
      _Der.encode(2, [1, for (var i = 0; i < 15; i++) serial.nextInt(256)]),
      algorithm,
      root[3].encoded, // Issuer DN of the self-signed root.
      _Der.sequence([
        _Der.time(now.subtract(const Duration(days: 1))),
        _Der.time(now.add(const Duration(days: 365))),
      ]),
      request[1].encoded, // CSR subject.
      request[2].encoded, // CSR subject public key.
    ]);
    final digest = [..._sha256DigestInfo, ...sha256.convert(signed).bytes];
    final size = (modulus.bitLength + 7) ~/ 8;
    final encodedMessage = [
      0,
      1,
      ...List.filled(size - digest.length - 3, 255),
      0,
      ...digest,
    ];
    var signature = _Der.asInteger(encodedMessage)
        .modPow(privateExponent, modulus);
    final bytes = List<int>.filled(size, 0);
    for (var i = size - 1; i >= 0; i--) {
      bytes[i] = (signature & BigInt.from(255)).toInt();
      signature >>= 8;
    }
    final encoded = base64Encode(
      _Der.sequence([
        signed,
        algorithm,
        _Der.encode(3, [0, ...bytes]),
      ]),
    );
    final lines = RegExp(r'.{1,64}')
        .allMatches(encoded)
        .map((match) => match[0]);
    return '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n-----END CERTIFICATE-----\n';
  }

  static const _sha256DigestInfo = [
    0x30,
    0x31,
    0x30,
    0x0d,
    0x06,
    0x09,
    0x60,
    0x86,
    0x48,
    0x01,
    0x65,
    0x03,
    0x04,
    0x02,
    0x01,
    0x05,
    0x00,
    0x04,
    0x20,
  ];

  static List<int> _decodePem(String value) =>
      base64Decode(value.replaceAll(RegExp(r'-----[^\r\n]+-----|\s'), ''));
}

final class _Der {
  const _Der(this.encoded, this.content);

  final List<int> encoded;
  final List<int> content;

  List<_Der> get children => _parse(content);
  BigInt get integer => asInteger(content);

  static List<_Der> sequenceFields(List<int> bytes) =>
      _parse(bytes).single.children;

  static List<_Der> _parse(List<int> bytes) {
    final fields = <_Der>[];
    var offset = 0;
    while (offset < bytes.length) {
      final start = offset++;
      var length = bytes[offset++];
      if (length >= 128) {
        final count = length & 127;
        length = 0;
        for (var i = 0; i < count; i++) {
          length = (length << 8) | bytes[offset++];
        }
      }
      final end = offset + length;
      fields.add(_Der(bytes.sublist(start, end), bytes.sublist(offset, end)));
      offset = end;
    }
    return fields;
  }

  static BigInt asInteger(List<int> bytes) => bytes.fold(
    BigInt.zero,
    (value, byte) => (value << 8) | BigInt.from(byte),
  );

  static List<int> encode(int tag, List<int> value) {
    final length = value.length;
    final lengths = <int>[];
    for (var remaining = length; remaining > 0; remaining >>= 8) {
      lengths.add(remaining & 255);
    }
    return [
      tag,
      if (length < 128)
        length
      else ...[
        128 | lengths.length,
        ...lengths.reversed,
      ],
      ...value,
    ];
  }

  static List<int> sequence(List<List<int>> fields) =>
      encode(0x30, [for (final field in fields) ...field]);

  static List<int> time(DateTime value) {
    final compact = value
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(RegExp(r'[-T:]'), '');
    return value.year >= 2050
        ? encode(0x18, ascii.encode('${compact}Z'))
        : encode(0x17, ascii.encode('${compact.substring(2)}Z'));
  }
}
