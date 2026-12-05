import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:whatsapp_client/whatsapp_client.dart';

import '../arca/certificate_setup.dart';
import '../arca/certificate_crypto.dart';
import '../demo/demo_arca.dart';
import '../demo/demo_certificate.dart';
import '../demo/demo_drive.dart';
import '../demo/demo_identity.dart';
import '../demo/demo_storage.dart';
import '../demo/demo_transport.dart';
import '../invoice_index.dart';
import '../invoice_pdf.dart';
import '../email_templates.dart';
import '../storage/json_backup.dart';
import '../storage/csv_invoice_index.dart';
import '../storage/csv_workspace.dart';
import '../storage/csv_schema.dart';
import '../storage/catalog_sync.dart';
import '../storage/issued_invoice_row.dart';
import '../storage/invoice_record.dart';
import '../workspace.dart';
import '../app_configuration.dart';
import '../billing_statistics.dart';
import '../billing_period_fields.dart'
    show BillingPeriodSelection, billingIssueDate;
import '../storage/billing_statistics_csv.dart';
import '../workspace_profiles.dart';
import 'google_drive.dart';
import 'gmail_mailer.dart';
import 'google_oauth_client.dart';
import 'oauth_config.dart';
import 'loopback_oauth.dart';

Future<bool> _openExternal(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

final class GoogleWorkspace
    implements
        Workspace,
        WorkspaceModeTransition,
        CatalogConflictWorkspace,
        WorkspaceProfiles,
        StartupProfilePreferences,
        StartupProfileCache,
        ConfigurableWorkspace,
        PeriodicWorkspaceSync,
        BillingStatisticsWorkspace,
        DriveDiagnosticsWorkspace,
        GmailWorkspace,
        WhatsAppPairingWorkspace,
        AuthorizationBackupWorkspace,
        WhatsAppWorkspace,
        GoogleBrowserAuthorization,
        TemplateWorkspace {
  GoogleWorkspace(
    this._client,
    this._secure, {
    this.launchSession,
    this.launchBrowser,
    this.onLinked,
    this.trace,
    required this.certificateCrypto,
    this.showBrowserCompletion = false,
    this.supportDirectory = getApplicationSupportDirectory,
  }) : demoAuthority = null;

  GoogleWorkspace.demo({
    required Future<Directory> Function() demoDirectory,
    required this.certificateCrypto,
    required this.launchBrowser,
    this.trace,
  }) : supportDirectory = demoDirectory,
       _client = DemoTransport(
         DemoDrive(
           DemoDocument(
             () async => Directory(
               p.join((await demoDirectory()).path, 'drive', 'demo'),
             ),
             'files.json',
           ),
         ),
         DemoArca(DemoDocument(demoDirectory, 'fiscal.json')),
       ),
       _secure = DemoStorage(DemoDocument(demoDirectory, 'session.json')),
       demoAuthority = DemoCertificateAuthority(),
       launchSession = null,
       onLinked = null,
       showBrowserCompletion = false;

  final http.Client _client;
  final CertificateCrypto certificateCrypto;
  final bool showBrowserCompletion;
  final DemoCertificateAuthority? demoAuthority;
  bool get _demo => demoAuthority != null;
  final Future<Directory> Function() supportDirectory;
  GoogleOAuthClient? _oauth;
  final FlutterSecureStorage _secure;
  final Future<void> Function(Uri, Uri)? launchSession;
  final Future<bool> Function(Uri)? launchBrowser;
  final Future<void> Function()? onLinked;
  final void Function(String)? trace;
  static const _gmailTokenKey = 'arcade.gmail.session.v1';
  static const _sessionKey = 'arcade.google.desktop.v1';
  static const _oauthAsset = 'config/google-oauth-desktop.json';
  WorkspaceConnection _connection = const WorkspaceConnection(
    ConnectionStatus.unlinked,
  );
  CsvWorkspace? _local;
  final _driveCheckAge = Stopwatch();
  static const _driveCheckWindow = Duration(seconds: 20);
  final _emptyProfilePasswords = <DriveProfile, Future<bool>>{};
  Future<WorkspaceConnection>? _operation;
  final _backgroundWork = <Future<Object?>>{};

  Future<T> _trackWork<T>(Future<T> work) {
    _backgroundWork.add(work);
    unawaited(
      work.then<void>(
        (_) => _backgroundWork.remove(work),
        onError: (Object _, StackTrace _) => _backgroundWork.remove(work),
      ),
    );
    return work;
  }

  @override
  Future<void> finishBackgroundWork() async {
    while (true) {
      final pending = <Future<Object?>>[
        ?_operation,
        ?_invoiceSync,
        ?_configurationWrite,
        ?_syncIntervalWrite,
        ..._catalogOperations.values,
        ..._certificateBackupChecks.values,
        ..._statisticsJobs.values,
        ..._backgroundWork,
      ];
      if (pending.isEmpty) return;
      await Future.wait(
        pending.map(
          (job) => job.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        ),
      );
    }
  }

  Future<Uint8List> Function()? _exportRecords;
  Future<InvoiceIndex>? _invoiceSync;
  bool _maintainingData = false;
  (GoogleDrive, String)? _certificateAccess;
  bool _configuringArca = false;
  bool _issuingInvoice = false;
  ArcaPadronClient? _padron;
  WsfeClient? _billing;

  DriveProfile? _active;
  List<DriveProfile> _profiles = [];
  (GoogleDrive, _Session)? _profileDrive;
  String? _localScope;
  @override
  String? get activeProfile => _active?.cuit;
  @override
  List<String> get profiles => [for (final profile in _profiles) profile.cuit];
  String? _defaultProfile;

  @override
  String? get defaultProfile =>
      _profiles.any((profile) => profile.cuit == _defaultProfile)
      ? _defaultProfile
      : null;

  String _defaultProfileKey(_Session session) =>
      'arcade.profile.default.${session.ownerId}';

  String _startupInvoiceKey(_Session session) =>
      '${_defaultProfileKey(session)}.localInvoices';

  @override
  Future<LocalStartupProfile?> readStartupProfile() async {
    final session = await _load();
    if (session == null || session.refreshToken == null) return null;
    final saved = await _readLocalProfile(session);
    if (saved == null) return null;
    final (profile, local) = saved;
    final index = CsvInvoiceIndex(local.root, offline: true);
    return LocalStartupProfile(
      cuit: profile.cuit,
      index: await index.hasCurrentFormat()
          ? index
          : DemoInvoiceIndex(const []),
      loadClients: local.clients,
      loadGroups: local.clientGroups,
      loadProducts: local.products,
      loadDrafts: local.list,
      loadTemplates: local.templates,
    );
  }

  Future<(DriveProfile, CsvWorkspace)?> _readLocalProfile(
    _Session session,
  ) async {
    final saved = await Future.wait([
      _secure.read(key: _defaultProfileKey(session)),
      _secure.read(key: _startupInvoiceKey(session)),
    ]);
    final cuit = saved.first;
    if (cuit == null || !isProfileCuit(cuit)) return null;
    final binding = saved.last?.split(':');
    if (binding == null ||
        (binding.length != 2 && binding.length != 3) ||
        binding.first != cuit ||
        binding[1].isEmpty) {
      return null;
    }
    final root = await _profileRoot(session.ownerId, cuit);
    final folder = File(p.join(root.path, '.drive-profile'));
    if (!await folder.exists() || await folder.readAsString() != binding[1]) {
      return null;
    }
    return (
      (
        cuit: cuit,
        folder: binding[1],
        verifier: binding.length == 3 ? binding[2] : '',
      ),
      CsvWorkspace(root),
    );
  }

  @override
  Future<String?> loadDefaultProfile() async {
    final session = _profileDrive?.$2;
    if (session == null) return null;
    _defaultProfile = await _secure.read(key: _defaultProfileKey(session));
    return defaultProfile;
  }

  @override
  Future<void> saveDefaultProfile(String cuit, {String? password}) =>
      _trackWork(_saveDefaultProfile(cuit, password));

  Future<void> _saveDefaultProfile(String cuit, String? password) async {
    final connection = _profileDrive;
    if (connection == null) {
      throw const WorkspaceFailure('El perfil no está disponible.');
    }
    final (drive, session) = connection;
    final profiles = password == null ? _profiles : await drive.listProfiles();
    final profile = profiles.where((item) => item.cuit == cuit).firstOrNull;
    if (profile == null) {
      throw const WorkspaceFailure('El perfil no está disponible.');
    }
    if (password != null && !await _matchesProfilePassword(profile, password)) {
      throw const WorkspaceFailure('La contraseña del perfil es incorrecta.');
    }
    if (_profileDrive?.$2 != session) {
      throw const WorkspaceFailure('El perfil no está disponible.');
    }
    if (_defaultProfile != cuit) {
      await _secure.delete(key: _startupInvoiceKey(session));
      await _secure.write(key: _defaultProfileKey(session), value: cuit);
    }
    _defaultProfile = cuit;
    if (profile == _active && await _matchesProfilePassword(profile, '')) {
      await _secure.write(
        key: _startupInvoiceKey(session),
        value: '$cuit:${profile.folder}:${profile.verifier}',
      );
    } else {
      await _secure.delete(key: _startupInvoiceKey(session));
    }
  }

  final _openedProfiles =
      <DriveProfile, ({CsvWorkspace local, String scope})>{};
  final _profileCertificates =
      <
        DriveProfile,
        ({
          ArcaCertificateStatus status,
          ArcaPadronClient padron,
          WsfeClient billing,
        })
      >{};
  bool _reopeningProfile = false;
  final _certificateBackupChecks = <String, Future<void>>{};

  Map<String, dynamic>? _configuration;
  Future<void>? _configurationWrite;

  Map<String, dynamic>? _projectConfiguration(String cuit) =>
      (_configuration?['projects'] as Map<String, dynamic>?)?[cuit]
          as Map<String, dynamic>?;

  Future<void> _editConfiguration(
    GoogleDrive drive,
    bool Function(Map<String, dynamic> global, Map<String, dynamic> projects)
    edit,
  ) async {
    final owner = _profileDrive?.$2.ownerId;
    final previous = _configurationWrite;
    final operation = () async {
      try {
        await previous;
      } on Exception {
        // The next edit reads from Drive and can retry independently.
      }
      for (var attempt = 0; ; attempt++) {
        final remote = await drive.readConfiguration();
        final document =
            remote?.values ??
            <String, dynamic>{
              'schemaVersion': 1,
              'global': <String, dynamic>{},
              'projects': <String, dynamic>{},
            };
        if (edit(
          document['global'] as Map<String, dynamic>,
          document['projects'] as Map<String, dynamic>,
        )) {
          try {
            await drive.writeConfiguration(
              remote?.id,
              document,
              etag: remote?.etag,
            );
          } on WorkspaceFailure catch (failure) {
            if (failure.httpStatus == 412 && attempt < 2) continue;
            rethrow;
          }
        }
        if (_profileDrive?.$2.ownerId == owner) _configuration = document;
        return;
      }
    }();
    _configurationWrite = operation;
    try {
      await operation;
    } finally {
      if (identical(_configurationWrite, operation)) _configurationWrite = null;
    }
  }

  Future<void> _editProjectConfiguration(
    GoogleDrive drive,
    String cuit,
    Map<String, dynamic> updates,
  ) => _editConfiguration(drive, (_, projects) {
    final project = projects.putIfAbsent(
      cuit,
      () => <String, dynamic>{},
    ) as Map<String, dynamic>;
    project.addAll(updates);
    return true;
  });

  static const _languageKey = 'arcade.ui.language';

  @override
  Future<String> loadLanguage(String systemLanguage) =>
      _trackWork(_loadLanguage(systemLanguage));

  Future<String> _loadLanguage(String systemLanguage) async {
    final fallback = supportedLanguage(systemLanguage);
    final saved = await _secure.read(key: _languageKey);
    if (saved != null) return supportedLanguage(saved);
    final drive = _profileDrive?.$1;
    if (drive == null || _connection.status != ConnectionStatus.linked) {
      return fallback;
    }
    if (_configuration == null) {
      await _editConfiguration(drive, (_, _) => false);
    }
    final stored = (_configuration?['global'] as Map?)?['language'];
    final seeded = stored is String ? supportedLanguage(stored) : fallback;
    final current = await _secure.read(key: _languageKey);
    if (current != null) return supportedLanguage(current);
    await saveLanguage(seeded);
    return seeded;
  }

  @override
  Future<void> saveLanguage(String language) =>
      _secure.write(key: _languageKey, value: supportedLanguage(language));

  @override
  Future<void> syncSharedSettings() async {
    final active = _active;
    final local = _local;
    final session = _profileDrive?.$2;
    if (active == null || local == null || session == null) return;
    final needsProfileRefresh = _canReuseDriveCheck;
    final status = await _driveForRead();
    final access = _certificateAccess;
    if (status.status != ConnectionStatus.linked ||
        access == null ||
        !identical(local, _local))
      return;
    final drive = access.$1;
    if (needsProfileRefresh) {
      final profiles = await drive.listProfiles();
      if (!identical(local, _local) ||
          _profileDrive?.$2.ownerId != session.ownerId)
        return;
      await _applyProfiles(drive, _profileDrive!.$2, profiles);
      if (!identical(local, _local)) return;
    }
    await _editConfiguration(drive, (_, _) => false);
    if (identical(local, _local)) await loadLocalStatisticsPreference();
  }

  @override
  bool get priceIncludesVat =>
      _projectConfiguration(activeProfile ?? '')?['priceIncludesVat'] == true;

  @override
  Future<void> savePriceIncludesVat(bool value) async {
    final profile = _active;
    final drive = _profileDrive?.$1;
    if (profile == null || drive == null) {
      throw const WorkspaceFailure(
        'Abrí un perfil para guardar la configuración de precios.',
      );
    }
    await _editProjectConfiguration(drive, profile.cuit, {
      'priceIncludesVat': value,
    });
  }

  @override
  bool get includeSkuOnInvoice =>
      _projectConfiguration(activeProfile ?? '')?['includeSkuOnInvoice'] ==
      true;

  @override
  Future<void> saveIncludeSkuOnInvoice(bool value) async {
    final profile = _active;
    final drive = _profileDrive?.$1;
    if (profile == null || drive == null) {
      throw const WorkspaceFailure(
        'Abrí un perfil para guardar la configuración del comprobante.',
      );
    }
    await _editProjectConfiguration(drive, profile.cuit, {
      'includeSkuOnInvoice': value,
    });
  }

  final _statisticsJobs = <String, Future<void>>{};
  final _statisticsStamps = <String, DateTime>{};

  final _localStatistics = <String, bool>{};

  String _statisticsKey(String scope) => 'arcade.ui.statistics.$scope';

  @override
  bool get useBillingStatistics => _localStatistics[_local?.root.path] == true;

  @override
  Future<void> loadLocalStatisticsPreference() =>
      _trackWork(_loadLocalStatisticsPreference());

  Future<void> _loadLocalStatisticsPreference() async {
    final local = _local;
    final scope = _localScope;
    final profile = _active;
    if (local == null ||
        scope == null ||
        profile == null ||
        _localStatistics.containsKey(local.root.path))
      return;
    final key = _statisticsKey(scope);
    final saved = await _secure.read(key: key);
    if (_localStatistics.containsKey(local.root.path)) return;
    if (saved != null) {
      _localStatistics[local.root.path] = saved == 'true';
      return;
    }
    // The saved Drive preference is a seed for devices with no local setting.
    if (!identical(local, _local) ||
        _configuration == null ||
        _connection.status != ConnectionStatus.linked)
      return;
    final value =
        _projectConfiguration(profile.cuit)?['useBillingStatistics'] == true;
    _localStatistics[local.root.path] = value;
    try {
      await _secure.write(key: key, value: '$value');
    } on Exception {
      if (_localStatistics[local.root.path] == value)
        _localStatistics.remove(local.root.path);
      rethrow;
    }
  }

  @override
  Future<void> saveUseBillingStatistics(bool value) async {
    final local = _local;
    final scope = _localScope;
    if (local == null || scope == null || !_connection.allowsEdits) {
      throw const WorkspaceFailure(
        'Abrí un perfil para guardar la configuración.',
      );
    }
    final key = local.root.path;
    await _secure.write(key: _statisticsKey(scope), value: '$value');
    _localStatistics[key] = value;
    _statisticsStamps.remove(key);
    if (value) {
      unawaited(_refreshBillingStatistics(local));
    } else {
      _trackWork(() async {
        try {
          await _statisticsJobs[key];
          if (_localStatistics[key] == true) return;
          await BillingStatisticsCsv(local.root).clear();
        } on Exception {
          trace?.call('Estadísticas: no se pudo borrar la copia local.');
        }
      }());
    }
  }

  @override
  Future<BillingStatistics> billingStatistics() async {
    final local = _local;
    if (local == null || !useBillingStatistics)
      return const BillingStatistics();
    await _refreshBillingStatistics(local);
    if (!identical(_local, local) || !useBillingStatistics)
      return const BillingStatistics();
    return BillingStatisticsCsv(local.root).read();
  }

  Future<void> _refreshBillingStatistics(CsvWorkspace local) {
    final scope = local.root.path;
    if (!identical(_local, local) || !useBillingStatistics)
      return Future.value();
    return _statisticsJobs[scope] ??=
        (() async {
          try {
            final cache = CsvInvoiceIndex(local.root);
            final revision = await cache.billingHistoryModified();
            if (revision != null && _statisticsStamps[scope] == revision)
              return;
            final history = await local.billingHistory();
            final remoteRows = await cache.billingHistoryRows();
            final snapshot = await cache.recordSnapshot();
            final records = snapshot?['items'];
            final remoteItems = records is Map<String, dynamic>
                ? CsvInvoiceIndex.privateItemRecords(records)
                : null;
            if (_localStatistics[scope] != true) return;
            await BillingStatisticsCsv(local.root).write((
              invoices: [...remoteRows, ...history.invoices],
              items: [
                ...?remoteItems?.values.map((record) => record.row),
                ...history.items,
              ],
            ));
            if (remoteItems != null && revision != null) {
              _statisticsStamps[scope] = revision;
            }
          } on Exception catch (error) {
            trace?.call(
              'Estadísticas: no se pudo actualizar la copia local (${error.runtimeType}).',
            );
          }
        })().whenComplete(() {
          _statisticsJobs.remove(scope);
        });
  }

  Future<void> _applyProfiles(
    GoogleDrive drive,
    _Session session,
    List<DriveProfile> available,
  ) async {
    _profiles = available;
    _emptyProfilePasswords.removeWhere(
      (profile, _) => !available.contains(profile),
    );
    _openedProfiles.removeWhere((profile, _) => !available.contains(profile));
    _profileCertificates.removeWhere(
      (profile, _) => !available.contains(profile),
    );
    _profileDrive = (drive, session);
    final active = _active;
    if (active == null) return;
    var current = available.where((profile) => profile == active).firstOrNull;
    if (current == null && active.verifier.isEmpty) {
      final legacy = available
          .where(
            (profile) =>
                profile.cuit == active.cuit && profile.folder == active.folder,
          )
          .firstOrNull;
      if (legacy != null && await _matchesProfilePassword(legacy, '')) {
        current = legacy;
        _active = legacy;
        await _secure.write(
          key: _startupInvoiceKey(session),
          value: '${legacy.cuit}:${legacy.folder}:${legacy.verifier}',
        );
      }
    }
    if (current == null) {
      _forgetProfile();
      if (_defaultProfile == active.cuit) {
        await _secure.delete(key: _startupInvoiceKey(session));
      }
      return;
    }
    _attachDrive(drive, current.folder);
  }

  void _forgetProfile() {
    _active = null;
    _reopeningProfile = false;
    _local = null;
    _localScope = null;
    _whatsappAddress = null;
    _exportRecords = null;
    _certificateAccess = null;
    _billing = null;
    _padron = null;
  }

  Future<Directory> _profileRoot(String ownerId, String cuit) async =>
      Directory(p.join((await _accountRoot(ownerId)).path, 'profiles', cuit));

  @override
  Future<WorkspaceConnection> switchProfile(String cuit, String password) =>
      _selectProfile(cuit, password);

  @override
  Future<WorkspaceConnection> createProfile(
    String cuit,
    String password,
  ) async {
    if (_demo && !isDemoCuit(cuit)) {
      throw const WorkspaceFailure(
        'Ingresá un CUIT/CUIL con prefijo y dígito verificador válidos.',
      );
    }
    return _selectProfile(cuit, password, create: true);
  }

  @override
  Future<bool> requiresProfilePassword(String cuit) async {
    final profile = _profiles.where((item) => item.cuit == cuit).firstOrNull;
    final required =
        profile == null || !await _matchesProfilePassword(profile, '');
    final session = _profileDrive?.$2;
    if (required && cuit == _defaultProfile && session != null) {
      await _secure.delete(key: _startupInvoiceKey(session));
    }
    return required;
  }

  Future<bool> _matchesProfilePassword(DriveProfile profile, String password) {
    if (password.isNotEmpty) {
      return ProfilePassword.matches(password, profile.verifier);
    }
    return _emptyProfilePasswords.putIfAbsent(
      profile,
      () => ProfilePassword.matches('', profile.verifier),
    );
  }

  @override
  Future<WorkspaceConnection> changeProfilePassword(
    String cuit,
    String current,
    String replacement,
  ) async {
    final connection = _profileDrive;
    if (connection == null ||
        _connection.status != ConnectionStatus.linked ||
        _operation != null ||
        _configuringArca ||
        _maintainingData ||
        _issuingInvoice ||
        _invoiceSync != null) {
      throw const WorkspaceFailure(
        'Conectate a Google Drive para cambiar la contraseña de un perfil.',
      );
    }
    return _exclusive(() async {
      try {
        final (drive, session) = connection;
        final profiles = await drive.listProfiles();
        final profile = profiles.where((item) => item.cuit == cuit).firstOrNull;
        if (profile == null)
          throw const WorkspaceFailure('El perfil ya no está disponible.');
        if (!await _matchesProfilePassword(profile, current)) {
          throw const WorkspaceFailure('La contraseña actual es incorrecta.');
        }
        if (cuit == _defaultProfile) {
          await _secure.delete(key: _startupInvoiceKey(session));
        }
        final verifier = await ProfilePassword.create(replacement);
        await drive.updateProfilePassword(profile, verifier);
        final updated = (
          folder: profile.folder,
          cuit: profile.cuit,
          verifier: verifier,
        );
        _emptyProfilePasswords.remove(profile);
        if (_openedProfiles.remove(profile) case final cached?) {
          _openedProfiles[updated] = cached;
        }
        if (_profileCertificates.remove(profile) case final certificate?) {
          _profileCertificates[updated] = certificate;
        }
        _emptyProfilePasswords[updated] = Future.value(replacement.isEmpty);
        if (activeProfile == cuit) _active = updated;
        _profiles = [
          for (final item in profiles) item == profile ? updated : item,
        ];
        return session.state(ConnectionStatus.linked);
      } on WorkspaceFailure {
        rethrow;
      } on Exception {
        throw const WorkspaceFailure(
          'No se pudo cambiar la contraseña del perfil.',
        );
      }
    });
  }

  @override
  Future<WorkspaceConnection> deleteProfile(
    String cuit,
    String password,
  ) async {
    if (_operation != null ||
        _maintainingData ||
        _issuingInvoice ||
        _configuringArca ||
        _invoiceSync != null ||
        _catalogOperations.isNotEmpty) {
      throw const WorkspaceFailure(
        'Esperá a que termine la operación en curso.',
      );
    }
    final connection = _profileDrive;
    if (connection == null || _connection.status != ConnectionStatus.linked) {
      throw const WorkspaceFailure(
        'Conectate a Google Drive para eliminar un perfil.',
      );
    }
    return _exclusive(() async {
      try {
        final (drive, session) = connection;
        final profiles = await drive.listProfiles();
        final profile = profiles.where((item) => item.cuit == cuit).firstOrNull;
        if (profile == null)
          throw const WorkspaceFailure('El perfil ya no está disponible.');
        if (!await _matchesProfilePassword(profile, password)) {
          throw const WorkspaceFailure(
            'La contraseña del perfil es incorrecta.',
          );
        }
        final latest = await drive.listProfiles();
        if (latest.length < 2)
          throw const WorkspaceFailure('Debe quedar al menos un perfil.');
        if (!latest.contains(profile)) {
          throw const WorkspaceFailure(
            'El perfil cambió. Volvé a abrir el selector.',
          );
        }
        final localRoot = await _profileRoot(session.ownerId, cuit);
        if (await _invoiceJournal(CsvWorkspace(localRoot)).exists()) {
          throw const WorkspaceFailure(
            'Resolvé el comprobante pendiente antes de eliminar el perfil.',
          );
        }
        await drive.archiveProfile(profile);
        _emptyProfilePasswords.remove(profile);
        _openedProfiles.remove(profile);
        _profileCertificates.remove(profile);
        _profiles = latest.where((item) => item != profile).toList();
        if (_active == profile) _forgetProfile();
        try {
          await _retireLocalProfile(session, cuit, localRoot);
        } on Exception {
          trace?.call(
            'ARCAde: la limpieza local del perfil eliminado quedó pendiente.',
          );
        }
        return session.state(ConnectionStatus.linked);
      } on WorkspaceFailure {
        rethrow;
      } on Exception {
        throw const WorkspaceFailure('No se pudo eliminar el perfil.');
      }
    });
  }

  Future<void> _retireLocalProfile(
    _Session session,
    String cuit,
    Directory root,
  ) async {
    final owner = await _accountRoot(session.ownerId);
    await ArcaCertificateSetup(
      crypto: certificateCrypto,
      client: _client,
      secure: _secure,
      accountRoot: root,
      scopeId: '${p.basename(owner.path)}.$cuit',
    ).clearLocal();
    if (await root.exists()) {
      final archived = Directory(p.join(owner.path, 'archived_profiles'));
      await archived.create(recursive: true);
      await root.rename(p.join(archived.path, '$cuit-${const Uuid().v7()}'));
    }
  }

  Future<WorkspaceConnection> _selectProfile(
    String cuit,
    String password, {
    bool create = false,
  }) async {
    if (!isProfileCuit(cuit)) {
      throw const WorkspaceFailure('Ingresá los 11 dígitos del CUIT/CUIL.');
    }
    if (!create && !_maintainingData && !_issuingInvoice && !_configuringArca) {
      await _operation;
      final connected = _profileDrive;
      final profile = _profiles.where((item) => item.cuit == cuit).firstOrNull;
      final cached = _openedProfiles[profile];
      if (connected != null &&
          profile != null &&
          cached != null &&
          _connection.status == ConnectionStatus.linked &&
          _operation == null) {
        if (!await _matchesProfilePassword(profile, password)) {
          throw const WorkspaceFailure(
            'La contraseña del perfil es incorrecta.',
          );
        }
        if (_openedProfiles[profile] == cached &&
            _operation == null &&
            !_maintainingData &&
            !_issuingInvoice &&
            !_configuringArca &&
            _connection.status == ConnectionStatus.linked) {
          final (drive, session) = _profileDrive!;
          _forgetProfile();
          _active = profile;
          _local = cached.local;
          _localScope = cached.scope;
          await _restoreWhatsAppAddress(drive, profile.folder);
          _attachDrive(drive, profile.folder);
          _reopeningProfile = true;
          trace?.call('ARCAde: perfil reabierto desde este dispositivo.');
          return session.state(ConnectionStatus.linked);
        }
      }
      await _invoiceSync;
    }
    if (_operation != null ||
        _maintainingData ||
        _issuingInvoice ||
        _configuringArca ||
        _invoiceSync != null) {
      throw const WorkspaceFailure(
        'Esperá a que termine la operación en curso.',
      );
    }
    if (_profileDrive == null ||
        _connection.status != ConnectionStatus.linked) {
      throw const WorkspaceFailure(
        'Conectate a Google Drive para abrir un perfil.',
      );
    }
    return _exclusive(() async {
      try {
        final refreshed =
            !create &&
                _driveCheckAge.isRunning &&
                _driveCheckAge.elapsed < _driveCheckWindow
            ? _connection
            : await _restore();
        final connected = _profileDrive;
        if (refreshed.status != ConnectionStatus.linked || connected == null) {
          throw WorkspaceFailure(
            refreshed.message ??
                'Conectate a Google Drive para abrir un perfil.',
          );
        }
        final (drive, session) = connected;
        var available = _profiles;
        var profile = available.where((item) => item.cuit == cuit).firstOrNull;
        if (create) {
          if (profile != null)
            throw const WorkspaceFailure('Ese CUIT/CUIL ya tiene un perfil.');
          final archived = await drive.archivedProfile(cuit);
          if (archived != null) {
            if (!await ProfilePassword.matches(password, archived.verifier)) {
              throw const WorkspaceFailure(
                'Ingresá la contraseña anterior del perfil archivado.',
              );
            }
            await _recoverLocalProfile(session, archived);
            await drive.reactivateProfile(archived);
          } else {
            await drive.createIssuerProfile(
              cuit,
              await ProfilePassword.create(password),
            );
          }
          available = await drive.listProfiles();
          profile = available.where((item) => item.cuit == cuit).firstOrNull;
          if (profile != null && _projectConfiguration(cuit) == null) {
            await _editProjectConfiguration(drive, cuit, {
              'passwordHash': password.isEmpty ? null : profile.verifier,
              'priceIncludesVat': false,
              'includeSkuOnInvoice': false,
              'syncInterval': {
                'amount': defaultSyncInterval.amount,
                'unit': defaultSyncInterval.unit.name,
              },
            });
          }
        }
        if (profile == null)
          throw const WorkspaceFailure('El perfil no está disponible.');
        if (!await _matchesProfilePassword(profile, password)) {
          throw const WorkspaceFailure(
            'La contraseña del perfil es incorrecta.',
          );
        }
        final root = await _profileRoot(session.ownerId, cuit);
        final binding = File(p.join(root.path, '.drive-profile'));
        final boundFolder = await binding.exists()
            ? await binding.readAsString()
            : null;
        final local = CsvWorkspace(root);
        if (boundFolder != profile.folder) {
          await drive.prepareProfile(profile);
          if (boundFolder != null) {
            await _retireLocalProfile(session, cuit, root);
          }
        }
        await local.initialize();
        if (boundFolder != profile.folder) {
          await binding.writeAsString(profile.folder, flush: true);
        }
        _forgetProfile();
        _local = local;
        _localScope =
            '${p.basename((await _accountRoot(session.ownerId)).path)}.$cuit';
        _active = profile;
        await _restoreWhatsAppAddress(drive, profile.folder);
        _openedProfiles[profile] = (local: local, scope: _localScope!);
        _emptyProfilePasswords[profile] = Future.value(password.isEmpty);
        _profiles = available;
        _attachDrive(drive, profile.folder);
        trace?.call('ARCAde: perfil de emisor abierto.');
        return session.state(ConnectionStatus.linked);
      } on WorkspaceFailure {
        rethrow;
      } on Exception {
        throw const WorkspaceFailure(
          'No se pudo abrir el perfil de ARCAde. Verificá la conexión con Drive.',
        );
      }
    });
  }

  Future<void> _recoverLocalProfile(
    _Session session,
    DriveProfile profile,
  ) async {
    final destination = await _profileRoot(session.ownerId, profile.cuit);
    if (await destination.exists()) return;
    final owner = await _accountRoot(session.ownerId);
    final archived = Directory(p.join(owner.path, 'archived_profiles'));
    if (!await archived.exists()) return;
    await for (final entry in archived.list(followLinks: false)) {
      if (entry is! Directory ||
          !p.basename(entry.path).startsWith('${profile.cuit}-'))
        continue;
      final binding = File(p.join(entry.path, '.drive-profile'));
      if (await binding.exists() &&
          await binding.readAsString() == profile.folder) {
        await destination.parent.create(recursive: true);
        await entry.rename(destination.path);
        return;
      }
    }
  }

  @override
  Future<List<({String path, bool folder})>> driveInventory() async {
    final state = await _driveForRead();
    final access = _profileDrive;
    if (state.status != ConnectionStatus.linked || access == null) {
      throw const WorkspaceFailure('Google Drive no está conectado.');
    }
    final files = await access.$1.privateInventory();
    if (!_demo) return files;
    return [
      (path: '/demo', folder: true),
      for (final file in files)
        (path: '/demo${file.path}', folder: file.folder),
    ];
  }

  @override
  PadronService? get padron => _padron;

  @override
  bool get isConfigured => _oauth != null;

  Future<GoogleOAuthClient?> _readOauth() async {
    if (_demo) {
      return GoogleOAuthClient(
        clientId: 'arcade-demo',
        clientSecret: '',
        httpClient: _client,
      );
    }
    final assets = await AssetManifest.loadFromAssetBundle(rootBundle);
    if (!assets.listAssets().contains(_oauthAsset)) return null;
    final contents = await rootBundle.loadString(_oauthAsset);
    final config = DesktopOauthConfig.parse(contents);
    return GoogleOAuthClient(
      clientId: config.clientId,
      clientSecret: config.clientSecret,
      httpClient: _client,
    );
  }

  Future<({String token, String sender})?> _gmailSession() async {
    final raw = await _secure.read(key: _gmailTokenKey);
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data case {'token': final String token, 'sender': final String sender}
        when token.isNotEmpty && validInvoiceEmail(sender)) {
      return (token: token, sender: sender);
    }
    return null;
  }

  final _pendingGoogleAuthorization = ValueNotifier<Uri?>(null);

  @override
  ValueListenable<Uri?> get pendingGoogleAuthorization =>
      _pendingGoogleAuthorization;

  Future<({String accessToken, String refreshToken})> _authorizeGoogle(
    GoogleOAuthClient oauth,
  ) async {
    final launch = launchBrowser;
    final completionLanguage = _demo || showBrowserCompletion
        ? await loadLanguage(
            Platform.environment[interfaceLanguageEnvironment] ?? 'es',
          )
        : null;
    final ({String accessToken, String refreshToken}) tokens;
    try {
      tokens = await LoopbackOAuth(
        client: oauth,
        demo: _demo,
        launch: launch == null
            ? _openExternal
            : (url) async {
                _pendingGoogleAuthorization.value = url;
                unawaited(_tryGoogleBrowser(launch, url));
                return true;
              },
        launchSession: launchSession,
        completionLanguage: completionLanguage,
        trace: trace,
      ).authorize();
    } finally {
      _pendingGoogleAuthorization.value = null;
    }
    return tokens;
  }

  Future<void> _tryGoogleBrowser(
    Future<bool> Function(Uri) launch,
    Uri url,
  ) async {
    try {
      if (await launch(url)) return;
    } on Exception {
      // The authorization URL remains available for a manual launch.
    }
    trace?.call('Google OAuth: el navegador no se pudo abrir automáticamente.');
  }

  @override
  Future<String?> gmailSender() async => (await _gmailSession())?.sender;

  @override
  Future<void> configureGmail(String sender) async {
    if (!validInvoiceEmail(sender)) {
      throw const WorkspaceFailure('Ingresá un correo Gmail válido.');
    }
    if (_connection.status != ConnectionStatus.linked) {
      throw const WorkspaceFailure(
        'Vinculá Google Drive antes de configurar Gmail.',
      );
    }
    final client = _demo ? _client : http.Client();
    try {
      final tokens = await _authorizeGoogle(
        _gmailOauth(client, loginHint: sender),
      );
      await _secure.write(
        key: _gmailTokenKey,
        value: jsonEncode({'token': tokens.refreshToken, 'sender': sender}),
      );
      await onLinked?.call();
    } finally {
      if (!_demo) client.close();
    }
  }

  @override
  Future<void> disconnectGmail() => _secure.delete(key: _gmailTokenKey);

  GoogleOAuthClient _gmailOauth(http.Client client, {String? loginHint}) {
    final oauth = _oauth;
    if (oauth == null) {
      throw const WorkspaceFailure(
        'La configuración OAuth de Google no está disponible.',
      );
    }
    // Gmail credentials and messages stay out of the Drive diagnostics client.
    return GoogleOAuthClient(
      clientId: oauth.clientId,
      clientSecret: oauth.clientSecret,
      httpClient: client,
      scopes: gmailScopes,
      loginHint: loginHint,
    );
  }

  String? get _whatsappStorageKey {
    final scope = _localScope;
    return scope == null ? null : 'arcade.whatsapp.$scope';
  }

  String? _whatsappAddress;

  @override
  bool get whatsappConfigured => !_demo && _whatsappAddress != null;

  Future<({String address, String credentials})?> _readWhatsAppPairing(
    String key,
  ) async {
    final raw = await _secure.read(key: key);
    if (raw == null) return null;
    return _decodeWhatsAppPairing(raw);
  }

  static ({String address, String credentials})? _decodeWhatsAppPairing(
    String raw,
  ) {
    final decoded = jsonDecode(raw);
    if (decoded case {'version': 1, 'unlinked': true} ||
        {'version': 1, 'backupRemoved': true}) return null;
    if (decoded
        case {
          'version': 1,
          'address': final String address,
          'credentials': final String credentials,
        }
        when address.isNotEmpty && credentials.isNotEmpty) {
      return (address: address, credentials: credentials);
    }
    throw const WorkspaceFailure(
      'La vinculación guardada de WhatsApp no es válida.',
    );
  }

  static bool _isLocalWhatsAppPairing(String? raw) {
    final decoded = raw == null ? null : jsonDecode(raw);
    return switch (decoded) {
      {'backupToDrive': false} => true,
      _ => false,
    };
  }

  Future<void> _restoreWhatsAppAddress(GoogleDrive drive, String folder) async {
    final key = _whatsappStorageKey;
    if (key == null) return;
    bool isCurrent() => _whatsappStorageKey == key && _active?.folder == folder;
    try {
      final remote = await drive.readWhatsAppBackup(folder);
      if (!isCurrent()) return;
      final local = await _secure.read(key: key);
      if (!isCurrent()) return;
      if (_isLocalWhatsAppPairing(local)) {
        _whatsappAddress = _decodeWhatsAppPairing(local!)?.address;
        return;
      }
      if (remote == null) {
        if (local == null) return;
        final pairing = _decodeWhatsAppPairing(local);
        if (pairing == null) return;
        _whatsappAddress = pairing.address;
        await drive.writeWhatsAppBackup(folder, local);
        trace?.call('WhatsApp: autorización local respaldada en Drive.');
        return;
      }
      if (jsonDecode(remote.content) case {'version': 1, 'backupRemoved': true}) {
        final pairing = local == null ? null : _decodeWhatsAppPairing(local);
        if (pairing != null) {
          await _secure.write(key: key, value: _localWhatsAppRecord(pairing));
        }
        if (isCurrent()) _whatsappAddress = pairing?.address;
        return;
      }
      final pairing = _decodeWhatsAppPairing(remote.content);
      if (pairing == null) {
        await _secure.delete(key: key);
      } else {
        await _secure.write(key: key, value: remote.content);
      }
      if (isCurrent()) _whatsappAddress = pairing?.address;
    } on Object catch (error) {
      trace?.call(
        'WhatsApp: no se pudo sincronizar la autorización con Drive '
        '(${error.runtimeType}).',
      );
      if (!isCurrent()) return;
      try {
        await pairedWhatsAppAddress();
      } on Object catch (error) {
        trace?.call(
          'WhatsApp: no se pudo leer la autorización local '
          '(${error.runtimeType}).',
        );
      }
    }
  }

  @override
  Future<String?> pairedWhatsAppAddress() async {
    final key = _whatsappStorageKey;
    if (key == null) return null;
    final record = await _readWhatsAppPairing(key);
    if (_whatsappStorageKey != key) return null;
    return _whatsappAddress = record?.address;
  }

  Future<(GoogleDrive, String)> _whatsAppDriveAccess(String key) async {
    final folder = _active?.folder;
    final connection = await _driveForRead();
    final access = _certificateAccess;
    if (connection.status != ConnectionStatus.linked ||
        access == null ||
        access.$2 != folder ||
        _whatsappStorageKey != key) {
      throw const WorkspaceFailure(
        'Conectate a Drive y abrí el perfil para actualizar WhatsApp.',
      );
    }
    return access;
  }

  @override
  Future<void> saveWhatsAppPairing(String address, String credentials, {bool backupToDrive = true}) async {
    final key = _whatsappStorageKey;
    if (key == null) {
      throw const WorkspaceFailure('Abrí el perfil para actualizar WhatsApp.');
    }
    final raw = jsonEncode({
      'version': 1,
      'address': address,
      'credentials': credentials,
      if (!backupToDrive) 'backupToDrive': false,
    });
    if (!backupToDrive) {
      final current = await _readWhatsAppPairing(key);
      if (current != null &&
          current != (address: address, credentials: credentials)) {
        throw const WorkspaceFailure(
          'Desvinculá el dispositivo anterior antes de volver a vincular.',
        );
      }
      await _secure.write(key: key, value: raw);
      if (_whatsappStorageKey == key) _whatsappAddress = address;
      return;
    }
    final (drive, folder) = await _whatsAppDriveAccess(key);
    final remote = await drive.readWhatsAppBackup(folder);
    final current = remote == null
        ? await _readWhatsAppPairing(key)
        : _decodeWhatsAppPairing(remote.content);
    if (current != null &&
        current != (address: address, credentials: credentials)) {
      throw const WorkspaceFailure(
        'Desvinculá el dispositivo anterior antes de volver a vincular.',
      );
    }
    await drive.writeWhatsAppBackup(
      folder,
      raw,
      id: remote?.id,
      etag: remote?.etag,
    );
    await _secure.write(key: key, value: raw);
    if (_whatsappStorageKey == key && _active?.folder == folder) {
      _whatsappAddress = address;
    }
  }

  @override
  Future<({bool arca, bool whatsapp})> authorizationBackups() async {
    final access = _certificateAccess;
    if (_demo || access == null) return (arca: false, whatsapp: false);
    final (drive, folder) = access;
    final results = await Future.wait([
      drive.hasArcaCertificateBackup(folder),
      drive.readWhatsAppBackup(folder).then(
        (remote) => remote != null && _decodeWhatsAppPairing(remote.content) != null,
      ),
    ]);
    return (arca: results[0], whatsapp: results[1]);
  }

  @override
  Future<void> deleteArcaAuthorizationBackup() =>
      _withArcaCertificate((setup, _) async {
        final (drive, folder) = _certificateAccess!;
        await _certificateBackupChecks[folder];
        await setup.disableDriveBackup();
        await drive.deleteArcaCertificateBackups(folder);
      }, reuseDriveCheck: true);

  static String _localWhatsAppRecord(({String address, String credentials}) pairing) =>
      jsonEncode({
        'version': 1,
        'address': pairing.address,
        'credentials': pairing.credentials,
        'backupToDrive': false,
      });

  @override
  Future<void> deleteWhatsAppAuthorizationBackup() async {
    final key = _whatsappStorageKey;
    if (key == null) throw const WorkspaceFailure('Abrí el perfil para actualizar WhatsApp.');
    final (drive, folder) = await _whatsAppDriveAccess(key);
    final remote = await drive.readWhatsAppBackup(folder);
    if (remote == null || _decodeWhatsAppPairing(remote.content) == null) return;
    final local = await _readWhatsAppPairing(key);
    final pairing = local ?? _decodeWhatsAppPairing(remote.content)!;
    await _secure.write(key: key, value: _localWhatsAppRecord(pairing));
    // A marker prevents devices using the previous backup from uploading it again.
    await drive.writeWhatsAppBackup(
      folder,
      jsonEncode({'version': 1, 'backupRemoved': true}),
      id: remote.id,
      etag: remote.etag,
    );
    if (_whatsappStorageKey == key) _whatsappAddress = pairing.address;
  }

  @override
  Future<void> unlinkWhatsApp() => _removeWhatsAppPairing(revoke: true);

  @override
  Future<void> clearLocalWhatsAppPairing() =>
      _removeWhatsAppPairing(revoke: false);

  Future<void> _removeWhatsAppPairing({required bool revoke}) async {
    final key = _whatsappStorageKey;
    if (key == null) {
      throw const WorkspaceFailure('Abrí el perfil para actualizar WhatsApp.');
    }
    final raw = await _secure.read(key: key);
    if (_isLocalWhatsAppPairing(raw)) {
      final pairing = _decodeWhatsAppPairing(raw!);
      if (revoke && pairing != null) {
        await unlinkWhatsAppDevice(
          pairing.credentials,
          trace: (message) => trace?.call('WhatsApp: $message'),
        );
      }
      await _secure.write(
        key: key,
        value: jsonEncode({'version': 1, 'unlinked': true, 'backupToDrive': false}),
      );
      if (_whatsappStorageKey == key) _whatsappAddress = null;
      return;
    }
    final (drive, folder) = await _whatsAppDriveAccess(key);
    final remote = await drive.readWhatsAppBackup(folder);
    if (revoke) {
      final local = await _readWhatsAppPairing(key);
      final pairing = remote == null
          ? local
          : _decodeWhatsAppPairing(remote.content);
      if (local != null && pairing != null && pairing != local) {
        throw const WorkspaceFailure(
          'Otro dispositivo cambió la vinculación de WhatsApp. Volvé a abrir el perfil.',
          httpStatus: 412,
        );
      }
      if (pairing != null) {
        await unlinkWhatsAppDevice(
          pairing.credentials,
          trace: (message) => trace?.call('WhatsApp: $message'),
        );
      }
    }
    // Keep a marker so an older device cannot restore its cached session to Drive.
    await drive.writeWhatsAppBackup(
      folder,
      jsonEncode({'version': 1, 'unlinked': true}),
      id: remote?.id,
      etag: remote?.etag,
    );
    await _secure.delete(key: key);
    if (_whatsappStorageKey == key && _active?.folder == folder) {
      _whatsappAddress = null;
    }
    trace?.call('WhatsApp: autorización eliminada del dispositivo y de Drive.');
  }

  @override
  Future<Client?> invoiceEmailClient(IssuedInvoice invoice) =>
      invoiceContact(invoice);

  @override
  Future<Client?> invoiceContact(IssuedInvoice invoice) async {
    final local = _local;
    if (local == null || invoice.id.issuer != activeProfile) return null;
    final clients = await local.clients();
    if (!identical(local, _local)) return null;
    final taxId = invoice.receiverTaxId?.trim();
    if (taxId != null && taxId.isNotEmpty) {
      return clients.where((client) => client.taxId == taxId).singleOrNull;
    }
    final details = await _invoiceDetails(invoice);
    if (!identical(local, _local)) return null;
    final id = details.invoice[1];
    return clients.where((client) => client.id == id).singleOrNull;
  }

  @override
  Future<void> sendInvoiceWhatsApp(
    IssuedInvoice invoice, {
    required String phone,
    String markdown = '',
    DocumentTemplate? template,
  }) async {
    final key = _whatsappStorageKey;
    final pairing = key == null ? null : await _readWhatsAppPairing(key);
    if (key == null ||
        pairing == null ||
        !whatsappConfigured ||
        _connection.status != ConnectionStatus.linked) {
      throw const WorkspaceFailure(
        'Configurá WhatsApp para enviar comprobantes.',
      );
    }
    final pdf = await invoicePdf(invoice);
    final current = await invoiceContact(invoice);
    if (normalizeWhatsAppPhone(current?.mobile) != phone) {
      throw const WorkspaceFailure(
        'Cambió el número del cliente. Volvé a revisar el envío.',
      );
    }
    if (await _readWhatsAppPairing(key) != pairing ||
        key != _whatsappStorageKey ||
        _connection.status != ConnectionStatus.linked) {
      throw const WorkspaceFailure(
        'Cambió la vinculación de WhatsApp. Volvé a revisar el envío.',
      );
    }
    await sendWhatsAppPdf(
      pairing.credentials,
      phone: phone,
      filename: invoicePdfFilename(
        issuer: invoice.id.issuer,
        documentType: invoice.id.documentType,
        pointOfSale: invoice.id.pointOfSale,
        number: invoice.id.number,
      ),
      caption: template == null
          ? markdown
          : renderInvoiceEmail(template.body, current!),
      bytes: pdf,
      trace: (message) => trace?.call('WhatsApp: $message'),
    );
  }

  @override
  Future<void> sendInvoiceEmail(
    IssuedInvoice invoice, {
    required String address,
    String subject = '',
    String body = '',
    DocumentTemplate? template,
  }) async {
    final session = await _gmailSession();
    if (session == null) {
      throw const WorkspaceFailure('Configurá Gmail para enviar comprobantes.');
    }
    final pdf = await invoicePdf(invoice);
    final latest = await invoiceEmailClient(invoice);
    if (latest?.email?.trim() != address) {
      throw const WorkspaceFailure(
        'Cambió el correo del cliente. Volvé a revisar el envío.',
      );
    }
    final client = _demo ? _client : http.Client();
    try {
      final access = await _gmailOauth(client).refresh(session.token);
      if (await _gmailSession() != session) {
        throw const WorkspaceFailure(
          'Cambió la conexión de Gmail. Volvé a revisar el envío.',
        );
      }
      if (access.refreshToken case final refreshed?) {
        await _secure.write(
          key: _gmailTokenKey,
          value: jsonEncode({'token': refreshed, 'sender': session.sender}),
        );
      }
      final sentAt = DateTime.now();
      await sendGmailPdf(
        client,
        access.accessToken,
        invoice,
        sender: session.sender,
        address: address,
        subject: template == null
            ? subject
            : renderInvoiceEmail(template.subject, latest!, sentAt: sentAt),
        body: template == null
            ? body
            : renderInvoiceEmail(template.body, latest!, sentAt: sentAt),
        pdf: pdf,
      );
    } finally {
      if (!_demo) client.close();
    }
  }

  @override
  Future<WorkspaceConnection> restore() => _exclusive(_restore);

  @override
  Future<WorkspaceConnection> connect() => _exclusive(_connect);

  @override
  Future<WorkspaceConnection> disconnect() async {
    if (_configuringArca || _maintainingData || _issuingInvoice) {
      throw const WorkspaceFailure(
        'Esperá a que termine la operación en curso.',
      );
    }
    return _exclusive(_disconnect);
  }

  Future<WorkspaceConnection> _exclusive(
    Future<WorkspaceConnection> Function() task,
  ) => _operation ??= task()
      .then((state) => _connection = state)
      .whenComplete(() => _operation = null);

  void _attachDrive(GoogleDrive drive, String folder) {
    final local = _local;
    final cuit = activeProfile;
    _exportRecords = () async => drive.exportPrivateRecords(
      folder,
      catalog: await local?.backupCatalog(),
      cuit: cuit,
      demo: _demo,
    );
    _certificateAccess = (drive, folder);
  }

  bool get _canReuseDriveCheck =>
      _operation == null &&
      _connection.status == ConnectionStatus.linked &&
      _certificateAccess != null &&
      _driveCheckAge.isRunning &&
      _driveCheckAge.elapsed < _driveCheckWindow;

  Future<WorkspaceConnection> _driveForRead() {
    if (_canReuseDriveCheck) {
      trace?.call('Drive: reutilizando verificación reciente.');
      return Future.value(_connection);
    }
    return restore();
  }

  Future<WorkspaceConnection> _restore() async {
    _driveCheckAge.stop();
    for (var attempt = 0; ; attempt++) {
      try {
        return await _restoreSession(retry: attempt == 0);
      } on Exception catch (error) {
        if (attempt != 0 ||
            (!_isTemporary(error) &&
                !(error is WorkspaceFailure && error.httpStatus == 401))) {
          rethrow;
        }
        trace?.call('Google Drive: reintentando la verificación de acceso.');
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
    }
  }

  Future<WorkspaceConnection> _restoreSession({required bool retry}) async {
    _Session? session;
    _exportRecords = null;
    _certificateAccess = null;
    try {
      _oauth = null;
      final oauth = _oauth = await _readOauth();
      session = await _load();
      if (session == null) {
        return const WorkspaceConnection(ConnectionStatus.unlinked);
      }
      final refreshToken = session.refreshToken;
      if (refreshToken == null) return session.state(ConnectionStatus.unlinked);
      if (oauth == null || session.clientId != oauth.clientId) {
        return session.state(
          ConnectionStatus.blocked,
          'Restaurá la configuración OAuth original para reconectar.',
        );
      }
      trace?.call('Google OAuth: renovando el acceso.');
      final tokens = await oauth.refresh(refreshToken);
      trace?.call('Google OAuth: acceso renovado.');
      if (tokens.refreshToken != null) {
        await _save(session.withToken(tokens.refreshToken!));
      }
      final drive = GoogleDrive(_client, tokens.accessToken, trace: trace);
      final results = await Future.wait<Object>([
        drive.identity(),
        drive.listProfiles(),
      ]);
      if ((results.first as DriveIdentity).id != session.ownerId) {
        return session.state(
          ConnectionStatus.blocked,
          'La cuenta no coincide con los datos locales.',
        );
      }
      await _applyProfiles(drive, session, results.last as List<DriveProfile>);
      _driveCheckAge
        ..reset()
        ..start();
      return session.state(ConnectionStatus.linked);
    } on WorkspaceFailure catch (failure) {
      if (retry && failure.httpStatus == 401) rethrow;
      return session?.state(ConnectionStatus.blocked, failure.message) ??
          WorkspaceConnection(
            ConnectionStatus.blocked,
            message: failure.message,
          );
    } on Object catch (error) {
      if (retry && _isTemporary(error)) rethrow;
      if (_isTemporary(error) &&
          session != null &&
          session.refreshToken != null) {
        if (_local == null) {
          try {
            if (await _readLocalProfile(session) case (
              final profile,
              final local,
            )) {
              _active = profile;
              _profiles = [profile];
              _defaultProfile = profile.cuit;
              _local = local;
              _localScope =
                  '${p.basename(p.dirname(p.dirname(local.root.path)))}.${profile.cuit}';
              _openedProfiles[profile] = (local: local, scope: _localScope!);
              trace?.call(
                'ARCAde: perfil predeterminado abierto sin conexión.',
              );
            }
          } on Exception {
            trace?.call(
              'ARCAde: no se pudo abrir el perfil local sin conexión.',
            );
          }
        }
        return session.state(
          ConnectionStatus.offline,
          _local == null
              ? 'Sin conexión con Google. Conectate para abrir el perfil.'
              : 'Sin conexión con Google. Los cambios quedan pendientes en este dispositivo.',
        );
      }
      return session?.state(
            ConnectionStatus.blocked,
            'No se pudo verificar la cuenta ni abrir el almacenamiento local.',
          ) ??
          const WorkspaceConnection(
            ConnectionStatus.blocked,
            message: 'No se pudo leer la configuración local segura.',
          );
    }
  }

  Future<WorkspaceConnection> _disconnect() async {
    _driveCheckAge.stop();
    _configuration = null;
    _emptyProfilePasswords.clear();
    _openedProfiles.clear();
    _profileCertificates.clear();
    try {
      final session = await _load();
      if (session == null) {
        return const WorkspaceConnection(ConnectionStatus.unlinked);
      }
      await _clearLocalArca(session.ownerId);
      _forgetProfile();
      _profileDrive = null;
      _profiles = [];
      final disconnected = session.withToken(null);
      await _save(disconnected);
      trace?.call('Google OAuth: sesión cerrada en este dispositivo.');
      return disconnected.state(
        ConnectionStatus.unlinked,
        'Cuenta desvinculada de este dispositivo. Podés volver a vincularla.',
      );
    } on WorkspaceFailure {
      rethrow;
    } on Exception {
      throw const WorkspaceFailure(
        'No se pudo completar la desvinculación. Volvé a intentar.',
      );
    }
  }

  Future<WorkspaceConnection> _connect() async {
    _driveCheckAge.stop();
    _configuration = null;
    _emptyProfilePasswords.clear();
    _openedProfiles.clear();
    _profileCertificates.clear();
    final oauth = _oauth;
    if (oauth == null) {
      throw const WorkspaceFailure(
        'Esta compilación necesita la configuración OAuth de escritorio de ARCAde.',
      );
    }
    try {
      final previous = await _load();
      if (previous != null && previous.clientId != oauth.clientId) {
        throw const WorkspaceFailure(
          'Restaurá el cliente OAuth original antes de reconectar estos datos.',
        );
      }
      trace?.call('Google OAuth: iniciando autorización en el navegador.');
      final tokens = await _authorizeGoogle(oauth);
      trace?.call(
        'Google OAuth: autorización completada y permisos verificados.',
      );
      final drive = GoogleDrive(_client, tokens.accessToken, trace: trace);
      final identity = await drive.identity();
      if (previous != null && previous.ownerId != identity.id) {
        throw const WorkspaceFailure(
          'Elegí la cuenta de Google con la que se vincularon los datos de este dispositivo.',
        );
      }
      if (previous != null) await _clearLocalArca(identity.id);
      _forgetProfile();
      final session = _Session(
        oauth.clientId,
        identity.id,
        identity.label,
        tokens.refreshToken,
      );
      await _save(session);
      await _applyProfiles(drive, session, await drive.listProfiles());
      _driveCheckAge
        ..reset()
        ..start();
      await onLinked?.call();
      return session.state(ConnectionStatus.linked);
    } on WorkspaceFailure {
      rethrow;
    } on Object catch (error) {
      if (_isTemporary(error)) {
        throw const WorkspaceFailure(
          'No se pudo conectar con Google. Probá de nuevo cuando vuelva la conexión.',
        );
      }
      throw const WorkspaceFailure(
        'No se pudo completar la vinculación. Revisá el almacenamiento seguro y los permisos de Google.',
      );
    }
  }

  Future<Directory> _accountRoot(String ownerId) async {
    final support = await supportDirectory();
    final accountDirectory = sha256.convert(utf8.encode(ownerId)).toString();
    return Directory(p.join(support.path, 'workspace', accountDirectory));
  }

  Future<void> _clearLocalArca(String ownerId) async {
    _padron = null;
    _billing = null;
    try {
      final accountRoot = await _accountRoot(ownerId);
      final profiles = Directory(p.join(accountRoot.path, 'profiles'));
      if (await profiles.exists()) {
        await for (final entry in profiles.list(followLinks: false)) {
          final cuit = p.basename(entry.path);
          if (entry is! Directory || !isProfileCuit(cuit)) continue;
          await ArcaCertificateSetup(
            crypto: certificateCrypto,
            client: _client,
            secure: _secure,
            accountRoot: entry,
            scopeId: '${p.basename(accountRoot.path)}.$cuit',
          ).clearLocal(preserveIssuerDetails: true);
        }
      }
      trace?.call('ARCA: sesión y material del certificado local eliminados.');
    } on Exception {
      trace?.call(
        'ARCA: no se pudo eliminar el material del certificado local.',
      );
      throw const WorkspaceFailure(
        'No se pudo eliminar el certificado local de ARCA. Volvé a intentar.',
      );
    }
  }

  Future<_Session?> _load() async {
    try {
      final raw = await _secure.read(key: _sessionKey);
      return raw == null
          ? null
          : _Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on PlatformException catch (error) {
      trace?.call(
        'Google Drive: falló la lectura del almacén seguro (${error.code}).',
      );
      rethrow;
    }
  }

  Future<void> _save(_Session session) async {
    final raw = jsonEncode(session.toJson());
    await _secure.write(key: _sessionKey, value: raw);
    if (await _secure.read(key: _sessionKey) != raw) {
      throw const WorkspaceFailure(
        'No se pudo confirmar la actualización del almacenamiento seguro.',
      );
    }
  }

  @override
  Future<List<InvoiceDraft>> list() async => await _local?.list() ?? [];

  final _catalogOperations = <(String, String), Future<void>>{};

  Future<void> _syncCatalog(
    CsvWorkspace local,
    String table,
    (GoogleDrive, String) access,
  ) async {
    final snapshot = await local.catalogSyncSnapshot(table);
    final result = await access.$1.syncCatalog(
      access.$2,
      table,
      snapshot.rows,
      snapshot.mutations,
    );
    final confirmed = {
      for (final operation in snapshot.operationKeys.entries)
        if (result.accepted.containsKey(operation.value)) operation.key,
    };
    await local.mergeCatalog(table, result.rows, confirmed, result: result);
    trace?.call(
      'Drive: ${result.rows.length} registros sincronizados en $table. Conflictos: ${result.conflicts.length}.',
    );
  }

  @override
  Future<List<CatalogConflict>> catalogConflicts() async =>
      await _local?.catalogConflicts() ?? const [];

  @override
  Future<void> resolveCatalogConflict(
    CatalogConflict conflict,
    List<String>? row,
  ) => _trackWork(_writable.resolveCatalogConflict(conflict, row));

  @override
  Future<void> syncCatalogs() async {
    final local = _local;
    if (local == null || _maintainingData) {
      throw const WorkspaceFailure(
        'Abrí un perfil para sincronizar con Drive.',
      );
    }
    final status = await _driveForRead();
    final access = _certificateAccess;
    if (status.status != ConnectionStatus.linked ||
        access == null ||
        !identical(_local, local)) {
      throw WorkspaceFailure(
        status.message ?? 'Conectá Google Drive para sincronizar.',
      );
    }
    final errors = <String>[];
    final profile = _active;
    final key = _syncSettingsKeyValue;
    if (profile != null && _syncIntervalWrite == null) {
      try {
        await _queueSyncIntervalWrite(() async {
          final pending = await _secure.read(key: '$key.pending');
          if (pending != null) {
            await _uploadSyncInterval(access.$1, profile, key, pending);
          }
        });
      } on Exception {
        errors.add(
          'Quedó pendiente subir el intervalo de sincronización a Drive.',
        );
      }
    }
    await Future.wait([
      for (final table in catalogTables)
        () async {
          final key = (local.root.path, table);
          try {
            await (_catalogOperations[key] ??=
                _syncCatalog(local, table, access).whenComplete(() {
                  _catalogOperations.remove(key);
                }));
          } on Exception catch (error) {
            const names = {
              'clients': 'clientes',
              'products': 'productos',
              'templates': 'plantillas',
            };
            final detail = error is WorkspaceFailure ? ' ${error.message}' : '';
            errors.add('No se pudo sincronizar ${names[table]}.$detail');
            trace?.call(
              'Drive: sincronización de $table interrumpida (${error.runtimeType}).$detail',
            );
          }
        }(),
    ]);
    if (errors.isNotEmpty) throw WorkspaceFailure(errors.join(' '));
  }

  @override
  Future<InvoiceIndex> cachedInvoices() async {
    final local = _local;
    if (local != null) {
      final cached = CsvInvoiceIndex(
        local.root,
        offline: _connection.status == ConnectionStatus.offline,
      );
      if (await cached.hasCurrentFormat()) return cached;
    }
    return DemoInvoiceIndex(const []);
  }

  static SyncInterval? _parseSyncInterval(String? raw) {
    final fields = raw?.split(':');
    if (fields == null || fields.length != 2) return null;
    final amount = int.tryParse(fields.first);
    final unit = SyncUnit.values
        .where((unit) => unit.name == fields.last)
        .firstOrNull;
    if (amount == null || amount < 1 || amount > 999999 || unit == null)
      return null;
    return (amount: amount, unit: unit);
  }

  Future<void>? _syncIntervalWrite;

  Future<void> _queueSyncIntervalWrite(Future<void> Function() action) async {
    final previous = _syncIntervalWrite;
    final write = () async {
      try {
        await previous;
      } on Exception {
        // A newer preference can still be saved after a failed upload.
      }
      await action();
    }();
    _syncIntervalWrite = write;
    try {
      await write;
    } finally {
      if (identical(_syncIntervalWrite, write)) _syncIntervalWrite = null;
    }
  }

  Future<void> _uploadSyncInterval(
    GoogleDrive drive,
    DriveProfile profile,
    String key,
    String raw,
  ) async {
    final interval = _parseSyncInterval(raw)!;
    await _editProjectConfiguration(drive, profile.cuit, {
      'syncInterval': {'amount': interval.amount, 'unit': interval.unit.name},
    });
    if (await _secure.read(key: '$key.pending') == raw) {
      await _secure.delete(key: '$key.pending');
    }
  }

  @override
  Future<SyncInterval> readSyncInterval() => _trackWork(_readSyncInterval());

  Future<SyncInterval> _readSyncInterval() async {
    final profile = _active;
    final access = _certificateAccess;
    final key = _syncSettingsKeyValue;
    final local = await _secure.read(key: key);
    if (profile == null ||
        access == null ||
        _connection.status != ConnectionStatus.linked) {
      return _parseSyncInterval(local) ?? defaultSyncInterval;
    }
    try {
      final pending = await _secure.read(key: '$key.pending');
      if (_parseSyncInterval(pending) case final interval?) return interval;
      if (_configuration == null) {
        await _configurationWrite;
        if (_configuration == null)
          await _editConfiguration(access.$1, (_, _) => false);
      }
      final project = _projectConfiguration(profile.cuit);
      if (configurationInterval(project?['syncInterval'])
          case final interval?) {
        final raw = '${interval.amount}:${interval.unit.name}';
        if (local != raw) await _secure.write(key: key, value: raw);
        return interval;
      }
      if (_parseSyncInterval(local) case final interval?) {
        await _queueSyncIntervalWrite(() async {
          if (await _secure.read(key: key) != local) return;
          await _secure.write(key: '$key.pending', value: local);
          await _uploadSyncInterval(access.$1, profile, key, local!);
        });
        return interval;
      }
      await _editConfiguration(access.$1, (_, projects) {
        final details = projects.putIfAbsent(
          profile.cuit,
          () => <String, dynamic>{},
        ) as Map<String, dynamic>;
        if (details.containsKey('syncInterval')) return false;
        details['syncInterval'] = {
          'amount': defaultSyncInterval.amount,
          'unit': defaultSyncInterval.unit.name,
        };
        return true;
      });
    } on Exception catch (error) {
      trace?.call(
        'Drive: no se pudo leer la preferencia de sincronización (${error.runtimeType}).',
      );
    }
    return _parseSyncInterval(local) ?? defaultSyncInterval;
  }

  @override
  Future<void> saveSyncInterval(SyncInterval interval) async {
    final profile = _active;
    if (profile == null)
      throw const WorkspaceFailure(
        'Abrí un perfil para guardar la sincronización.',
      );
    final key = _syncSettingsKeyValue;
    final raw = '${interval.amount}:${interval.unit.name}';
    await _queueSyncIntervalWrite(() async {
      await _secure.write(key: '$key.pending', value: raw);
      await _secure.write(key: key, value: raw);
      final status = await _driveForRead();
      final access = _certificateAccess;
      if (status.status != ConnectionStatus.linked ||
          access == null ||
          _active?.folder != profile.folder) {
        throw const WorkspaceFailure(
          'El intervalo se guardó en este equipo. Se subirá a Drive cuando vuelva la conexión.',
        );
      }
      try {
        await _uploadSyncInterval(access.$1, profile, key, raw);
      } on Exception {
        throw const WorkspaceFailure(
          'El intervalo se guardó en este equipo. La próxima sincronización volverá a intentar subirlo.',
        );
      }
    });
  }

  String get _syncSettingsKeyValue => 'arcade.drive.sync.${_localScope ?? ''}';

  @override
  Future<List<Client>> clients() async => await _local?.clients() ?? [];

  @override
  Future<int> pendingCount() async => await _local?.pendingCount() ?? 0;

  @override
  Future<void> addClient(Client client) =>
      _trackWork(_writable.addClient(client));

  @override
  Future<void> updateClient(Client client) =>
      _trackWork(_writable.updateClient(client));

  @override
  Future<void> deleteClient(String id) =>
      _trackWork(_writable.deleteClient(id));

  @override
  Future<List<List<String>>> clientGroups() async =>
      await _local?.clientGroups() ?? [];

  @override
  Future<Map<String, String>> clientGroupNames() async =>
      await _local?.clientGroupNames() ?? {};

  @override
  Future<void> addClientGroup(List<String> path) =>
      _trackWork(_writable.addClientGroup(path));

  @override
  Future<List<DocumentTemplate>> templates() async =>
      await _local?.templates() ?? const [];

  @override
  Future<void> saveTemplate(DocumentTemplate template) =>
      _trackWork(_writable.saveTemplate(template));

  @override
  Future<void> deleteTemplate(String id) =>
      _trackWork(_writable.deleteTemplate(id));

  @override
  Future<List<Product>> products() async => await _local?.products() ?? [];

  @override
  Future<void> addProduct(
    String description,
    Money price,
    String? sku, {
    String? groupId,
  }) => _trackWork(
    _writable.addProduct(description, price, sku, groupId: groupId),
  );

  @override
  Future<Map<String, String>> productGroups() async =>
      await _local?.productGroups() ?? {};

  @override
  Future<void> addProductGroup(String name) =>
      _trackWork(_writable.addProductGroup(name));

  @override
  Future<void> updateProduct(Product product) =>
      _trackWork(_writable.updateProduct(product));

  @override
  Future<void> deleteProduct(String id) =>
      _trackWork(_writable.deleteProduct(id));

  @override
  Future<InvoiceIndex> syncInvoices() {
    if (_maintainingData || _issuingInvoice) {
      return Future.error(
        const WorkspaceFailure(
          'Esperá a que termine la operación con los CSV.',
        ),
      );
    }
    return _invoiceSync ??= _syncInvoices().whenComplete(() {
      _invoiceSync = null;
    });
  }

  Future<InvoiceIndex> _syncInvoices() async {
    final current = _local;
    final hasJournal =
        current != null && await _invoiceJournal(current).exists();
    final status = await (hasJournal ? restore() : _driveForRead());
    final local = _local;
    if (local == null || !identical(local, current) || !status.allowsEdits) {
      throw WorkspaceFailure(
        status.message ?? 'Vinculá Google para actualizar las facturas.',
      );
    }

    final cache = CsvInvoiceIndex(local.root);
    final access = _certificateAccess;
    if (status.status == ConnectionStatus.linked && access != null) {
      try {
        final journal = _invoiceJournal(local);
        if (await journal.exists()) {
          final lock = await _lockInvoiceJournal(journal);
          try {
            if (await journal.exists()) {
              final saved = await _readInvoiceJournal(journal);
              if (saved['row'] != null) {
                await _publishInvoiceJournal(
                  journal,
                  saved,
                  access.$1,
                  access.$2,
                  local,
                );
              }
            }
          } finally {
            await lock.close();
          }
        }
        await _syncPrivateInvoiceRecords(cache, access.$1, access.$2);
        unawaited(_refreshBillingStatistics(local));
      } on Object catch (error) {
        _driveCheckAge.stop();
        if (_isTemporary(error) && await cache.hasCurrentFormat()) {
          return CsvInvoiceIndex(local.root, offline: true);
        }
        rethrow;
      }
      return cache;
    }
    if (await cache.hasCurrentFormat())
      return CsvInvoiceIndex(local.root, offline: true);
    throw const WorkspaceFailure(
      'La primera descarga de facturas requiere conexión con Google.',
    );
  }

  Future<void> _syncPrivateInvoiceRecords(
    CsvInvoiceIndex cache,
    GoogleDrive drive,
    String root,
  ) async {
    final entries = await drive.listPrivateInvoiceRecords(root);
    final snapshot = await cache.recordSnapshot();
    final previousInvoices = snapshot?['invoices'];
    final previous =
        snapshot?['format'] == 1 && previousInvoices is Map<String, dynamic>
        ? previousInvoices
        : null;
    final previousItems = snapshot?['items'];
    final cachedItems = CsvInvoiceIndex.privateItemRecords(
      previousItems is Map<String, dynamic> ? previousItems : null,
    );
    final records = <String, Map<String, Object>>{};
    final itemRecords = <String, Map<String, Object>>{};
    final unique = <String, InvoiceRecord>{};
    var downloads = 0;
    Future<InvoiceRecord> getRecord(PrivateInvoiceRecord entry) async {
      final cached = previous?[entry.id];
      if (cached is Map && cached['checksum'] == entry.checksum) {
        final fields = cached['row'];
        final ids = cached['itemIds'];
        if (fields is List &&
            ids is List &&
            fields.length == tableHeaders['invoices']!.length &&
            fields.every((field) => field is String) &&
            fields[3] == 'authorized' &&
            ids.every(
              (id) =>
                  cachedItems[id]?.checksum == entry.checksum &&
                  cachedItems[id]?.row[1] == fields[0],
            )) {
          final row = fields.cast<String>();
          if (sha256
                  .convert(utf8.encode(jsonEncode(row.sublist(11, 15))))
                  .toString() ==
              entry.key) {
            return (
              invoice: row,
              items: [for (final id in ids) cachedItems[id]!.row],
            );
          }
        }
      }
      downloads++;
      return drive.readInvoiceRecord(entry);
    }

    for (var offset = 0; offset < entries.length; offset += 8) {
      final batch = entries.skip(offset).take(8).toList();
      final documents = await Future.wait(batch.map(getRecord));
      for (final (index, record) in documents.indexed) {
        final entry = batch[index];
        final checksum = entry.checksum;
        final existing = unique[entry.key];
        if (existing != null &&
            encodeInvoiceRecord(existing) != encodeInvoiceRecord(record)) {
          throw const WorkspaceFailure(
            'Hay dos versiones privadas distintas de un mismo comprobante.',
          );
        }
        unique[entry.key] = record;
        records[entry.id] = {
          'checksum': checksum,
          'row': record.invoice,
          'itemIds': record.items.map((item) => item.first).toList(),
        };
        for (final item in record.items) {
          final saved = itemRecords[item.first];
          if (saved != null && jsonEncode(saved['row']) != jsonEncode(item)) {
            throw const WorkspaceFailure(
              'Hay dos renglones con el mismo UUID.',
            );
          }
          itemRecords[item.first] = {'checksum': checksum, 'row': item};
        }
      }
    }
    trace?.call(
      'Drive: ${entries.length} comprobantes privados listados, $downloads descargados.',
    );
    if (previous != null &&
        downloads == 0 &&
        records.length == previous.length &&
        records.keys.every(previous.containsKey) &&
        itemRecords.length == cachedItems.length) {
      return;
    }
    await cache.replace(
      unique.values.map((record) => IssuedInvoiceRow(record.invoice)).toList(),
      revision: jsonEncode({
        'format': 1,
        'invoices': records,
        'items': itemRecords,
      }),
    );
  }

  Future<({List<String> invoice, List<List<String>> items})> _invoiceDetails(
    IssuedInvoice invoice, {
    bool localOnly = false,
  }) async {
    final local = _local;
    final access = _certificateAccess;
    var details = await local?.issuedInvoiceDetails(invoice.key);
    if ((details == null || details.items.isEmpty) && local != null) {
      details = await CsvInvoiceIndex(local.root).issuedInvoiceDetails(invoice);
    }
    if (details == null || details.items.isEmpty) {
      if (!localOnly &&
          access != null &&
          _connection.status != ConnectionStatus.offline) {
        details = await access.$1.readPrivateInvoiceDetails(
          access.$2,
          invoice.key,
        );
      }
    }
    if (details == null || details.items.isEmpty) {
      if (localOnly) {
        throw const WorkspaceFailure(
          'Faltan los ítems en la copia local de este comprobante. Sincronizá con Google Drive para descargarlos.',
        );
      }
      throw const WorkspaceFailure(
        'El respaldo no contiene los ítems de este comprobante.',
      );
    }
    return details;
  }

  @override
  Future<CreditBalanceSnapshot> creditBalances() async {
    final billing = _billing;
    final point = await arcadeBillingPoint();
    if (billing == null || !identical(billing, _billing)) {
      throw const WorkspaceFailure('Volvé a verificar la conexión de ARCA.');
    }
    final invoiceTypes = await invoicesRequireVat() ? {1, 6} : {11};
    final batches = await Future.wait([
      for (final type in invoiceTypes)
        () async {
          final creditType = creditNoteTypes[type]!;
          final last = await billing.lastAuthorized(
            pointOfSale: point,
            documentType: creditType,
          );
          return billing.creditedTotals(
            creditPoint: point,
            through: last,
            creditType: creditType,
          );
        }(),
    ]);
    return (
      issuer: billing.cuit,
      totals: {for (final batch in batches) ...batch},
      invoiceTypes: invoiceTypes,
    );
  }

  @override
  Future<PreparedCreditNote> prepareCreditNote(IssuedInvoice invoice) async {
    final billing = _billing;
    if (invoice.simulated ||
        !creditNoteTypes.containsKey(invoice.id.documentType) ||
        billing == null ||
        invoice.id.issuer != billing.cuit) {
      throw const WorkspaceFailure(
        'Elegí una factura emitida por el CUIT vinculado.',
      );
    }
    final associated = (
      documentType: invoice.id.documentType,
      pointOfSale: invoice.id.pointOfSale,
      number: invoice.id.number,
    );
    final creditPoint = await arcadeBillingPoint();
    try {
      final last = await billing.lastAuthorized(
        pointOfSale: creditPoint,
        documentType: creditNoteTypes[associated.documentType]!,
      );
      await _remainingCredit(
        billing,
        creditPoint,
        associated,
        invoice.total,
        last,
      );
    } on ArcaProtocolException catch (error) {
      throw WorkspaceFailure(error.message);
    } on ArcaServiceException catch (error) {
      throw WorkspaceFailure(error.toString());
    }
    final details = await _invoiceDetails(invoice);
    final fiscal = _pdfDataFromRow(details.invoice);
    final source = await _creditSource(billing, associated, details.invoice[7]);
    final concept = source.concept ?? int.tryParse(fiscal['Concepto'] ?? '');
    final vatId =
        source.vat ?? int.tryParse(fiscal['CondicionIVAReceptorId'] ?? '');
    if (!const {1, 2, 3}.contains(concept) || vatId == null) {
      throw const WorkspaceFailure(
        'Faltan datos fiscales de la factura original.',
      );
    }
    final issuedOn = BillingPeriodSelection.format(billingIssueDate());
    InvoiceCServicePeriod? period;
    if (concept != 1) {
      final start = source.start ?? fiscal['FchServDesde'];
      final end = source.end ?? fiscal['FchServHasta'];
      final due = source.due ?? fiscal['FchVtoPago'];
      if (start == null ||
          end == null ||
          due == null ||
          _pdfFiscalDate(start) == null ||
          _pdfFiscalDate(end) == null ||
          _pdfFiscalDate(due) == null ||
          start.compareTo(end) > 0) {
        throw const WorkspaceFailure(
          'Faltan los períodos de la factura original.',
        );
      }
      period = (
        start: start,
        end: end,
        paymentDue: due.compareTo(issuedOn) < 0 ? issuedOn : due,
      );
    }
    final draft = InvoiceDraft.withItems(
      client: Client(
        id: details.invoice[1],
        name: details.invoice[2],
        taxId: details.invoice[7],
        address: details.invoice[8],
      ),
      creditNoteFor: associated,
      templateId: details.invoice[9].isEmpty ? null : details.invoice[9],
      templateVersion: details.invoice[10].isEmpty ? null : details.invoice[10],
      items: [
        for (final line in details.items)
          InvoiceItem(
            description: line[2],
            quantity: Quantity.tryParse(line[3])!,
            unitPrice: Money.tryParse(line[4])!,
            productId: line[6].isEmpty ? null : line[6],
            sku: line.elementAtOrNull(7),
            updateCatalogPrice: false,
          ),
      ],
    );
    return (
      draft: draft,
      details: (
        vatId: vatId,
        vatRate: source.rate,
        concept: concept!,
        issuedOn: issuedOn,
        period: period,
        receiverAddress: details.invoice[8],
        saleTerms: invoiceSaleTermsOrDefault(
          details.invoice.elementAtOrNull(17),
        ),
      ),
    );
  }

  @override
  Future<({String address, String saleTerms})> invoiceReceiverDetails(
    Client client,
  ) async {
    final taxId = client.taxId?.trim() ?? '';
    final issuer = _billing?.cuit;
    final saleTerms = issuer == null || taxId.isEmpty
        ? null
        : await _local?.lastSaleTerms(issuer, taxId);
    return (
      address: await _receiverAddress(taxId, client.address ?? ''),
      saleTerms: invoiceSaleTermsOrDefault(saleTerms),
    );
  }

  Future<String> _receiverAddress(String taxId, String saved) async {
    if (saved.trim().isNotEmpty) return saved.trim();
    if (!RegExp(r'^[0-9]{11}$').hasMatch(taxId)) return '';
    final cached = (await clients())
        .where((client) => client.taxId == taxId)
        .map((client) => client.address?.trim() ?? '')
        .firstOrNull;
    if (cached != null && cached.isNotEmpty) return cached;
    final padron = _padron;
    if (padron == null) return '';
    try {
      final address = (await padron.findByTaxId(taxId)).singleOrNull?.address;
      if (address != null && address.isNotEmpty) return address;
    } on Exception {
      trace?.call('ARCA: domicilio del receptor no disponible en Padrón A13.');
    }
    try {
      return await padron.fiscalAddress(taxId) ?? '';
    } on Exception {
      trace?.call(
        'ARCA: domicilio del receptor no disponible en Constancia de Inscripción.',
      );
      return '';
    }
  }

  Future<IssuerDetails?> _issuerDetailsFor(
    String cuit,
    ArcaCertificateSetup? setup,
  ) async {
    final access =
        activeProfile == cuit && _connection.status == ConnectionStatus.linked
        ? _certificateAccess
        : null;
    try {
      if (_configuration == null && access != null) {
        await _configurationWrite;
        if (_configuration == null) {
          await _editConfiguration(access.$1, (_, _) => false);
        }
      }
      final configured = configurationIssuerDetails(
        _projectConfiguration(cuit)?['issuerDetails'],
      );
      if (configured != null) return configured;
    } on Exception {
      trace?.call('Drive: no se pudieron consultar los datos del emisor.');
    }

    final local = await setup?.issuerDetails(cuit);
    if (local == null ||
        local.activityStart.trim().isEmpty ||
        local.grossIncome.trim().isEmpty)
      return null;
    if (access != null) {
      try {
        await _editConfiguration(access.$1, (_, projects) {
          final project = projects.putIfAbsent(
            cuit,
            () => <String, dynamic>{},
          ) as Map<String, dynamic>;
          if (configurationIssuerDetails(project['issuerDetails']) != null) {
            return false;
          }
          project['issuerDetails'] = issuerDetailsConfiguration(local);
          return true;
        });
        return configurationIssuerDetails(
              _projectConfiguration(cuit)?['issuerDetails'],
            ) ??
            local;
      } on Exception {
        trace?.call('Drive: no se pudo respaldar la configuración del emisor.');
      }
    }
    return local;
  }

  Future<void> _saveIssuerDetails(String cuit, IssuerDetails details) async {
    final access = _certificateAccess;
    if (access == null ||
        activeProfile != cuit ||
        _connection.status != ConnectionStatus.linked) {
      throw const WorkspaceFailure(
        'Vinculá Google Drive para guardar los datos del emisor.',
      );
    }
    await _editProjectConfiguration(access.$1, cuit, {
      'issuerDetails': issuerDetailsConfiguration(details),
    });
  }

  @override
  Future<bool> hasIssuerDetails() async {
    final padron = _padron;
    final signer = padron?.wsaa.signer;
    return padron != null &&
        await _issuerDetailsFor(
              padron.cuit,
              signer is ArcaCertificateSetup ? signer : null,
            ) !=
            null;
  }

  File _invoiceLogoFile() {
    final local = _local;
    if (local == null || !_connection.allowsEdits) {
      throw const WorkspaceFailure(
        'Vinculá Google Drive para configurar el logo del comprobante.',
      );
    }
    return File(p.join(local.root.path, 'invoice-logo'));
  }

  @override
  Future<InvoiceLogo?> invoiceLogo() async {
    final file = _invoiceLogoFile();
    if (!await file.exists()) return null;
    final data = await file.readAsBytes();
    if (data.length < 2 || data.first > 1) {
      throw const WorkspaceFailure('El logo guardado está dañado.');
    }
    return (bytes: Uint8List.sublistView(data, 1), svg: data.first == 1);
  }

  @override
  Future<void> setInvoiceLogo(InvoiceLogo? logo) =>
      _trackWork(_setInvoiceLogo(logo));

  Future<void> _setInvoiceLogo(InvoiceLogo? logo) async {
    final file = _invoiceLogoFile();
    if (logo == null) {
      if (await file.exists()) await file.delete();
      return;
    }
    try {
      validateInvoiceLogo(logo);
    } on Object {
      throw const WorkspaceFailure(
        'Elegí un logo SVG, PNG o JPEG válido de hasta 2 MB.',
      );
    }
    final temp = await file.parent.createTemp('.invoice-logo-');
    try {
      final candidate = File(p.join(temp.path, 'logo'));
      await candidate.writeAsBytes([
        logo.svg ? 1 : 0,
        ...logo.bytes,
      ], flush: true);
      await candidate.rename(file.path);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  File? _pdfCache(CsvWorkspace? local, String file) => local == null
      ? null
      : File(p.join(local.root.path, 'pdf_data', '$file.json'));

  Future<Map<String, String>> _readPdfCache(File? file) async {
    if (file == null) return {};
    try {
      return Map<String, String>.from(
        jsonDecode(await file.readAsString()) as Map,
      );
    } on Exception {
      return {};
    } on TypeError {
      return {};
    }
  }

  Future<void> _writePdfCache(File? file, Map<String, String> fields) async {
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      final staging = await file.parent.createTemp('.pdf-');
      try {
        final data = File(p.join(staging.path, 'data'));
        await data.writeAsString(jsonEncode(fields), flush: true);
        await data.rename(file.path);
      } finally {
        await staging.delete(recursive: true);
      }
    } on FileSystemException {
      trace?.call('PDF: no se pudo guardar la copia local de los datos.');
    }
  }

  Future<Client?> _pdfIssuer(
    ArcaPadronClient? padron,
    String cuit,
    CsvWorkspace? local,
  ) async {
    final cache = _pdfCache(local, '$cuit-issuer');
    final saved = await _readPdfCache(cache);
    if (saved['taxId'] == cuit && saved['name']?.trim().isNotEmpty == true) {
      return Client(
        id: cuit,
        taxId: cuit,
        name: saved['name']!,
        address: saved['address'],
      );
    }
    if (padron == null) return null;
    Client? issuer;
    try {
      issuer = (await padron.findByTaxId(cuit)).singleOrNull;
    } on Exception catch (error) {
      trace?.call(
        'PDF: Padrón A13 no respondió correctamente (${error.runtimeType}). Consultando Constancia de Inscripción.',
      );
      issuer = await padron.fiscalIdentity(cuit);
    }
    if (issuer != null) {
      _trackWork(
        _writePdfCache(cache, {
          'taxId': cuit,
          'name': issuer.name,
          'address': issuer.address ?? '',
        }),
      );
    }
    return issuer;
  }

  Map<String, String> _pdfDataFromRow(List<String> row) {
    final index = tableHeaders['invoices']!.indexOf('datos_pdf');
    final snapshot = row.elementAtOrNull(index);
    if (snapshot == null || snapshot.isEmpty) return {};
    try {
      return Map<String, String>.from(jsonDecode(snapshot) as Map);
    } on Exception {
      throw const WorkspaceFailure(
        'Los datos guardados para generar el PDF están dañados.',
      );
    } on TypeError {
      throw const WorkspaceFailure(
        'Los datos guardados para generar el PDF están dañados.',
      );
    }
  }

  @override
  Future<Uint8List> invoicePdf(IssuedInvoice invoice) async {
    if (invoice.id.issuer != activeProfile ||
        !const {1, 3, 6, 8, 11, 13}.contains(invoice.id.documentType)) {
      throw const WorkspaceFailure(
        'Abrí el perfil del CUIT emisor para generar el PDF.',
      );
    }
    var stage = 'lectura del comprobante guardado';
    try {
      final details = await _invoiceDetails(invoice, localOnly: true);
      stage = 'lectura de los datos fiscales guardados';
      final fiscal = _pdfDataFromRow(details.invoice);
      final showSku = switch (fiscal['ShowSku']) {
        'true' => true,
        'false' => false,
        _ => includeSkuOnInvoice,
      };
      final lineCodes = [
        if (showSku)
          for (final item in details.items)
            item.elementAtOrNull(7)?.trim() ?? '',
      ];
      if (fiscal.isEmpty) {
        throw const WorkspaceFailure(
          'Este comprobante no contiene los datos necesarios para generar el PDF.',
        );
      }
      String? field(String tag) => fiscal[tag];
      final issueDate = _pdfFiscalDate(field('CbteFch'));
      final expires = _pdfFiscalDate(field('FchVto'));
      final documentType = int.tryParse(field('DocTipo') ?? '');
      final documentNumber = int.tryParse(field('DocNro') ?? '');
      final total = num.tryParse(field('ImpTotal') ?? '');
      final exchangeRate = num.tryParse(field('MonCotiz') ?? '');
      final currency = field('MonId');
      final vat = switch (field('CondicionIVAReceptorId')) {
        '1' => 'IVA Responsable Inscripto',
        '4' => 'IVA Sujeto Exento',
        '5' => 'Consumidor Final',
        '6' => 'Responsable Monotributo',
        '7' => 'Sujeto No Categorizado',
        '8' => 'Proveedor del Exterior',
        '9' => 'Cliente del Exterior',
        '10' => 'IVA Liberado · Ley 19.640',
        '13' => 'Monotributista Social',
        '15' => 'IVA No Alcanzado',
        '16' => 'Monotributo Trabajador Independiente Promovido',
        _ => '',
      };
      final result = field('Resultado');
      if ((result != null && result != 'A') ||
          field('CodAutorizacion') != invoice.cae ||
          int.tryParse(field('PtoVta') ?? '') != invoice.id.pointOfSale ||
          int.tryParse(field('CbteTipo') ?? '') != invoice.id.documentType ||
          int.tryParse(field('CbteDesde') ?? '') != invoice.id.number ||
          int.tryParse(field('CbteHasta') ?? '') != invoice.id.number ||
          issueDate == null ||
          expires == null ||
          documentType == null ||
          documentNumber == null ||
          total == null ||
          !total.isFinite ||
          (total * 100).round().toString() != invoice.total.cents.toString() ||
          exchangeRate == null ||
          !exchangeRate.isFinite ||
          currency == null ||
          currency.isEmpty) {
        throw const WorkspaceFailure(
          'Los datos fiscales no coinciden con el comprobante guardado.',
        );
      }
      final issuerName = field('IssuerName') ?? '';
      if (issuerName.trim().isEmpty) {
        throw const WorkspaceFailure(
          'El comprobante no contiene el nombre fiscal del emisor.',
        );
      }
      final serviceStart = _pdfFiscalDate(field('FchServDesde'));
      final serviceEnd = _pdfFiscalDate(field('FchServHasta'));
      final paymentDue = _pdfFiscalDate(field('FchVtoPago'));
      final hasService = const {'2', '3'}.contains(field('Concepto'));
      final associatedPoint = int.tryParse(field('AssociatedPoint') ?? '');
      final associatedNumber = int.tryParse(field('AssociatedNumber') ?? '');
      stage = 'lectura del logo y datos complementarios';
      final logo = await invoiceLogo();
      stage = 'preparación y renderizado';
      final issuerVat = switch (invoice.id.documentType) {
        1 || 3 || 6 || 8 => 'IVA Responsable Inscripto',
        _ => field('IssuerVat') ?? '',
      };
      final receiverAddress = field('ReceiverAddress') ?? details.invoice[8];
      final displayCurrency = currency == 'PES' ? 'ARS' : currency;
      return await InvoicePdf(
        demo: _demo,
        title: creditSourceTypes.containsKey(invoice.id.documentType)
            ? 'Nota de crédito'
            : 'Factura',
        letter: invoiceClassForDocument(invoice.id.documentType),
        documentType: invoice.id.documentType,
        pointOfSale: invoice.id.pointOfSale,
        number: invoice.id.number,
        issueDate: issueDate,
        issuer: (
          name: issuerName,
          taxId: invoice.id.issuer,
          address: field('IssuerAddress') ?? '',
          vatStatus: issuerVat,
        ),
        receiver: (
          name: documentType == 99 && documentNumber == 0
              ? 'A CONSUMIDOR FINAL'
              : details.invoice[2],
          taxId: details.invoice[7],
          address: receiverAddress,
          vatStatus: vat,
        ),
        receiverDocument: documentType == 99 && documentNumber == 0
            ? null
            : (type: documentType, number: documentNumber),
        lines: [
          for (final item in details.items)
            (
              description: item[2],
              quantity: item[3],
              unitPrice: item[4],
              total: item[5],
            ),
        ],
        lineCodes: lineCodes,
        fiscalLegend:
            const {1, 3}.contains(invoice.id.documentType) &&
                const {
                  '6',
                  '13',
                  '16',
                }.contains(field('CondicionIVAReceptorId'))
            ? 'El crédito fiscal discriminado en el presente comprobante, solo podrá ser computado a efectos del Régimen de Sostenimiento e Inclusión Fiscal para Pequeños Contribuyentes de la Ley Nº 27.618'
            : null,
        amounts: [
          for (final (tag, label) in [
            if (!const {6, 8}.contains(invoice.id.documentType))
              ('ImpNeto', 'Importe neto'),
            if (!const {6, 8}.contains(invoice.id.documentType))
              ('ImpIVA', 'Importe IVA'),
            if (!const {6, 8}.contains(invoice.id.documentType))
              ('ImpTrib', 'Importe otros tributos'),
          ])
            if (num.tryParse(field(tag) ?? '') case final amount?)
              (
                label: label,
                value: '$displayCurrency ${amount.toStringAsFixed(2)}',
              ),
        ],
        includedVat: const {6, 8}.contains(invoice.id.documentType)
            ? num.tryParse(field('ImpIVA') ?? '')
            : null,
        issuerActivityStart: field('IssuerActivityStart'),
        issuerGrossIncome: field('IssuerGrossIncome'),
        logoSvg: logo?.svg == true ? utf8.decode(logo!.bytes) : null,
        logoImage: logo?.svg == false ? logo!.bytes : null,
        total: total,
        currency: currency,
        exchangeRate: exchangeRate,
        authorizationCode: invoice.cae,
        authorizationExpires: expires,
        saleTerms: invoiceSaleTermsOrDefault(
          details.invoice.elementAtOrNull(17),
        ),
        servicePeriod: hasService
            ? (start: serviceStart, end: serviceEnd, paymentDue: paymentDue)
            : null,
        relatedDocument: associatedPoint == null || associatedNumber == null
            ? null
            : formattedCreditReference(associatedPoint, associatedNumber),
      ).render();
    } catch (error) {
      trace?.call('PDF: falló la etapa de $stage (${error.runtimeType}).');
      if (error is TimeoutException) {
        throw WorkspaceFailure(
          'Se agotó el tiempo al generar el PDF ($stage).',
        );
      }
      if (error is SocketException || error is http.ClientException) {
        throw const WorkspaceFailure(
          'No se pudo conectar para consultar los datos necesarios del PDF.',
        );
      }
      rethrow;
    }
  }

  Future<String> _invoiceCIssuerVat(WsfeClient billing) async {
    try {
      if (await billing.issuerVatId() == 4) return 'IVA Sujeto Exento';
    } on Exception {
      trace?.call(
        'PDF: no se pudo verificar la condición del emisor en Padrón.',
      );
    }
    return 'Responsable Monotributo';
  }

  static DateTime? _pdfFiscalDate(String? value) =>
      value != null && RegExp(r'^[0-9]{8}$').hasMatch(value)
      ? DateTime.tryParse(value)
      : null;

  Future<void> _storeDraft(Future<void> Function(CsvWorkspace) action) async {
    final local = _writable;
    await _trackWork(action(local));
  }

  @override
  Future<void> save(InvoiceDraft draft) =>
      _storeDraft((local) => local.save(draft));

  @override
  Future<void> replace(InvoiceDraft original, InvoiceDraft replacement) =>
      _storeDraft((local) => local.replace(original, replacement));

  @override
  Future<void> delete(InvoiceDraft draft) =>
      _trackWork(_writable.delete(draft));

  @override
  Future<Uint8List> exportDriveBackup() async {
    final state = await restore();
    final exportRecords = _exportRecords;
    if (state.status != ConnectionStatus.linked || exportRecords == null) {
      throw const WorkspaceFailure(
        'Conectá Google Drive para exportar el respaldo.',
      );
    }
    await syncCatalogs();
    return exportRecords();
  }

  @override
  Future<void> importDriveBackup(Uint8List bytes) => _maintainCsv(() async {
    final tables = readJsonBackup(
      bytes,
      expectedCuit: activeProfile,
      demo: _demo,
    );
    final state = await restore();
    final access = _certificateAccess;
    final local = _local;
    if (state.status != ConnectionStatus.linked ||
        access == null ||
        local == null) {
      throw const WorkspaceFailure(
        'Conectá Google Drive para importar el respaldo.',
      );
    }
    final (drive, folder) = access;
    if (await _invoiceJournal(local).exists()) {
      throw const WorkspaceFailure(
        'Resolvé el comprobante pendiente antes de importar otro respaldo.',
      );
    }
    for (final row in tables['invoices']!) {
      if (row[11] != activeProfile) {
        throw const WorkspaceFailure(
          'El ZIP contiene comprobantes de otro CUIT.',
        );
      }
    }
    await drive.importPrivateRecords(folder, tables);
    await local.restoreCatalog(tables);
    try {
      await _syncPrivateInvoiceRecords(
        CsvInvoiceIndex(local.root),
        drive,
        folder,
      );
    } on Exception {
      throw const WorkspaceFailure(
        'Se importó el respaldo en Drive. Actualizá el listado para descargar los comprobantes.',
      );
    }
  });

  @override
  Future<void> clearLocalCsv() => _maintainCsv(() async {
    final local = _local;
    if (local == null) {
      throw const WorkspaceFailure('Todavía no hay un perfil abierto.');
    }
    if (await _invoiceJournal(local).exists()) {
      throw const WorkspaceFailure(
        'Resolvé el comprobante pendiente antes de limpiar los datos locales.',
      );
    }
    await _statisticsJobs[local.root.path];
    await local.clearCsvFiles();
    await BillingStatisticsCsv(local.root).clear();
    _statisticsStamps.remove(local.root.path);
    trace?.call('ARCAde: Datos locales eliminados.');
  });

  Future<void> _maintainCsv(Future<void> Function() operation) async {
    if (_maintainingData ||
        _configuringArca ||
        _issuingInvoice ||
        _operation != null) {
      throw const WorkspaceFailure(
        'Esperá a que termine la operación en curso.',
      );
    }
    _maintainingData = true;
    try {
      try {
        await Future.wait([?_invoiceSync, ..._catalogOperations.values]);
      } on Exception {
        // The refresh may have failed, but its cache writes have finished.
      }
      await operation();
    } finally {
      _maintainingData = false;
    }
  }

  @override
  Future<int> arcadeBillingPoint() async {
    final billing = _billing;
    final signer = billing?.wsaa.signer;
    if (billing == null ||
        signer is! ArcaCertificateSetup ||
        _connection.status != ConnectionStatus.linked) {
      throw const WorkspaceFailure(
        'Verificá las conexiones de ARCA y Google Drive.',
      );
    }
    final cuit = billing.cuit;
    final access = _certificateAccess;
    final local = await signer.verifiedPoint(cuit);
    if (local != null) {
      if (access != null && _configuredBillingPoint(cuit) == null) {
        _trackWork(_saveBillingPoint(access.$1, cuit, local, replace: false));
      }
      return local;
    }
    if (access != null) {
      if (_configuredBillingPoint(cuit) == null) {
        await _editConfiguration(access.$1, (_, _) => false);
      }
      if (_configuredBillingPoint(cuit) case final point?) return point;
    }
    throw const WorkspaceFailure(
      'Verificá el punto de venta ARCAde desde Configuración → Configurar ARCA.',
    );
  }

  int? _configuredBillingPoint(String cuit) {
    final point = _projectConfiguration(cuit)?['verifiedPointOfSale'];
    return point is int && point >= 1 && point <= 99998 ? point : null;
  }

  Future<void> _saveBillingPoint(
    GoogleDrive drive,
    String cuit,
    int point, {
    required bool replace,
  }) async {
    try {
      await _editConfiguration(drive, (_, projects) {
        final project = projects.putIfAbsent(
          cuit,
          () => <String, dynamic>{},
        ) as Map<String, dynamic>;
        final current = project['verifiedPointOfSale'];
        if (current == point ||
            (!replace && current is int && current >= 1 && current <= 99998)) {
          return false;
        }
        project['verifiedPointOfSale'] = point;
        return true;
      });
    } on Exception {
      trace?.call('ARCA: no se pudo sincronizar el punto de venta en Drive.');
    }
  }

  @override
  Future<bool> invoicesRequireVat() async {
    final billing = _billing;
    if (billing == null) {
      throw const WorkspaceFailure('Verificá la conexión de ARCA.');
    }
    return switch (await billing.issuerVatId()) {
      1 => true,
      4 || 6 || 13 || 16 => false,
      _ => throw const WorkspaceFailure(
        'El padrón de ARCA no confirmó la condición de IVA del emisor.',
      ),
    };
  }

  @override
  Future<ReceiverVatSelection> invoiceCVat(
    String? taxId, {
    CreditNoteReference? creditNoteFor,
  }) async {
    final billing = _billing;
    if (billing == null || _connection.status != ConnectionStatus.linked) {
      throw const WorkspaceFailure(
        'Verificá las conexiones de ARCA y Google Drive.',
      );
    }
    final general = await invoicesRequireVat();
    if (creditNoteFor != null) _checkCreditClass(creditNoteFor, general);
    final source = creditNoteFor == null
        ? null
        : await _creditSource(billing, creditNoteFor, taxId);
    return billing.receiverVatSelection(
      invoiceClass: creditNoteFor != null
          ? invoiceClassForDocument(creditNoteFor.documentType)
          : general
          ? 'AB'
          : 'C',
      receiverTaxId: taxId,
      originalVatId: source?.vat,
      originalRate: source?.rate,
    );
  }

  static void _checkCreditClass(CreditNoteReference invoice, bool general) {
    if (!creditNoteTypes.containsKey(invoice.documentType) ||
        (invoice.documentType != 11) != general) {
      throw const WorkspaceFailure(
        'La clase de la factura asociada no corresponde al régimen del emisor.',
      );
    }
  }

  @override
  Future<InvoiceIssueResult> issueInvoiceC(
    InvoiceDraft draft,
    InvoiceCDetails details, {
    int? monthOffset,
  }) async {
    if (_issuingInvoice ||
        _maintainingData ||
        _configuringArca ||
        _invoiceSync != null) {
      throw const WorkspaceFailure(
        'Esperá a que termine la operación en curso.',
      );
    }
    final associated = draft.creditNoteFor;
    final showSku = includeSkuOnInvoice;
    _issuingInvoice = true;
    RandomAccessFile? lock;
    try {
      final status = await restore();
      final access = _certificateAccess;
      final local = _local;
      final billing = _billing;
      if (status.status != ConnectionStatus.linked ||
          access == null ||
          local == null ||
          billing == null) {
        throw const WorkspaceFailure(
          'Verificá las conexiones de ARCA y Google Drive.',
        );
      }
      final (drive, root) = access;
      final journal = _invoiceJournal(local);
      lock = await _lockInvoiceJournal(journal);
      if (await journal.exists()) {
        final saved = await _readInvoiceJournal(journal);
        if (saved['row'] == null) {
          throw WorkspaceFailure(
            'El comprobante ${saved['point']}-${saved['number']} quedó con resultado incierto. '
            'Verificá ese número en ARCA antes de emitir de nuevo.',
          );
        }
        final recovered = await _publishInvoiceJournal(
          journal,
          saved,
          drive,
          root,
          local,
        );
        throw WorkspaceFailure(
          '${recovered.message} Revisá el comprobante actual antes de volver a confirmar la emisión.',
        );
      }
      final point = await arcadeBillingPoint();
      final general = await invoicesRequireVat();
      final issuerVat = general
          ? 'IVA Responsable Inscripto'
          : await _invoiceCIssuerVat(billing);
      if (associated != null) _checkCreditClass(associated, general);
      final documentType = associated != null
          ? creditNoteTypes[associated.documentType]!
          : !general
          ? 11
          : regularInvoiceClass(details.vatId) == 'A'
          ? 1
          : 6;
      final label = invoiceIssueLabel(documentType);
      final rate = details.vatRate;
      if (general && rate == null) {
        throw const WorkspaceFailure('Seleccioná la alícuota de IVA.');
      }
      final receiverUnidentified =
          draft.client.taxId?.trim().isNotEmpty != true;
      if (receiverUnidentified &&
          (!const {6, 8, 11, 13}.contains(documentType) ||
              details.vatId != 5)) {
        throw const WorkspaceFailure(
          'Ingresá el CUIT del receptor para esta condición de IVA.',
        );
      }
      final inclusive = associated == null
          ? priceIncludesVat
          : documentType == 8;
      final amounts = general
          ? rate!.amounts(draft, inclusive: inclusive)
          : null;
      final total = amounts?.total ?? draft.subtotal;
      if (receiverUnidentified && consumerFinalRequiresIdentification(total)) {
        throw const WorkspaceFailure(finalConsumerIdentificationMessage);
      }
      final points = await billing.caePointsOfSale(generalOnly: general);
      if (!points.contains(point)) {
        throw const WorkspaceFailure(
          'WSFE no confirmó que el punto ARCAde esté habilitado para el régimen del emisor. Revisalo desde Configuración.',
        );
      }
      final original = associated == null
          ? null
          : await _creditSource(billing, associated, draft.client.taxId);
      if (original?.vat case final vat? when details.vatId != vat) {
        throw const WorkspaceFailure(
          'Usá la condición de IVA que figura en la factura original.',
        );
      }
      if (original != null && original.rate != rate) {
        throw const WorkspaceFailure(
          'Usá la alícuota de IVA de la factura original.',
        );
      }
      final padron = _padron;
      if (padron == null || padron.cuit != billing.cuit) {
        throw const WorkspaceFailure('Verificá la conexión a Padrón de ARCA.');
      }
      final Client? issuer;
      try {
        issuer = await _pdfIssuer(padron, billing.cuit, local);
      } on TimeoutException {
        throw const WorkspaceFailure(
          'Se agotó el tiempo al consultar los datos del emisor. No se solicitó el CAE.',
        );
      }
      if (issuer == null || issuer.name.trim().isEmpty) {
        throw const WorkspaceFailure(
          'ARCA no devolvió los datos del emisor para generar la factura.',
        );
      }
      final signer = padron.wsaa.signer;
      final issuerDetails = await _issuerDetailsFor(
        billing.cuit,
        signer is ArcaCertificateSetup ? signer : null,
      );
      final reservation = await drive.reserveInvoiceRecords(root, 1);
      final uuid = const Uuid().v7();
      final items = <List<String>>[
        for (final (index, item) in draft.items.indexed)
          [
            invoiceLineStorageKey(uuid, index),
            uuid,
            item.description,
            _units(item.quantity.thousandths, 3),
            _units(
              invoiceFiscalLinePrice(
                item.unitPrice.cents,
                rate,
                documentType,
                inclusive: inclusive,
              ),
              2,
            ),
            _units(
              invoiceFiscalLinePrice(
                item.subtotal.cents,
                rate,
                documentType,
                inclusive: inclusive,
              ),
              2,
            ),
            item.productId?.toString() ?? '',
            item.sku ?? '',
          ],
      ];
      final codes = await local.invoiceLineCodes(items);
      for (final (index, code) in codes.indexed) {
        items[index][7] = code;
      }
      for (var attempt = 0; attempt < 3; attempt++) {
        if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 2));
        final last = await billing.lastAuthorized(
          pointOfSale: point,
          documentType: documentType,
        );
        if (associated != null && original != null) {
          final remaining = await _remainingCredit(
            billing,
            point,
            associated,
            original.total,
            last,
          );
          if (draft.subtotal.cents > remaining) {
            throw WorkspaceFailure(
              'La nota supera el saldo que queda por acreditar (ARS ${_units(remaining, 2)}).',
            );
          }
        }
        final number = last + 1;
        final saved = <String, dynamic>{
          'issuer': billing.cuit,
          'point': point,
          'number': number,
          'documentType': documentType,
          if (associated != null)
            'associated': [associated.pointOfSale, associated.number],
          'folder': reservation.folder,
          'ids': reservation.ids,
          'items': items,
          'updatePrices': [
            for (final item in draft.items) item.updateCatalogPrice,
          ],
          'draftId': draft.localId,
          'receiver': draft.client.taxId,
          'total': _units(total.cents, 2),
          'vat': details.vatId,
          'issuedOn': details.issuedOn,
          'concept': details.concept,
          if (monthOffset != null) 'monthOffset': monthOffset,
          'saleTerms': invoiceSaleTermsOrDefault(details.saleTerms),
          if (details.period case final period?)
            'period': [period.start, period.end, period.paymentDue],
        };
        await _writeInvoiceJournal(journal, saved);
        final InvoiceCAuthorization approval;
        try {
          approval = await billing.requestInvoiceC(
            pointOfSale: point,
            number: number,
            receiver: draft.client,
            receiverVatId: details.vatId,
            total: total,
            invoiceType: documentType,
            vatRate: rate,
            net: amounts?.net,
            vat: amounts?.tax,
            issuedOn: details.issuedOn,
            concept: details.concept,
            servicePeriod: details.period,
            creditNoteFor: associated,
          );
        } on ArcaServiceException catch (error) {
          await journal.delete();
          if (error.codes.length == 1 && error.codes.single == 10016) continue;
          throw WorkspaceFailure(error.toString());
        } on ArgumentError {
          await journal.delete();
          throw WorkspaceFailure(
            'Revisá los datos fiscales del comprobante $label.',
          );
        } on Exception {
          throw WorkspaceFailure(
            'ARCA no confirmó el resultado de $label $point-$number. '
            'El intento quedó guardado. Verificá el número en ARCA antes de volver a emitir.',
          );
        }
        final receiverTaxId = draft.client.taxId?.trim() ?? '';
        final pdfFiscal = <String, String>{
          'Resultado': 'A',
          'CodAutorizacion': approval.cae,
          'PtoVta': '$point',
          'CbteTipo': '$documentType',
          'CbteDesde': '$number',
          'CbteHasta': '$number',
          'CbteFch': details.issuedOn,
          'FchVto': approval.expiresOn,
          'DocTipo': receiverTaxId.isEmpty ? '99' : '80',
          'DocNro': receiverTaxId.isEmpty ? '0' : receiverTaxId,
          'ImpTotal': _units(total.cents, 2),
          'MonCotiz': '1',
          'MonId': 'ARS',
          'ShowSku': '$showSku',
          'CondicionIVAReceptorId': '${details.vatId}',
          'Concepto': '${details.concept}',
          'ImpNeto': _units(amounts?.net ?? total.cents, 2),
          'ImpIVA': _units(amounts?.tax ?? BigInt.zero, 2),
          'ImpTrib': '0.00',
          'IssuerVat': issuerVat,
          'IssuerName': issuer.name,
          'IssuerAddress': issuer.address ?? '',
          'IssuerActivityStart': issuerDetails?.activityStart ?? '',
          'IssuerGrossIncome': issuerDetails?.grossIncome ?? '',
          if (details.period case final period?) ...{
            'FchServDesde': period.start,
            'FchServHasta': period.end,
            'FchVtoPago': period.paymentDue,
          },
          if (associated != null) ...{
            'AssociatedPoint': '${associated.pointOfSale}',
            'AssociatedNumber': '${associated.number}',
          },
        };
        saved['row'] = [
          uuid,
          receiverTaxId.isEmpty ? draft.client.id : receiverTaxId,
          draft.client.name,
          'authorized',
          'ARS',
          _units(total.cents, 2),
          DateTime.parse('${details.issuedOn}T00:00:00-03:00')
              .toUtc()
              .toIso8601String(),
          draft.client.taxId ?? '',
          details.receiverAddress.trim(),
          draft.templateId ?? '',
          draft.templateVersion ?? '',
          billing.cuit,
          '$point',
          '$documentType',
          '$number',
          approval.cae,
          approval.expiresOn,
          invoiceSaleTermsOrDefault(details.saleTerms),
          jsonEncode(pdfFiscal),
        ];
        await _writeInvoiceJournal(journal, saved);
        try {
          return await _publishInvoiceJournal(
            journal,
            saved,
            drive,
            root,
            local,
          );
        } on Exception {
          return (
            message:
                '$label $point-$number autorizada. El guardado en Drive quedó pendiente.',
            invoice: null,
          );
        }
      }
      throw const WorkspaceFailure(
        'ARCA rechazó la numeración tres veces. Volvé a intentar.',
      );
    } on ArcaServiceException catch (error) {
      throw WorkspaceFailure(error.toString());
    } on ArcaProtocolException catch (error) {
      throw WorkspaceFailure(error.message);
    } finally {
      _issuingInvoice = false;
      await lock?.close();
    }
  }

  Future<BigInt> _remainingCredit(
    WsfeClient billing,
    int point,
    CreditNoteReference invoice,
    Money total,
    int through,
  ) async {
    final credited = await billing.creditedCents(
      creditPoint: point,
      invoice: invoice,
      through: through,
    );
    final remaining = total.cents - credited;
    if (remaining <= BigInt.zero) {
      throw const WorkspaceFailure(
        'La factura ya está acreditada en su totalidad.',
      );
    }
    return remaining;
  }

  Future<
    ({
      Money total,
      int? vat,
      InvoiceVatRate? rate,
      int? concept,
      String? start,
      String? end,
      String? due,
    })
  >
  _creditSource(
    WsfeClient billing,
    CreditNoteReference associated,
    String? taxId,
  ) async {
    final original = await billing.consult(
      pointOfSale: associated.pointOfSale,
      documentType: associated.documentType,
      number: associated.number,
    );
    final originalTotal = Money.tryParse(original.fieldText('ImpTotal') ?? '');
    final result = original.fieldText('Resultado');
    final receiver = taxId?.trim() ?? '';
    final anonymous =
        const {6, 11}.contains(associated.documentType) && receiver.isEmpty;
    if (original.fieldText('CbteTipo') != '${associated.documentType}' ||
        int.tryParse(original.fieldText('PtoVta') ?? '') !=
            associated.pointOfSale ||
        int.tryParse(original.fieldText('CbteDesde') ?? '') !=
            associated.number ||
        int.tryParse(original.fieldText('CbteHasta') ?? '') !=
            associated.number ||
        original.fieldText('DocTipo') != (anonymous ? '99' : '80') ||
        original.fieldText('DocNro') != (anonymous ? '0' : receiver) ||
        original.fieldText('MonId') != 'PES' ||
        !RegExp(r'^[0-9]{14}$')
            .hasMatch(original.fieldText('CodAutorizacion') ?? '') ||
        (result != null && result != 'A') ||
        originalTotal == null) {
      throw const WorkspaceFailure(
        'Elegí la factura original en pesos y el mismo receptor del comprobante.',
      );
    }
    final vat = int.tryParse(
      original.fieldText('CondicionIVAReceptorId') ??
          (anonymous && associated.documentType == 11 ? '5' : ''),
    );
    InvoiceVatRate? rate;
    if (associated.documentType != 11) {
      final rows = original.child('Iva')?.childElements.toList();
      final id = int.tryParse(rows?.singleOrNull?.fieldText('Id') ?? '');
      rate = InvoiceVatRate.values.where((rate) => rate.id == id).firstOrNull;
      if (rate == null || vat == null) {
        throw const WorkspaceFailure(
          'La factura original debe informar la condición fiscal del receptor y una única alícuota de IVA compatible.',
        );
      }
    }
    return (
      total: originalTotal,
      vat: vat,
      rate: rate,
      concept: int.tryParse(original.fieldText('Concepto') ?? ''),
      start: original.fieldText('FchServDesde'),
      end: original.fieldText('FchServHasta'),
      due: original.fieldText('FchVtoPago'),
    );
  }

  static File _invoiceJournal(CsvWorkspace local) =>
      File(p.join(local.root.path, 'invoice-c.pending.json'));

  static Future<RandomAccessFile> _lockInvoiceJournal(File journal) async {
    final lock = await File('${journal.path}.lock').open(mode: FileMode.append);
    try {
      return await lock.lock(FileLock.exclusive);
    } on FileSystemException {
      await lock.close();
      throw const WorkspaceFailure(
        'Hay una emisión en curso en este dispositivo.',
      );
    }
  }

  static Future<Map<String, dynamic>> _readInvoiceJournal(File journal) async =>
      (jsonDecode(await journal.readAsString()) as Map).cast<String, dynamic>();

  static Future<void> _writeInvoiceJournal(
    File journal,
    Map<String, dynamic> saved,
  ) async {
    final staging = File('${journal.path}.new');
    await staging.writeAsString(jsonEncode(saved), flush: true);
    await staging.rename(journal.path);
  }

  Future<InvoiceIssueResult> _publishInvoiceJournal(
    File journal,
    Map<String, dynamic> saved,
    GoogleDrive drive,
    String root,
    CsvWorkspace local,
  ) async {
    final values = List<String>.from(saved['row'] as List);
    final lines = [
      for (final item in saved['items'] as List)
        List<String>.from(item as List),
    ];
    final row = IssuedInvoiceRow(values);
    final items = await local.recordAuthorizedInvoice(
      row.values,
      lines,
      (saved['updatePrices'] as List).cast<bool>(),
      saved['draftId'] as String?,
    );
    _statisticsStamps.remove(local.root.path);
    await drive.publishAuthorizedInvoice(
      root,
      folder: saved['folder'] as String,
      ids: (saved['ids'] as List).cast<String>(),
      invoice: row,
      items: items,
    );
    await journal.delete();
    if (const {1, 6, 11}.contains(row.invoice.id.documentType) &&
        _localStatistics[local.root.path] == true &&
        saved['concept'] is int) {
      final concept = saved['concept'] as int;
      _trackWork(
        BillingStatisticsCsv(local.root)
            .recordConcept(
              row.invoice.key,
              billingCustomerKey(row.values[1], row.values[7]),
              concept,
              monthOffset: saved['monthOffset'] is int
                  ? saved['monthOffset'] as int
                  : null,
            )
            .then<void>(
              (_) {},
              onError: (Object _, StackTrace _) {
                trace?.call('Estadísticas: no se pudo registrar el concepto.');
              },
            ),
      );
    }

    final label = invoiceIssueLabel(row.invoice.id.documentType);
    return (
      message: _demo
          ? '$label ${row.invoice.formattedNumber} guardada en la demo.'
          : '$label ${row.invoice.formattedNumber} autorizada y guardada.',
      invoice: row.invoice,
    );
  }

  static String _units(BigInt value, int decimals) {
    final digits = value.toString().padLeft(decimals + 1, '0');
    return '${digits.substring(0, digits.length - decimals)}.${digits.substring(digits.length - decimals)}';
  }

  @override
  Future<List<int>> billingPointsOfSale({bool monotributeOnly = false}) async {
    final billing = _billing;
    if (_connection.status != ConnectionStatus.linked || billing == null) {
      throw const WorkspaceFailure(
        'Conectá Google Drive y verificá el certificado para consultar facturación.',
      );
    }
    trace?.call('WSFE: consultando puntos de venta CAE en producción.');
    try {
      final points = await billing.caePointsOfSale(
        monotributeOnly: monotributeOnly,
      );
      trace?.call('WSFE: ${points.length} puntos de venta CAE habilitados.');
      return points;
    } on ArcaProtocolException catch (error) {
      trace?.call(
        'WSFE: no se pudo consultar puntos de venta. ${error.message}',
      );
      throw WorkspaceFailure(error.message);
    } on ArcaServiceException catch (error) {
      trace?.call('WSFE: ${error.toString()}');
      if (error.codes.length == 1 && error.codes.single == 602) {
        throw const WorkspaceFailure(
          'ARCA no encontró puntos de venta para Web Services (código 602). '
          'Revisá la modalidad del punto de venta en el portal de ARCA.',
        );
      }
      throw WorkspaceFailure(error.toString());
    } on Exception catch (error) {
      trace?.call(
        'WSFE: consulta de puntos de venta interrumpida (${error.runtimeType}).',
      );
      rethrow;
    }
  }

  @override
  Future<ArcaCertificateStatus?> checkArcaCertificate() async {
    final profile = _active;
    final cached = _profileCertificates[profile];
    if (_reopeningProfile) {
      _reopeningProfile = false;
      if (cached != null && cached.status.expiresAt.isAfter(DateTime.now())) {
        _padron = cached.padron;
        _billing = cached.billing;
        return cached.status;
      }
    }
    _profileCertificates.remove(profile);
    _padron = null;
    _billing = null;
    return _withArcaCertificate(
      (setup, offline) async {
        final folder = _certificateAccess?.$2;
        final result = await (offline
            ? setup.checkLocal()
            : setup.check(
                expectedCuit: profile?.cuit,
                deferLocalBackup: (verify) {
                  if (folder == null) return;
                  _certificateBackupChecks.putIfAbsent(folder, () async {
                    try {
                      await verify();
                    } on Exception {
                      trace?.call(
                        'ARCA: no se pudo verificar el respaldo en Drive.',
                      );
                    } finally {
                      _certificateBackupChecks.remove(folder);
                    }
                  });
                },
              ));
        if (result != null && profile != null && _active == profile) {
          _useArcaCertificate(setup, profile, result);
        }
        return result;
      },
      allowOffline: true,
      reuseDriveCheck: true,
    );
  }

  void _useArcaCertificate(
    ArcaCertificateSetup setup,
    DriveProfile profile,
    ArcaCertificateStatus result,
  ) {
    if (result.cuit != profile.cuit) {
      throw const WorkspaceFailure(
        'El certificado de Drive pertenece a otro CUIT.',
      );
    }
    final wsaa = WsaaClient(
      ArcaSoapClient(
        httpClient: _client,
        environment: ArcaEnvironment.production,
        trace: trace,
      ),
      setup,
    );
    final padron = _padron = ArcaPadronClient(wsaa, result.cuit);
    final billing = _billing = WsfeClient(wsaa, result.cuit);
    _profileCertificates[profile] = (
      status: result,
      padron: padron,
      billing: billing,
    );
  }

  @override
  Future<ArcaCertificateStatus?> syncArcaCertificate() async {
    final profile = _active;
    final local = _local;
    final access = _certificateAccess;
    if (profile == null || local == null || access == null) return null;
    bool canAdopt() =>
        identical(local, _local) &&
        profile == _active &&
        !_configuringArca &&
        !_issuingInvoice &&
        !_maintainingData &&
        _connection.status == ConnectionStatus.linked;
    if (!canAdopt() || _certificateBackupChecks.containsKey(access.$2))
      return null;
    final setup = _certificateSetup(local, access);
    if (!await setup.backupEnabled || !canAdopt()) return null;
    return setup.syncBackup(
      cuit: profile.cuit,
      current: _profileCertificates[profile]?.status,
      versions: (fingerprint) => access.$1.arcaCertificateBackups(
        access.$2,
        stopAtFingerprint: fingerprint,
      ),
      canAdopt: canAdopt,
      adopt: (status, store) async {
        if (!canAdopt()) return false;
        _configuringArca = true;
        try {
          await store();
          if (!identical(local, _local) || profile != _active) return false;
          _useArcaCertificate(setup, profile, status);
          return true;
        } finally {
          _configuringArca = false;
        }
      },
    );
  }

  @override
  Future<Uint8List> exportArcaCertificate() => _withArcaCertificate(
    (setup, _) => setup.exportCertificate(),
    allowOffline: true,
  );

  @override
  Future<void> removeArcaCertificate() async {
    if (_configuringArca ||
        _maintainingData ||
        _issuingInvoice ||
        _invoiceSync != null) {
      throw const WorkspaceFailure(
        'Esperá a que termine la operación en curso.',
      );
    }
    await _withArcaCertificate((setup, _) async {
      final (drive, folder) = _certificateAccess!;
      await _certificateBackupChecks[folder];
      await drive.deleteArcaCertificateBackups(folder);
      _profileCertificates.remove(_active);
      _billing = null;
      _padron = null;
      try {
        await setup.clearLocal(certificateOnly: true);
      } on Exception {
        throw const WorkspaceFailure(
          'El respaldo se eliminó de Drive, pero falta limpiar el certificado local. Volvé a intentar.',
        );
      }
    });
  }

  @override
  Future<Uri> configureArcaCertificate(
    String cuit,
    String password, {
    bool backupToDrive = true,
    SelectArcaPointOfSale? selectPointOfSale,
    ConfirmIssuerDetails? confirmIssuerDetails,
  }) => _withArcaCertificate((setup, _) async {
    if (cuit != activeProfile) {
      throw const WorkspaceFailure('Usá el CUIT/CUIL del perfil seleccionado.');
    }
    _profileCertificates.remove(_active);
    final saved = await _issuerDetailsFor(cuit, setup);
    final backup = await setup.enroll(
      cuit,
      password,
      backupToDrive: backupToDrive,
      selectPointOfSale: selectPointOfSale,
      confirmIssuerDetails: saved != null || confirmIssuerDetails == null
          ? null
          : (suggestion) async {
              final confirmed = await confirmIssuerDetails(suggestion);
              if (confirmed != null) await _saveIssuerDetails(cuit, confirmed);
              return confirmed;
            },
    );
    final point = await setup.verifiedPoint(cuit);
    final access = _certificateAccess;
    if (point != null && access != null) {
      await _saveBillingPoint(access.$1, cuit, point, replace: true);
    }
    return backup;
  });

  @override
  Future<void> editIssuerDetails(
    ConfirmIssuerDetails confirm,
    RequestArcaPassword requestPassword,
  ) async {
    final padron = _padron;
    final signer = padron?.wsaa.signer;
    if (padron == null || signer is! ArcaCertificateSetup) {
      throw const WorkspaceFailure('Verificá el certificado de ARCA primero.');
    }
    try {
      final cuit = padron.cuit;
      final saved = await _issuerDetailsFor(cuit, signer);
      if (saved != null) {
        final confirmed = await confirm(saved);
        if (confirmed != null) await _saveIssuerDetails(cuit, confirmed);
        return;
      }
      await signer.editIssuerDetails(cuit, (suggestion) async {
        final confirmed = await confirm(suggestion);
        if (confirmed != null) await _saveIssuerDetails(cuit, confirmed);
        return confirmed;
      }, requestPassword);
    } on ArcaProtocolException catch (error) {
      throw WorkspaceFailure(error.message);
    }
  }

  @override
  Future<int?> configureArcaPointOfSale(
    String cuit,
    String password,
    SelectArcaPointOfSale select,
  ) => _withArcaCertificate((setup, _) async {
    final point = await setup.configurePointOfSale(cuit, password, select);
    final access = _certificateAccess;
    if (point != null && access != null) {
      await _saveBillingPoint(access.$1, cuit, point, replace: true);
    }
    return point;
  });

  ArcaCertificateSetup _certificateSetup(
    CsvWorkspace local,
    (GoogleDrive, String)? access,
  ) => ArcaCertificateSetup(
    crypto: certificateCrypto,
    client: _client,
    trace: trace,
    secure: _secure,
    accountRoot: local.root,
    scopeId: _localScope,
    demoAuthority: demoAuthority,
    demoProfile: _demo ? activeProfile : null,
    backup: access == null
        ? null
        : (fingerprint, files) async {
            final folder = await access.$1.backupArcaCertificate(
              access.$2,
              fingerprint,
              files,
              space: 'appDataFolder',
            );
            return _demo
                ? Uri(
                    scheme: 'arcade-demo',
                    path: '/drive/demo/certs/$fingerprint',
                  )
                : folder;
          },
    hasBackupFolder: access == null ? null : () => access.$1.hasArcaCertificateBackupFolder(access.$2),
    download: access == null
        ? null
        : () => access.$1.arcaCertificateBackups(
            access.$2,
            space: 'appDataFolder',
          ),
  );

  Future<T> _withArcaCertificate<T>(
    Future<T> Function(ArcaCertificateSetup, bool offline) action, {
    bool allowOffline = false,
    bool reuseDriveCheck = false,
  }) async {
    if (_configuringArca) {
      throw const WorkspaceFailure(
        'Ya se está gestionando un certificado de ARCA.',
      );
    }
    _configuringArca = true;
    try {
      final status =
          reuseDriveCheck &&
              allowOffline &&
              _connection.status == ConnectionStatus.offline
          ? _connection
          : await (reuseDriveCheck ? _driveForRead() : restore());
      final local = _local;
      final access = _certificateAccess;
      final offline = allowOffline && status.status == ConnectionStatus.offline;
      if (local == null ||
          (!offline &&
              (status.status != ConnectionStatus.linked || access == null))) {
        throw const WorkspaceFailure(
          'Vinculá Google Drive para preparar el certificado.',
        );
      }
      return await action(_certificateSetup(local, access), offline);
    } on ArcaProtocolException catch (error) {
      trace?.call('ARCA: el portal interrumpió el trámite.');
      throw WorkspaceFailure(error.message);
    } on WorkspaceFailure catch (error) {
      trace?.call(
        'ARCA: operación interrumpida${error.httpStatus == null ? '' : ' (HTTP ${error.httpStatus})'}.',
      );
      rethrow;
    } on TimeoutException {
      trace?.call('ARCA: se agotó el tiempo de espera durante el trámite.');
      throw const WorkspaceFailure(
        'Se agotó el tiempo de espera durante el trámite. Volvé a intentar con el mismo CUIT.',
      );
    } on TlsException {
      trace?.call('ARCA: falló la conexión TLS durante el trámite.');
      throw const WorkspaceFailure(
        'No se pudo establecer una conexión segura durante el trámite.',
      );
    } on http.ClientException {
      trace?.call('ARCA: se interrumpió la conexión durante el trámite.');
      throw const WorkspaceFailure(
        'Se interrumpió la conexión durante el trámite. Volvé a intentar con el mismo CUIT.',
      );
    } on PlatformException {
      trace?.call(
        'ARCA: falló el acceso al almacenamiento seguro del dispositivo.',
      );
      throw const WorkspaceFailure(
        'El dispositivo no pudo acceder al almacenamiento seguro del certificado.',
      );
    } on FileSystemException {
      trace?.call(
        'ARCA: falló el acceso a los archivos temporales del trámite.',
      );
      throw const WorkspaceFailure(
        'El dispositivo no pudo preparar los archivos temporales del certificado.',
      );
    } on Exception catch (error) {
      trace?.call('ARCA: el trámite falló (${error.runtimeType}).');
      throw const WorkspaceFailure(
        'No se pudo completar el trámite del certificado. Revisá el registro de diagnóstico.',
      );
    } finally {
      _configuringArca = false;
    }
  }

  CsvWorkspace get _writable {
    final local = _local;
    if (local == null ||
        _operation != null ||
        _maintainingData ||
        !_connection.allowsEdits) {
      throw const WorkspaceFailure(
        'Verificá la vinculación de Google antes de guardar.',
      );
    }
    return local;
  }
}

bool _isTemporary(Object error) =>
    error is SocketException ||
    error is TimeoutException ||
    error is http.ClientException ||
    error is GoogleUnavailable;

final class _Session {
  const _Session(this.clientId, this.ownerId, this.label, this.refreshToken);

  factory _Session.fromJson(Map<String, dynamic> data) => _Session(
    data['client_id'] as String,
    data['owner_id'] as String,
    data['label'] as String,
    data['refresh_token'] as String?,
  );

  final String clientId;
  final String ownerId;
  final String label;
  final String? refreshToken;
  _Session withToken(String? token) =>
      _Session(clientId, ownerId, label, token);

  WorkspaceConnection state(ConnectionStatus status, [String? message]) =>
      WorkspaceConnection(
        status,
        account: label,
        message: message,
        canDisconnect: refreshToken != null,
      );

  Map<String, String> toJson() => {
    'client_id': clientId,
    'owner_id': ownerId,
    'label': label,
    'refresh_token': ?refreshToken,
  };
}
