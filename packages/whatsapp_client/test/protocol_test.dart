import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:test/test.dart';
import 'package:protobuf/protobuf.dart';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart'
    show Curve;
import 'package:whatsapp_client/src/frame_socket.dart';
import 'package:whatsapp_client/src/binary_node.dart';
import 'package:whatsapp_client/src/noise_session.dart';
import 'package:whatsapp_client/src/registration.dart';
import 'package:whatsapp_client/src/pdf_upload.dart';
import 'package:whatsapp_client/whatsapp_client.dart';

Future<(FrameSocket, WebSocket)> _connectedSockets() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final upgraded = Completer<WebSocket>();
  server.listen((request) async {
    upgraded.complete(await WebSocketTransformer.upgrade(request));
  });
  final socket = FrameSocket(
    await WebSocket.connect('ws://127.0.0.1:${server.port}/ws/chat'),
  );
  final peer = await upgraded.future;
  addTearDown(() async {
    await Future.wait([socket.close(), peer.close()]);
  });
  return (socket, peer);
}

void main() {
  test('requests media access and rejects mismatched or untrusted replies', () async {
    const id = 'pdf-upload';
    final request = requestPdfMediaConnection(id);
    expect(request.attributes['xmlns'], 'w:m');
    expect(request.child('media_conn'), isNotNull);

    final pdf = await encryptPdf(Uint8List.fromList(ascii.encode('%PDF-1.7')));
    for (final (replyId, hostname) in [
      ('wrong-id', 'mmg.whatsapp.net'),
      (id, 'mmg.whatsapp.net.example.org'),
    ]) {
      final reply = WaNode(
        'iq',
        attributes: {'id': replyId, 'type': 'result', 'from': 's.whatsapp.net'},
        children: [
          WaNode(
            'media_conn',
            attributes: {'auth': 'test'},
            children: [
              WaNode('host', attributes: {'hostname': hostname}),
            ],
          ),
        ],
      );
      await expectLater(
        uploadEncryptedPdf(
          pdf,
          reply,
          id,
          createClient: () {
            fail(
              'Invalid replies must be rejected before opening an HTTP client.',
            );
          },
        ),
        throwsFormatException,
      );
    }
  });

  test('preserves hosted LID device addresses in message stanzas', () {
    final message = WaNode(
      'message',
      attributes: {
        'to': '123456789@lid',
        'peer_recipient_pn': '12345678901@s.whatsapp.net',
      },
      children: [
        WaNode('to', attributes: {'jid': '123456789:4@hosted.lid'}),
        WaNode('to', attributes: {'jid': '123456789@hosted.lid'}),
      ],
    );
    final decoded = WaNode.decode(message.encode());
    expect(decoded.attributes, message.attributes);
    expect(decoded.children.map((node) => node.attributes['jid']), [
      '123456789:4@hosted.lid',
      '123456789@hosted.lid',
    ]);
  });

  test('sends the protocol header only on the first binary frame', () async {
    final (socket, peer) = await _connectedSockets();
    final received = peer.take(2).toList();
    socket.send([0xaa]);
    socket.send([0xbb, 0xcc]);

    expect(await received, [
      [0x57, 0x41, 6, 3, 0, 0, 1, 0xaa],
      [0, 0, 2, 0xbb, 0xcc],
    ]);
  });

  test(
    'reassembles fragmented frames and separates coalesced frames',
    () async {
      final (socket, peer) = await _connectedSockets();
      final received = socket.frames.take(2).toList();
      peer.add([0]);
      peer.add([0, 3, 1]);
      peer.add([2, 3, 0, 0, 2, 4, 5]);

      expect(await received, [
        [1, 2, 3],
        [4, 5],
      ]);
    },
  );

  test('rejects a truncated frame when its socket closes', () async {
    final (socket, peer) = await _connectedSockets();
    final received = expectLater(
      socket.frames,
      emitsError(
        isA<IncompleteFrameException>()
            .having((error) => error.receivedBytes, 'received bytes', 4)
            .having((error) => error.expectedBytes, 'expected bytes', 5)
            .having(
              (error) => error.closeCode,
              'WebSocket close code',
              WebSocketStatus.normalClosure,
            ),
      ),
    );
    peer.add([0, 0, 2, 1]);
    await peer.close(WebSocketStatus.normalClosure);
    await received;
  });

  test(
    'rejects a malformed server hello before sending the client payload',
    () async {
      final (socket, peer) = await _connectedSockets();
      final staticKey = await X25519().newKeyPair();
      final sent = <List<int>>[];
      final sentHello = Completer<void>();
      final subscription = peer.listen((frame) {
        sent.add(frame as List<int>);
        if (sent.length == 1) sentHello.complete();
      });
      addTearDown(subscription.cancel);
      final rejected = expectLater(
        connectNoise(socket, staticKey: staticKey, clientPayload: [0xaa]),
        throwsFormatException,
      );
      await sentHello.future;
      peer.add([0, 0, 2, 0x1a, 0]);
      await rejected;
      expect(sent, hasLength(1));
    },
  );

  test(
    'registration contains the matching identity and signed prekey',
    () async {
      final device = await PendingRegistration.create();
      final message = _protobufBytes(device.payload());
      final registration = _protobufBytes(message[19]!);

      expect(registration[1], hasLength(4));
      expect(registration[2], [5]);
      expect(registration[3], device.identity.publicKey.serialize().skip(1));
      expect(registration[4], [0, 0, 1]);
      expect(
        registration[5],
        device.signedPreKey.publicKey.serialize().skip(1),
      );
      expect(
        Curve.verifySignature(
          device.identity.publicKey,
          Uint8List.fromList([5, ...registration[5]!]),
          registration[6],
        ),
        isTrue,
      );
    },
  );

  test(
    'round-trips a compressed pairing stanza and preserves byte content',
    () {
      final stanza = WaNode(
        'iq',
        attributes: {'to': '5491111111111@s.whatsapp.net', 'id': 'pair-1'},
        children: [
          WaNode('ref', data: Uint8List.fromList([0, 255, 7])),
        ],
      );
      final plain = stanza.encode();
      final compressed = Uint8List.fromList([
        2,
        ...zlib.encode(plain.sublist(1)),
      ]);
      final decoded = WaNode.decode(compressed);
      expect(decoded.tag, stanza.tag);
      expect(decoded.attributes, stanza.attributes);
      expect(decoded.child('ref')?.data, [0, 255, 7]);
    },
  );

  test(
    'builds a document body with padding, a 10-byte MAC and both hashes',
    () async {
      final source = Uint8List.fromList(ascii.encode('%PDF-1.4\n%%EOF\n'));
      final result = await encryptPdf(source);

      expect(result.fileLength, source.length);
      expect(result.mediaKey, hasLength(32));
      expect(result.fileSha256, (await Sha256().hash(source)).bytes);
      expect(result.encryptedSha256, (await Sha256().hash(result.body)).bytes);

      final expanded = await Hkdf(hmac: Hmac.sha256(), outputLength: 112)
          .deriveKey(
            secretKey: SecretKey(result.mediaKey),
            nonce: List.filled(32, 0),
            info: ascii.encode('WhatsApp Document Keys'),
          );
      final keys = await expanded.extractBytes();
      final iv = keys.sublist(0, 16);
      final ciphertext = result.body.sublist(0, result.body.length - 10);
      final tag = await Hmac.sha256().calculateMac([
        ...iv,
        ...ciphertext,
      ], secretKey: SecretKey(keys.sublist(48, 80)));
      expect(result.body.sublist(ciphertext.length), tag.bytes.take(10));
      final plaintext =
          await AesCbc.with256bits(
            macAlgorithm: MacAlgorithm.empty,
            paddingAlgorithm: PaddingAlgorithm.pkcs7,
          ).decrypt(
            SecretBox(ciphertext, nonce: iv, mac: Mac.empty),
            secretKey: SecretKey(keys.sublist(16, 48)),
          );
      expect(plaintext, source);
    },
  );

  test('rejects an attachment without the PDF signature', () async {
    await expectLater(encryptPdf(Uint8List(8)), throwsFormatException);
  });
}

Map<int, Uint8List> _protobufBytes(Uint8List data) {
  final reader = CodedBufferReader(data);
  final fields = <int, Uint8List>{};
  while (!reader.isAtEnd()) {
    final tag = reader.readTag();
    if (tag & 7 == 2) {
      fields[tag >> 3] = reader.readBytes();
    } else {
      reader.skipField(tag);
    }
  }
  return fields;
}
