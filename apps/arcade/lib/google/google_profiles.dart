part of 'google_drive.dart';

typedef DriveProfile = ({String folder, String cuit, String verifier});

extension GoogleDriveProfiles on GoogleDrive {
  Future<({String id, String? etag, Map<String, dynamic> values})?>
  readConfiguration() async {
    final entry = await _certificateEntry(
      'appDataFolder',
      'arcade_configuration',
      space: 'appDataFolder',
    );
    if (entry == null) return null;
    _requireFile(entry, 'application/json');
    final id = entry['id'] as String;
    final response = await _response(
      'GET',
      Uri.https('www.googleapis.com', '/drive/v3/files/$id', {'alt': 'media'}),
    );
    final document = jsonDecode(utf8.decode(response.bodyBytes));
    if (document is! Map<String, dynamic> ||
        document['schemaVersion'] != 1 ||
        document['global'] is! Map<String, dynamic> ||
        document['projects'] is! Map<String, dynamic> ||
        !(document['projects'] as Map).values.every(
          (project) => project is Map<String, dynamic>,
        )) {
      throw const WorkspaceFailure(
        'La configuración de Drive tiene un formato incompatible.',
      );
    }
    return (id: id, etag: response.headers['etag'], values: document);
  }

  Future<void> writeConfiguration(
    String? id,
    Map<String, dynamic> document, {
    String? etag,
  }) => _uploadText(
    {
      'name': 'configuration.json',
      'mimeType': 'application/json',
      if (id == null) ...{
        'parents': ['appDataFolder'],
        'appProperties': {'arcade_role': 'arcade_configuration'},
      },
    },
    jsonEncode(document),
    fileId: id,
    ifMatch: etag,
  );

  Future<List<DriveProfile>> listProfiles() async {
    final profiles = <String, DriveProfile>{};
    String? page;
    do {
      final result = await _drive('GET', '/files', {
        'q':
            "trashed = false and mimeType = '$_folderType' and "
            "appProperties has { key='arcade_profile' and value='1' }",
        'spaces': 'appDataFolder',
        'fields': 'nextPageToken,files(name,$_fileFields)',
        'pageToken': ?page,
      });
      for (final entry
          in (result['files'] as List? ?? []).cast<Map<String, dynamic>>()) {
        _requireFile(entry, _folderType);
        final props = entry['appProperties'] as Map;
        final cuit = entry['name'] as String;
        final verifier = props['profile_verifier'];
        if (!isProfileCuit(cuit) ||
            verifier is! String ||
            profiles.containsKey(cuit)) {
          throw const WorkspaceFailure(
            'Hay perfiles de ARCAde incompatibles o duplicados en Drive.',
          );
        }
        profiles[cuit] = (
          folder: entry['id'] as String,
          cuit: cuit,
          verifier: verifier,
        );
      }
      page = result['nextPageToken'] as String?;
    } while (page != null);
    return profiles.values.toList()..sort((a, b) => a.cuit.compareTo(b.cuit));
  }

  Future<void> createIssuerProfile(String cuit, String verifier) async {
    if (!isProfileCuit(cuit)) throw ArgumentError.value(cuit, 'cuit');
    final props = <String, String>{
      'arcade_profile': '1',
      'profile_verifier': verifier,
    };
    await _create('issuer_profile', {
      'name': cuit,
      'mimeType': _folderType,
      'parents': ['appDataFolder'],
      'appProperties': props,
    });
  }

  Future<void> updateProfilePassword(
    DriveProfile profile,
    String verifier,
  ) async {
    await _drive(
      'PATCH',
      '/files/${profile.folder}',
      {'fields': 'id'},
      body: {
        'appProperties': {'profile_verifier': verifier},
      },
    );
  }

  Future<void> archiveProfile(DriveProfile profile) async {
    await _drive(
      'PATCH',
      '/files/${profile.folder}',
      {'fields': 'id'},
      body: {
        'appProperties': {
          'arcade_role': 'archived_profile',
          'arcade_profile': '0',
        },
      },
    );
  }

  Future<DriveProfile?> archivedProfile(String cuit) async {
    final result = await _drive('GET', '/files', {
      'q':
          "trashed = false and mimeType = '$_folderType' and name = '$cuit' "
          "and appProperties has { key='arcade_profile' and value='0' }",
      'spaces': 'appDataFolder',
      'fields': 'nextPageToken,files(name,$_fileFields)',
      'pageSize': '2',
    });
    final entries = (result['files'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    if (entries.isEmpty) return null;
    if (entries.length != 1 || result['nextPageToken'] != null) {
      throw const WorkspaceFailure(
        'Hay varios archivos archivados para ese CUIT/CUIL.',
      );
    }
    final entry = entries.single;
    _requireFile(entry, _folderType);
    final verifier = (entry['appProperties'] as Map)['profile_verifier'];
    if (verifier is! String) {
      throw const WorkspaceFailure(
        'Este perfil fue archivado sin conservar su verificador. La contraseña anterior no se puede comprobar.',
      );
    }
    return (folder: entry['id'] as String, cuit: cuit, verifier: verifier);
  }

  Future<void> reactivateProfile(DriveProfile profile) async {
    await _drive(
      'PATCH',
      '/files/${profile.folder}',
      {'fields': 'id'},
      body: {
        'appProperties': {
          'arcade_role': 'issuer_profile',
          'arcade_profile': '1',
          'profile_ready': 'true',
        },
      },
    );
  }

  Future<void> prepareProfile(DriveProfile profile) async {
    final entry = await _drive('GET', '/files/${profile.folder}', {
      'fields': _fileFields,
    });
    _requireFile(entry, _folderType);
  }
}
