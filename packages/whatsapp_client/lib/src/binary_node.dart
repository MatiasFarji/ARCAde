// WhatsApp node format adapted from whatsmeow/binary. MPL-2.0.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'node_tokens.dart';

final class WaNode {
  const WaNode(
    this.tag, {
    this.attributes = const {},
    this.data,
    this.children = const [],
  });

  final String tag;
  final Map<String, String> attributes;
  final Uint8List? data;
  final List<WaNode> children;

  WaNode? child(String tag) =>
      children.where((node) => node.tag == tag).firstOrNull;

  static WaNode decode(Uint8List frame) {
    if (frame.isEmpty) throw const FormatException('Trama WhatsApp vacía.');
    final payload = Uint8List.sublistView(frame, 1);
    final decoded = frame.first & 2 == 0 ? payload : _inflate(payload);
    final reader = _NodeReader(decoded);
    final node = reader.node(0);
    if (reader.offset != decoded.length) {
      throw const FormatException('La trama WhatsApp tiene datos adicionales.');
    }
    return node;
  }

  Uint8List encode() {
    final out = BytesBuilder(copy: false)..addByte(0);

    void length(int tag, int value, int width) {
      out.addByte(tag);
      for (var shift = (width - 1) * 8; shift >= 0; shift -= 8) {
        out.addByte((value >> shift) & 255);
      }
    }

    void list(int count) {
      if (count == 0) {
        out.addByte(0);
      } else if (count <= 255) {
        length(248, count, 1);
      } else if (count <= 65535) {
        length(249, count, 2);
      } else {
        throw ArgumentError('La lista WhatsApp es demasiado grande.');
      }
    }

    void binary(List<int> bytes) {
      if (bytes.length <= 255) {
        length(252, bytes.length, 1);
      } else {
        length(254, bytes.length, 4);
      }
      out.add(bytes);
    }

    void string(String value) {
      final token = singleTokens.indexOf(value);
      if (token > 0) {
        out.addByte(token);
      } else {
        binary(utf8.encode(value));
      }
    }

    void attribute(String key, String value) {
      if (const {'to', 'from', 'jid', 'peer_recipient_pn'}.contains(key) &&
          value.contains('@')) {
        final delimiter = value.lastIndexOf('@');
        final user = value.substring(0, delimiter);
        final server = value.substring(delimiter + 1);
        final parts = user.split(':');
        final device = parts.length == 2 ? int.tryParse(parts.last) : null;
        final domain = switch (server) {
          's.whatsapp.net' => 0,
          'lid' => 1,
          'hosted' => 128,
          'hosted.lid' => 129,
          _ => null,
        };
        if (domain != null &&
            ((device != null && device > 0 && device <= 255) ||
                (device == null && domain >= 128))) {
          out.add([247, domain, device ?? 0]);
          string(parts.first);
        } else {
          out.addByte(250);
          string(user);
          string(server);
        }
      } else {
        string(value);
      }
    }

    void writeNode(WaNode node) {
      final hasContent = node.data != null || node.children.isNotEmpty;
      list(1 + 2 * node.attributes.length + (hasContent ? 1 : 0));
      string(node.tag);
      for (final entry in node.attributes.entries) {
        string(entry.key);
        attribute(entry.key, entry.value);
      }
      if (node.data case final bytes?) {
        binary(bytes);
      } else if (node.children.isNotEmpty) {
        list(node.children.length);
        for (final child in node.children) {
          writeNode(child);
        }
      }
    }

    writeNode(this);
    return out.takeBytes();
  }
}

Uint8List _inflate(Uint8List bytes) {
  final output = _BoundedInflate();
  ZLibDecoder().startChunkedConversion(output)
    ..add(bytes)
    ..close();
  return output.bytes.takeBytes();
}

final class _BoundedInflate implements Sink<List<int>> {
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > 1 << 24) {
      throw const FormatException(
        'La trama WhatsApp descomprimida es demasiado grande.',
      );
    }
    bytes.add(data);
  }

  @override
  void close() {}
}

final class _NodeReader {
  _NodeReader(this.bytes);

  final Uint8List bytes;
  int offset = 0;

  Uint8List read(int length) {
    if (length < 0 || offset + length > bytes.length) {
      throw const FormatException('Nodo WhatsApp incompleto.');
    }
    final value = Uint8List.sublistView(bytes, offset, offset + length);
    offset += length;
    return value;
  }

  int integer(int width) =>
      read(width).fold(0, (value, byte) => (value << 8) | byte);

  int listSize(int tag) => switch (tag) {
    0 => 0,
    248 => integer(1),
    249 => integer(2),
    _ => throw const FormatException('Lista WhatsApp inválida.'),
  };

  WaNode node(int depth) {
    if (depth > 64)
      throw const FormatException('Nodo WhatsApp demasiado anidado.');
    final count = listSize(integer(1));
    if (count == 0) throw const FormatException('Nodo WhatsApp vacío.');
    final name = string();
    final attributes = <String, String>{};
    for (var i = 0; i < (count - 1) ~/ 2; i++) {
      final key = string();
      attributes[key] = string();
    }
    if (count.isOdd) return WaNode(name, attributes: attributes);
    final tag = integer(1);
    if (tag == 248 || tag == 249 || tag == 0) {
      final count = listSize(tag);
      return WaNode(
        name,
        attributes: attributes,
        children: [for (var i = 0; i < count; i++) node(depth + 1)],
      );
    }
    final data = binary(tag);
    return WaNode(name, attributes: attributes, data: data);
  }

  Uint8List binary(int tag) => read(switch (tag) {
    252 => integer(1),
    253 => integer(3) & 0xfffff,
    254 => integer(4),
    _ => throw const FormatException('Dato binario WhatsApp inválido.'),
  });

  String string([int depth = 0]) {
    if (depth > 8) throw const FormatException('Dirección WhatsApp inválida.');
    final tag = integer(1);
    switch (tag) {
      case 0:
        return '';
      case 236 || 237 || 238 || 239:
        return doubleTokens[tag - 236][integer(1)];
      case 250:
        final user = string(depth + 1);
        final server = string(depth + 1);
        return user.isEmpty ? server : '$user@$server';
      case 247:
        final domain = integer(1);
        final device = integer(1);
        final user = string(depth + 1);
        final server = switch (domain) {
          0 => 's.whatsapp.net',
          1 => 'lid',
          128 => 'hosted',
          129 => 'hosted.lid',
          _ => throw const FormatException(
            'Tipo de dispositivo WhatsApp desconocido.',
          ),
        };
        return device == 0 ? '$user@$server' : '$user:$device@$server';
      case 251 || 255:
        final size = integer(1);
        final digits = read(size & 127);
        final codeUnits = <int>[
          for (final byte in digits) ...[byte >> 4, byte & 15],
        ];
        if (size & 128 != 0 && codeUnits.isNotEmpty) codeUnits.removeLast();
        const hex = '0123456789ABCDEF';
        const nibble = '0123456789-.';
        final alphabet = tag == 251 ? hex : nibble;
        if (codeUnits.any((value) => value >= alphabet.length)) {
          throw const FormatException('Número WhatsApp inválido.');
        }
        return codeUnits.map((value) => alphabet[value]).join();
      case 252 || 253 || 254:
        return utf8.decode(binary(tag));
      default:
        if (tag < singleTokens.length) return singleTokens[tag];
        throw const FormatException('Token WhatsApp desconocido.');
    }
  }
}
