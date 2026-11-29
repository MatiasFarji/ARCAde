// WhatsApp Noise handshake adapted from whatsmeow/handshake.go and socket/.
// Copyright (c) 2021, 2025 Tulir Asokan. MPL-2.0.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart'
    show Curve, DjbECPublicKey;
import 'package:protobuf/protobuf.dart';

import 'frame_socket.dart';

const _rootKey = [
  0x14,
  0x23,
  0x75,
  0x57,
  0x4d,
  0x0a,
  0x58,
  0x71,
  0x66,
  0xaa,
  0xe7,
  0x1e,
  0xbe,
  0x51,
  0x64,
  0x37,
  0xc4,
  0xa2,
  0x8b,
  0x73,
  0xe3,
  0x69,
  0x5c,
  0x6c,
  0xe1,
  0xf7,
  0xf9,
  0x54,
  0x5d,
  0xa8,
  0xee,
  0x6b,
];

final _gcm = AesGcm.with256bits();
final _sha = Sha256();
final _kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 64);

/// The responder key is authenticated against the WhatsApp Noise certificate
/// chain before a client registration or reconnection payload can be sent.
Future<NoiseSession> connectNoise(
  FrameSocket socket, {
  required SimpleKeyPair staticKey,
  required List<int> clientPayload,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final incoming = StreamIterator(socket.frames);
  try {
    final keys = await _negotiate(
      socket,
      incoming,
      staticKey,
      Uint8List.fromList(clientPayload),
    ).timeout(timeout);
    return NoiseSession._(socket, incoming, keys.$1, keys.$2);
  } catch (_) {
    await socket.close();
    await incoming.cancel();
    rethrow;
  }
}

Future<(SecretKey, SecretKey)> _negotiate(
  FrameSocket socket,
  StreamIterator<Uint8List> incoming,
  SimpleKeyPair staticKey,
  Uint8List clientPayload,
) async {
  final exchange = X25519();
  final ephemeral = await exchange.newKeyPair();
  final publicKey = await ephemeral.extractPublicKey();
  final transcript = _Transcript();
  await transcript.mixHash(whatsappSocketHeader);
  await transcript.mixHash(publicKey.bytes);
  socket.send(
    _encode({
      2: _encode({1: publicKey.bytes}),
    }),
  );

  if (!await incoming.moveNext()) {
    throw const FormatException('El servidor cerró el saludo de WhatsApp.');
  }
  final hello = _decode(_bytes(_decode(incoming.current), 3));
  final remoteEphemeral = _bytes(hello, 1, length: 32);
  final remotePublicKey = SimplePublicKey(
    remoteEphemeral,
    type: KeyPairType.x25519,
  );

  await transcript.mixHash(remoteEphemeral);
  await transcript.mixKey(
    await exchange.sharedSecretKey(
      keyPair: ephemeral,
      remotePublicKey: remotePublicKey,
    ),
  );
  final serverStatic = await transcript.open(_bytes(hello, 2));
  if (serverStatic.length != 32) {
    throw const FormatException('Clave del servidor de WhatsApp inválida.');
  }
  await transcript.mixKey(
    await exchange.sharedSecretKey(
      keyPair: ephemeral,
      remotePublicKey: SimplePublicKey(serverStatic, type: KeyPairType.x25519),
    ),
  );
  _verifyChain(await transcript.open(_bytes(hello, 3)), serverStatic);

  final encryptedPublic = await transcript.seal(
    (await staticKey.extractPublicKey()).bytes,
  );
  await transcript.mixKey(
    await exchange.sharedSecretKey(
      keyPair: staticKey,
      remotePublicKey: remotePublicKey,
    ),
  );
  socket.send(
    _encode({
      4: _encode({1: encryptedPublic, 2: await transcript.seal(clientPayload)}),
    }),
  );
  return transcript.split();
}

final class NoiseSession {
  NoiseSession._(this._socket, this._incoming, SecretKey write, SecretKey read)
    : _write = _Cipher(write),
      _read = _Cipher(read);

  final FrameSocket _socket;
  final StreamIterator<Uint8List> _incoming;
  final _Cipher _write;
  final _Cipher _read;
  Future<void> _writes = Future.value();
  late final Stream<Uint8List> frames = _readFrames();

  Future<void> send(List<int> frame) {
    final bytes = Uint8List.fromList(frame);
    return _writes = _writes.then((_) async {
      try {
        _socket.send(await _write.seal(bytes, const []));
      } catch (_) {
        await close();
        rethrow;
      }
    });
  }

  Stream<Uint8List> _readFrames() async* {
    try {
      while (await _incoming.moveNext()) {
        yield await _read.open(_incoming.current, const []);
      }
    } finally {
      await close();
    }
  }

  Future<void> close() async {
    await _socket.close();
    await _incoming.cancel();
  }
}

final class _Transcript {
  _Transcript()
    : _hash = ascii.encode('Noise_XX_25519_AESGCM_SHA256\x00\x00\x00\x00'),
      _salt = ascii.encode('Noise_XX_25519_AESGCM_SHA256\x00\x00\x00\x00');

  List<int> _hash;
  List<int> _salt;
  late _Cipher _cipher;

  Future<void> mixHash(List<int> data) async {
    _hash = (await _sha.hash([..._hash, ...data])).bytes;
  }

  Future<List<int>> _derive(SecretKey input) async {
    final result = await _kdf.deriveKey(secretKey: input, nonce: _salt);
    return result.extractBytes();
  }

  Future<void> mixKey(SecretKey input) async {
    final keys = await _derive(input);
    _salt = keys.sublist(0, 32);
    _cipher = _Cipher(SecretKey(keys.sublist(32)));
  }

  Future<Uint8List> seal(List<int> bytes) async {
    final encrypted = await _cipher.seal(bytes, _hash);
    await mixHash(encrypted);
    return encrypted;
  }

  Future<Uint8List> open(Uint8List encrypted) async {
    final value = await _cipher.open(encrypted, _hash);
    await mixHash(encrypted);
    return value;
  }

  Future<(SecretKey, SecretKey)> split() async {
    final keys = await _derive(SecretKey(const []));
    return (SecretKey(keys.sublist(0, 32)), SecretKey(keys.sublist(32)));
  }
}

final class _Cipher {
  _Cipher(this.key);

  final SecretKey key;
  int _counter = 0;

  Uint8List _nonce() {
    if (_counter > 0xffffffff) throw StateError('Contador Noise agotado.');
    return (ByteData(
      12,
    )..setUint32(8, _counter++, Endian.big)).buffer.asUint8List();
  }

  Future<Uint8List> seal(List<int> bytes, List<int> aad) async {
    final box = await _gcm.encrypt(
      bytes,
      secretKey: key,
      nonce: _nonce(),
      aad: aad,
    );
    return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
  }

  Future<Uint8List> open(Uint8List bytes, List<int> aad) async {
    if (bytes.length < 16) throw const FormatException('Trama Noise inválida.');
    final offset = bytes.length - 16;
    return Uint8List.fromList(
      await _gcm.decrypt(
        SecretBox(
          Uint8List.sublistView(bytes, 0, offset),
          nonce: _nonce(),
          mac: Mac(Uint8List.sublistView(bytes, offset)),
        ),
        secretKey: key,
        aad: aad,
      ),
    );
  }
}

void _verifyChain(Uint8List chain, Uint8List staticKey) {
  final certificates = _decode(chain);
  final intermediate = _verifyCertificate(_bytes(certificates, 2), _rootKey);
  final leaf = _verifyCertificate(
    _bytes(certificates, 1),
    _bytes(intermediate, 3, length: 32),
  );
  if (intermediate[2] != 0 ||
      intermediate[1] is! int ||
      leaf[2] != intermediate[1] ||
      !_bytes(
        leaf,
        3,
        length: 32,
      ).asMap().entries.every((byte) => staticKey[byte.key] == byte.value)) {
    throw const FormatException('Cadena de certificados Noise inválida.');
  }
}

Map<int, Object> _verifyCertificate(Uint8List bytes, List<int> signingKey) {
  final certificate = _decode(bytes);
  final details = _bytes(certificate, 1);
  if (!Curve.verifySignature(
    DjbECPublicKey(Uint8List.fromList(signingKey)),
    details,
    _bytes(certificate, 2, length: 64),
  )) {
    throw const FormatException('Firma del certificado Noise inválida.');
  }
  final fields = _decode(details);
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final start = fields[4];
  final end = fields[5];
  if (start is! int || end is! int || now < start || now > end) {
    throw const FormatException('Certificado Noise fuera de vigencia.');
  }
  return fields;
}

Uint8List _bytes(Map<int, Object> fields, int field, {int? length}) {
  final value = fields[field];
  if (value is! Uint8List || (length != null && value.length != length)) {
    throw const FormatException('Faltan campos del protocolo Noise.');
  }
  return value;
}

Uint8List _encode(Map<int, List<int>> fields) {
  final writer = CodedBufferWriter();
  fields.forEach(
    (number, value) => writer.writeField(number, PbFieldType.OY, value),
  );
  return writer.toBuffer();
}

Map<int, Object> _decode(Uint8List bytes) {
  final reader = CodedBufferReader(bytes);
  final fields = <int, Object>{};
  while (!reader.isAtEnd()) {
    final tag = reader.readTag();
    final number = tag >> 3;
    switch (tag & 7) {
      case 0:
        fields[number] = reader.readUint64().toInt();
      case 2:
        fields[number] = reader.readBytes();
      case 1 || 5:
        if (!reader.skipField(tag)) {
          throw const FormatException('Campo del protocolo incompleto.');
        }
      default:
        throw const FormatException('Campo del protocolo incompatible.');
    }
  }
  return fields;
}
