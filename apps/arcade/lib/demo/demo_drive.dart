import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import 'demo_storage.dart';

final class DemoDrive {
  DemoDrive(this.document);

  final DemoDocument document;

  static const _root = 'demo';
  static final _parent = RegExp(r"'([^']+)' in parents");
  static final _properties = RegExp(r"key='([^']+)' and value='([^']+)'");
  static final _fields = RegExp(r"(mimeType|name) = '([^']+)'");

  Future<http.StreamedResponse> respond(http.BaseRequest request) async {
    final uri = request.url;
    if (uri.path == '/drive/v3/about' && request.method == 'GET') {
      return demoJson({
        'user': {
          'permissionId': 'arcade-demo',
          'emailAddress': 'demo@example.invalid',
        },
      });
    }

    if (uri.path == '/drive/v3/files/generateIds' && request.method == 'GET') {
      final count = int.tryParse(uri.queryParameters['count'] ?? '');
      if (count == null || count < 1 || count > 1000) {
        return demoJson({}, status: 400);
      }
      return demoJson({
        'ids': [for (var i = 0; i < count; i++) const Uuid().v4()],
      });
    }

    final path = uri.pathSegments;
    final uploading = path.firstOrNull == 'upload';
    final route = uploading ? path.skip(1).toList() : path;
    if (route.length < 3 ||
        route.length > 4 ||
        route[0] != 'drive' ||
        route[1] != 'v3' ||
        route[2] != 'files') {
      return demoJson({}, status: 404);
    }
    final id = route.length == 4 ? route.last : null;
    final body = await request.finalize().bytesToString(utf8);
    final method = request.method;
    return document.access((values) {
      if (method == 'GET' && id == null) {
        final query = uri.queryParameters['q'] ?? '';
        final parent = _parent.firstMatch(query)?.group(1);
        final pageSize = int.tryParse(uri.queryParameters['pageSize'] ?? '');
        final offset =
            int.tryParse(uri.queryParameters['pageToken'] ?? '') ?? 0;
        final files = values.values
            .cast<Map<String, dynamic>>()
            .where((entry) {
              if (entry['trashed'] == true) return false;
              if (parent != null &&
                  !(entry['parents'] as List).contains(
                    parent == 'appDataFolder' ? _root : parent,
                  )) {
                return false;
              }
              return _fields
                      .allMatches(query)
                      .every((match) => entry[match[1]] == match[2]) &&
                  _properties
                      .allMatches(query)
                      .every(
                        (match) =>
                            (entry['appProperties'] as Map)[match[1]] ==
                            match[2],
                      );
            })
            .skip(offset)
            .toList();
        final limit = pageSize ?? files.length;
        return demoJson({
          'files': files.take(limit).map(_public).toList(),
          if (files.length > limit) 'nextPageToken': '${offset + limit}',
          'incompleteSearch': false,
        });
      }
      final current = values[id] as Map<String, dynamic>?;
      if (method == 'GET') {
        if (current == null) return demoJson({}, status: 404);
        if (uri.queryParameters['alt'] == 'media') {
          return demoResponse(
            current['content'] as String? ?? '',
            contentType: current['mimeType'] as String,
            etag: current['etag'] as String,
          );
        }
        return demoJson(_public(current));
      }
      if (method == 'DELETE') {
        if (current == null) return demoJson({}, status: 404);
        _remove(values, id!);
        return demoResponse('', status: 204);
      }
      if (method != 'POST' && method != 'PATCH') {
        return demoJson({}, status: 405);
      }
      if (method == 'PATCH' && current == null) {
        return demoJson({}, status: 404);
      }
      final ifMatch = request.headers['if-match'];
      if (ifMatch != null && current?['etag'] != ifMatch) {
        return demoJson({}, status: 412);
      }
      final parts = uploading
          ? body.split(
              '--${request.headers['content-type']!.split('boundary=').last}',
            )
          : const <String>[];
      String payload(String part) =>
          part.substring(part.indexOf('\r\n\r\n') + 4, part.length - 2);
      final metadata = jsonDecode(
        uploading ? payload(parts[1]) : body,
      ) as Map<String, dynamic>;
      final content = uploading
          ? payload(parts[2])
          : current?['content'] as String?;
      final fileId = id ?? metadata['id'] as String? ?? const Uuid().v4();
      if (method == 'POST' && values.containsKey(fileId)) {
        return demoJson({}, status: 409);
      }
      final parents =
          (metadata['parents'] as List? ??
                  current?['parents'] as List? ??
                  const [_root])
              .map((parent) => parent == 'appDataFolder' ? _root : parent)
              .toList();
      if (parents.any(
        (parent) => parent != _root && !values.containsKey(parent),
      )) {
        return demoJson({}, status: 404);
      }
      final entry = values[fileId] = <String, dynamic>{
        ...?current,
        ...metadata,
        'id': fileId,
        'parents': parents,
        'appProperties': {
          ...?current?['appProperties'] as Map?,
          ...?metadata['appProperties'] as Map?,
        },
        'trashed': metadata['trashed'] ?? current?['trashed'] ?? false,
        'capabilities': {'canEdit': true},
        'modifiedTime': DateTime.now().toUtc().toIso8601String(),
        'etag': '"${const Uuid().v4()}"',
        if (content != null) ...{
          'content': content,
          'size': '${utf8.encode(content).length}',
          'md5Checksum': md5.convert(utf8.encode(content)).toString(),
        },
      };
      return demoJson(_public(entry));
    }, write: method != 'GET');
  }

  static Map<String, dynamic> _public(Map<String, dynamic> entry) =>
      {
          ...entry,
          'parents': (entry['parents'] as List)
              .map((parent) => parent == _root ? 'appDataFolder' : parent)
              .toList(),
        }
        ..remove('content')
        ..remove('etag');

  static void _remove(Map<String, dynamic> entries, String id) {
    final children = entries.entries
        .where((entry) => (entry.value['parents'] as List).contains(id))
        .map((entry) => entry.key)
        .toList();
    for (final child in children) {
      _remove(entries, child);
    }
    entries.remove(id);
  }
}

http.StreamedResponse demoJson(Object value, {int status = 200}) =>
    demoResponse(
      jsonEncode(value),
      status: status,
      contentType: 'application/json',
    );

http.StreamedResponse demoResponse(
  String body, {
  int status = 200,
  String contentType = 'text/plain',
  String? etag,
}) => http.StreamedResponse(
  Stream.value(utf8.encode(body)),
  status,
  headers: {'content-type': '$contentType; charset=utf-8', 'etag': ?etag},
);
