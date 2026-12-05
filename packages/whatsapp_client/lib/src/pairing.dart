// Companion pairing flow adapted from whatsmeow/pair.go and pair-code.go.
// Copyright (c) Tulir Asokan. MPL-2.0.
//
// QR rotation follows whatsmeow's qrchan.go (60 seconds for the first of
// six references, then 20 seconds each). In a live test the first reference
// worked after 65 seconds but failed at 140, while the sixth worked at 140
// in a separate session. The display schedule does not specify exact expiry.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart'
    show Curve, DjbECPublicKey;
import 'package:protobuf/protobuf.dart';

import 'binary_node.dart';
import 'frame_socket.dart';
import 'linked_device.dart';
import 'noise_session.dart';
import 'registration.dart';

/// The QR session ended before WhatsApp confirmed a scan.
final class WhatsAppQrExpired implements Exception {
  const WhatsAppQrExpired();
}

/// An interactive pairing attempt. Phone codes and QR payloads are temporary.
final class WhatsAppPairing {
  NoiseSession? _session;
  FrameSocket? _socket;
  bool _closed = false;

  Future<({String address, String credentials})> run({
    String? phone,
    required void Function(String challenge) onChallenge,
    void Function()? onQrExpired,
    void Function(String message)? trace,
  }) async {
    var stage = 'preparar dispositivo';
    void step(String value) {
      stage = value;
      trace?.call('Vinculación: $stage.');
    }

    trace?.call(
      phone == null
          ? 'Vinculación por QR iniciada.'
          : 'Vinculación por código iniciada.',
    );
    try {
      final registration = await PendingRegistration.create();
      if (_closed) throw StateError('Vinculación cancelada.');
      step('abrir WebSocket');
      final socket = _socket = await FrameSocket.connect().timeout(
        const Duration(seconds: 15),
      );
      if (_closed) throw StateError('Vinculación cancelada.');
      step('negociar Noise y verificar certificado');
      final session = _session = await connectNoise(
        socket,
        staticKey: registration.noiseKey,
        clientPayload: registration.payload(),
      );
      if (_closed) throw StateError('Vinculación cancelada.');
      step('esperar solicitud del servidor');
      final incoming = StreamIterator(session.frames);
      Timer? nextQr;
      Completer<WaNode>? qrExpiration;
      late final ({String address, String credentials, WaNode ack}) signed;
      try {
        var expires = DateTime.now().add(const Duration(seconds: 160));
        Future<WaNode> next({bool allowRestart = false}) async {
          final expiration = qrExpiration;
          final read = _readPairingNode(
            incoming,
            expires,
            awaitingQrScan: expiration != null,
          );
          final WaNode node;
          try {
            node = expiration == null
                ? await read
                : await Future.any([read, expiration.future]);
          } on IncompleteFrameException catch (error) {
            if (expiration == null || _closed) rethrow;
            trace?.call(
              'Vinculación: conexión QR interrumpida '
              '(${error.receivedBytes}/${error.expectedBytes} bytes, '
              'cierre ${error.closeCode ?? 'sin código'}).',
            );
            throw const WhatsAppQrExpired();
          }
          if (_isServerPing(node)) {
            await session.send(_reply(node).encode());
          }
          if (allowRestart && _requiresReconnect(node)) return node;
          if (node.tag == 'failure' || node.tag == 'stream:error') {
            final code = _pairingStatus(
              node.attributes['reason'] ?? node.attributes['code'],
            );
            trace?.call('Vinculación: WhatsApp cerró la sesión ($code).');
            throw const FormatException(
              'WhatsApp cerró la sesión de vinculación.',
            );
          }
          return node;
        }

        WaNode first;
        do {
          first = await next();
        } while (first.tag != 'iq' || first.child('pair-device') == null);
        _requireServer(first);
        await session.send(_reply(first).encode());
        trace?.call('Vinculación: solicitud inicial recibida y confirmada.');

        final noisePublic =
            (await registration.noiseKey.extractPublicKey()).bytes;
        final identityPublic = registration.identity.publicKey
            .serialize()
            .sublist(1);
        List<int> advSecret = registration.advSecret;
        _PhoneLink? code;
        if (phone == null) {
          final refs = first
              .child('pair-device')!
              .children
              .where(
                (node) => node.tag == 'ref' && node.data?.isNotEmpty == true,
              )
              .take(6)
              .map((node) => utf8.decode(node.data!))
              .toList();
          if (refs.isEmpty) {
            throw const FormatException('WhatsApp no devolvió un código QR.');
          }
          final firstLifetime = Duration(seconds: refs.length == 6 ? 60 : 20);
          expires = DateTime.now().add(
            firstLifetime + Duration(seconds: 20 * (refs.length - 1)),
          );
          var index = 0;
          final expiration = qrExpiration = Completer<WaNode>();
          void showQr() {
            if (_closed) return;
            onChallenge(
              'https://wa.me/settings/linked_devices#${refs[index]},'
              '${base64.encode(noisePublic)},${base64.encode(identityPublic)},'
              '${base64.encode(advSecret)},9',
            );
            final lifetime = index == 0
                ? firstLifetime
                : const Duration(seconds: 20);
            trace?.call(
              'Vinculación: QR disponible (${index + 1}/${refs.length}). '
              'Cambio previsto en ${lifetime.inSeconds} s.',
            );
            index++;
            nextQr = Timer(lifetime, () {
              if (_closed) return;
              if (index < refs.length) {
                showQr();
              } else {
                expiration.completeError(const WhatsAppQrExpired());
              }
            });
          }

          showQr();
        } else {
          final digits = phone.replaceAll(RegExp(r'[\s()+-]'), '');
          if (!RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(digits)) {
            throw const FormatException(
              'Ingresá un número en formato internacional.',
            );
          }
          step('solicitar código de vinculación');
          code = await _PhoneLink.create('$digits@s.whatsapp.net');
          await session.send(code.request(noisePublic).encode());
          WaNode result;
          do {
            result = await next();
          } while (result.tag != 'iq' ||
              result.attributes['id'] != _codeRequestId);
          _requireServer(result);
          if (result.attributes['type'] != 'result') {
            final status = _pairingStatus(
              result.child('error')?.attributes['code'],
            );
            trace?.call(
              'Vinculación: solicitud de código rechazada ($status).',
            );
            throw const FormatException(
              'WhatsApp rechazó el pedido de código.',
            );
          }
          final ref = result
              .child('link_code_companion_reg')
              ?.child('link_code_pairing_ref')
              ?.data;
          if (ref == null || ref.isEmpty) {
            throw const FormatException(
              'WhatsApp no devolvió una referencia de vinculación.',
            );
          }
          code.ref = ref;
          trace?.call('Vinculación: código recibido.');
          onChallenge('${code.code.substring(0, 4)}-${code.code.substring(4)}');
        }

        step('esperar confirmación desde el teléfono');
        var phoneFinished = false;
        while (true) {
          final node = await next();
          final notification = node.child('link_code_companion_reg');
          if (node.tag == 'notification' && notification != null) {
            if (code == null) {
              throw const FormatException(
                'No hay código de vinculación pendiente.',
              );
            }
            final from = node.attributes['from'];
            final id = node.attributes['id'];
            if (from == null || id == null) {
              throw const FormatException(
                'Notificación de WhatsApp incompleta.',
              );
            }
            await session.send(
              WaNode(
                'ack',
                attributes: {
                  'class': 'notification',
                  'to': from,
                  'id': id,
                  if (node.attributes['type'] case final type?) 'type': type,
                },
              ).encode(),
            );
            if (phoneFinished) continue;
            step('validar confirmación del código');
            final finished = await code.finish(
              notification,
              registration,
              identityPublic,
            );
            advSecret = finished.secret;
            phoneFinished = true;
            await session.send(finished.reply.encode());
            step('esperar identidad firmada por WhatsApp');
          } else if (node.tag == 'iq' && node.child('pair-success') != null) {
            nextQr?.cancel();
            if (qrExpiration != null) {
              expires = DateTime.now().add(const Duration(seconds: 20));
            }
            qrExpiration = null;
            _requireServer(node);
            step('validar identidad firmada y confirmar dispositivo');
            signed = await _signPairing(
              node.child('pair-success')!,
              registration,
              identityPublic,
              advSecret,
              trace: trace,
            );
            await session.send(_reply(node, children: [signed.ack]).encode());
            trace?.call('Vinculación: confirmación del dispositivo enviada.');
            step('esperar confirmación de inicio de sesión');
            while (true) {
              final reply = await next(allowRestart: true);
              if (reply.tag == 'success') {
                trace?.call(
                  'Vinculación: inicio de sesión confirmado por WhatsApp.',
                );
                return (
                  address: signed.address,
                  credentials: signed.credentials,
                );
              }
              if (_requiresReconnect(reply)) break;
            }
            break;
          }
        }
      } on WhatsAppQrExpired {
        nextQr?.cancel();
        if (!_closed) onQrExpired?.call();
        await session.close();
        rethrow;
      } finally {
        nextQr?.cancel();
        await incoming.cancel();
      }
      step('reconectar el dispositivo vinculado (código 515)');
      await session.close();
      if (_closed) throw StateError('Vinculación cancelada.');
      _session = null;
      final (session: restored, address: _) = await openLinkedDeviceSession(
        signed.credentials,
        onSocket: (socket) {
          if (_closed) throw StateError('Vinculación cancelada.');
          _socket = socket;
        },
      );
      if (_closed) throw StateError('Vinculación cancelada.');
      _session = restored;
      step('esperar confirmación de la sesión restaurada');
      final login = StreamIterator(restored.frames);
      try {
        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (true) {
          final node = await _readPairingNode(login, deadline);
          if (_isServerPing(node)) {
            await restored.send(_reply(node).encode());
          }
          if (node.tag == 'success') break;
          if (node.tag == 'failure' || node.tag == 'stream:error') {
            final code = _pairingStatus(
              node.attributes['reason'] ?? node.attributes['code'],
            );
            trace?.call(
              'Vinculación: WhatsApp rechazó el inicio de sesión ($code).',
            );
            throw const FormatException(
              'WhatsApp rechazó el inicio de sesión.',
            );
          }
        }
      } finally {
        await login.cancel();
      }
      trace?.call('Vinculación: inicio de sesión confirmado por WhatsApp.');
      return (address: signed.address, credentials: signed.credentials);
    } on WhatsAppQrExpired {
      rethrow;
    } catch (error) {
      if (!_closed)
        trace?.call('Vinculación: falló al $stage (${error.runtimeType}).');
      rethrow;
    } finally {
      await close();
    }
  }

  Future<void> close() async {
    _closed = true;
    if (_session case final session?) {
      await session.close();
    } else {
      await _socket?.close();
    }
  }
}

bool _requiresReconnect(WaNode node) =>
    node.tag == 'stream:error' && node.attributes['code'] == '515';

Future<WaNode> _readPairingNode(
  StreamIterator<Uint8List> incoming,
  DateTime deadline, {
  bool awaitingQrScan = false,
}) async {
  final remaining = deadline.difference(DateTime.now());
  Never expire() {
    if (awaitingQrScan) throw const WhatsAppQrExpired();
    throw TimeoutException('Venció el intento de vinculación.');
  }

  if (remaining <= Duration.zero) {
    expire();
  }
  if (!await incoming.moveNext().timeout(remaining, onTimeout: expire)) {
    if (awaitingQrScan) throw const WhatsAppQrExpired();
    throw const FormatException(
      'WhatsApp cerró la conexión antes de confirmarla.',
    );
  }
  return WaNode.decode(incoming.current);
}

String _pairingStatus(String? code) =>
    code != null && RegExp(r'^[0-9]{3}$').hasMatch(code)
    ? 'código $code'
    : 'sin código';

const _server = 's.whatsapp.net';
const _codeRequestId = 'arcade-code-1';

bool _isServerPing(WaNode node) =>
    node.tag == 'iq' &&
    node.attributes['from'] == _server &&
    node.attributes['type'] == 'get' &&
    (node.attributes['xmlns'] == 'w:p' ||
        node.attributes['xmlns'] == 'urn:xmpp:ping' ||
        node.child('ping') != null);

void _requireServer(WaNode node) {
  if (node.attributes['from'] != _server || node.attributes['id'] == null) {
    throw const FormatException('Respuesta de vinculación inválida.');
  }
}

WaNode _reply(WaNode request, {List<WaNode> children = const []}) => WaNode(
  'iq',
  attributes: {
    'to': _server,
    'type': 'result',
    if (request.attributes['id'] case final id?) 'id': id,
  },
  children: children,
);

Uint8List _randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
}

Uint8List _bytes(List<int> bytes) => Uint8List.fromList(bytes);

bool _equal(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  var mismatch = 0;
  for (var i = 0; i < left.length; i++) {
    mismatch |= left[i] ^ right[i];
  }
  return mismatch == 0;
}

final class _PhoneLink {
  _PhoneLink(this.jid, this.code, this.key, this.wrapped);
  final String jid;
  final String code;
  final SimpleKeyPair key;
  final Uint8List wrapped;
  late final Uint8List ref;

  static Future<_PhoneLink> create(String jid) async {
    const alphabet = '123456789ABCDEFGHJKLMNPQRSTVWXYZ';
    final random = Random.secure();
    final code = List.generate(8, (_) => alphabet[random.nextInt(32)]).join();
    final key = await X25519().newKeyPair();
    final salt = _randomBytes(32);
    final iv = _randomBytes(16);
    final encrypted = await _ctr(
      code,
      salt,
      iv,
      (await key.extractPublicKey()).bytes,
    );
    return _PhoneLink(jid, code, key, _bytes([...salt, ...iv, ...encrypted]));
  }

  static Future<List<int>> _ctr(
    String code,
    List<int> salt,
    List<int> iv,
    List<int> bytes,
  ) async {
    final key = await Pbkdf2.hmacSha256(
      iterations: 131072,
      bits: 256,
    ).deriveKey(secretKey: SecretKey(ascii.encode(code)), nonce: salt);
    final box = await AesCtr.with256bits(macAlgorithm: MacAlgorithm.empty)
        .encrypt(bytes, secretKey: key, nonce: iv);
    return box.cipherText;
  }

  WaNode request(List<int> noisePublic) =>
      _codeIq(_codeRequestId, 'companion_hello', [
        WaNode(
          'link_code_pairing_wrapped_companion_ephemeral_pub',
          data: wrapped,
        ),
        WaNode('companion_server_auth_key_pub', data: _bytes(noisePublic)),
        WaNode('companion_platform_id', data: _bytes(ascii.encode('1'))),
        WaNode(
          'companion_platform_display',
          data: _bytes(ascii.encode('Chrome (Linux)')),
        ),
        WaNode('link_code_pairing_nonce', data: _bytes([0])),
      ]);

  WaNode _codeIq(String id, String stage, List<WaNode> children) => WaNode(
    'iq',
    attributes: {'to': _server, 'type': 'set', 'xmlns': 'md', 'id': id},
    children: [
      WaNode(
        'link_code_companion_reg',
        attributes: {
          'jid': jid,
          'stage': stage,
          if (stage == 'companion_hello')
            'should_show_push_notification': 'false',
        },
        children: children,
      ),
    ],
  );

  Future<({List<int> secret, WaNode reply})> finish(
    WaNode node,
    PendingRegistration registration,
    List<int> identityPublic,
  ) async {
    final reference = node.child('link_code_pairing_ref')?.data;
    final primary = node
        .child('link_code_pairing_wrapped_primary_ephemeral_pub')
        ?.data;
    final primaryIdentity = node.child('primary_identity_pub')?.data;
    if (reference == null ||
        !_equal(reference, ref) ||
        primary == null ||
        primary.length < 80 ||
        primaryIdentity == null ||
        primaryIdentity.length != 32) {
      throw const FormatException(
        'La respuesta del código de WhatsApp es inválida.',
      );
    }
    final remoteKey = await _ctr(
      code,
      primary.sublist(0, 32),
      primary.sublist(32, 48),
      primary.sublist(48, 80),
    );
    final ephemeral = await X25519().sharedSecretKey(
      keyPair: key,
      remotePublicKey: SimplePublicKey(remoteKey, type: KeyPairType.x25519),
    );
    final salt = _randomBytes(32);
    final nonce = _randomBytes(12);
    final random = _randomBytes(32);
    final kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final bundleKey = await kdf.deriveKey(
      secretKey: ephemeral,
      nonce: salt,
      info: ascii.encode('link_code_pairing_key_bundle_encryption_key'),
    );
    final box = await AesGcm.with256bits().encrypt(
      [...identityPublic, ...primaryIdentity, ...random],
      secretKey: bundleKey,
      nonce: nonce,
    );
    final sharedIdentity = Curve.calculateAgreement(
      DjbECPublicKey(primaryIdentity),
      registration.identity.privateKey,
    );
    final secret = await kdf.deriveKey(
      secretKey: SecretKey([
        ...await ephemeral.extractBytes(),
        ...sharedIdentity,
        ...random,
      ]),
      nonce: List.filled(32, 0),
      info: ascii.encode('adv_secret'),
    );
    return (
      secret: await secret.extractBytes(),
      reply: _codeIq('arcade-code-2', 'companion_finish', [
        WaNode(
          'link_code_pairing_wrapped_key_bundle',
          data: _bytes([
            ...salt,
            ...nonce,
            ...box.cipherText,
            ...box.mac.bytes,
          ]),
        ),
        WaNode('companion_identity_public', data: _bytes(identityPublic)),
        WaNode('link_code_pairing_ref', data: ref),
      ]),
    );
  }
}

Future<({String address, String credentials, WaNode ack})> _signPairing(
  WaNode node,
  PendingRegistration registration,
  List<int> identity,
  List<int> advSecret, {
  void Function(String message)? trace,
}) async {
  final device = node.child('device');
  final address = device?.attributes['jid'];
  final payload = node.child('device-identity')?.data;
  if (address == null || address.isEmpty || payload == null) {
    throw const FormatException(
      'WhatsApp no confirmó la identidad del dispositivo.',
    );
  }
  trace?.call('Vinculación: identidad recibida, verificando integridad.');
  final envelope = _fields(payload);
  final signed = _field(envelope, 1);
  final signature = _field(envelope, 2, 32);
  final mac = await Hmac.sha256().calculateMac([
    if (envelope[3] == 1) ...[6, 5],
    ...signed,
  ], secretKey: SecretKey(advSecret));
  if (!_equal(signature, mac.bytes)) {
    throw const FormatException(
      'La firma de vinculación de WhatsApp es inválida.',
    );
  }
  trace?.call(
    'Vinculación: integridad verificada, comprobando firma de cuenta.',
  );
  final account = _fields(signed);
  final details = _field(account, 1);
  final detailsFields = _fields(details);
  final index = detailsFields[3];
  final key = _field(account, 2, 32);
  final accountSignature = _field(account, 3, 64);
  if (index is! int ||
      !Curve.verifySignature(
        DjbECPublicKey(key),
        _bytes([6, detailsFields[5] == 1 ? 5 : 0, ...details, ...identity]),
        accountSignature,
      )) {
    throw const FormatException(
      'La identidad firmada por WhatsApp es inválida.',
    );
  }
  trace?.call('Vinculación: firma de cuenta verificada.');
  final deviceSignature = Curve.calculateSignature(
    registration.identity.privateKey,
    _bytes([6, 1, ...details, ...identity, ...key]),
  );
  Uint8List writeIdentity({required bool includeAccountKey}) {
    final writer = CodedBufferWriter();
    writer.writeField(1, PbFieldType.OY, details);
    if (includeAccountKey) writer.writeField(2, PbFieldType.OY, key);
    writer.writeField(3, PbFieldType.OY, accountSignature);
    writer.writeField(4, PbFieldType.OY, deviceSignature);
    return writer.toBuffer();
  }

  final credentials = jsonEncode({
    'version': 1,
    'address': address,
    'lid': device?.attributes['lid'],
    'registrationId': registration.registrationId,
    'noisePrivate': base64.encode(
      await registration.noiseKey.extractPrivateKeyBytes(),
    ),
    'identityPrivate': base64.encode(
      registration.identity.privateKey.serialize(),
    ),
    'signedPreKeyPrivate': base64.encode(
      registration.signedPreKey.privateKey.serialize(),
    ),
    'advSecret': base64.encode(advSecret),
    'account': base64.encode(writeIdentity(includeAccountKey: true)),
  });
  return (
    address: address,
    credentials: credentials,
    ack: WaNode(
      'pair-device-sign',
      children: [
        WaNode(
          'device-identity',
          attributes: {'key-index': '$index'},
          data: writeIdentity(includeAccountKey: false),
        ),
      ],
    ),
  );
}

Map<int, Object> _fields(Uint8List bytes) {
  final reader = CodedBufferReader(bytes);
  final fields = <int, Object>{};
  while (!reader.isAtEnd()) {
    final tag = reader.readTag();
    switch (tag & 7) {
      case 0:
        fields[tag >> 3] = reader.readUint64().toInt();
      case 2:
        fields[tag >> 3] = reader.readBytes();
      default:
        if (!reader.skipField(tag)) {
          throw const FormatException('Mensaje de vinculación incompleto.');
        }
    }
  }
  return fields;
}

Uint8List _field(Map<int, Object> fields, int index, [int? size]) {
  final value = fields[index];
  if (value is! Uint8List || (size != null && value.length != size)) {
    throw const FormatException('Faltan datos de identidad de WhatsApp.');
  }
  return value;
}
