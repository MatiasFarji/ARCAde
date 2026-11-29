// The companion send flow follows whatsmeow/send.go, user.go and prekeys.go.
// Copyright (c) Tulir Asokan. MPL-2.0.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart';
import 'package:protobuf/protobuf.dart';

import 'binary_node.dart';
import 'linked_device.dart';
import 'noise_session.dart';
import 'pdf_media.dart';
import 'pdf_upload.dart';

const _server = 's.whatsapp.net';
final _random = Random.secure();

/// Sends an encrypted PDF and caption to a single WhatsApp account.
Future<void> sendWhatsAppPdf(
  String credentials, {
  required String phone,
  required String filename,
  required String caption,
  required Uint8List bytes,
  void Function(String stage)? trace,
}) async {
  if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phone)) {
    throw const FormatException(
      'El número de WhatsApp debe ser internacional.',
    );
  }
  final recipientPhone = '${phone.substring(1)}@$_server';
  final saved = jsonDecode(credentials);
  if (saved is! Map<String, dynamic> ||
      saved['identityPrivate'] is! String ||
      saved['account'] is! String ||
      saved['registrationId'] is! int) {
    throw const FormatException('La autorización de WhatsApp está incompleta.');
  }
  final identity = Curve.generateKeyPairFromPrivate(
    base64.decode(saved['identityPrivate'] as String),
  );
  final store = InMemorySignalProtocolStore(
    IdentityKeyPair(IdentityKey(identity.publicKey), identity.privateKey),
    saved['registrationId'] as int,
  );
  final account = base64.decode(saved['account'] as String);
  if (account.isEmpty) {
    throw const FormatException(
      'Falta la identidad del dispositivo de WhatsApp.',
    );
  }
  final pdf = await encryptPdf(bytes);
  trace?.call('Envío: conectando el dispositivo.');
  final (:session, :address) = await openLinkedDeviceSession(credentials);
  final wire = _DocumentConnection(session);
  try {
    final login = await wire.waitFor((node) => node.tag == 'success');
    await wire.iq('passive', 'set', WaNode('active'));

    final (ownPhoneUser, ownDevice, _) = _parseJid(address);
    final ownPhone = '$ownPhoneUser@$_server';
    trace?.call('Envío: consultando dispositivos y claves.');
    final knownOwnLid =
        _accountLid(login.attributes['lid']) ?? _accountLid(saved['lid']);
    final lids = await _lids(wire, {
      recipientPhone,
      if (knownOwnLid == null) ownPhone,
    });
    final recipient = lids[recipientPhone];
    if (recipient == null) {
      throw const FormatException('El número no está disponible en WhatsApp.');
    }
    final ownAccount = knownOwnLid ?? lids[ownPhone];
    if (ownAccount == null) {
      throw const FormatException('WhatsApp no devolvió la cuenta vinculada.');
    }
    final devices = await _devices(wire, {recipient, ownAccount});
    final recipientDevices = devices[recipient] ?? {};
    final ownDevices = devices[ownAccount] ?? {};
    final ownUser = _parseJid(ownAccount).$1;
    final targets = {...recipientDevices, ...ownDevices}
      ..removeWhere((target) {
        final (user, device, _) = _parseJid(target);
        return user == ownUser && device == ownDevice;
      });
    if (!recipientDevices.any(targets.contains)) {
      throw const FormatException(
        'No hay dispositivos destinatarios disponibles.',
      );
    }
    final bundles = await _bundles(wire, targets);
    trace?.call('Envío: cargando PDF cifrado.');
    final mediaId = _requestId();
    final media = await wire.exchange(requestPdfMediaConnection(mediaId), 'iq');
    final uploaded = await uploadEncryptedPdf(pdf, media, mediaId);
    final message = _documentMessage(
      pdf,
      uploaded.url,
      uploaded.directPath,
      filename,
      caption,
    );
    final deviceCopy = _message((writer) {
      writer.writeField(
        31,
        PbFieldType.OY,
        _message((writer) {
          writer.writeField(1, PbFieldType.OS, recipient);
          writer.writeField(2, PbFieldType.OY, message);
        }),
      );
    });
    final participants = <WaNode>[];
    for (final target in targets) {
      final (user, device, domain) = _parseJid(target);
      final signalAddress = SignalProtocolAddress(
        domain == _server ? user : '${user}_${_domainCode(domain)}',
        device,
      );
      await SessionBuilder.fromSignalStore(
        store,
        signalAddress,
      ).processPreKeyBundle(bundles[target]!);
      final plaintext = ownDevices.contains(target) ? deviceCopy : message;
      final padding = _random.nextInt(15) + 1;
      final padded = Uint8List(plaintext.length + padding)
        ..setAll(0, plaintext)
        ..fillRange(plaintext.length, plaintext.length + padding, padding);
      final cipher = await SessionCipher.fromStore(
        store,
        signalAddress,
      ).encrypt(padded);
      participants.add(
        WaNode(
          'to',
          attributes: {'jid': target},
          children: [
            WaNode(
              'enc',
              attributes: {'v': '2', 'type': 'pkmsg', 'mediatype': 'document'},
              data: cipher.serialize(),
            ),
          ],
        ),
      );
    }
    trace?.call('Envío: esperando confirmación de WhatsApp.');
    final ack = await wire.exchange(
      WaNode(
        'message',
        attributes: {
          'to': recipient,
          'peer_recipient_pn': recipientPhone,
          'id': _requestId().toUpperCase(),
          'type': 'media',
        },
        children: [
          WaNode('participants', children: participants),
          WaNode('device-identity', data: account),
        ],
      ),
      'ack',
    );
    if (ack.attributes['class'] != 'message' ||
        (ack.attributes['error'] != null && ack.attributes['error'] != '0') ||
        ack.attributes['type'] == 'error') {
      throw const FormatException('WhatsApp rechazó el mensaje.');
    }
    trace?.call('Envío: mensaje aceptado por WhatsApp.');
  } on Exception catch (error) {
    trace?.call('Envío: operación interrumpida (${error.runtimeType}).');
    rethrow;
  } finally {
    await wire.close();
  }
}

String? _accountLid(Object? jid) {
  if (jid is! String) return null;
  final match = RegExp(r'^([0-9]+)(?::[0-9]+)?@lid$').firstMatch(jid);
  return match == null ? null : '${match[1]}@lid';
}

Future<Map<String, String>> _lids(
  _DocumentConnection wire,
  Set<String> phones,
) async {
  final users = await _queryUsers(
    wire,
    phones,
    mode: 'full',
    context: 'background',
    query: WaNode('lid'),
  );
  return {
    for (final entry in users.entries)
      if (_accountLid(entry.value.child('lid')?.attributes['val'])
          case final lid?)
        entry.key: lid,
  };
}

Future<Map<String, WaNode>> _queryUsers(
  _DocumentConnection wire,
  Set<String> accounts, {
  required String mode,
  required String context,
  required WaNode query,
}) async {
  final reply = await wire.iq(
    'usync',
    'get',
    WaNode(
      'usync',
      attributes: {
        'sid': _requestId(),
        'mode': mode,
        'last': 'true',
        'index': '0',
        'context': context,
      },
      children: [
        WaNode('query', children: [query]),
        WaNode(
          'list',
          children: [
            for (final account in accounts)
              WaNode('user', attributes: {'jid': account}),
          ],
        ),
      ],
    ),
  );
  final list = reply.child('usync')?.child('list');
  if (list == null) {
    throw const FormatException(
      'WhatsApp devolvió una lista de cuentas inválida.',
    );
  }
  return {
    for (final node in list.children)
      if (node.tag == 'user' && accounts.contains(node.attributes['jid']))
        node.attributes['jid']!: node,
  };
}

Future<Map<String, Set<String>>> _devices(
  _DocumentConnection wire,
  Set<String> accounts,
) async {
  final users = await _queryUsers(
    wire,
    accounts,
    mode: 'query',
    context: 'message',
    query: WaNode('devices', attributes: {'version': '2'}),
  );
  final result = <String, Set<String>>{};
  for (final entry in users.entries) {
    final jid = entry.key;
    final node = entry.value;
    final (user, _, domain) = _parseJid(jid);
    final ids = result.putIfAbsent(jid, () => <String>{});
    for (final entry
        in node.child('devices')?.child('device-list')?.children ??
            <WaNode>[]) {
      if (entry.tag != 'device') continue;
      final id = int.tryParse(entry.attributes['id'] ?? '');
      if (id == null || id < 0 || id > 255) continue;
      final host = entry.attributes['is_hosted'] == 'true'
          ? 'hosted.lid'
          : domain;
      ids.add(id == 0 ? '$user@$host' : '$user:$id@$host');
    }
  }
  return result;
}

Future<Map<String, PreKeyBundle>> _bundles(
  _DocumentConnection wire,
  Set<String> targets,
) async {
  final reply = await wire.iq(
    'encrypt',
    'get',
    WaNode(
      'key',
      children: [
        for (final jid in targets)
          WaNode('user', attributes: {'jid': jid, 'reason': 'identity'}),
      ],
    ),
  );
  final bundles = <String, PreKeyBundle>{};
  for (final node in reply.child('list')?.children ?? <WaNode>[]) {
    final jid = node.attributes['jid'];
    if (node.tag != 'user' ||
        !targets.contains(jid) ||
        node.child('error') != null)
      continue;
    final (_, device, _) = _parseJid(jid!);
    final keys = node.child('keys') ?? node;
    final preKey = keys.child('key');
    final signed = keys.child('skey');
    bundles[jid] = PreKeyBundle(
      _integer(_keyData(node.child('registration'), 4)),
      device,
      preKey == null ? null : _integer(_keyData(preKey.child('id'), 3)),
      preKey == null
          ? null
          : DjbECPublicKey(_keyData(preKey.child('value'), 32)),
      _integer(_keyData(signed?.child('id'), 3)),
      DjbECPublicKey(_keyData(signed?.child('value'), 32)),
      _keyData(signed?.child('signature'), 64),
      IdentityKey(DjbECPublicKey(_keyData(keys.child('identity'), 32))),
    );
  }
  if (bundles.length != targets.length) {
    throw const FormatException(
      'WhatsApp no devolvió todas las claves de destino.',
    );
  }
  return bundles;
}

Uint8List _keyData(WaNode? node, int length) {
  final data = node?.data;
  if (data == null || data.length != length) {
    throw const FormatException('WhatsApp devolvió una clave inválida.');
  }
  return data;
}

int _integer(List<int> bytes) =>
    bytes.fold(0, (value, byte) => (value << 8) | byte);

(String, int, String) _parseJid(String jid) {
  final match = RegExp(
    r'^([0-9]+)(?::([0-9]+))?@(s\.whatsapp\.net|lid|hosted|hosted\.lid)$',
  ).firstMatch(jid);
  if (match == null)
    throw const FormatException('Dirección de WhatsApp inválida.');
  return (match[1]!, int.parse(match[2] ?? '0'), match[3]!);
}

int _domainCode(String domain) => switch (domain) {
  'lid' => 1,
  'hosted' => 128,
  'hosted.lid' => 129,
  _ => 0,
};

String _requestId() => List.generate(
  12,
  (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

Uint8List _message(void Function(CodedBufferWriter) build) {
  final writer = CodedBufferWriter();
  build(writer);
  return writer.toBuffer();
}

Uint8List _documentMessage(
  EncryptedPdf pdf,
  String url,
  String path,
  String filename,
  String caption,
) => _message((writer) {
  writer.writeField(
    7,
    PbFieldType.OY,
    _message((document) {
      document.writeField(1, PbFieldType.OS, url);
      document.writeField(2, PbFieldType.OS, 'application/pdf');
      document.writeField(4, PbFieldType.OY, pdf.fileSha256);
      document.writeField(5, PbFieldType.OU6, Int64(pdf.fileLength));
      document.writeField(7, PbFieldType.OY, pdf.mediaKey);
      document.writeField(8, PbFieldType.OS, filename);
      document.writeField(9, PbFieldType.OY, pdf.encryptedSha256);
      document.writeField(10, PbFieldType.OS, path);
      document.writeField(
        11,
        PbFieldType.O6,
        Int64(DateTime.now().millisecondsSinceEpoch ~/ 1000),
      );
      if (caption.isNotEmpty) document.writeField(20, PbFieldType.OS, caption);
    }),
  );
});

final class _DocumentConnection {
  _DocumentConnection(this.session) : incoming = StreamIterator(session.frames);

  final NoiseSession session;
  final StreamIterator<Uint8List> incoming;

  Future<WaNode> waitFor(bool Function(WaNode) matches) async {
    final deadline = Stopwatch()..start();
    const timeout = Duration(seconds: 20);
    while (true) {
      final remaining = timeout - deadline.elapsed;
      if (remaining <= Duration.zero ||
          !await incoming.moveNext().timeout(remaining)) {
        throw const FormatException(
          'WhatsApp cerró la sesión antes de confirmarla.',
        );
      }
      final node = WaNode.decode(incoming.current);
      if (node.tag == 'failure' || node.tag == 'stream:error') {
        throw const FormatException(
          'WhatsApp rechazó la sesión del dispositivo.',
        );
      }
      if (matches(node)) return node;
    }
  }

  Future<WaNode> exchange(WaNode request, String tag) async {
    await session.send(request.encode());
    return waitFor(
      (node) =>
          node.tag == tag && node.attributes['id'] == request.attributes['id'],
    );
  }

  Future<WaNode> iq(String namespace, String type, WaNode body) async {
    final reply = await exchange(
      WaNode(
        'iq',
        attributes: {
          'id': _requestId(),
          'to': _server,
          'type': type,
          'xmlns': namespace,
        },
        children: [body],
      ),
      'iq',
    );
    if (reply.attributes['from'] != _server ||
        reply.attributes['type'] != 'result') {
      throw const FormatException(
        'WhatsApp rechazó una consulta para el envío.',
      );
    }
    return reply;
  }

  Future<void> close() async {
    await incoming.cancel();
    await session.close();
  }
}
