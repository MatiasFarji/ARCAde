// The WhatsApp document envelope follows whatsmeow/upload.go and download.go
// (Copyright (c) Tulir Asokan, MPL-2.0).

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

typedef EncryptedPdf = ({
  Uint8List body,
  List<int> mediaKey,
  List<int> fileSha256,
  List<int> encryptedSha256,
  int fileLength,
});

/// Prepares the authenticated media body and metadata for a WhatsApp document.
Future<EncryptedPdf> encryptPdf(Uint8List bytes) async {
  if (bytes.length < 5 ||
      ascii.decode(bytes.take(5).toList(), allowInvalid: true) != '%PDF-') {
    throw const FormatException('El adjunto debe ser un PDF.');
  }
  final plaintext = Uint8List.fromList(bytes);
  final random = Random.secure();
  final mediaKey = List<int>.generate(32, (_) => random.nextInt(256));
  final derived = await Hkdf(hmac: Hmac.sha256(), outputLength: 112).deriveKey(
    secretKey: SecretKey(mediaKey),
    nonce: List<int>.filled(32, 0),
    info: utf8.encode('WhatsApp Document Keys'),
  );
  final keys = await derived.extractBytes();
  final iv = keys.sublist(0, 16);
  final macKey = SecretKey(keys.sublist(48, 80));
  final encrypted = await AesCbc.with256bits(
    macAlgorithm: MacAlgorithm.empty,
    paddingAlgorithm: PaddingAlgorithm.pkcs7,
  ).encrypt(plaintext, secretKey: SecretKey(keys.sublist(16, 48)), nonce: iv);
  final tag = await Hmac.sha256().calculateMac([
    ...iv,
    ...encrypted.cipherText,
  ], secretKey: macKey);
  final body = Uint8List.fromList([
    ...encrypted.cipherText,
    ...tag.bytes.take(10),
  ]);
  final sha256 = Sha256();
  return (
    body: body,
    mediaKey: mediaKey,
    fileSha256: (await sha256.hash(plaintext)).bytes,
    encryptedSha256: (await sha256.hash(body)).bytes,
    fileLength: plaintext.length,
  );
}
