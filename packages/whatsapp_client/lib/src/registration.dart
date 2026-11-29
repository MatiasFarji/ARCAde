// WhatsApp registration payload adapted from whatsmeow/store/clientpayload.go.
// Copyright (c) Tulir Asokan. MPL-2.0.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;
import 'package:cryptography/cryptography.dart' show SimpleKeyPair, X25519;
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart'
    show Curve, ECKeyPair, generateRegistrationId;
import 'package:protobuf/protobuf.dart';
import 'package:fixnum/fixnum.dart';

/// Private device material for an unlinked WhatsApp companion.
final class PendingRegistration {
  PendingRegistration._(
    this.noiseKey,
    this.identity,
    this.signedPreKey,
    this.registrationId,
    this.advSecret,
  );

  final SimpleKeyPair noiseKey;
  final ECKeyPair identity;
  final ECKeyPair signedPreKey;
  final int registrationId;
  final Uint8List advSecret;

  static Future<PendingRegistration> create() async {
    final random = Random.secure();
    return PendingRegistration._(
      await X25519().newKeyPair(),
      Curve.generateKeyPair(),
      Curve.generateKeyPair(),
      generateRegistrationId(true),
      Uint8List.fromList(List.generate(32, (_) => random.nextInt(256))),
    );
  }

  Uint8List payload() {
    final preKey = signedPreKey.publicKey.serialize();
    final signature = Curve.calculateSignature(identity.privateKey, preKey);
    final device = _message([
      (1, PbFieldType.OS, 'ARCAde'),
      (2, PbFieldType.OY, _version([0, 1, 0])),
      (3, PbFieldType.OU3, 0),
      (4, PbFieldType.OB, false),
    ]);
    final registration = _message([
      (
        1,
        PbFieldType.OY,
        (ByteData(4)..setUint32(0, registrationId)).buffer.asUint8List(),
      ),
      (2, PbFieldType.OY, [Curve.djbType]),
      (3, PbFieldType.OY, identity.publicKey.serialize().sublist(1)),
      (4, PbFieldType.OY, [0, 0, 1]),
      (5, PbFieldType.OY, preKey.sublist(1)),
      (6, PbFieldType.OY, signature),
      (7, PbFieldType.OY, md5.convert(ascii.encode(version.join('.'))).bytes),
      (8, PbFieldType.OY, device),
    ]);
    return _message([
      (3, PbFieldType.OB, false),
      ..._basePayload(),
      (19, PbFieldType.OY, registration),
      (33, PbFieldType.OB, false),
    ]);
  }
}

Uint8List loginPayload(int user, int device) => _message([
  (1, PbFieldType.OU6, Int64(user)),
  (3, PbFieldType.OB, true),
  ..._basePayload(),
  (18, PbFieldType.OU3, device),
  (24, PbFieldType.O3, 1),
  (33, PbFieldType.OB, true),
  (41, PbFieldType.OB, true),
]);

// Web protocol version of the upstream whatsmeow revision.
const version = [2, 3000, 1054751086];

List<(int, int, Object)> _basePayload() {
  final userAgent = _message([
    (1, PbFieldType.OU3, 14), // WEB
    (2, PbFieldType.OY, _version(version)),
    (3, PbFieldType.OS, '000'),
    (4, PbFieldType.OS, '000'),
    (5, PbFieldType.OS, '0.1'),
    (6, PbFieldType.OS, ''),
    (7, PbFieldType.OS, 'Desktop'),
    (8, PbFieldType.OS, '0.1'),
    (10, PbFieldType.OU3, 0), // RELEASE
    (11, PbFieldType.OS, 'es'),
    (12, PbFieldType.OS, 'AR'),
  ]);
  return [
    (5, PbFieldType.OY, userAgent),
    (6, PbFieldType.OY, _message([(4, PbFieldType.OU3, 0)])), // WEB_BROWSER
    (12, PbFieldType.OU3, 1), // WIFI_UNKNOWN
    (13, PbFieldType.OU3, 1), // USER_ACTIVATED
  ];
}

Uint8List _version(List<int> parts) => _message([
  for (final (index, part) in parts.indexed) (index + 1, PbFieldType.OU3, part),
]);

Uint8List _message(List<(int, int, Object)> fields) {
  final writer = CodedBufferWriter();
  for (final (number, type, value) in fields) {
    writer.writeField(number, type, value);
  }
  return writer.toBuffer();
}
