import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'platforms/support_directory.dart';
import 'release_manifest.dart';

enum ReleaseCheckStatus { checking, current, available, unavailable }

final class PublishedRelease {
  const PublishedRelease(this.version, this.manifest);

  final ReleaseVersion version;
  final ReleaseManifest? manifest;

  Uri get url =>
      Uri.https('github.com', '/MatiasFarji/ARCAde/releases/tag/v$version');
}

final class ReleaseUpdates extends ChangeNotifier {
  ReleaseUpdates({
    String version = const String.fromEnvironment('FLUTTER_BUILD_NAME'),
    Future<Directory> Function()? supportDirectory,
    http.Client Function()? openClient,
    this.trace,
  }) : installed = ReleaseVersion.parse(version),
       _supportDirectory = supportDirectory ?? arcadeSupportDirectory,
       _openClient = openClient ?? (() => http.Client());

  final Future<Directory> Function() _supportDirectory;
  final http.Client Function() _openClient;
  final void Function(String)? trace;
  String? lastFailure;
  final ReleaseVersion? installed;
  PublishedRelease? latest;
  PublishedRelease? requiredRelease;
  ReleaseCheckStatus status = ReleaseCheckStatus.checking;
  bool starting = true;

  ReleaseVersion? _dismissed;
  Future<void>? _pending;
  File? _preferences;
  bool _disposed = false;
  Future<void> _writes = Future.value();

  bool get showNotice =>
      latest != null &&
      requiredRelease == null &&
      (_dismissed == null || latest!.version.compareTo(_dismissed!) != 0);

  Future<void> check() {
    if (_pending case final pending?) return pending;
    status = ReleaseCheckStatus.checking;
    final operation = _check().whenComplete(() {
      _pending = null;
      starting = false;
      _publish();
    });
    _pending = operation;
    _publish();
    return operation;
  }

  Future<void> _check() async {
    try {
      if (installed == null) {
        throw const _ReleaseCheckFailure('versión instalada inválida');
      }
      if (_preferences == null) {
        try {
          await _restore();
        } on Exception {
          // An unreadable preference file must not prevent an online check.
        }
      }
      final client = _openClient();
      try {
        final releases = await _list(
          client,
          installed!,
        ).timeout(const Duration(seconds: 7));
        latest = releases.firstOrNull;
        for (final release in releases) {
          if (release.manifest?.requiredUpdate != true) continue;
          if (requiredRelease == null ||
              release.version.compareTo(requiredRelease!.version) > 0) {
            requiredRelease = release;
          }
          break;
        }
        status = latest == null
            ? ReleaseCheckStatus.current
            : ReleaseCheckStatus.available;
        lastFailure = null;
        if (requiredRelease != null) await _save();
      } finally {
        client.close();
      }
    } on Exception catch (error) {
      status = ReleaseCheckStatus.unavailable;
      final reason = switch (error) {
        _ReleaseCheckFailure(:final reason) => reason,
        TimeoutException() => 'GitHub no respondió dentro de 7 segundos',
        TlsException() => 'falló la conexión TLS con GitHub',
        SocketException(:final osError) =>
          'error de red o DNS (código ${osError?.errorCode ?? 'desconocido'})',
        http.ClientException() => 'falló la solicitud HTTPS a GitHub',
        FormatException() => 'respuesta JSON o metadatos de release inválidos',
        _ => 'error de consulta (${error.runtimeType})',
      };
      final message =
          'Actualizaciones: no se pudieron consultar las releases. Motivo: $reason.';
      lastFailure = message;
      trace?.call(message);
    }
  }

  Future<List<PublishedRelease>> _list(
    http.Client client,
    ReleaseVersion current,
  ) async {
    final result = <PublishedRelease>[];
    for (var page = 1; ; page++) {
      final response = await client.get(
        Uri.https('api.github.com', '/repos/MatiasFarji/ARCAde/releases', {
          'per_page': '100',
          'page': '$page',
        }),
        headers: const {'Accept': 'application/vnd.github+json'},
      );
      if (response.statusCode != 200) {
        throw _ReleaseCheckFailure(
          'GitHub respondió HTTP ${response.statusCode} en la página $page',
        );
      }
      final entries = jsonDecode(response.body);
      if (entries is! List) throw const FormatException('Respuesta inválida.');
      for (final entry in entries) {
        if (entry is! Map ||
            entry['draft'] != false ||
            entry['prerelease'] != false) {
          continue;
        }
        final tag = entry['tag_name'];
        if (tag is! String || !tag.startsWith('v')) continue;
        final version = ReleaseVersion.parse(tag.substring(1));
        if (version == null || version.compareTo(current) <= 0) continue;
        final body = entry['body'];
        final manifest = body is String ? ReleaseManifest.fromBody(body) : null;
        if (manifest != null && manifest.version.compareTo(version) != 0) {
          throw _ReleaseCheckFailure(
            'el changelog no coincide con el tag $tag',
          );
        }
        result.add(PublishedRelease(version, manifest));
      }
      if (entries.length < 100) break;
    }
    return result..sort((a, b) => b.version.compareTo(a.version));
  }

  Future<void> _restore() async {
    final directory = await _supportDirectory();
    final file = File.fromUri(directory.uri.resolve('release-updates.json'));
    _preferences = file;
    if (!await file.exists()) return;
    final json = jsonDecode(await file.readAsString());
    if (json is! Map) return;
    final dismissed = json['dismissed'];
    if (dismissed is String) _dismissed = ReleaseVersion.parse(dismissed);
    final cached = json['required'];
    if (cached != null) {
      final manifest = ReleaseManifest.fromJson(cached);
      if (manifest.requiredUpdate &&
          manifest.version.compareTo(installed!) > 0) {
        requiredRelease = PublishedRelease(manifest.version, manifest);
      }
    }
  }

  Future<void> _save() {
    return _writes = _writes.then((_) => _writePreferences());
  }

  Future<void> _writePreferences() async {
    try {
      final file = _preferences;
      if (file == null) return;
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          'dismissed': _dismissed?.toString(),
          'required': requiredRelease?.manifest?.toJson(),
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    } on FileSystemException {
      // The current session still enforces a known mandatory release.
    }
  }

  Future<void> dismissLatest() async {
    if (!showNotice || status == ReleaseCheckStatus.checking) return;
    _dismissed = latest!.version;
    _publish();
    await _save();
  }

  void _publish() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

final class _ReleaseCheckFailure implements Exception {
  const _ReleaseCheckFailure(this.reason);

  final String reason;
}
