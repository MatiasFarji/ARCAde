// The WhatsApp frame format follows whatsmeow/socket/framesocket.go
// (Copyright (c) 2025 Tulir Asokan, MPL-2.0).

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

const whatsappSocketHeader = [0x57, 0x41, 6, 3];
const _lengthBytes = 3;
const _maxFrameSize = 1 << 24;

final class IncompleteFrameException extends FormatException {
  const IncompleteFrameException(
    this.receivedBytes,
    this.expectedBytes,
    this.closeCode,
  ) : super('El WebSocket terminó con una trama incompleta.');

  final int receivedBytes;
  final int expectedBytes;
  final int? closeCode;
}

/// Sends WhatsApp length-prefixed frames over a binary WebSocket.
final class FrameSocket {
  FrameSocket(this._socket) : frames = _decodeFrames(_socket);

  static Future<FrameSocket> connect() async => FrameSocket(
    await WebSocket.connect(
      'wss://web.whatsapp.com/ws/chat',
      headers: const {
        'Origin': 'https://web.whatsapp.com',
        'Cache-Control': 'no-cache',
        'Pragma': 'no-cache',
      },
    ),
  );

  final WebSocket _socket;
  final Stream<Uint8List> frames;
  bool _headerSent = false;

  void send(List<int> payload) {
    if (_socket.readyState != WebSocket.open) {
      throw StateError('El WebSocket está cerrado.');
    }
    if (payload.length >= _maxFrameSize) {
      throw ArgumentError('La trama excede el tamaño permitido.');
    }
    final headerSize = _headerSent ? 0 : whatsappSocketHeader.length;
    final length = payload.length;
    final frame = Uint8List(headerSize + _lengthBytes + length);
    if (!_headerSent) {
      frame.setAll(0, whatsappSocketHeader);
    }
    frame[headerSize] = length >> 16;
    frame[headerSize + 1] = (length >> 8) & 0xff;
    frame[headerSize + 2] = length & 0xff;
    frame.setAll(headerSize + _lengthBytes, payload);
    _socket.add(frame);
    _headerSent = true;
  }

  Future<void> close() async {
    await _socket.close();
  }

  static Stream<Uint8List> _decodeFrames(WebSocket socket) async* {
    final length = Uint8List(_lengthBytes);
    var lengthRead = 0;
    Uint8List? frame;
    var received = 0;
    await for (final message in socket) {
      if (message is! List<int>) {
        throw const FormatException('Se esperaba una trama binaria.');
      }
      var offset = 0;
      while (offset < message.length) {
        if (frame == null) {
          length[lengthRead++] = message[offset++];
          if (lengthRead != _lengthBytes) continue;
          frame = Uint8List((length[0] << 16) | (length[1] << 8) | length[2]);
        }
        final remaining = frame.length - received;
        final available = message.length - offset;
        final count = remaining < available ? remaining : available;
        frame.setRange(received, received + count, message, offset);
        received += count;
        offset += count;
        if (received == frame.length) {
          yield frame;
          frame = null;
          lengthRead = 0;
          received = 0;
        }
      }
    }
    if (lengthRead != 0) {
      throw IncompleteFrameException(
        frame == null ? lengthRead : received + _lengthBytes,
        frame == null ? _lengthBytes : frame.length + _lengthBytes,
        socket.closeCode,
      );
    }
  }
}
