import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../arca/native_certificate_crypto.dart';
import '../app_configuration.dart';
import '../diagnostic_http_client.dart';
import '../demo/demo_storage.dart';
import '../diagnostics.dart';
import '../google/google_workspace.dart';
import '../workspace.dart';
import 'linux/certificate_crypto.dart';
import 'linux/google_return.dart';
import 'macos/google_session.dart';
import 'support_directory.dart';
import 'windows/google_return.dart';
import 'android/certificate_crypto.dart';
import 'android/google_return.dart';

bool get supportsDemoMode =>
    Platform.isMacOS ||
    Platform.isWindows ||
    Platform.isLinux ||
    Platform.isAndroid;

String get initialInterfaceLanguage => supportedLanguage(
  Platform.environment[interfaceLanguageEnvironment] ?? 'es',
);

Future<Directory> _demoRoot() async =>
    Directory(p.join((await arcadeSupportDirectory()).path, 'demo'));

final _mode = DemoDocument(_demoRoot, 'mode.json');

Future<bool?> readDemoMode() async {
  if (!await File(p.join((await _demoRoot()).path, 'mode.json')).exists())
    return null;
  return _mode.access((values) => values['enabled'] as bool?);
}

Future<Directory> _demoDriveRoot() async =>
    Directory(p.join((await _demoRoot()).path, 'drive', 'demo'));

Future<void> saveDemoMode(bool enabled) async {
  if (enabled) await (await _demoDriveRoot()).create(recursive: true);
  await _mode.access((values) => values['enabled'] = enabled, write: true);
}

Workspace? createWorkspace(Diagnostics diagnostics, {bool demo = false}) {
  if (!supportsDemoMode) return null;
  final macOS = Platform.isMacOS;
  const windowsChannel = MethodChannel('arcade/windows_crypto');
  final certificateCrypto = Platform.isAndroid
      ? const AndroidCertificateCrypto()
      : macOS
      ? const NativeCertificateCrypto(
          MethodChannel('arcade/macos_crypto'),
          'macOS',
        )
      : Platform.isWindows
      ? NativeCertificateCrypto(
          windowsChannel,
          'Windows',
          trace: diagnostics.record,
        )
      : const LinuxCertificateCrypto();
  if (demo) {
    return GoogleWorkspace.demo(
      demoDirectory: _demoRoot,
      certificateCrypto: certificateCrypto,
      launchBrowser: (uri) =>
          launchUrl(uri, mode: LaunchMode.externalApplication),
      trace: (message) => diagnostics.record('DEMO · $message'),
    );
  }
  return GoogleWorkspace(
    DiagnosticHttpClient(_ArcaPortalClient(http.Client()), diagnostics),
    macOS ? macSecureStorage : const FlutterSecureStorage(),
    trace: diagnostics.record,
    certificateCrypto: certificateCrypto,
    launchBrowser: Platform.isLinux
        ? (uri) => openLinuxGoogleBrowser(uri, trace: diagnostics.record)
        : null,
    launchSession: macOS
        ? openMacOAuthSession
        : Platform.isAndroid
        ? openAndroidGoogleSession
        : null,
    onLinked: macOS
        ? activateMacWindow
        : Platform.isWindows
        ? () async => activateWindowsOAuthWindow(diagnostics.record)
        : null,
    showBrowserCompletion: Platform.isLinux || Platform.isWindows,
    supportDirectory: arcadeSupportDirectory,
  );
}

final class _ArcaPortalClient extends http.BaseClient {
  _ArcaPortalClient(this._defaultClient);

  static const _portalHost = 'portalcf.cloud.afip.gob.ar';
  final http.Client _defaultClient;
  Future<IOClient>? _portalClient;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    if (uri.scheme != 'https' || uri.host != _portalHost || uri.port != 443) {
      return _defaultClient.send(request);
    }
    // The portal omits its Sectigo intermediate. Keep the supplemental
    // certificate confined to this host and validate every redirect separately.
    request.followRedirects = false;
    final client = await (_portalClient ??= _openPortalClient());
    return client.send(request);
  }

  Future<IOClient> _openPortalClient() async {
    final certificate = await rootBundle.load(
      'config/arca-portal-sectigo-ov-r36.pem',
    );
    final context = SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificatesBytes(
        certificate.buffer.asUint8List(
          certificate.offsetInBytes,
          certificate.lengthInBytes,
        ),
      );
    return IOClient(HttpClient(context: context));
  }

  @override
  void close() {
    _defaultClient.close();
    _portalClient?.then<void>(
      (client) => client.close(),
      onError: (Object _) {},
    );
  }
}

Future<String?> readGuideState() =>
    _mode.access((values) => values['guide'] as String?);

Future<void> saveGuideState(String state) =>
    _mode.access((values) => values['guide'] = state, write: true);
