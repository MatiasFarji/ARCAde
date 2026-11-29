// Linked-device removal follows whatsmeow/client.go. MPL-2.0.

import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'binary_node.dart';
import 'frame_socket.dart';
import 'noise_session.dart';
import 'registration.dart';

Future<({NoiseSession session, String address})> openLinkedDeviceSession(
  String credentials, {
  void Function(FrameSocket socket)? onSocket,
}) async {
  final saved = jsonDecode(credentials);
  if (saved is! Map<String, dynamic> || saved['version'] != 1) {
    throw const FormatException(
      'La sesión guardada de WhatsApp no es compatible.',
    );
  }
  final address = saved['address'];
  final jid = address is String
      ? RegExp(r'^([0-9]{7,15}):([0-9]{1,3})@s\.whatsapp\.net$')
            .firstMatch(address)
      : null;
  final seed = saved['noisePrivate'];
  if (jid == null || seed is! String) {
    throw const FormatException(
      'Faltan las credenciales del dispositivo de WhatsApp.',
    );
  }
  final device = int.parse(jid[2]!);
  if (device == 0 || device > 255) {
    throw const FormatException(
      'El identificador de dispositivo no es válido.',
    );
  }
  final key = await X25519().newKeyPairFromSeed(base64.decode(seed));
  final socket = await FrameSocket.connect();
  try {
    onSocket?.call(socket);
    final session = await connectNoise(
      socket,
      staticKey: key,
      clientPayload: loginPayload(int.parse(jid[1]!), device),
    );
    return (session: session, address: address as String);
  } catch (_) {
    await socket.close();
    rethrow;
  }
}

/// Reconnects using stored companion credentials and removes that companion.
Future<void> unlinkWhatsAppDevice(
  String credentials, {
  void Function(String message)? trace,
}) async {
  trace?.call('Desvinculación: abriendo sesión guardada.');
  final (:session, :address) = await openLinkedDeviceSession(credentials);
  final incoming = StreamIterator(session.frames);
  try {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    Future<WaNode> next() async {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero ||
          !await incoming.moveNext().timeout(remaining)) {
        throw const FormatException('WhatsApp no confirmó la desvinculación.');
      }
      final node = WaNode.decode(incoming.current);
      if (node.tag == 'failure' || node.tag == 'stream:error') {
        throw const FormatException('WhatsApp rechazó la sesión guardada.');
      }
      return node;
    }

    while ((await next()).tag != 'success') {}
    trace?.call('Desvinculación: sesión restaurada, solicitando baja.');
    const id = 'arcade-unlink-1';
    const server = 's.whatsapp.net';
    await session.send(
      WaNode(
        'iq',
        attributes: {'to': server, 'xmlns': 'md', 'type': 'set', 'id': id},
        children: [
          WaNode(
            'remove-companion-device',
            attributes: {'jid': address, 'reason': 'user_initiated'},
          ),
        ],
      ).encode(),
    );
    while (true) {
      final reply = await next();
      if (reply.tag != 'iq' || reply.attributes['id'] != id) continue;
      if (reply.attributes['from'] != server ||
          reply.attributes['type'] != 'result') {
        throw const FormatException('WhatsApp rechazó la desvinculación.');
      }
      trace?.call('Desvinculación: baja confirmada por WhatsApp.');
      return;
    }
  } finally {
    await incoming.cancel();
    await session.close();
  }
}
