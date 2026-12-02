import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../diagnostic_http_client.dart';
import '../workspace.dart';
import '../workspace_profiles.dart';
import '../storage/csv_schema.dart';
import '../storage/catalog_record.dart';
import '../storage/catalog_sync.dart';
import '../storage/issued_invoice_row.dart';
import '../storage/invoice_record.dart';
import 'google_oauth_client.dart';

part 'google_private_records.dart';
part 'google_profiles.dart';

const _folderType = 'application/vnd.google-apps.folder';
const _fileFields =
    'id,mimeType,trashed,parents,appProperties,capabilities(canEdit)';

final class DriveIdentity {
  const DriveIdentity(this.id, this.label);
  final String id;
  final String label;
}

final class GoogleDrive {
  GoogleDrive(this.httpClient, this._token, {this.trace});
  final http.Client httpClient;
  final String _token;
  final void Function(String)? trace;

  Future<DriveIdentity> identity() async {
    final data = await _drive('GET', '/about', {
      'fields': 'user(permissionId,emailAddress,displayName)',
    });
    final user = data['user'] as Map<String, dynamic>;
    return DriveIdentity(
      user['permissionId'] as String,
      (user['emailAddress'] ?? user['displayName'] ?? 'Cuenta de Google')
          as String,
    );
  }

  static const _whatsAppRole = 'whatsapp_pairing';

  Future<({String id, String? etag, String content})?> readWhatsAppBackup(
    String folder,
  ) async {
    final entry = await _certificateEntry(folder, _whatsAppRole);
    if (entry == null) return null;
    _requireFile(entry, 'application/json', parent: folder);
    final id = entry['id'] as String;
    final response = await _response(
      'GET',
      Uri.https('www.googleapis.com', '/drive/v3/files/$id', {'alt': 'media'}),
      whatsAppBackup: true,
    );
    return (
      id: id,
      etag: response.headers['etag'],
      content: utf8.decode(response.bodyBytes),
    );
  }

  Future<void> writeWhatsAppBackup(
    String folder,
    String content, {
    String? id,
    String? etag,
  }) => _uploadText(
    {
      'name': 'whatsapp.json',
      'mimeType': 'application/json',
      if (id == null) ...{
        'parents': [folder],
        'appProperties': {'arcade_role': _whatsAppRole},
      },
    },
    content,
    fileId: id,
    ifMatch: etag,
    whatsAppBackup: true,
  );

  Future<Uri> backupArcaCertificate(
    String rootFolder,
    String fingerprint,
    Map<String, String> files, {
    String space = 'appDataFolder',
  }) async {
    trace?.call('Drive: verificando respaldo versionado del certificado.');
    final certs = await _certificateFolder(
      rootFolder,
      'arca_certs',
      'certs',
      space,
    );
    final version = await _certificateFolder(
      certs,
      'arca_cert_$fingerprint',
      fingerprint,
      space,
    );
    final entries = files.entries.toList();
    final existingFiles = await Future.wait([
      for (final entry in entries)
        _certificateEntry(version, 'arca_file_${entry.key}', space: space),
    ]);
    for (final (index, entry) in entries.indexed) {
      final role = 'arca_file_${entry.key}';
      final bytes = utf8.encode(entry.value);
      final digest = sha256.convert(bytes).toString();
      final existing = existingFiles[index];
      if (existing != null) {
        if ((existing['appProperties'] as Map?)?['arcade_sha256'] != digest ||
            existing['md5Checksum'] != md5.convert(bytes).toString()) {
          throw const WorkspaceFailure(
            'Ya existe un respaldo de certificado con contenido distinto.',
          );
        }
        continue;
      }
      await _uploadText({
        'name': entry.key,
        'mimeType': 'text/plain',
        'parents': [version],
        'appProperties': {'arcade_role': role, 'arcade_sha256': digest},
      }, entry.value);
    }
    trace?.call('Drive: respaldo del certificado confirmado.');
    return Uri.https('drive.google.com', '/drive/folders/$version');
  }

  Future<bool> hasArcaCertificateBackupFolder(String rootFolder) async =>
      await _certificateEntry(rootFolder, 'arca_certs') != null;

  Future<bool> hasArcaCertificateBackup(String rootFolder) async {
    return !await arcaCertificateBackups(rootFolder).isEmpty;
  }

  Future<void> deleteArcaCertificateBackups(String rootFolder) async {
    final folders = <String>{};
    String? page;
    do {
      final result = await _drive('GET', '/files', {
        'q':
            "'$rootFolder' in parents and trashed = false and "
            "mimeType = '$_folderType' and "
            "appProperties has { key='arcade_role' and value='arca_certs' }",
        'spaces': 'appDataFolder',
        'fields': 'nextPageToken,incompleteSearch,files($_fileFields)',
        'pageSize': '100',
        'pageToken': ?page,
      });
      if (result['incompleteSearch'] == true) throw const GoogleUnavailable();
      for (final file
          in (result['files'] as List? ?? []).cast<Map<String, dynamic>>()) {
        _requireFile(file, _folderType, parent: rootFolder);
        if ((file['appProperties'] as Map?)?['arcade_role'] != 'arca_certs') {
          throw const WorkspaceFailure(
            'Drive devolvió una carpeta de certificados inválida.',
          );
        }
        folders.add(file['id'] as String);
      }
      page = result['nextPageToken'] as String?;
    } while (page != null);

    for (final folder in folders) {
      try {
        await _response(
          'DELETE',
          Uri.https('www.googleapis.com', '/drive/v3/files/$folder'),
        );
      } on WorkspaceFailure catch (error) {
        if (error.httpStatus != 404) rethrow;
      }
    }
  }

  Stream<Map<String, String>> arcaCertificateBackups(
    String rootFolder, {
    String space = 'appDataFolder',
    String? stopAtFingerprint,
  }) async* {
    final certs = await _certificateEntry(
      rootFolder,
      'arca_certs',
      space: space,
    );
    if (certs == null) return;
    _requireFile(certs, _folderType, parent: rootFolder);
    final certsId = certs['id'] as String;
    String? page;
    do {
      final result = await _drive('GET', '/files', {
        'q':
            "'$certsId' in parents and trashed = false and mimeType = '$_folderType'",
        'spaces': space,
        'orderBy': 'createdTime desc',
        'fields': 'nextPageToken,incompleteSearch,files(id,name,appProperties)',
        'pageSize': '100',
        'pageToken': ?page,
      });
      if (result['incompleteSearch'] == true) throw const GoogleUnavailable();
      for (final raw in (result['files'] as List? ?? [])) {
        final version = raw as Map<String, dynamic>;
        final fingerprint = version['name'] as String? ?? '';
        if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint) ||
            (version['appProperties'] as Map?)?['arcade_role'] !=
                'arca_cert_$fingerprint') {
          continue;
        }
        if (fingerprint == stopAtFingerprint) return;
        final files = await _downloadCertificateVersion(
          version['id'] as String,
          space,
        );
        if (files != null &&
            sha256.convert(utf8.encode(files['arcade.pem']!)).toString() ==
                fingerprint) {
          yield files;
        }
      }
      page = result['nextPageToken'] as String?;
    } while (page != null);
  }

  Future<Map<String, String>?> _downloadCertificateVersion(
    String folder,
    String space,
  ) async {
    final files = <String, String>{};
    for (final name in [
      'arcade.key',
      'arcade.csr',
      'arcade.pem',
      'passphrase.txt',
    ]) {
      final entry = await _certificateEntry(
        folder,
        'arca_file_$name',
        space: space,
      );
      if (entry == null || entry['mimeType'] != 'text/plain') return null;
      final size = int.tryParse(entry['size']?.toString() ?? '');
      if (size != null && size > 64000) return null;
      final id = entry['id'] as String;
      final response = await _response(
        'GET',
        Uri.https('www.googleapis.com', '/drive/v3/files/$id', {
          'alt': 'media',
        }),
        certificateDownload: true,
      );
      final bytes = response.bodyBytes;
      if (bytes.length > 64000 ||
          (entry['appProperties'] as Map?)?['arcade_sha256'] !=
              sha256.convert(bytes).toString()) {
        return null;
      }
      files[name] = utf8.decode(bytes);
    }
    return files;
  }

  Future<String> _certificateFolder(
    String parent,
    String role,
    String name,
    String space,
  ) async {
    final file =
        await _certificateEntry(parent, role, space: space) ??
        await _create(role, {
          'name': name,
          'mimeType': _folderType,
          'parents': [parent],
        });
    _requireFile(file, _folderType, parent: parent);
    return file['id'] as String;
  }

  Future<Map<String, dynamic>?> _certificateEntry(
    String parent,
    String role, {
    String space = 'appDataFolder',
  }) async {
    final result = await _drive('GET', '/files', {
      'q':
          "'$parent' in parents and trashed = false and "
          "appProperties has { key='arcade_role' and value='$role' }",
      'spaces': space,
      'fields': 'nextPageToken,files($_fileFields,md5Checksum,size)',
      'pageSize': '2',
    });
    final files = (result['files'] as List? ?? []).cast<Map<String, dynamic>>();
    if (files.length > 1 || result['nextPageToken'] != null) {
      throw const WorkspaceFailure(
        'Hay más de un respaldo de certificado para la misma versión en Drive.',
      );
    }
    return files.firstOrNull;
  }

  Future<List<({String path, bool folder})>> privateInventory() async {
    final entries = <String, Map<String, dynamic>>{};
    final pages = <String>{};
    String? page;
    do {
      final result = await _drive('GET', '/files', {
        'q': 'trashed = false',
        'spaces': 'appDataFolder',
        'fields':
            'nextPageToken,incompleteSearch,files(id,name,mimeType,parents)',
        'pageSize': '1000',
        'pageToken': ?page,
      });
      if (result['incompleteSearch'] == true) throw const GoogleUnavailable();
      for (final entry
          in (result['files'] as List).cast<Map<String, dynamic>>()) {
        entries[entry['id'] as String] = entry;
      }
      page = result['nextPageToken'] as String?;
      if (page != null && !pages.add(page)) throw const GoogleUnavailable();
    } while (page != null);

    final cachedPaths = <String, String>{};
    final visiting = <String>{};
    String pathFor(String id) {
      if (cachedPaths[id] case final known?) return known;
      final entry = entries[id]!;
      if (!visiting.add(id)) throw const GoogleUnavailable();
      final parent = (entry['parents'] as List?)?.firstOrNull;
      final prefix = entries.containsKey(parent)
          ? pathFor(parent as String)
          : '';
      visiting.remove(id);
      return cachedPaths[id] = '$prefix/${entry['name']}';
    }

    return [
      for (final entry in entries.entries)
        (
          path: pathFor(entry.key),
          folder: entry.value['mimeType'] == _folderType,
        ),
    ]..sort((a, b) => a.path.compareTo(b.path));
  }

  Future<String> _csvFolder(String folder) async {
    final root = await _drive('GET', '/files/$folder', {'fields': _fileFields});
    _requireFile(root, _folderType);
    final generation = (root['appProperties'] as Map?)?['csv_generation'];
    if (generation == null) return folder;
    if (generation is! String ||
        !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(generation)) {
      throw const WorkspaceFailure(
        'El respaldo activo de Drive tiene una referencia inválida.',
      );
    }
    final entry = await _drive('GET', '/files/$generation', {
      'fields': _fileFields,
    });
    _requireFile(entry, _folderType, parent: folder);
    return generation;
  }

  Future<void> importPrivateRecords(
    String folder,
    Map<String, List<List<String>>> tables,
  ) async {
    final before = await _csvFolder(folder);
    final lines = <String, List<List<String>>>{};
    final lineIds = <String>{};
    for (final row in tables['invoice_items']!) {
      if (row.first.isEmpty || !lineIds.add(row.first)) {
        throw const WorkspaceFailure(
          'El respaldo contiene renglones duplicados o sin UUID.',
        );
      }
      (lines[row[1]] ??= []).add(row);
    }
    final invoices = tables['invoices']!;
    final invoiceIds = invoices.map((row) => row.first).toSet();
    if (invoiceIds.length != invoices.length || invoiceIds.contains('')) {
      throw const WorkspaceFailure(
        'El respaldo contiene comprobantes duplicados o sin UUID.',
      );
    }
    if (!invoiceIds.containsAll(lines.keys)) {
      throw const WorkspaceFailure(
        'El respaldo contiene renglones sin comprobante.',
      );
    }
    final generation =
        (await _create('csv_generation', {
              'name': 'Respaldo importado',
              'mimeType': _folderType,
              'parents': [folder],
            }))['id']
            as String;
    for (final table in [...catalogTables, 'invoices']) {
      final (directory, _) = await _recordsForTable(generation, table);
      final written = <String, String>{};
      for (final row in tables[table]!) {
        final invoice = table == 'invoices';
        final key = invoice
            ? GooglePrivateRecords._recordKey(IssuedInvoiceRow(row))
            : sha256.convert(utf8.encode(row.first)).toString();
        if (written.containsKey(key)) {
          throw WorkspaceFailure('Identidad de registro duplicada en $table.');
        }
        final encoded = invoice
            ? encodeInvoiceRecord((invoice: row, items: lines[row.first] ?? []))
            : encodeCatalogRecord(table, row);
        if (invoice) decodeInvoiceRecord(encoded);
        final name = '${row.first}.json';
        written[key] = md5.convert(utf8.encode(encoded)).toString();
        await _uploadText({
          'name': invoice
              ? (invoiceRecordFile.hasMatch(name)
                    ? name
                    : '${const Uuid().v7()}.json')
              : _catalogName(table, row),
          'mimeType': 'application/json',
          'parents': [directory],
          'appProperties': {'arcade_role': 'record_$table', 'record_key': key},
        }, encoded);
      }
      final records = await _recordEntries(directory, table);
      if (records.length != written.length ||
          records.map((record) => record.key).toSet().length !=
              written.length ||
          records.any((record) => record.checksum != written[record.key])) {
        throw const WorkspaceFailure(
          'Drive no confirmó el contenido del respaldo.',
        );
      }
    }
    if (await _csvFolder(folder) != before) {
      throw const WorkspaceFailure(
        'Otro dispositivo cambió el respaldo activo. Volvé a intentar.',
      );
    }

    await _drive(
      'PATCH',
      '/files/$folder',
      {'fields': 'id'},
      body: {
        'appProperties': {'csv_generation': generation},
      },
    );
    trace?.call('Drive: respaldo privado importado y activado.');
  }

  Future<Map<String, dynamic>> _create(
    String role,
    Map<String, dynamic> metadata,
  ) => _drive(
    'POST',
    '/files',
    {'fields': _fileFields},
    body: {
      ...metadata,
      'appProperties': {
        ...?metadata['appProperties'] as Map<String, String>?,
        'arcade_role': role,
      },
    },
  );

  Future<void> _uploadText(
    Map<String, dynamic> metadata,
    String content, {
    bool verifyConflict = false,
    String? fileId,
    String? ifMatch,
    bool whatsAppBackup = false,
  }) async {
    final boundary = 'arcade_${const Uuid().v4()}';
    final response = await _response(
      fileId == null ? 'POST' : 'PATCH',
      Uri.https(
        'www.googleapis.com',
        '/upload/drive/v3/files${fileId == null ? '' : '/$fileId'}',
        {'uploadType': 'multipart', 'fields': 'id'},
      ),
      contentType: 'multipart/related; boundary=$boundary',
      acceptConflict: verifyConflict,
      ifMatch: ifMatch,
      whatsAppBackup: whatsAppBackup,
      body:
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'
          '${jsonEncode(metadata)}\r\n--$boundary\r\nContent-Type: ${metadata['mimeType']}; charset=UTF-8\r\n\r\n'
          '$content\r\n--$boundary--\r\n',
    );
    if (response.statusCode == 409) {
      final file = await _drive('GET', '/files/${metadata['id']}', {
        'fields': 'parents,trashed,md5Checksum',
      });
      if (file['trashed'] != false ||
          (file['parents'] as List?)?.singleOrNull !=
              (metadata['parents'] as List).single ||
          file['md5Checksum'] != md5.convert(utf8.encode(content)).toString()) {
        throw const WorkspaceFailure(
          'Drive devolvió un registro en conflicto.',
        );
      }
    }
  }

  void _requireFile(Map<String, dynamic> file, String mime, {String? parent}) {
    if (file['mimeType'] != mime ||
        file['trashed'] != false ||
        (file['capabilities'] as Map?)?['canEdit'] != true ||
        (parent != null &&
            !((file['parents'] as List?)?.contains(parent) ?? false))) {
      throw const WorkspaceFailure(
        'La carpeta o un archivo de ARCAde está en la papelera, fue movido o no se puede editar.',
      );
    }
  }

  Future<Map<String, dynamic>> _drive(
    String method,
    String path,
    Map<String, dynamic> query, {
    Object? body,
  }) => _request(
    method,
    Uri.https('www.googleapis.com', '/drive/v3$path', query),
    body: body == null ? null : jsonEncode(body),
  );

  Future<Map<String, dynamic>> _request(
    String method,
    Uri url, {
    String? body,
    String contentType = 'application/json; charset=UTF-8',
  }) async {
    final response = await _response(
      method,
      url,
      body: body,
      contentType: contentType,
    );
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<http.Response> _response(
    String method,
    Uri url, {
    String? body,
    String contentType = 'application/json; charset=UTF-8',
    bool acceptConflict = false,
    String? ifMatch,
    bool certificateDownload = false,
    bool whatsAppBackup = false,
  }) async {
    final request =
        (certificateDownload
              ? CertificateDownloadRequest(method, url)
              : whatsAppBackup
              ? WhatsAppBackupRequest(method, url)
              : http.Request(method, url))
          ..followRedirects = false;
    request.headers['Authorization'] = 'Bearer $_token';
    if (ifMatch != null) request.headers['If-Match'] = ifMatch;
    if (body != null) {
      request.headers['Content-Type'] = contentType;
      request.body = body;
    }
    final response = await (() async {
      return http.Response.fromStream(await httpClient.send(request));
    })().timeout(const Duration(seconds: 20));
    if (acceptConflict && response.statusCode == 409) return response;
    if (response.statusCode >= 500 || response.statusCode == 429) {
      throw const GoogleUnavailable();
    }
    if (response.statusCode == 401 ||
        response.statusCode == 403 ||
        response.statusCode == 404) {
      throw WorkspaceFailure(
        'Google no permite acceder a los datos de ARCAde. Revisá los permisos y la papelera antes de reconectar.',
        httpStatus: response.statusCode,
      );
    }
    if (whatsAppBackup && response.statusCode == 412) {
      throw const WorkspaceFailure(
        'Otro dispositivo cambió la vinculación de WhatsApp. Volvé a abrir el perfil.',
        httpStatus: 412,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw WorkspaceFailure(
        'Google no pudo completar la configuración de Drive.',
        httpStatus: response.statusCode,
      );
    }
    return response;
  }
}
