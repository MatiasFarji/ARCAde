// The media upload protocol follows whatsmeow/upload.go and mediaconn.go.
// Copyright (c) Tulir Asokan. MPL-2.0.

import 'dart:convert';
import 'dart:io';

import 'binary_node.dart';
import 'pdf_media.dart';

WaNode requestPdfMediaConnection(String id) => WaNode(
  'iq',
  attributes: {'id': id, 'to': 's.whatsapp.net', 'xmlns': 'w:m', 'type': 'set'},
  children: [WaNode('media_conn')],
);

Future<({String url, String directPath})> uploadEncryptedPdf(
  EncryptedPdf pdf,
  WaNode reply,
  String requestId, {
  HttpClient Function()? createClient,
}) async {
  final media = reply.child('media_conn');
  if (reply.tag != 'iq' ||
      reply.attributes['type'] != 'result' ||
      reply.attributes['from'] != 's.whatsapp.net' ||
      reply.attributes['id'] != requestId ||
      media == null) {
    throw const FormatException('WhatsApp rechazó la conexión de adjuntos.');
  }
  final auth = media.attributes['auth'];
  final host = media.child('host')?.attributes['hostname'];
  if (auth == null || auth.isEmpty || host == null || !_isMediaHost(host)) {
    throw const FormatException('La conexión de adjuntos es inválida.');
  }
  final token = base64Url.encode(pdf.encryptedSha256);
  final endpoint = Uri.https(host, '/mms/document/$token', {
    'auth': auth,
    'token': token,
  });
  final client = (createClient ?? HttpClient.new)();
  client.connectionTimeout = const Duration(seconds: 15);
  try {
    try {
      return await _upload(
        client,
        endpoint,
        pdf,
      ).timeout(const Duration(seconds: 45));
    } on SocketException {
      throw const HttpException('No se pudo conectar con WhatsApp.');
    } on HttpException {
      throw const HttpException('No se pudo cargar el adjunto a WhatsApp.');
    }
  } finally {
    client.close(force: true);
  }
}

bool _isMediaHost(String host) =>
    RegExp(r'^(?:[a-z0-9-]+\.)+(?:whatsapp\.net|whatsapp\.com)$')
        .hasMatch(host.toLowerCase());

Future<({String url, String directPath})> _upload(
  HttpClient client,
  Uri endpoint,
  EncryptedPdf pdf,
) async {
  final request = await client.postUrl(endpoint);
  request.followRedirects = false;
  request.contentLength = pdf.body.length;
  request.headers.set('Origin', 'https://web.whatsapp.com');
  request.headers.set('Referer', 'https://web.whatsapp.com/');
  request.headers.contentType = ContentType.binary;
  request.add(pdf.body);
  final response = await request.close();
  if (response.statusCode != HttpStatus.ok) {
    throw HttpException(
      'WhatsApp rechazó la carga del adjunto (HTTP ${response.statusCode}).',
    );
  }
  final json = await response.fold<List<int>>([], (body, chunk) {
    if (body.length + chunk.length > 65536) {
      throw const FormatException('La respuesta de adjuntos excede el límite.');
    }
    return body..addAll(chunk);
  });
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(json));
  } on FormatException {
    throw const FormatException('La respuesta de adjuntos es inválida.');
  }
  if (decoded is Map<String, dynamic> && decoded['url'] is String) {
    final url = decoded['url'] as String;
    final uri = Uri.tryParse(url);
    final path = decoded['direct_path'];
    if (uri != null &&
        uri.scheme == 'https' &&
        uri.userInfo.isEmpty &&
        _isMediaHost(uri.host) &&
        path is String &&
        path.startsWith('/') &&
        !path.startsWith('//')) {
      return (url: url, directPath: path);
    }
  }
  throw const FormatException('WhatsApp no devolvió el adjunto cargado.');
}
