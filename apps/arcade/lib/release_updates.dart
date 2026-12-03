import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'platforms/release_abi.dart';
import 'platforms/support_directory.dart';
import 'release_manifest.dart';

enum ReleaseCheckStatus { checking, current, available, unavailable }

final class PublishedRelease {
  const PublishedRelease(
    this.version,
    this.manifest, {
    this.notes = '',
    this.assets = const [],
  });

  final ReleaseVersion version;
  final ReleaseManifest? manifest;
  final String notes;
  final List<ReleaseAsset> assets;

  ReleaseAsset? assetFor(String? abi) {
    final editions = switch (abi) {
      'android_arm' => ['android-arm.apk'],
      'android_arm64' => ['android-arm64.apk'],
      'android_x64' => ['android-x64.apk'],
      'macos_arm64' => ['macos-universal.dmg', 'macos-arm64.dmg'],
      'macos_x64' => ['macos-universal.dmg', 'macos-x64.dmg'],
      'windows_arm64' => ['windows-arm64.exe'],
      'windows_x64' => ['windows-x64.exe'],
      'linux_arm64' => ['linux-debian-arm64.deb'],
      'linux_x64' => ['linux-debian-x64.deb'],
      _ => const <String>[],
    };
    for (final edition in editions) {
      final name = 'ARCAde-$version-$edition';
      for (final asset in assets) {
        if (asset.name == name) return asset;
      }
    }
    return null;
  }
}

final class ReleaseAsset {
  const ReleaseAsset(this.name, this.size, this.digest);

  final String name;
  final int size;
  final String? digest;

  Map<String, Object?> toJson() => {
    'name': name,
    'size': size,
    'digest': digest,
  };
}

final class ReleaseUpdates extends ChangeNotifier {
  ReleaseUpdates({
    String version = const String.fromEnvironment('FLUTTER_BUILD_NAME'),
    Future<Directory> Function()? supportDirectory,
    http.Client Function()? openClient,
    Future<Directory> Function()? temporaryDirectory,
    this.trace,
  }) : installed = ReleaseVersion.parse(version),
       _supportDirectory = supportDirectory ?? arcadeSupportDirectory,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _openClient = openClient ?? (() => http.Client());

  final Future<Directory> Function() _supportDirectory;
  final Future<Directory> Function() _temporaryDirectory;
  final http.Client Function() _openClient;
  final void Function(String)? trace;
  String? lastFailure;
  final ReleaseVersion? installed;
  PublishedRelease? latest;
  PublishedRelease? requiredRelease;
  ReleaseCheckStatus status = ReleaseCheckStatus.checking;

  final _dismissed = <String>{};
  final _presented = <String>{};
  Future<void>? _pending;
  Timer? _timer;
  File? _preferences;
  bool _disposed = false;
  Future<void> _writes = Future.value();

  bool get showNotice =>
      latest != null &&
      requiredRelease == null &&
      !_dismissed.contains(latest!.version.toString());

  PublishedRelease? get pendingNotice {
    final release = latest;
    return release != null &&
            showNotice &&
            !_presented.contains(release.version.toString())
        ? release
        : null;
  }

  void markNoticePresented(PublishedRelease release) {
    _presented.add(release.version.toString());
  }

  ReleaseAsset? installerFor(PublishedRelease release) =>
      release.assetFor(currentReleaseAbi);

  void start() {
    if (_timer != null || _disposed) return;
    unawaited(check());
    _timer = Timer.periodic(
      const Duration(hours: 1),
      (_) => unawaited(check()),
    );
  }

  Future<void> check() {
    if (_disposed) return Future.value();
    if (_pending case final pending?) return pending;
    status = ReleaseCheckStatus.checking;
    final operation = _check().whenComplete(() {
      _pending = null;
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
          if (requiredRelease != null) _publish();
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
              release.version.compareTo(requiredRelease!.version) >= 0) {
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
        result.add(
          PublishedRelease(
            version,
            manifest,
            notes: body is String ? body.trim() : '',
            assets: _assets(entry['assets']),
          ),
        );
      }
      if (entries.length < 100) break;
    }
    return result..sort((a, b) => b.version.compareTo(a.version));
  }

  static List<ReleaseAsset> _assets(Object? json) {
    if (json is! List) return const [];
    return [
      for (final asset in json)
        if (asset case {'name': final String name, 'size': final int size}
            when size > 0)
          ReleaseAsset(
            name,
            size,
            asset['digest'] is String ? asset['digest'] as String : null,
          ),
    ];
  }

  Future<void> _restore() async {
    final directory = await _supportDirectory();
    final file = File.fromUri(directory.uri.resolve('release-updates.json'));
    _preferences = file;
    if (!await file.exists()) return;
    final json = jsonDecode(await file.readAsString());
    if (json is! Map) return;
    final dismissed = json['dismissed'];
    if (dismissed is String) _dismissed.add(dismissed);
    if (dismissed is List) _dismissed.addAll(dismissed.whereType<String>());
    final cached = json['required'];
    if (cached != null) {
      final manifest = ReleaseManifest.fromJson(cached);
      if (manifest.requiredUpdate &&
          manifest.version.compareTo(installed!) > 0) {
        requiredRelease = PublishedRelease(
          manifest.version,
          manifest,
          assets: _assets(json['requiredAssets']),
        );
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
          'dismissed': _dismissed.toList(),
          'required': requiredRelease?.manifest?.toJson(),
          'requiredAssets': requiredRelease?.assets
              .map((asset) => asset.toJson())
              .toList(),
        }),
        flush: true,
      );
      await temporary.rename(file.path);
    } on FileSystemException {
      // The current session still enforces a known mandatory release.
    }
  }

  Future<void> dismiss(PublishedRelease release) async {
    if (release.manifest?.requiredUpdate == true ||
        !_dismissed.add(release.version.toString())) {
      return;
    }
    _publish();
    await _save();
  }

  http.Client openDownloadClient() => _openClient();

  Future<File> download(
    PublishedRelease release, {
    required http.Client client,
    required void Function(double) onProgress,
    String? abi,
  }) async {
    final asset = release.assetFor(abi ?? currentReleaseAbi);
    if (asset == null) throw StateError('No matching release asset');
    final base = await _temporaryDirectory();
    final root = Directory.fromUri(base.uri.resolve('updates/'));
    await root.create(recursive: true);
    final staging = await root.createTemp('arcade-');
    final file = File.fromUri(staging.uri.resolve(asset.name));
    try {
      final url = Uri.https(
        'github.com',
        '/MatiasFarji/ARCAde/releases/download/v${release.version}/${asset.name}',
      );
      final response = await client
          .send(http.Request('GET', url))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw http.ClientException('HTTP ${response.statusCode}', url);
      }
      var received = 0;
      final output = await file.open(mode: FileMode.writeOnly);
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 30),
        )) {
          received += chunk.length;
          if (received > asset.size) throw const FormatException('Asset size');
          await output.writeFrom(chunk);
          onProgress(received / asset.size);
        }
      } finally {
        await output.close();
      }
      if (received != asset.size) throw const FormatException('Asset size');
      final digest = asset.digest;
      if (digest != null &&
          digest.startsWith('sha256:') &&
          'sha256:${await sha256.bind(file.openRead()).first}' != digest) {
        throw const FormatException('Asset digest');
      }
      return file;
    } catch (_) {
      await staging.delete(recursive: true);
      rethrow;
    }
  }

  void _publish() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

final class _ReleaseCheckFailure implements Exception {
  const _ReleaseCheckFailure(this.reason);

  final String reason;
}
