import 'dart:convert';
import 'dart:async';

import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';

import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'arca_certificate_dialog.dart';
import 'app_configuration.dart';
import 'billing_statistics.dart';
import 'billing_period_fields.dart';
import 'bulk_billing.dart';
import 'client_lookup.dart';
import 'client_search/dateas_provider.dart';
import 'catalog_conflict_dialog.dart';
import 'storage/catalog_sync.dart';
import 'client_details_dialog.dart';
import 'diagnostics.dart';
import 'demo/demo_identity.dart';
import 'demo/demo_examples.dart';
import 'onboarding.dart';
import 'email_templates.dart';
import 'template_catalog.dart';
import 'message_template_preview.dart';
import 'draft_editor.dart';
import 'invoice_c_dialog.dart';
import 'invoice_index.dart';
import 'invoice_export.dart';
import 'invoice_export_dialog.dart';
import 'platforms/export_file.dart';
import 'invoice_issuance.dart';
import 'invoice_pdf.dart';
import 'invoice_pdf_preview.dart';
import 'invoice_search.dart';
import 'storage/json_backup.dart';
import 'workspace.dart';
import 'whatsapp_pairing_dialog.dart';
import 'workspace_profiles.dart';
import 'profile_dialog.dart';
import 'record_card.dart';
import 'release_update_panel.dart';
import 'release_updates.dart';
import 'search_matching.dart';
import 'platforms/android/documents.dart';

class ArcadeApp extends StatefulWidget {
  const ArcadeApp({
    super.key,
    required this.repository,
    this.workspace,
    this.padron,
    this.diagnostics,
    this.releaseUpdates,
    this.systemLanguage = 'es',
    this.demoMode = false,
    this.onDemoModeChanged,
    this.initialGuide,
    this.onGuideChanged,
  });

  final DraftRepository repository;
  final Workspace? workspace;
  final PadronService? padron;
  final Diagnostics? diagnostics;
  final ReleaseUpdates? releaseUpdates;

  final String systemLanguage;
  final bool demoMode;
  final Future<void> Function(bool)? onDemoModeChanged;
  final String? initialGuide;
  final ValueChanged<String>? onGuideChanged;

  @override
  State<ArcadeApp> createState() => _ArcadeAppState();
}

class _ArcadeAppState extends State<ArcadeApp> {
  late String _language = supportedLanguage(widget.systemLanguage);

  @override
  Widget build(BuildContext context) {
    final updates = widget.releaseUpdates;
    if (updates == null) return _buildApp(null);
    return ListenableBuilder(
      listenable: updates,
      builder: (_, _) => _buildApp(updates),
    );
  }

  Widget _buildApp(ReleaseUpdates? updates) {
    const navy = Color(0xff14263e);
    const petrol = Color(0xff12645e);
    const ivory = Color(0xfff8f6f1);
    const sand = Color(0xffeee3d8);
    final scheme = ColorScheme.fromSeed(seedColor: petrol).copyWith(
      primary: navy,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xffdce9ea),
      onPrimaryContainer: navy,
      secondary: petrol,
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xffe0eee7),
      onSecondaryContainer: const Color(0xff174f4a),
      surface: ivory,
      onSurface: const Color(0xff1c2828),
      onSurfaceVariant: const Color(0xff475653),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xfff4eee6),
      surfaceContainer: const Color(0xfff0e9e0),
      surfaceContainerHigh: sand,
      surfaceContainerHighest: const Color(0xffe9ddd0),
      outline: const Color(0xff727e78),
      outlineVariant: const Color(0xffd8d1c9),
      scrim: const Color(0xff0b0c0e),
    );
    return MaterialApp(
      title: 'ARCAde',
      debugShowCheckedModeBanner: false,
      locale: _language == 'es'
          ? const Locale('es', 'AR')
          : const Locale('en', 'US'),
      supportedLocales: const [Locale('es', 'AR'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        textTheme: const TextTheme(
          bodyMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          bodyLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          titleMedium: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          titleLarge: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          labelLarge: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          bodySmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          titleSmall: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          labelMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        colorScheme: scheme,
        appBarTheme: const AppBarTheme(
          backgroundColor: ivory,
          foregroundColor: navy,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        cardTheme: CardThemeData(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: ivory,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: scheme.outlineVariant),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: scheme.outline),
          ),
        ),
      ),
      builder: updates != null && updates.requiredRelease != null
          ? (_, _) => ReleaseUpdateGate(updates)
          : null,
      home: _Workspace(
        repository: widget.repository,
        workspace: widget.workspace,
        padron: widget.padron,
        diagnostics: widget.diagnostics,
        releaseUpdates: updates,
        demoMode: widget.demoMode,
        onDemoModeChanged: widget.onDemoModeChanged,
        initialGuide: widget.initialGuide,
        onGuideChanged: widget.onGuideChanged,
        language: _language,
        onLanguage: (value) {
          if (value != _language) setState(() => _language = value);
        },
      ),
    );
  }
}

enum _Section {
  clients('Clientes', Icons.people_outline),
  invoices('Comprobantes', Icons.receipt_long_outlined),
  drafts('Borradores', Icons.edit_note_outlined),
  templates('Plantillas', Icons.description_outlined),
  products('Productos', Icons.inventory_2_outlined),
  bulk('Facturación masiva', Icons.view_list_outlined),
  settings('Configuración', Icons.settings_outlined);

  const _Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _sampleClients = [
  Client(id: 'demo-1', name: 'Estudio Jacarandá'),
  Client(id: 'demo-2', name: 'Tienda La Ribera'),
  Client(id: 'demo-3', name: 'Taller Arrayán'),
];

class _Workspace extends StatefulWidget {
  const _Workspace({
    required this.repository,
    this.workspace,
    this.padron,
    this.diagnostics,
    this.releaseUpdates,
    required this.language,
    required this.onLanguage,
    required this.demoMode,
    this.onDemoModeChanged,
    this.initialGuide,
    this.onGuideChanged,
  });
  final DraftRepository repository;
  final Workspace? workspace;
  final PadronService? padron;
  final Diagnostics? diagnostics;
  final ReleaseUpdates? releaseUpdates;
  final String language;
  final ValueChanged<String> onLanguage;
  final bool demoMode;
  final Future<void> Function(bool)? onDemoModeChanged;
  final String? initialGuide;
  final ValueChanged<String>? onGuideChanged;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  bool _updateNoticeOpen = false;

  void _presentUpdateNotice(ReleaseUpdates updates) {
    if (_updateNoticeOpen ||
        updates.pendingNotice == null ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    _updateNoticeOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final release = updates.pendingNotice;
        if (release == null || ModalRoute.isCurrentOf(context) != true) return;
        updates.markNoticePresented(release);
        await showReleaseUpdateNotice(context, updates, release);
      } finally {
        if (mounted) setState(() => _updateNoticeOpen = false);
      }
    });
  }
  _Section _section = _Section.invoices;
  bool _showMoreSections = false;
  final _guideOverlay = GlobalKey<GuideOverlayState>();
  final _guideTargets = {
    for (final step in GuideStep.values) step: GlobalKey(),
  };
  late GuideStep _guideProgress =
      GuideStep.values.asNameMap()[widget.initialGuide?.split(':').last] ??
      GuideStep.drive;
  late bool _guiding =
      widget.initialGuide != null &&
      !widget.initialGuide!.startsWith('paused:') &&
      GuideStep.values.asNameMap().containsKey(
        widget.initialGuide!.split(':').last,
      );
  bool _guidePrompt = false;
  bool _guideStarted = false;
  late bool _resumePractice =
      !widget.demoMode && (widget.initialGuide?.contains('practice:') ?? false);
  late bool _practice = _guiding && _resumePractice;
  final _bulkGuideCell = GlobalKey();
  final _invoiceSelectionTarget = GlobalKey();
  final _invoiceConfirmationTarget = GlobalKey();
  InvoiceSelection? _invoiceSelection;
  bool _bulkGuideHasClients = false;
  bool _practicedDouble = false;
  bool _practicedTriple = false;
  bool _seedingDemo = false;

  GuideStep get _guideStep {
    if (_demo) return GuideStep.invoice;
    if (!_connection.allowsEdits) return GuideStep.drive;
    if (_profileRequired) return GuideStep.profile;
    if (!_hasValidArca || _configuredArcadePoint == null) return GuideStep.arca;
    if (_guideProgress.index <= GuideStep.settings.index ||
        (!widget.demoMode &&
            !_practice &&
            _guideProgress.index > GuideStep.backup.index)) {
      return _availableOverview.firstOrNull ?? GuideStep.backup;
    }
    return _guideProgress;
  }

  bool get _hasSendingSettings =>
      widget.demoMode ||
      _whatsappPairingWorkspace != null ||
      _gmailWorkspace != null &&
          (_gmailLinked || _connection.status == ConnectionStatus.linked);

  List<GuideStep> get _availableOverview => [
    if (_hasSendingSettings && _connection.allowsEdits) GuideStep.settings,
    if (_statisticsWorkspace != null && _connection.allowsEdits)
      GuideStep.statistics,
    if (!_demo && _connection.allowsEdits) GuideStep.sync,
    if (_connection.status == ConnectionStatus.linked) GuideStep.backup,
  ];

  bool _isOverview(GuideStep step) =>
      step.index >= GuideStep.settings.index &&
      step.index <= GuideStep.backup.index;

  void _continueOverview() {
    final next = _availableOverview
        .where((step) => step.index > _guideStep.index)
        .firstOrNull;
    if (next != null) {
      _guideTo(next);
    } else {
      _finishOverview();
    }
  }

  void _finishOverview() {
    if (widget.demoMode) {
      unawaited(_startDemoPractice());
    } else {
      _endGuide();
    }
  }

  void _guideTo(GuideStep step) {
    if (!mounted) return;
    if (step == GuideStep.bulk && _guideProgress != step) {
      _bulkGuideHasClients = false;
      _practicedDouble = false;
      _practicedTriple = false;
    }
    setState(() {
      _guiding = true;
      _guideProgress = step;
    });
    widget.onGuideChanged?.call(
      _practice ? 'practice:${step.name}' : step.name,
    );
    _select(switch (_guideStep) {
      GuideStep.invoice ||
      GuideStep.send ||
      GuideStep.export => _Section.invoices,
      GuideStep.bulk => _Section.bulk,
      GuideStep.template => _Section.templates,
      _ => _Section.settings,
    });
  }

  void _endGuide({bool paused = false}) {
    final progress = _practice
        ? 'practice:${_guideProgress.name}'
        : _guideProgress.name;
    setState(() {
      _resumePractice = paused && _practice;
      if (_practice) _bulkGuideHasClients = false;
      if (!paused) _guideProgress = GuideStep.settings;
      _guiding = false;
      _practice = false;
    });
    widget.onGuideChanged?.call(paused ? 'paused:$progress' : 'done');
    if (paused) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: UiText('Tocá ? en Configuración para reanudar la guía.'),
          ),
        );
    } else {
      _notice('Guía completada.');
    }
  }

  Future<void> _chooseGuideMode() async {
    if (_guidePrompt || !_canSwitchMode) return;
    _guidePrompt = true;
    _guideStarted = true;
    final demo = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const UiText('¿Cómo querés empezar?'),
        content: const UiText(
          'En modo demo practicás con datos de ejemplo y envíos simulados. '
          'En modo real configurás tus cuentas y podés recorrer la facturación sin emitir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('Modo real'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('Modo demo'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    _guidePrompt = false;
    if (demo == null) {
      _endGuide(paused: true);
      return;
    }
    _guideTo(GuideStep.drive);
    if (demo != widget.demoMode) await _toggleDemo(demo);
  }

  Future<void> _startDemoPractice({bool advance = true}) async {
    final workspace = widget.workspace;
    if (!widget.demoMode || workspace == null || _seedingDemo) return;
    setState(() => _seedingDemo = true);
    try {
      await _syncJob;
      final seeded = await seedDemoExamples(workspace);
      if (!mounted) return;
      setState(() {
        _reloadLocal();
        _issued = Future.value(seeded);
      });
      if (advance && _guiding) _guideTo(GuideStep.invoice);
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } on Exception {
      if (mounted) _notice('No se pudieron cargar los ejemplos de la demo.');
    } finally {
      if (mounted) setState(() => _seedingDemo = false);
    }
  }

  void _bulkGuideTap(int taps, int clients) {
    if (!_guiding || _guideStep != GuideStep.bulk || clients < 2) return;
    setState(() {
      _practicedDouble |= taps == 2;
      _practicedTriple |= taps == 3;
    });
    if (_practicedDouble && _practicedTriple) {
      if (_practice) {
        _endGuide();
      } else {
        _guideTo(GuideStep.template);
        unawaited(_checkGuideTemplate());
      }
    }
  }

  Future<void> _simulateDelivery(
    List<IssuedInvoice> invoices,
    TemplateKind kind,
  ) async {
    if (!widget.demoMode || !_canEdit || invoices.isEmpty) return;
    final whatsapp = kind == TemplateKind.whatsapp;
    final workspace = _templateWorkspace;
    final profile = _profiles?.activeProfile;
    final List<DocumentTemplate> templates;
    try {
      templates = templatesForKind(
        kind,
        widget.language,
        await workspace?.templates() ?? [],
      );
    } on Exception {
      if (mounted) _notice('No se pudieron cargar las plantillas.');
      return;
    }
    if (!mounted || profile != _profiles?.activeProfile) return;
    var template = templates.last;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: UiText(
            whatsapp
                ? 'Enviar comprobantes por WhatsApp'
                : 'Enviar comprobantes por email',
          ),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const UiText(
                'Se simulará el envío de los comprobantes seleccionados.',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: template.id,
                isExpanded: true,
                decoration: const InputDecoration(label: UiText('Plantilla')),
                items: [
                  for (final option in templates)
                    DropdownMenuItem(
                      value: option.id,
                      child: Text(option.label),
                    ),
                ],
                onChanged: (id) => update(() {
                  template = templates.firstWhere((option) => option.id == id);
                }),
              ),
              const SizedBox(height: 12),
              Text(
                renderInvoiceEmail(
                  template.body,
                  Client(id: 'demo-preview', name: invoices.first.customer),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const UiText('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const UiText('Simular envío'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true || profile != _profiles?.activeProfile)
      return;
    _notice(
      '${uiWords(context, 'Envío simulado')} · ${whatsapp ? 'WhatsApp' : 'Gmail'} · ${invoices.length}',
    );
    if (_guiding && _guideStep == GuideStep.send && whatsapp) {
      _guideTo(GuideStep.export);
    }
  }

  bool _demoWhatsApp = false;

  bool _switchingMode = false;
  late Future<List<InvoiceDraft>> _drafts = _track(widget.repository.list());
  Future<List<List<String>>> _clientGroups = Future.value(const []);
  late Future<List<Client>> _clients = Future.value(_sampleClients);
  Future<InvoiceIndex>? _issued;
  Future<CreditBalanceSnapshot>? _credits;
  late final _demoIssuance = InvoiceIssuance(
    fiscal: SimulatedFiscalAuthorization(),
    registry: DemoInvoiceRegistry(),
    series: (issuer: '00000000000', pointOfSale: 1, documentType: 11),
  );
  final _issuing = <InvoiceDraft>{};
  WorkspaceConnection _connection = const WorkspaceConnection(
    ConnectionStatus.unlinked,
  );
  SyncInterval _syncInterval = defaultSyncInterval;
  Timer? _syncTimer;
  Future<void>? _syncSettingsWrite;
  Future<void>? _syncJob;
  String? _syncMessage;
  final _catalogConflicts = ValueNotifier<List<CatalogConflict>>(const []);

  CatalogConflictWorkspace? get _catalogConflictWorkspace {
    final workspace = widget.workspace;
    return workspace is CatalogConflictWorkspace
        ? workspace as CatalogConflictWorkspace
        : null;
  }

  Future<void> _refreshCatalogConflicts() async {
    final active = _profiles?.activeProfile;
    final account = _connection.account;
    try {
      final conflicts =
          await _catalogConflictWorkspace?.catalogConflicts() ?? const [];
      if (mounted &&
          active == _profiles?.activeProfile &&
          account == _connection.account &&
          _connection.allowsEdits) {
        _catalogConflicts.value = conflicts;
      }
    } on Exception {
      _diagnostics.record('Drive: no se pudo leer el estado de conflictos.');
    }
  }

  Future<void> _reviewCatalogConflict(CatalogConflict conflict) async {
    final workspace = _catalogConflictWorkspace;
    final active = _profiles?.activeProfile;
    final account = _connection.account;
    if (workspace == null || !_canEdit) return;
    final current = widget.workspace;
    final names = switch (conflict.table) {
      'clients' => await current?.clientGroupNames(),
      'products' => await current?.productGroups(),
      _ => null,
    };
    if (!mounted ||
        active != _profiles?.activeProfile ||
        account != _connection.account)
      return;
    final choice = await showCatalogConflict(
      context,
      conflict,
      groupNames: names ?? {},
    );
    if (choice == null ||
        !mounted ||
        active != _profiles?.activeProfile ||
        account != _connection.account)
      return;
    try {
      await workspace.resolveCatalogConflict(conflict, choice.row);
      if (!mounted ||
          active != _profiles?.activeProfile ||
          account != _connection.account)
        return;
      setState(() {
        _reloadLocal();
        if (widget.workspace case final current?) {
          _products = _track(current.products());
        }
      });
      await _refreshCatalogConflicts();
      await _syncJob;
      if (mounted &&
          active == _profiles?.activeProfile &&
          account == _connection.account) {
        unawaited(_syncNow());
      }
    } on WorkspaceFailure catch (failure) {
      if (mounted) _notice(failure.message);
      await _refreshCatalogConflicts();
    } on Exception {
      if (mounted) _notice('No se pudo guardar la versión elegida.');
    }
  }

  VoidCallback? _reviewRecord(String table, String id) {
    final conflict = _catalogConflicts.value
        .where((item) => item.table == table && item.id == id)
        .firstOrNull;
    return conflict == null
        ? null
        : () => unawaited(_reviewCatalogConflict(conflict));
  }

  Future<void> _showCatalogConflicts() async {
    final choice = await showDialog<CatalogConflict>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Cambios por revisar'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: ValueListenableBuilder<List<CatalogConflict>>(
            valueListenable: _catalogConflicts,
            builder: (context, conflicts, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final conflict in conflicts)
                  ListTile(
                    title: Text(conflict.name),
                    subtitle: UiText(catalogTableLabel(conflict.table)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(context, conflict),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cerrar'),
          ),
        ],
      ),
    );
    if (mounted && choice != null) await _reviewCatalogConflict(choice);
  }

  bool _foregroundIssuance = false;
  bool _bulkIssuing = false;

  bool _checking = false;
  bool _removingCertificate = false;
  late final AppLifecycleListener _lifecycle;
  bool _switchingProfile = false;
  Future<ArcaCertificateStatus?>? _arcaCertificate;
  ArcaCertificateStatus? _verifiedArca;
  bool _checkingArcaCertificate = false;
  int? _configuredArcadePoint;
  bool? _issuerDetailsConfigured;
  late final _diagnostics = widget.diagnostics ?? Diagnostics();
  late final KeyEventCallback _keyHandler = _handleDiagnosticKey;
  String _diagnosticCode = '';
  Duration? _lastDiagnosticKey;
  bool _arcaDialogOpen = false;
  bool _canDownloadCertificate = false;

  WorkspaceProfiles? get _profiles {
    final workspace = widget.workspace;
    return workspace is WorkspaceProfiles
        ? workspace as WorkspaceProfiles
        : null;
  }

  String? _displayedProfile;
  bool get _profileRequired =>
      _profiles != null && _profiles!.activeProfile == null;
  bool _choosingProfile = false;
  bool _offeredStartupProfile = false;
  bool _restoringAtStartup = false;
  LocalStartupProfile? _startupProfile;

  Future<void> _restoreAtStartup() async {
    _restoringAtStartup = true;
    final workspace = widget.workspace;
    if (workspace is StartupProfileCache) {
      unawaited(_readStartupProfile(workspace as StartupProfileCache));
    }
    try {
      await _checkGoogle();
    } finally {
      _restoringAtStartup = false;
      if (mounted) {
        setState(() {
          if (!_checkingArcaCertificate) _startupProfile = null;
        });
      }
    }
  }

  Future<void> _readStartupProfile(StartupProfileCache workspace) async {
    try {
      final saved = await workspace.readStartupProfile();
      if (mounted &&
          _restoringAtStartup &&
          saved != null &&
          !_startupPasswordRequired &&
          !_hasValidArca) {
        setState(() {
          _startupProfile = saved;
        });
      }
    } on Exception {
      _diagnostics.record(
        'Comprobantes: no se pudo abrir la copia local al iniciar.',
      );
    }
  }

  bool _startupPasswordRequired = false;

  StartupProfilePreferences? get _startupPreferences {
    final workspace = widget.workspace;
    return workspace is StartupProfilePreferences
        ? workspace as StartupProfilePreferences
        : null;
  }

  Future<void> _openStartupProfile() async {
    final profiles = _profiles;
    if (profiles == null ||
        profiles.activeProfile != null ||
        _offeredStartupProfile ||
        _switchingMode ||
        _choosingProfile ||
        _connection.status != ConnectionStatus.linked) {
      return;
    }
    if (profiles.profiles.isEmpty) {
      if (_restoringAtStartup) {
        _offeredStartupProfile = true;
        await _chooseProfile('new');
      }
      return;
    }
    final preferences = _startupPreferences;
    if (preferences == null) return;
    _offeredStartupProfile = true;
    try {
      final preferred = await preferences.loadDefaultProfile();
      if (!mounted || _switchingMode || profiles.activeProfile != null) return;
      final cuit =
          preferred ??
          (profiles.profiles.length == 1 ? profiles.profiles.single : null);
      if (_startupProfile != null && _startupProfile?.cuit != cuit) {
        setState(() => _startupProfile = null);
      }
      if (cuit != null) await _chooseProfile(cuit);
    } on Exception {
      if (mounted) _notice('No se pudo leer el perfil predeterminado.');
    }
  }

  Future<void> _setDefaultProfile(
    WorkspaceProfiles profiles,
    String cuit, {
    required bool needsPassword,
  }) async {
    final preferences = _startupPreferences;
    if (preferences == null) return;
    try {
      if (needsPassword) {
        final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ProfileDialog(
            workspace: profiles,
            demo: widget.demoMode,
            cuit: cuit,
            onSetDefault: (password) async {
              try {
                await preferences.saveDefaultProfile(cuit, password: password);
              } on WorkspaceFailure {
                rethrow;
              } on Exception {
                throw const WorkspaceFailure(
                  'No se pudo guardar el perfil predeterminado.',
                );
              }
            },
          ),
        );
        if (saved != true) return;
      } else {
        await preferences.saveDefaultProfile(cuit, password: '');
      }
      if (mounted) {
        setState(() {});
        _notice('Perfil predeterminado guardado.');
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } on Exception {
      if (mounted) _notice('No se pudo guardar el perfil predeterminado.');
    }
  }

  Future<void> _chooseProfile(String choice) async {
    final profiles = _profiles;
    if (profiles == null ||
        _checking ||
        _switchingMode ||
        _seedingDemo ||
        _foregroundIssuance ||
        _bulkIssuing ||
        _savingConfiguration ||
        _choosingProfile ||
        _maintainingCsv ||
        _exportingBackup ||
        _openingInvoicePdf ||
        _gmailBusy ||
        _whatsappBusy ||
        _changingWhatsApp ||
        _arcaDialogOpen)
      return;
    setState(() => _choosingProfile = true);
    var profileChanged = false;
    try {
      final changing = choice.startsWith('change:');
      final settingDefault = choice.startsWith('default:');
      if (!changing) {
        if (choice == 'new' || choice.startsWith('delete:')) {
          await _syncJob;
        }
        await _syncSettingsWrite;
      }
      if (!mounted) return;
      final deleting = choice.startsWith('delete:');
      final cuit = choice == 'new'
          ? null
          : choice.substring(choice.indexOf(':') + 1);
      final switching = !deleting && !changing && !settingDefault && cuit != null;
      if (switching && cuit == profiles.activeProfile) return;
      if (switching) setState(() => _switchingProfile = true);
      final needsPassword =
          cuit == null || await profiles.requiresProfilePassword(cuit);
      if (!mounted) return;
      if (settingDefault && cuit != null) {
        await _setDefaultProfile(profiles, cuit, needsPassword: needsPassword);
        return;
      }
      if (switching && needsPassword) {
        setState(() {
          _switchingProfile = false;
          if (_restoringAtStartup) {
            _startupPasswordRequired = true;
            _startupProfile = null;
          }
        });
      }
      final state = !deleting && !changing && cuit != null && !needsPassword
          ? await profiles.switchProfile(cuit, '')
          : await showDialog<WorkspaceConnection>(
              context: context,
              barrierDismissible: false,
              builder: (_) => ProfileDialog(
                workspace: profiles,
                demo: widget.demoMode,
                cuit: cuit,
                delete: deleting,
                change: changing,
                requirePassword: needsPassword,
              ),
            );
      if (mounted && state != null && !changing) {
        if (switching) setState(() => _switchingProfile = true);
        await _checkGoogle(() async => state);
        profileChanged = true;
        final preferences = _startupPreferences;
        final active = profiles.activeProfile;
        if (preferences != null && active != null) {
          try {
            final preferred = await preferences.loadDefaultProfile();
            if (preferred == null || preferred == active) {
              await preferences.saveDefaultProfile(active);
            }
          } on Exception {
            if (mounted)
              _notice('No se pudo guardar el perfil predeterminado.');
          }
        }
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } finally {
      if (mounted) {
        setState(() {
          _choosingProfile = false;
          _switchingProfile = false;
        });
        if (profileChanged) unawaited(_syncNow());
      }
    }
  }

  Widget _profileSelector(WorkspaceProfiles profiles) {
    final active = profiles.activeProfile;
    final preferences = _startupPreferences;
    final enabled =
        !_checking &&
        !_switchingMode &&
        !_seedingDemo &&
        !_choosingProfile &&
        _connection.status == ConnectionStatus.linked;
    return MenuAnchor(
      menuChildren: [
        for (final (index, cuit) in profiles.profiles.indexed)
          _profileMenuItem(
            cuit,
            index,
            selected: cuit == active,
            isDefault: cuit == preferences?.defaultProfile,
            canSetDefault: preferences != null,
            canDelete: profiles.profiles.length > 1,
          ),
        Tooltip(
          message: uiWords(context, 'Nuevo perfil'),
          child: MenuItemButton(
            style: const ButtonStyle(alignment: Alignment.center),
            onPressed: () => _chooseProfile('new'),
            child: const Center(child: Icon(Icons.add, size: 20)),
          ),
        ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: uiWords(context, 'Cambiar perfil de ARCA'),
        child: InkWell(
          onTap: !enabled
              ? null
              : () {
                  if (controller.isOpen) {
                    controller.close();
                  } else {
                    controller.open();
                  }
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (constraints.maxWidth >= 76) ...[
                      if (_switchingProfile || _checkingArcaCertificate)
                        const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: 'Cambiando de perfil',
                          ),
                        )
                      else
                        const Icon(Icons.manage_accounts_outlined, size: 18),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: UiText(
                          switch (active) {
                            final cuit? =>
                              '...${cuit.substring(cuit.length > 3 ? cuit.length - 3 : 0)}',
                            null => 'Perfiles',
                          },
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (constraints.maxWidth >= 56)
                      const Icon(Icons.arrow_drop_down, size: 16),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _profileMenuItem(
    String cuit,
    int index, {
    required bool selected,
    required bool isDefault,
    required bool canSetDefault,
    required bool canDelete,
  }) {
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 6);
    final style = ButtonStyle(
      backgroundColor: WidgetStatePropertyAll(
        index.isEven ? const Color(0xffe2e2e2) : const Color(0xfff2f2f2),
      ),
      padding: const WidgetStatePropertyAll(padding),
    );
    return SubmenuButton(
      style: style,
      leadingIcon: selected ? const Icon(Icons.check, size: 16) : null,
      trailingIcon: const Icon(Icons.chevron_right, size: 16),
      menuChildren: [
        if (!selected)
          MenuItemButton(
            onPressed: () => _chooseProfile(cuit),
            child: const UiText('Abrir perfil'),
          ),
        MenuItemButton(
          onPressed: () => _chooseProfile('change:$cuit'),
          child: const UiText('Cambiar contraseña'),
        ),
        if (canSetDefault && !isDefault)
          MenuItemButton(
            onPressed: () => _chooseProfile('default:$cuit'),
            child: const UiText('Usar este perfil al abrir'),
          ),
        if (canDelete)
          MenuItemButton(
            onPressed: () => _chooseProfile('delete:$cuit'),
            child: const UiText('Eliminar perfil'),
          ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.demoMode ? demoName(cuit) : cuit),
              if (widget.demoMode)
                Text(cuit, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          if (isDefault)
            Tooltip(
              message: uiWords(context, 'Perfil predeterminado'),
              child: Icon(
                Icons.star_rounded,
                size: 16,
                color: Theme.of(context).colorScheme.secondary,
              ),
            ),
        ],
      ),
    );
  }

  bool get _hasValidArca =>
      _verifiedArca?.expiresAt.isAfter(DateTime.now()) ?? false;
  bool get _requiresSetup =>
      !_demo &&
      (!_connection.allowsEdits || _profileRequired || !_hasValidArca);
  bool _canSelectSection(_Section section) =>
      !_requiresSetup ||
      section == _Section.settings ||
      _startupProfile != null;

  _Section get _visibleSection =>
      _canSelectSection(_section) ? _section : _Section.settings;
  bool get _demo => widget.workspace == null;
  bool get _canSwitchMode =>
      !_switchingMode &&
      !_seedingDemo &&
      !_checking &&
      !_restoringAtStartup &&
      !_checkingArcaCertificate &&
      !_choosingProfile &&
      !_foregroundIssuance &&
      !_bulkIssuing &&
      !_savingConfiguration &&
      !_maintainingCsv &&
      !_exportingBackup &&
      !_openingInvoicePdf &&
      !_gmailBusy &&
      !_whatsappBusy &&
      !_changingWhatsApp &&
      !_arcaDialogOpen &&
      !_removingCertificate;

  Future<void> _toggleDemo(bool enabled) async {
    final change = widget.onDemoModeChanged;
    if (change == null || !_canSwitchMode) return;
    setState(() => _switchingMode = true);
    _syncTimer?.cancel();
    try {
      await _syncJob;
      await _syncSettingsWrite;
      final workspace = widget.workspace;
      if (workspace is WorkspaceModeTransition) {
        await (workspace as WorkspaceModeTransition).finishBackgroundWork();
      }
      if (mounted) await change(enabled);
    } on Exception {
      if (!mounted) return;
      setState(() => _switchingMode = false);
      if (_connection.allowsEdits && !_profileRequired) _scheduleSync();
      _notice('No se pudo cambiar el modo de ARCAde.');
    }
  }

  bool get _canEdit =>
      !_switchingMode &&
      !_seedingDemo &&
      (_demo ||
          (!_checking &&
              !_maintainingCsv &&
              !_removingCertificate &&
              !_requiresSetup));

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _verifyGoogleOnReturn);
    HardwareKeyboard.instance.addHandler(_keyHandler);
    if (!_demo) {
      unawaited(_loadInterfaceConfiguration());
      unawaited(_loadGmail());
      _clients = Future.value([]);
      _clientGroups = Future.value(const []);
      unawaited(
        _restoreAtStartup().whenComplete(() {
          if (mounted && _guiding) _guideTo(_guideProgress);
        }),
      );
    } else {
      _loadInitialInvoices();
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _lifecycle.dispose();
    _catalogConflicts.dispose();
    HardwareKeyboard.instance.removeHandler(_keyHandler);
    super.dispose();
  }

  bool _handleDiagnosticKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.synthesized) return false;
    final keyboard = HardwareKeyboard.instance;
    if (_visibleSection != _Section.settings ||
        _arcaDialogOpen ||
        keyboard.isAltPressed ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed) {
      _diagnosticCode = '';
      return false;
    }
    final lastKey = _lastDiagnosticKey;
    if (lastKey != null &&
        event.timeStamp - lastKey > const Duration(seconds: 4)) {
      _diagnosticCode = '';
    }
    _lastDiagnosticKey = event.timeStamp;
    final key = event.logicalKey;
    final digit = switch (key) {
      LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => '1',
      LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => '3',
      LogicalKeyboardKey.digit7 || LogicalKeyboardKey.numpad7 => '7',
      _ => '',
    };
    _diagnosticCode = digit.isEmpty ? '' : _diagnosticCode + digit;
    if (_diagnosticCode.length > 4) {
      _diagnosticCode = _diagnosticCode.substring(_diagnosticCode.length - 4);
    }
    switch (_diagnosticCode) {
      case '1337' when !_diagnostics.enabled:
        setState(() {
          _diagnostics.enable();
          if (widget.releaseUpdates?.lastFailure case final failure?) {
            _diagnostics.record(failure);
          }
          _diagnostics.record('Google Drive: ${_connection.status.name}.');
          _diagnostics.record(
            _checkingArcaCertificate
                ? 'ARCA: verificación del certificado en curso.'
                : _hasValidArca
                ? 'ARCA: certificado local verificado.'
                : 'ARCA: todavía no hay un certificado verificado.',
          );
        });
        unawaited(_logDriveInventory());
        _notice('Registro de diagnóstico activado.');
      case '7331' when _diagnostics.enabled:
        setState(() {
          _diagnostics.disable();
          _canDownloadCertificate = false;
        });
        _notice('Registro de diagnóstico desactivado.');
      default:
        return false;
    }
    _diagnosticCode = '';
    return true;
  }

  Future<void> _logDriveInventory() async {
    final workspace = widget.workspace;
    if (workspace is! DriveDiagnosticsWorkspace) return;
    try {
      final files = await (workspace as DriveDiagnosticsWorkspace)
          .driveInventory();
      if (!mounted || !_diagnostics.enabled) return;
      _diagnostics.record(
        'Google Drive: inventario privado.\n'
        '${const JsonEncoder.withIndent('  ').convert({
          'space': widget.demoMode ? 'demo' : 'appDataFolder',
          'entries': [
            for (final entry in files) {'path': entry.path, 'type': entry.folder ? 'folder' : 'file'},
          ],
        })}',
        localOnly: true,
      );
    } on Exception {
      if (mounted)
        _diagnostics.record(
          'Google Drive: no se pudo listar el inventario privado.',
        );
    }
  }

  Future<void> _copyDiagnostics() async {
    await Clipboard.setData(ClipboardData(text: _diagnostics.text));
    if (mounted) _notice('Registro de diagnóstico copiado.');
  }

  void _verifyGoogleOnReturn() {
    if (_switchingMode ||
        _connection.account == null ||
        _choosingProfile ||
        _arcaDialogOpen) {
      return;
    }
    if (_connection.status == ConnectionStatus.offline ||
        _connection.status == ConnectionStatus.blocked) {
      unawaited(_checkGoogle());
    }
  }

  Future<void> _checkGoogle([
    Future<WorkspaceConnection> Function()? action,
    Future<void> Function()? onLinked,
  ]) async {
    final workspace = widget.workspace;
    if (workspace == null || _checking || _switchingMode) return;
    final allowCertificateDownload = _diagnostics.enabled;
    setState(() => _checking = true);
    _diagnostics.record('Google Drive: verificando conexión.');
    var linked = false;
    try {
      final status = await (action ?? workspace.restore)();
      if (!mounted) return;
      setState(() {
        final activeProfile = _profiles?.activeProfile;
        final keepOfflineCertificate =
            activeProfile == _displayedProfile &&
            status.status == ConnectionStatus.offline &&
            _connection.status == ConnectionStatus.offline &&
            _hasValidArca;
        if (_displayedProfile != activeProfile) {
          _displayedProfile = activeProfile;
          _clientQuery = '';
          _useBillingStatistics =
              _statisticsWorkspace?.useBillingStatistics ?? false;
          final configuration = widget.workspace;
          _priceIncludesVat =
              configuration is ConfigurableWorkspace &&
              (configuration as ConfigurableWorkspace).priceIncludesVat;
          _includeSkuOnInvoice =
              configuration is ConfigurableWorkspace &&
              (configuration as ConfigurableWorkspace).includeSkuOnInvoice;
          _catalogConflicts.value = const [];
          _productQuery = '';
          _products = Future.value(const []);
          _draftQuery = '';
          _verifiedArca = null;
          _canDownloadCertificate = false;
          _issued = null;
          _credits = null;
          if (_startupProfile == null) _section = _Section.invoices;
          _showMoreSections = false;
        }
        if (!status.allowsEdits || status.account != _connection.account) {
          _verifiedArca = null;
          _canDownloadCertificate = false;
        }
        if (!status.allowsEdits) _issued = null;
        if (status.status != ConnectionStatus.linked ||
            status.account != _connection.account) {
          _credits = null;
        }
        _connection = status;
        if (!status.allowsEdits || _profileRequired)
          _catalogConflicts.value = const [];
        if (!keepOfflineCertificate) {
          if (status.allowsEdits && !_profileRequired) {
            _startArcaCheck(
              workspace,
              allowCertificateDownload: allowCertificateDownload,
            );
          } else {
            _arcaCertificate = null;
            _configuredArcadePoint = null;
            _issuerDetailsConfigured = null;
            _checkingArcaCertificate = false;
          }
        }
        _reloadLocal();
      });
      _diagnostics.record('Google Drive: ${status.status.name}.');
      if (status.allowsEdits) unawaited(_loadInterfaceConfiguration());
      if (status.allowsEdits && !_profileRequired) {
        unawaited(_configureSyncForProfile());
        unawaited(_refreshCatalogConflicts());
      } else {
        _syncTimer?.cancel();
      }
      linked = status.status == ConnectionStatus.linked;
    } on WorkspaceFailure catch (failure) {
      _diagnostics.record('Google Drive: error en la operación.');
      if (mounted) _notice(failure.message);
    } finally {
      if (mounted) {
        setState(() => _checking = false);
        _loadInitialInvoices();
        await _openStartupProfile();
      }
    }
    if (mounted && linked) await onLinked?.call();
  }

  Future<void> _linkGoogle() =>
      _checkGoogle(widget.workspace?.connect, () async {
        _notice(
          'Cuenta vinculada. Si la pestaña de Google sigue abierta, ya podés cerrarla.',
        );
        if (_profiles case final profiles?
            when profiles.activeProfile == null && profiles.profiles.isEmpty) {
          await _chooseProfile('new');
        }
      });

  BillingStatisticsWorkspace? get _statisticsWorkspace {
    final workspace = widget.workspace;
    return workspace is BillingStatisticsWorkspace
        ? workspace as BillingStatisticsWorkspace
        : null;
  }

  bool _useBillingStatistics = false;
  bool _priceIncludesVat = false;
  bool _includeSkuOnInvoice = false;
  bool _savingConfiguration = false;

  Future<void> _loadInterfaceConfiguration() async {
    final configuration = widget.workspace;
    if (configuration is! ConfigurableWorkspace) return;
    final account = _connection.account;
    final profile = _profiles?.activeProfile;
    try {
      final language = await (configuration as ConfigurableWorkspace)
          .loadLanguage(widget.language);
      if (configuration is PeriodicWorkspaceSync) {
        await (configuration as PeriodicWorkspaceSync)
            .loadLocalStatisticsPreference();
      }
      if (!mounted || account != _connection.account) return;
      widget.onLanguage(language);
      if (profile == _profiles?.activeProfile) {
        setState(() {
          final settings = configuration as ConfigurableWorkspace;
          _priceIncludesVat = settings.priceIncludesVat;
          _includeSkuOnInvoice = settings.includeSkuOnInvoice;
          _useBillingStatistics =
              _statisticsWorkspace?.useBillingStatistics ?? false;
        });
      }
    } on Exception {
      _diagnostics.record('Drive: no se pudo cargar configuration.json.');
    }
  }

  Future<void> _changePreferences({
    String? language,
    bool? priceIncludesVat,
    bool? includeSkuOnInvoice,
  }) async {
    if (_savingConfiguration) return;
    final configuration = widget.workspace;
    if (configuration is! ConfigurableWorkspace ||
        (language == null && _connection.status != ConnectionStatus.linked)) {
      if (language != null) widget.onLanguage(language);
      return;
    }
    final previousLanguage = widget.language;
    final previousPrice = _priceIncludesVat;
    final previousSku = _includeSkuOnInvoice;
    if (language != null) widget.onLanguage(language);
    setState(() {
      _savingConfiguration = true;
      if (priceIncludesVat != null) _priceIncludesVat = priceIncludesVat;
      if (includeSkuOnInvoice != null)
        _includeSkuOnInvoice = includeSkuOnInvoice;
    });
    try {
      final settings = configuration as ConfigurableWorkspace;
      if (language != null) {
        await settings.saveLanguage(language);
      }
      if (priceIncludesVat != null) {
        await settings.savePriceIncludesVat(priceIncludesVat);
      }
      if (includeSkuOnInvoice != null) {
        await settings.saveIncludeSkuOnInvoice(includeSkuOnInvoice);
      }
    } on Exception {
      if (mounted) {
        if (language != null) widget.onLanguage(previousLanguage);
        if (priceIncludesVat != null)
          setState(() => _priceIncludesVat = previousPrice);
        if (includeSkuOnInvoice != null)
          setState(() => _includeSkuOnInvoice = previousSku);
        _notice(
          language == null
              ? 'No se pudo guardar la configuración en Drive.'
              : 'No se pudo guardar el idioma en este dispositivo.',
        );
      }
    } finally {
      if (mounted) setState(() => _savingConfiguration = false);
    }
  }

  Future<void> _changeBillingStatistics(bool enabled) async {
    final statistics = _statisticsWorkspace;
    if (statistics == null || _savingConfiguration) return;
    setState(() => _savingConfiguration = true);
    try {
      await statistics.saveUseBillingStatistics(enabled);
      if (mounted) setState(() => _useBillingStatistics = enabled);
    } on Exception {
      if (mounted)
        _notice('No se pudo guardar la preferencia en este dispositivo.');
    } finally {
      if (mounted) setState(() => _savingConfiguration = false);
    }
  }

  Future<void> _configureSyncForProfile() async {
    final workspace = widget.workspace!;
    final profile = _profiles?.activeProfile;
    final account = _connection.account;
    SyncInterval interval = defaultSyncInterval;
    try {
      interval = await workspace.readSyncInterval();
    } on Exception {
      _diagnostics.record(
        'Drive: no se pudo leer el intervalo de sincronización.',
      );
    }
    if (!mounted ||
        profile != _profiles?.activeProfile ||
        account != _connection.account ||
        _profileRequired ||
        !_connection.allowsEdits)
      return;
    setState(() {
      _syncInterval = interval;
      _syncMessage = null;
    });
    _scheduleSync();
    if (_connection.status == ConnectionStatus.linked) {
      unawaited(_syncNow());
    }
  }

  void _scheduleSync() {
    _syncTimer?.cancel();
    if (_switchingMode || !mounted) return;
    _syncTimer = Timer.periodic(
      Duration(
        seconds: _syncInterval.amount * _syncInterval.unit.secondsPerUnit,
      ),
      (_) => unawaited(_syncNow()),
    );
  }

  Future<void> _setSyncInterval(SyncInterval interval) async {
    final workspace = widget.workspace;
    if (workspace == null || _profileRequired) return;
    setState(() => _syncInterval = interval);
    _scheduleSync();
    final previous = _syncSettingsWrite;
    final write = () async {
      await previous;
      try {
        await workspace.saveSyncInterval(interval);
      } on WorkspaceFailure catch (failure) {
        if (mounted) _notice(failure.message);
      } on Exception {
        if (mounted)
          _notice('No se pudo guardar el intervalo de sincronización.');
      }
    }();
    _syncSettingsWrite = write;
    await write;
    if (identical(_syncSettingsWrite, write)) _syncSettingsWrite = null;
  }

  Future<void> _syncNow() {
    if (_syncJob case final active?) return active;
    final workspace = widget.workspace;
    if (workspace == null ||
        _switchingMode ||
        _seedingDemo ||
        _profileRequired ||
        !_connection.allowsEdits ||
        _foregroundIssuance ||
        _bulkIssuing ||
        _choosingProfile ||
        _maintainingCsv ||
        _exportingBackup ||
        _removingCertificate ||
        _gmailBusy) {
      return Future.value();
    }
    if (_connection.status == ConnectionStatus.offline) return _checkGoogle();
    final profile = _profiles?.activeProfile;
    final account = _connection.account;
    final job = _performSync(workspace, profile, account);
    setState(() {
      _syncJob = job;
      _syncMessage = null;
    });
    return job;
  }

  Future<void> _performSync(
    Workspace workspace,
    String? profile,
    String? account,
  ) async {
    // Keep the state transition asynchronous even if a provider completes immediately.
    await Future<void>.value();
    var message = 'Sincronización completada.';
    final errors = <String>[];
    InvoiceIndex? index;
    try {
      if (workspace is PeriodicWorkspaceSync) {
        final background = workspace as PeriodicWorkspaceSync;
        try {
          await background.syncSharedSettings();
          if (!mounted || account != _connection.account) return;
          if (profile != _profiles?.activeProfile) {
            await _checkGoogle();
            return;
          }
          final interval = await workspace.readSyncInterval();
          if (!mounted ||
              profile != _profiles?.activeProfile ||
              account != _connection.account)
            return;
          if (!_savingConfiguration && workspace is ConfigurableWorkspace) {
            final configuration = workspace as ConfigurableWorkspace;
            setState(() {
              _priceIncludesVat = configuration.priceIncludesVat;
              _includeSkuOnInvoice = configuration.includeSkuOnInvoice;
              _useBillingStatistics =
                  _statisticsWorkspace?.useBillingStatistics ?? false;
            });
          }
          if (_syncSettingsWrite == null && interval != _syncInterval) {
            setState(() => _syncInterval = interval);
            _scheduleSync();
          }
        } on Exception {
          errors.add('No se pudo actualizar la configuración compartida.');
        }
        if (!mounted ||
            profile != _profiles?.activeProfile ||
            account != _connection.account)
          return;
        if (!_checkingArcaCertificate &&
            !_foregroundIssuance &&
            !_bulkIssuing) {
          try {
            final certificate = await background.syncArcaCertificate();
            if (!mounted ||
                profile != _profiles?.activeProfile ||
                account != _connection.account)
              return;
            if (certificate != null) {
              setState(() {
                _verifiedArca = certificate;
                _arcaCertificate = Future.value(certificate);
                _startupProfile = null;
              });
              await _refreshRecoveredCertificateDetails(workspace, certificate);
            }
          } on Exception {
            errors.add('No se pudieron revisar los certificados en Drive.');
          }
        }
      }
      try {
        await workspace.syncCatalogs();
      } on Exception catch (error) {
        errors.add(
          error is WorkspaceFailure
              ? error.message
              : 'No se pudieron sincronizar los catálogos.',
        );
      }
      if (!mounted ||
          profile != _profiles?.activeProfile ||
          account != _connection.account)
        return;
      await _refreshCatalogConflicts();
      try {
        index = await workspace.syncInvoices();
        if (index.offline)
          errors.add('Se muestran comprobantes guardados en este equipo.');
      } on Exception catch (error) {
        errors.add(
          error is WorkspaceFailure
              ? error.message
              : 'No se pudieron sincronizar los comprobantes.',
        );
      }
      if (errors.isNotEmpty) message = errors.join(' ');
      if (!mounted ||
          profile != _profiles?.activeProfile ||
          account != _connection.account ||
          !_connection.allowsEdits)
        return;
      setState(() {
        _reloadLocal();
        _products = _track(workspace.products());
        if (index != null) _issued = Future.value(index);
        _syncMessage = errors.isEmpty ? null : message;
      });
      _diagnostics.record('Drive: $message');
    } finally {
      if (mounted) {
        setState(() => _syncJob = null);
        final current = _profiles?.activeProfile;
        if (profile != current && current != null) unawaited(_syncNow());
      }
    }
  }

  void _reloadLocal() {
    _drafts = _track(widget.repository.list());
    final workspace = widget.workspace;
    if (workspace != null) {
      _clients = _track(workspace.clients());
      _clientGroups = _track(workspace.clientGroups());
    }
  }

  Future<T> _track<T>(Future<T> future) {
    // A different tab may be visible when the update completes.
    unawaited(future.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    return future;
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: UiText(message)));
  }

  void _select(_Section selected) {
    if (_bulkIssuing) return;
    if (!_canSelectSection(selected)) return;
    if (selected == _section && !_showMoreSections) return;
    final changed = selected != _section;
    setState(() {
      _section = selected;
      if (changed) {
        _bulkGuideHasClients = false;
        _invoiceSelection = null;
      }
      _showMoreSections = false;
      final workspace = widget.workspace;
      if (changed && workspace != null && _startupProfile == null) {
        if (selected == _Section.products) {
          _products = _track(workspace.products());
        }
        if (selected == _Section.clients) {
          _clients = _track(workspace.clients());
          _clientGroups = _track(workspace.clientGroups());
        }
      }
      _diagnosticCode = '';
    });
    if (changed && selected == _Section.invoices) _refreshIssued();
  }

  void _loadInitialInvoices() {
    if (_visibleSection == _Section.invoices && _canEdit && _issued == null) {
      _refreshIssued();
    }
  }

  void _refreshIssued() {
    final workspace = widget.workspace;
    if (workspace != null && !_canEdit) return;
    if (workspace == null) {
      setState(() {
        _issued = _track(_demoIssuance.refresh().then(DemoInvoiceIndex.new));
      });
      return;
    }
    if (_issued == null) {
      setState(() {
        _issued = _track(workspace.cachedInvoices());
      });
    }
  }

  void _refreshInvoicesNow() {
    unawaited(_syncNow());
    final workspace = widget.workspace;
    if (workspace != null &&
        _configuredArcadePoint != null &&
        _connection.status == ConnectionStatus.linked) {
      setState(() {
        _credits = _track(workspace.creditBalances());
      });
    }
  }

  Future<void> _issueDemo(InvoiceDraft draft) async {
    if (_issuing.contains(draft)) return;
    setState(() => _issuing.add(draft));
    try {
      final outcome = await _demoIssuance.issue(draft);
      _diagnostics.record('Emisión simulada: ${outcome.name}.');
      if (!mounted) return;
      _notice(switch (outcome) {
        IssuanceOutcome.published =>
          'Factura simulada autorizada. Actualizá la lista para verla.',
        IssuanceOutcome.pendingPublication =>
          'Factura simulada autorizada. La sincronización queda pendiente.',
        IssuanceOutcome.numberUnavailable =>
          'No se pudo obtener un número disponible. Volvé a intentar.',
        IssuanceOutcome.uncertain => 'El resultado sigue pendiente. Volvé a consultar el mismo comprobante.',
      });
    } on Exception {
      if (mounted) _notice('No se pudo completar la emisión simulada.');
    } finally {
      if (mounted) setState(() => _issuing.remove(draft));
    }
  }

  Future<void> _newDraft({
    InvoiceDraft? original,
    PreparedCreditNote? credit,
    bool startWithBilling = false,
  }) async {
    if (!_canEdit) return;
    List<Client> clients = const [];
    List<Product> products = const [];
    List<List<String>> groups = const [];
    if (credit == null) {
      try {
        clients = await _clients;
        groups = await _clientGroups;
        products = await widget.workspace?.products() ?? [];
      } catch (_) {
        if (mounted) _notice('No se pudieron cargar clientes y productos.');
        return;
      }
    }
    if (!mounted || !_canEdit) return;
    final guided = !_demo && _guiding && _guideStep == GuideStep.invoice;
    final rehearsal = _practice;
    final padron = widget.padron ?? widget.workspace?.padron;
    final workspace = widget.workspace;
    final canIssue =
        workspace != null && _connection.status == ConnectionStatus.linked;
    final needsSetup = canIssue && startWithBilling;
    final setup = needsSetup ? await _chooseInvoiceBilling() : null;
    if (!mounted || !_canEdit || (needsSetup && setup == null)) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    InvoiceIssueResult? authorized;
    final draft = await Navigator.of(context).push<InvoiceDraft>(
      MaterialPageRoute(
        builder: (_) => DraftEditor(
          clients: clients,
          clientGroups: groups,
          saveClient: workspace == null
              ? null
              : (client) async {
                  await workspace.addClient(client);
                  if (mounted) setState(_reloadLocal);
                },
          original: original,
          prefill: credit?.draft,
          billingSetup: setup,
          loadReceiver: setup == null
              ? null
              : (client) async => (
                  vat: await workspace!.invoiceCVat(client.taxId),
                  address: (await workspace.invoiceReceiverDetails(client))
                      .address,
                  requiresVat: await workspace.invoicesRequireVat(),
                ),
          issuePrepared: setup == null
              ? null
              : (draft, details) async {
                  if (rehearsal) {
                    return _confirmInvoice(draft, details, rehearsal: true);
                  }
                  authorized = await _issueInvoiceC(
                    workspace!,
                    draft,
                    prepared: details,
                    monthOffset: setup.dates.monthlyOffset,
                  );
                  return authorized != null;
                },
          products: products,
          billingStatistics: credit == null && _useBillingStatistics
              ? _statisticsWorkspace?.billingStatistics
              : null,
          demo: _demo || widget.demoMode,
          guided: guided,
          onGuidePause: guided ? () => _endGuide(paused: true) : null,
          rehearsal: rehearsal,
          padron: padron,
          trace: _diagnostics.record,
          issue: !canIssue
              ? null
              : (draft) async {
                  authorized = await _issueInvoiceC(
                    workspace!,
                    draft,
                    prepared: credit?.details,
                    guided: guided,
                    rehearsal: rehearsal,
                  );
                  return rehearsal || authorized != null;
                },
        ),
      ),
    );
    if (!mounted) return;
    if (authorized case final result?) {
      await _showIssuedInvoice(result);
      if (mounted && guided && _guiding) _guideTo(GuideStep.bulk);
      return;
    }
    if (rehearsal) {
      if (guided && _guiding) _guideTo(GuideStep.bulk);
      return;
    }
    if (draft == null) return;
    try {
      if (original == null) {
        await widget.repository.save(draft);
      } else {
        await widget.repository.replace(original, draft);
      }
      _diagnostics.record('Comprobantes: borrador guardado localmente.');
    } catch (_) {
      if (!mounted) return;
      _notice('No se pudo agregar el borrador.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _reloadLocal();
      _section = _Section.drafts;
    });
    _notice(
      _demo
          ? 'Borrador agregado a la sesión de demostración.'
          : 'Borrador guardado en este dispositivo.',
    );
  }

  Future<void> _creditFromInvoice(IssuedInvoice invoice) async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit) return;
    try {
      final prefill = await workspace.prepareCreditNote(invoice);
      if (mounted) await _newDraft(credit: prefill);
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } on Exception {
      if (mounted) _notice('No se pudo cargar la factura original.');
    }
  }

  Future<InvoiceIssueResult?> _issueInvoiceC(
    Workspace workspace,
    InvoiceDraft draft, {
    bool guided = false,
    bool rehearsal = false,
    InvoiceCDetails? prepared,
    int? monthOffset,
  }) async {
    if (_foregroundIssuance || _practice && !rehearsal) return null;
    _foregroundIssuance = true;
    try {
      await _syncJob;
      if (!mounted) return null;
      if (prepared != null) {
        if (draft.creditNoteFor == null) await workspace.arcadeBillingPoint();
        if (!mounted) return null;
        final confirmed = await _confirmInvoice(
          draft,
          prepared,
          rehearsal: rehearsal,
        );
        if (!mounted || !confirmed || rehearsal) return null;
        return await workspace.issueInvoiceC(
          draft,
          prepared,
          monthOffset: monthOffset,
        );
      }
      await workspace.arcadeBillingPoint();
      final receiverDetails = await workspace.invoiceReceiverDetails(
        draft.client,
      );
      final vat = await workspace.invoiceCVat(
        draft.client.taxId,
        creditNoteFor: draft.creditNoteFor,
      );
      final associated = draft.creditNoteFor;
      final requiresVat = associated == null
          ? await workspace.invoicesRequireVat()
          : associated.documentType != 11;
      if (!mounted) return null;
      final setup = associated == null
          ? await _chooseInvoiceBilling(receiverDetails.saleTerms)
          : null;
      if (!mounted || (associated == null && setup == null)) return null;
      final details = await showDialog<InvoiceCDetails>(
        context: context,
        builder: (_) => InvoiceCDialog(
          draft: draft,
          guided: guided,
          rehearsal: rehearsal,
          demo: widget.demoMode,
          vat: vat,
          requiresVat: requiresVat,
          priceIncludesVat: associated == null
              ? _priceIncludesVat
              : associated.documentType == 6,
          receiverDetails: receiverDetails,
          billingSetup: setup,
        ),
      );
      if (!mounted || details == null || rehearsal) return null;
      return await workspace.issueInvoiceC(
        draft,
        details,
        monthOffset: setup?.dates.monthlyOffset,
      );
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } on ArcaProtocolException catch (error) {
      if (mounted) _notice(error.message);
    } on ArcaServiceException catch (error) {
      if (mounted) _notice(error.toString());
    } on Exception {
      if (mounted) {
        _notice(
          'No se pudo completar la emisión. Revisá el registro de diagnóstico.',
        );
      }
    } finally {
      _foregroundIssuance = false;
    }
    return null;
  }

  Future<InvoiceBillingSetup?> _chooseInvoiceBilling([
    String? saleTerms,
  ]) async {
    BillingStatistics? statistics;
    if (_useBillingStatistics) {
      try {
        statistics = await _statisticsWorkspace?.billingStatistics();
      } on Exception {
        _diagnostics.record('Estadísticas: no se pudo sugerir el concepto.');
      }
    }
    if (!mounted) return null;
    final concept = statistics?.preferredConcept ?? 1;
    var dates = BillingPeriodSelection(
      issuedOn: billingIssueDate(),
      concept: concept,
    );
    if (statistics?.monthOffsets[concept] case final offset?
        when concept != 1) {
      dates = dates.withPreset(offset, 'Mes');
    }
    return showDialog<InvoiceBillingSetup>(
      context: context,
      builder: (_) => InvoiceBillingDialog(
        initial: (
          dates: dates,
          saleTerms: invoiceSaleTermsOrDefault(saleTerms),
        ),
      ),
    );
  }

  Future<bool> _confirmInvoice(
    InvoiceDraft draft,
    InvoiceCDetails details, {
    required bool rehearsal,
  }) async {
    final associated = draft.creditNoteFor;
    final rate = details.vatRate;
    final inclusive = associated == null
        ? _priceIncludesVat
        : associated.documentType == 6;
    final documentType = creditNoteTypes[associated?.documentType] ??
        (rate == null
            ? 11
            : regularInvoiceClass(details.vatId) == 'A'
            ? 1
            : 6);
    final total =
        rate?.amounts(draft, inclusive: inclusive).total ?? draft.subtotal;
    if (draft.client.taxId?.trim().isNotEmpty != true &&
        consumerFinalRequiresIdentification(total)) {
      _notice(finalConsumerIdentificationMessage);
      return false;
    }
    final title = rehearsal
        ? 'Revisar comprobante de práctica'
        : widget.demoMode
        ? 'Emitir comprobante de demostración'
        : invoiceIssueLabel(documentType);
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: UiText(title, textAlign: TextAlign.center),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 24,
            ),
            scrollable: true,
            content: SizedBox(
              width: 520,
              child: InvoicePreview(
                draft: draft,
                documentType: documentType,
                vatRate: rate,
                priceIncludesVat: inclusive,
                total: total,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const UiText('Volver'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: UiText(
                  rehearsal
                      ? 'Terminar práctica'
                      : widget.demoMode
                      ? 'Simular emisión'
                      : 'Confirmar',
                ),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _deleteDraft(InvoiceDraft draft) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Eliminar borrador'),
        content: const UiText('Se eliminará el borrador y sus ítems.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('Eliminar'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || !_canEdit) return;
    try {
      await widget.repository.delete(draft);
      if (mounted) setState(_reloadLocal);
    } on Exception {
      if (mounted) _notice('No se pudo eliminar el borrador.');
    }
  }

  Future<void> _editProduct([Product? product]) async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit) return;
    final groups = await workspace.productGroups();
    if (!mounted || widget.workspace != workspace) return;
    final edit =
        await showDialog<
          ({String description, Money price, String? sku, String? groupId})
        >(
          context: context,
          builder: (_) => _ProductDialog(
            product,
            priceIncludesVat: _priceIncludesVat,
            groups: groups,
          ),
        );
    if (edit == null || !mounted || !_canEdit) return;
    await _changeProducts(
      () => product == null
          ? workspace.addProduct(
              edit.description,
              edit.price,
              edit.sku,
              groupId: edit.groupId,
            )
          : workspace.updateProduct(
              Product(
                id: product.id,
                description: edit.description,
                unitPrice: edit.price,
                sku: edit.sku,
                groupId: edit.groupId,
              ),
            ),
    );
  }

  Future<void> _newProductGroup() async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit) return;
    var name = '';
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Nuevo grupo de productos'),
        content: TextField(
          autofocus: true,
          maxLength: 50,
          decoration: const InputDecoration(label: UiText('Nombre del grupo')),
          onChanged: (value) => name = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, name.trim()),
            child: const UiText('Guardar'),
          ),
        ],
      ),
    );
    if (!mounted ||
        selected == null ||
        selected.isEmpty ||
        !_canEdit ||
        widget.workspace != workspace)
      return;
    await _changeProducts(() => workspace.addProductGroup(selected));
  }

  Future<void> _deleteProduct(Product product) async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit) return;
    final confirmed = await _confirmCsvChange(
      'Eliminar producto',
      '¿Eliminar ${product.description} del catálogo? Sus comprobantes y borradores se conservan.',
      'Eliminar',
    );
    if (confirmed && mounted && _canEdit) {
      await _changeProducts(() => workspace.deleteProduct(product.id));
    }
  }

  Future<void> _changeProducts(Future<void> Function() change) async {
    try {
      await change();
      if (mounted) {
        final products = _track(widget.workspace!.products());
        setState(() {
          _products = products;
        });
      }
    } on WorkspaceFailure catch (failure) {
      if (mounted) _notice(failure.message);
    } on Exception {
      if (mounted) _notice('No se pudo guardar el cambio en Productos.');
    }
  }

  Future<void> _newClient() async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit) return;
    final padron = widget.padron ?? workspace.padron;
    if (padron == null) {
      _notice('La consulta al padrón de ARCA todavía no está configurada.');
      return;
    }
    final found = await showDialog<Client>(
      context: context,
      builder: (_) => ClientLookup(
        padron: padron,
        trace: _diagnostics.record,
        nameProviders: widget.demoMode
            ? const [DemoClientNameProvider()]
            : const [DateasProvider()],
      ),
    );
    if (found == null || !mounted) return;
    await _changeClients(() async {
      final existing = (await workspace.clients())
          .where((client) => client.taxId == found.taxId)
          .firstOrNull;
      final groups = await _clientGroups;
      if (!mounted) return;
      final client = await showClientDetails(
        context,
        existing ?? found,
        groups,
        editing: existing != null,
        padronIdentity: found,
      );
      if (client == null || !mounted || !_canEdit) return;
      if (existing == null) {
        await workspace.addClient(client);
      } else {
        await workspace.updateClient(client);
      }
    });
  }

  Future<void> _editClient(Client client) async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit) return;
    await _changeClients(() async {
      final groups = await _clientGroups;
      if (!mounted) return;
      final updated = await showClientDetails(
        context,
        client,
        groups,
        editing: true,
      );
      if (updated != null && mounted && _canEdit)
        await workspace.updateClient(updated);
    });
  }

  Future<void> _deleteClient(Client client) async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Eliminar cliente'),
        content: UiText(
          '¿Eliminar a ${client.name} de Clientes? Sus comprobantes y borradores se conservan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && _canEdit) {
      await _changeClients(() => workspace.deleteClient(client.id));
    }
  }

  Future<void> _newClientGroup() async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit) return;
    await _changeClients(() async {
      final groups = await _clientGroups;
      if (!mounted) return;
      var parent = <String>[];
      var name = '';
      final form = GlobalKey<FormState>();
      final group = await showDialog<List<String>>(
        context: context,
        builder: (context) => AlertDialog(
          title: const UiText('Nuevo grupo'),
          scrollable: true,
          content: SizedBox(
            width: 380,
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    autofocus: true,
                    maxLength: 50,
                    decoration: const InputDecoration(
                      label: UiText('Nombre del grupo'),
                    ),
                    validator: (value) =>
                        value!.trim().isEmpty ? 'Ingresá el nombre.' : null,
                    onSaved: (value) => name = value!.trim(),
                  ),
                  ClientGroupField(
                    groups: groups.where((group) => group.length < 3).toList(),
                    emptyLabel: 'Nivel principal',
                    label: 'Grupo principal',
                    onChanged: (value) => parent = value,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const UiText('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final state = form.currentState!;
                if (!state.validate()) return;
                state.save();
                Navigator.pop(context, [...parent, name]);
              },
              child: const UiText('Crear grupo'),
            ),
          ],
        ),
      );
      if (group != null && mounted && _canEdit)
        await workspace.addClientGroup(group);
    });
  }

  Future<void> _changeClients(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) setState(_reloadLocal);
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } catch (_) {
      if (mounted) _notice('No se pudieron guardar los cambios de Clientes.');
    }
  }

  bool _exportingBackup = false;
  bool _maintainingCsv = false;

  Future<void> _maintainCsv(Future<void> Function(Workspace) action) async {
    final workspace = widget.workspace;
    if (workspace == null || _maintainingCsv || _exportingBackup) return;
    setState(() => _maintainingCsv = true);
    try {
      await action(workspace);
    } on WorkspaceFailure catch (failure) {
      if (mounted) _notice(failure.message);
    } on Exception {
      if (mounted) _notice('No se pudo completar la operación con los CSV.');
    } finally {
      if (mounted) setState(() => _maintainingCsv = false);
    }
  }

  Future<bool> _confirmCsvChange(
    String title,
    String description,
    String label,
  ) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: UiText(title),
            content: UiText(description),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const UiText('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: UiText(label),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _importDriveBackup() => _maintainCsv((workspace) async {
    final source = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'ZIP',
          extensions: ['zip'],
          uniformTypeIdentifiers: ['public.zip-archive'],
        ),
      ],
    );
    if (!mounted || source == null) return;
    if (await source.length() > maxJsonBackupSize) {
      throw const WorkspaceFailure('El ZIP supera el límite de 32 MB.');
    }
    if (!mounted ||
        !await _confirmCsvChange(
          'Importar respaldo ZIP',
          'Los registros de ${source.name} pasarán a ser los datos activos de ARCAde en Google Drive. '
              'Esto cambia el listado de comprobantes para los dispositivos vinculados.',
          'Importar en Drive',
        )) {
      return;
    }
    if (!mounted) return;
    await workspace.importDriveBackup(await source.readAsBytes());
    if (!mounted) return;
    setState(() => _issued = null);
    _notice('Respaldo importado en Google Drive.');
  });

  Future<void> _clearLocalCsv() => _maintainCsv((workspace) async {
    if (!_diagnostics.enabled) return;
    if (!await _confirmCsvChange(
          'Limpiar datos locales',
          'Se borrarán los borradores, clientes, productos, plantillas, cambios pendientes y la copia local '
              'de los comprobantes de este equipo. Los archivos de Google Drive se conservan.',
          'Borrar datos locales',
        ) ||
        !mounted ||
        !_diagnostics.enabled) {
      return;
    }
    await workspace.clearLocalCsv();
    if (!mounted) return;
    setState(() {
      _issued = null;
      _reloadLocal();
    });
    _notice('Datos locales eliminados.');
  });

  Future<void> _exportDriveBackup() async {
    final workspace = widget.workspace;
    if (workspace == null || _exportingBackup) return;
    setState(() => _exportingBackup = true);
    try {
      final date = DateTime.now().toIso8601String().substring(0, 10);
      final name = widget.demoMode
          ? 'ARCAde-Demo-$date.zip'
          : 'ARCAde-$date.zip';
      if (AndroidDocuments.isAvailable) {
        final bytes = await workspace.exportDriveBackup();
        if (mounted &&
            await AndroidDocuments.save(name, 'application/zip', bytes) &&
            mounted) {
          _notice('Respaldo ZIP guardado.');
        }
        return;
      }

      final destination = await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'ZIP',
            extensions: ['zip'],
            uniformTypeIdentifiers: ['public.zip-archive'],
          ),
        ],
      );
      if (destination == null) return;
      _diagnostics.record('Google Drive: exportando respaldo de registros.');
      final bytes = await workspace.exportDriveBackup();
      await XFile.fromData(
        bytes,
        mimeType: 'application/zip',
      ).saveTo(destination.path);
      _diagnostics.record('Google Drive: respaldo de registros guardado.');
      if (mounted) _notice('Respaldo ZIP guardado.');
    } on WorkspaceFailure catch (failure) {
      if (mounted) _notice(failure.message);
    } on Exception {
      if (mounted) _notice('No se pudo exportar el respaldo ZIP.');
    } finally {
      if (mounted) setState(() => _exportingBackup = false);
    }
  }

  String? _gmailSender;
  bool get _gmailLinked => _gmailSender != null;
  bool _gmailBusy = false;

  GmailWorkspace? get _gmailWorkspace {
    final workspace = widget.workspace;
    return workspace is GmailWorkspace ? workspace as GmailWorkspace : null;
  }

  Future<void> _loadGmail() async {
    try {
      final sender = await _gmailWorkspace?.gmailSender();
      if (mounted && !_gmailBusy) setState(() => _gmailSender = sender);
    } on Exception {
      _diagnostics.record('Gmail: no se pudo leer la conexión local.');
    }
  }

  Future<void> _changeGmailConnection() async {
    final gmail = _gmailWorkspace;
    if (gmail == null || _gmailBusy) return;
    final unlink = _gmailLinked;
    final sender = unlink ? null : await _chooseGmailSender();
    if (!mounted || _gmailBusy || !unlink && sender == null) return;
    setState(() => _gmailBusy = true);
    try {
      if (unlink) {
        await gmail.disconnectGmail();
        if (mounted) setState(() => _gmailSender = null);
      } else {
        await gmail.configureGmail(sender!);
        if (mounted) setState(() => _gmailSender = sender);
      }
    } on WorkspaceFailure catch (failure) {
      if (mounted) _notice(failure.message);
    } on Exception {
      if (mounted) _notice('No se pudo actualizar la conexión de Gmail.');
    } finally {
      if (mounted) setState(() => _gmailBusy = false);
    }
  }

  Future<String?> _chooseGmailSender() {
    final key = GlobalKey<FormState>();
    final account = _connection.account ?? '';
    var sender = validInvoiceEmail(account) ? account : '';
    void submit(BuildContext context) {
      final form = key.currentState!;
      if (!form.validate()) return;
      form.save();
      Navigator.pop(context, sender);
    }

    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Configurar Gmail'),
        content: Form(
          key: key,
          child: TextFormField(
            initialValue: sender,
            autofocus: widget.demoMode,
            onFieldSubmitted: (_) => submit(context),
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              label: UiText('Correo Gmail remitente'),
            ),
            validator: (value) => validInvoiceEmail(value?.trim() ?? '')
                ? null
                : uiWords(context, 'Ingresá un correo Gmail válido.'),
            onSaved: (value) => sender = value!.trim(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cancelar'),
          ),
          FilledButton(
            onPressed: () => submit(context),
            child: const UiText('Autorizar Gmail'),
          ),
        ],
      ),
    );
  }

  GmailWorkspace? get _availableGmail =>
      _gmailLinked &&
          !_gmailBusy &&
          _connection.status == ConnectionStatus.linked
      ? _gmailWorkspace
      : null;

  Future<void> _offerInvoiceEmail(
    List<IssuedInvoice> invoices, {
    Client? resolvedRecipient,
  }) async {
    final gmail = _availableGmail;
    if (gmail == null || invoices.isEmpty) return;
    setState(() => _gmailBusy = true);
    try {
      await _syncJob;
      if (!mounted) return;
      final templates = templatesForKind(
        TemplateKind.email,
        widget.language,
        await _templateWorkspace?.templates() ?? const [],
      );
      if (!mounted) return;
      final recipients = <({IssuedInvoice invoice, Client? client})>[];
      for (final invoice in invoices) {
        try {
          recipients.add((
            invoice: invoice,
            client:
                resolvedRecipient ?? await gmail.invoiceEmailClient(invoice),
          ));
        } on Exception {
          recipients.add((invoice: invoice, client: null));
        }
        if (!mounted) return;
      }
      final available = recipients
          .where((row) => validInvoiceEmail(row.client?.email?.trim() ?? ''))
          .toList();
      var template = templates.first;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: const UiText('Enviar comprobantes por email'),
            scrollable: true,
            content: SizedBox(
              width: 480,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: template.id,
                    decoration: const InputDecoration(
                      label: UiText('Plantilla de email'),
                    ),
                    items: [
                      for (final choice in templates)
                        DropdownMenuItem(
                          value: choice.id,
                          child: Text(choice.label),
                        ),
                    ],
                    onChanged: (id) => update(
                      () => template = templates.firstWhere(
                        (choice) => choice.id == id,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final row in recipients)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: CopyableText(
                        child: Text(
                          '${row.invoice.formattedNumber} · ${row.invoice.customer}',
                        ),
                      ),
                      subtitle:
                          validInvoiceEmail(row.client?.email?.trim() ?? '')
                          ? CopyableText(child: Text(row.client!.email!.trim()))
                          : const UiText('Cliente sin correo válido'),
                    ),
                  if (available.isNotEmpty) ...[
                    const Divider(),
                    renderMessagePreview(template, available.first.client!),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const UiText('Omitir'),
              ),
              FilledButton(
                onPressed: available.isEmpty || !canPreviewMessage(template)
                    ? null
                    : () => Navigator.pop(context, true),
                child: const UiText('Enviar por Gmail'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || confirmed != true) return;
      var sent = 0;
      final failures = <String>[];
      final progress = ValueNotifier((completed: 0, total: available.length));
      final done = showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const UiText('Enviando comprobantes…'),
            content: ValueListenableBuilder(
              valueListenable: progress,
              builder: (_, value, _) =>
                  LinearProgressIndicator(value: value.completed / value.total),
            ),
          ),
        ),
      );
      try {
        for (final row in available) {
          if (!mounted) break;
          final client = row.client!;
          try {
            await gmail.sendInvoiceEmail(
              row.invoice,
              address: client.email!.trim(),
              template: template,
            );
            sent++;
          } on WorkspaceFailure catch (failure) {
            failures.add('${row.invoice.formattedNumber} · ${failure.message}');
          } on Exception {
            failures.add(row.invoice.formattedNumber);
          }
          progress.value = (
            completed: sent + failures.length,
            total: available.length,
          );
        }
      } finally {
        if (mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          await done;
        }
        progress.dispose();
      }
      if (mounted) {
        if (failures.isEmpty) {
          final label = widget.demoMode
              ? 'Envíos simulados'
              : 'Correos enviados';
          _notice('${uiWords(context, label)}: $sent');
        } else {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const UiText('Gmail no confirmó todos los envíos.'),
              scrollable: true,
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${uiWords(context, 'Correos enviados')}: $sent'),
                  for (final failure in failures)
                    CopyableText(child: UiText(failure)),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const UiText('Cerrar'),
                ),
              ],
            ),
          );
        }
      }
    } on Exception {
      if (mounted) _notice('No se pudo preparar el envío por Gmail.');
    } finally {
      if (mounted) setState(() => _gmailBusy = false);
    }
  }

  WhatsAppPairingWorkspace? get _whatsappPairingWorkspace =>
      switch (widget.workspace) {
        WhatsAppPairingWorkspace pairing
            when !kIsWeb &&
                !widget.demoMode &&
                !_demo &&
                !_profileRequired &&
                _connection.status == ConnectionStatus.linked =>
          pairing,
        _ => null,
      };

  Object? _authorizationBackupScope;
  Future<({bool arca, bool whatsapp})>? _authorizationBackups;
  bool _deletingAuthorizationBackup = false;

  Object get _backupScope => (widget.workspace, _profiles?.activeProfile, _connection.account);

  Future<({bool arca, bool whatsapp})>? _loadAuthorizationBackups() {
    final workspace = widget.workspace;
    if (workspace is! AuthorizationBackupWorkspace ||
        _connection.status != ConnectionStatus.linked ||
        _profileRequired || widget.demoMode) return null;
    final scope = _backupScope;
    if (_authorizationBackupScope != scope || _authorizationBackups == null) {
      _authorizationBackupScope = scope;
      _authorizationBackups = (workspace as AuthorizationBackupWorkspace).authorizationBackups();
    }
    return _authorizationBackups;
  }

  Future<void> _deleteAuthorizationBackup({required bool arca}) async {
    final workspace = widget.workspace;
    if (workspace is! AuthorizationBackupWorkspace || _deletingAuthorizationBackup) return;
    final scope = _backupScope;
    final confirmation = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Eliminar copia de autorización de Google Drive'),
        content: const UiText('La autorización de este dispositivo se conserva. Tus otros dispositivos ya no podrán recuperarla desde Drive.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const UiText('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const UiText('Eliminar copia')),
        ],
      ),
    );
    if (!mounted || confirmation != true || scope != _backupScope ||
        _deletingAuthorizationBackup || _changingWhatsApp || _whatsappBusy || _arcaDialogOpen) return;
    setState(() => _deletingAuthorizationBackup = true);
    try {
      final backups = workspace as AuthorizationBackupWorkspace;
      if (arca) {
        await backups.deleteArcaAuthorizationBackup();
      } else {
        await backups.deleteWhatsAppAuthorizationBackup();
      }
      if (mounted) _notice('Se eliminó la copia de autorización de Google Drive.');
    } on Exception {
      if (mounted) _notice('No se pudo eliminar la copia de autorización de Google Drive.');
    } finally {
      if (mounted) setState(() {
        _deletingAuthorizationBackup = false;
        _authorizationBackups = null;
        if (!arca) _whatsappAddress = null;
      });
    }
  }

  Object? _whatsappSettingsScope;
  Future<String?>? _whatsappAddress;
  bool _changingWhatsApp = false;

  Widget _whatsAppSettings(WhatsAppPairingWorkspace pairing) {
    final scope = (pairing, _profiles?.activeProfile, _connection.account);
    if (_whatsappSettingsScope != scope || _whatsappAddress == null) {
      _whatsappSettingsScope = scope;
      _whatsappAddress = Future.sync(pairing.pairedWhatsAppAddress);
    }
    return FutureBuilder<String?>(
      key: ValueKey(scope),
      future: _whatsappAddress,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done ||
            _changingWhatsApp) {
          return const LinearProgressIndicator();
        }
        if (snapshot.hasError) {
          return const UiText(
            'No se pudo leer la vinculación guardada de WhatsApp.',
          );
        }
        final address = snapshot.data;
        final action = OutlinedButton(
          onPressed: _checking || _whatsappBusy || _deletingAuthorizationBackup
              ? null
              : address == null
              ? () => _configureWhatsApp(pairing)
              : () => _unlinkWhatsApp(pairing),
          child: UiText(
            address == null ? 'Configurar WhatsApp' : 'Desvincular WhatsApp',
            textAlign: TextAlign.center,
          ),
        );
        return FutureBuilder<({bool arca, bool whatsapp})>(
          future: _loadAuthorizationBackups(),
          builder: (context, backup) {
            if (backup.connectionState != ConnectionState.done || backup.data?.whatsapp != true) return action;
            return Row(
              children: [
                Expanded(child: action),
                const SizedBox(width: 4),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _deletingAuthorizationBackup || _changingWhatsApp || _whatsappBusy
                        ? null
                        : () => _deleteAuthorizationBackup(arca: false),
                    child: const UiText('Eliminar copia de Drive', textAlign: TextAlign.center),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _configureWhatsApp(WhatsAppPairingWorkspace pairing) async {
    final linked = await showDialog<bool>(
      context: context,
      builder: (_) => WhatsAppPairingDialog(
        workspace: pairing,
        trace: (message) => _diagnostics.record('WhatsApp: $message'),
      ),
    );
    if (mounted && linked == true) {
      setState(() {
        _whatsappAddress = null;
        _authorizationBackups = null;
      });
      _notice('Se guardó la vinculación de WhatsApp en este dispositivo.');
    }
  }

  Future<void> _unlinkWhatsApp(
    WhatsAppPairingWorkspace pairing, {
    bool force = false,
  }) async {
    if (_changingWhatsApp || _whatsappBusy) return;
    final scope = (_profiles?.activeProfile, _connection.account);
    if (force) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const UiText('Forzar desvinculación de WhatsApp'),
          content: const UiText(
            'Se borrará la autorización del dispositivo y de Drive. Si el dispositivo sigue apareciendo en WhatsApp, quitalo desde Dispositivos vinculados.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const UiText('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const UiText('Borrar autorización'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true || !_diagnostics.enabled) return;
    }
    if (!identical(_whatsappPairingWorkspace, pairing) ||
        scope != (_profiles?.activeProfile, _connection.account) ||
        _changingWhatsApp ||
        _whatsappBusy) {
      return;
    }
    setState(() => _changingWhatsApp = true);
    try {
      if (force) {
        await pairing.clearLocalWhatsAppPairing();
      } else {
        try {
          await pairing.unlinkWhatsApp();
        } on Object catch (error) {
          _diagnostics.record(
            'WhatsApp: falló la baja remota (${error.runtimeType}).',
          );
          if (error is WorkspaceFailure && error.httpStatus == 412 ||
              !identical(_whatsappPairingWorkspace, pairing) ||
              scope != (_profiles?.activeProfile, _connection.account)) {
            rethrow;
          }
          await pairing.clearLocalWhatsAppPairing();
          if (mounted) {
            _notice(
              'Se borró la autorización del dispositivo y de Drive. Si el dispositivo sigue apareciendo en WhatsApp, quitalo desde Dispositivos vinculados.',
            );
          }
          return;
        }
      }
      if (mounted) _notice('WhatsApp desvinculado.');
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } on FormatException catch (error) {
      if (mounted) _notice(error.message);
    } on Object catch (error) {
      _diagnostics.record(
        'WhatsApp: falló la desvinculación (${error.runtimeType}).',
      );
      if (mounted) _notice('No se pudo desvincular WhatsApp.');
    } finally {
      if (mounted) {
        setState(() {
          _changingWhatsApp = false;
          _whatsappAddress = null;
          _authorizationBackups = null;
        });
      }
    }
  }

  bool _whatsappBusy = false;

  WhatsAppWorkspace? get _configuredWhatsApp {
    final workspace = widget.workspace;
    if (workspace is! WhatsAppWorkspace ||
        kIsWeb ||
        _changingWhatsApp ||
        _demo ||
        _profileRequired ||
        _connection.status != ConnectionStatus.linked) {
      return null;
    }
    final whatsapp = workspace as WhatsAppWorkspace;
    return whatsapp.whatsappConfigured ? whatsapp : null;
  }

  Future<Client?> _invoiceDeliveryContact(
    IssuedInvoice invoice,
    Future<Client?> Function(IssuedInvoice)? lookup,
  ) async {
    try {
      return await lookup?.call(invoice);
    } on Exception {
      return null;
    }
  }

  Future<bool> _canSendInvoiceEmail(IssuedInvoice invoice) async {
    final client = await _invoiceDeliveryContact(
      invoice,
      _availableGmail?.invoiceEmailClient,
    );
    return validInvoiceEmail(client?.email?.trim() ?? '');
  }

  Future<bool> _canSendInvoiceWhatsApp(IssuedInvoice invoice) async {
    final client = await _invoiceDeliveryContact(
      invoice,
      _configuredWhatsApp?.invoiceContact,
    );
    return normalizeWhatsAppPhone(client?.mobile) != null;
  }

  Future<void> _offerInvoiceDelivery(
    List<IssuedInvoice> invoices, {
    bool individual = false,
  }) async {
    if (invoices.isEmpty || widget.demoMode) return;
    final workspace = widget.workspace;
    final scope = (_profiles?.activeProfile, _connection.account);
    bool canContinue() =>
        mounted &&
        identical(widget.workspace, workspace) &&
        scope == (_profiles?.activeProfile, _connection.account) &&
        _connection.status == ConnectionStatus.linked;
    final gmail = _availableGmail;
    final whatsapp = _whatsappBusy ? null : _configuredWhatsApp;
    var offerEmail = gmail != null;
    var offerWhatsApp = whatsapp != null;
    Client? emailRecipient;
    Client? whatsappRecipient;
    if (individual && (offerEmail || offerWhatsApp)) {
      await _syncJob;
      if (!canContinue()) return;
      final invoice = invoices.single;
      final emailContact = _invoiceDeliveryContact(
        invoice,
        gmail?.invoiceEmailClient,
      );
      final whatsappContact = _invoiceDeliveryContact(
        invoice,
        whatsapp?.invoiceContact,
      );
      emailRecipient = await emailContact;
      whatsappRecipient = await whatsappContact;
      if (!canContinue()) return;
      offerEmail =
          offerEmail &&
          identical(gmail, _availableGmail) &&
          validInvoiceEmail(emailRecipient?.email?.trim() ?? '');
      offerWhatsApp =
          offerWhatsApp &&
          !_whatsappBusy &&
          identical(whatsapp, _configuredWhatsApp) &&
          normalizeWhatsAppPhone(whatsappRecipient?.mobile) != null;
    }
    if (!offerWhatsApp) {
      if (offerEmail) {
        await _offerInvoiceEmail(invoices, resolvedRecipient: emailRecipient);
      }
      return;
    }
    if (!offerEmail) {
      await _offerInvoiceWhatsApp(
        invoices,
        resolvedRecipient: whatsappRecipient,
      );
      return;
    }
    final useWhatsApp = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Enviar comprobantes'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Omitir'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('Enviar por Gmail'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('Enviar por WhatsApp'),
          ),
        ],
      ),
    );
    if (!canContinue() || useWhatsApp == null) return;
    if (useWhatsApp) {
      await _offerInvoiceWhatsApp(
        invoices,
        resolvedRecipient: whatsappRecipient,
      );
    } else {
      await _offerInvoiceEmail(invoices, resolvedRecipient: emailRecipient);
    }
  }

  Future<void> _offerInvoiceWhatsApp(
    List<IssuedInvoice> invoices, {
    Client? resolvedRecipient,
  }) async {
    final whatsapp = _configuredWhatsApp;
    if (whatsapp == null || _whatsappBusy || invoices.isEmpty) return;
    final profile = _profiles?.activeProfile;
    final account = _connection.account;
    bool canContinue() =>
        mounted &&
        identical(_configuredWhatsApp, whatsapp) &&
        _profiles?.activeProfile == profile &&
        _connection.account == account;
    setState(() => _whatsappBusy = true);
    try {
      await _syncJob;
      if (!canContinue()) return;
      final templates = templatesForKind(
        TemplateKind.whatsapp,
        widget.language,
        await _templateWorkspace?.templates() ?? const [],
      );
      final recipients =
          <({IssuedInvoice invoice, Client? client, String? phone})>[];
      for (final invoice in invoices) {
        Client? client;
        try {
          client = resolvedRecipient ?? await whatsapp.invoiceContact(invoice);
        } on Exception {
          // One missing recipient should not prevent reviewing the batch.
        }
        if (!canContinue()) return;
        recipients.add((
          invoice: invoice,
          client: client,
          phone: normalizeWhatsAppPhone(client?.mobile),
        ));
      }
      final available = recipients.where((row) => row.phone != null).toList();
      var template = templates.first;
      var previewIndex = 0;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: const UiText('Enviar comprobantes por WhatsApp'),
            scrollable: true,
            content: SizedBox(
              width: 480,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: template.id,
                    decoration: const InputDecoration(
                      label: UiText('Plantilla de WhatsApp'),
                    ),
                    items: [
                      for (final option in templates)
                        DropdownMenuItem(
                          value: option.id,
                          child: Text(option.label),
                        ),
                    ],
                    onChanged: (id) => update(
                      () => template = templates.firstWhere(
                        (option) => option.id == id,
                      ),
                    ),
                  ),
                  for (final row in recipients)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${row.invoice.formattedNumber} · ${row.invoice.customer}',
                      ),
                      subtitle: row.phone == null
                          ? const UiText(
                              'Cliente sin número internacional válido',
                            )
                          : Text(row.phone!),
                    ),
                  if (available.isNotEmpty) ...[
                    const Divider(),
                    if (available.length > 1)
                      DropdownButtonFormField<int>(
                        initialValue: previewIndex,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          label: UiText('Vista previa para'),
                        ),
                        items: [
                          for (final (index, row) in available.indexed)
                            DropdownMenuItem(
                              value: index,
                              child: Text(
                                row.client!.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (index) {
                          if (index != null) update(() => previewIndex = index);
                        },
                      ),
                    renderMessagePreview(
                      template,
                      available[previewIndex].client!,
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const UiText('Omitir'),
              ),
              FilledButton(
                onPressed: available.isEmpty || !canPreviewMessage(template)
                    ? null
                    : () => Navigator.pop(context, true),
                child: const UiText('Enviar por WhatsApp'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || confirmed != true) return;
      var sent = 0;
      final failed = <String>[];
      for (final row in available) {
        if (!mounted) break;
        if (!canContinue()) {
          failed.add(row.invoice.formattedNumber);
          continue;
        }
        try {
          final current = await whatsapp.invoiceContact(row.invoice);
          if (!canContinue() ||
              current == null ||
              normalizeWhatsAppPhone(current.mobile) != row.phone) {
            failed.add(row.invoice.formattedNumber);
            continue;
          }
          await whatsapp.sendInvoiceWhatsApp(
            row.invoice,
            phone: row.phone!,
            template: template,
          );
          sent++;
        } on Exception {
          failed.add(row.invoice.formattedNumber);
        }
      }
      if (mounted) {
        final details = [
          '${uiWords(context, 'Mensajes enviados por WhatsApp')}: $sent',
          if (failed.isNotEmpty)
            '${uiWords(context, 'Envíos sin confirmar')}: ${failed.join(', ')}',
        ];
        _notice(details.join(' · '));
      }
    } on Exception {
      if (mounted) _notice('No se pudo preparar el envío por WhatsApp.');
    } finally {
      if (mounted) setState(() => _whatsappBusy = false);
    }
  }

  TemplateWorkspace? get _templateWorkspace {
    final workspace = widget.workspace;
    return workspace is TemplateWorkspace
        ? workspace as TemplateWorkspace
        : null;
  }

  Widget _templateCategories() => Center(
    child: Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        for (final (kind, name, icon) in [
          (TemplateKind.invoice, 'Facturas', Icons.receipt_long_outlined),
          (TemplateKind.email, 'Emails', Icons.email_outlined),
          (TemplateKind.whatsapp, 'WhatsApps', Icons.chat_outlined),
        ])
          OutlinedButton.icon(
            icon: Icon(icon),
            label: UiText(name),
            key: kind == TemplateKind.whatsapp
                ? _guideTargets[GuideStep.template]
                : null,
            onPressed: () async {
              await showDialog<void>(
                context: context,
                builder: (_) => TemplateCatalog(
                  kind: kind,
                  title: name,
                  language: widget.language,
                  workspace: _canEdit ? _templateWorkspace : null,
                  cachedTemplates: _startupProfile?.templates,
                  onChanged: () => unawaited(_syncNow()),
                  conflicts: _catalogConflicts,
                  onReviewConflict: _reviewCatalogConflict,
                ),
              );
              if (mounted &&
                  _guiding &&
                  _guideStep == GuideStep.template &&
                  kind == TemplateKind.whatsapp) {
                await _checkGuideTemplate();
              }
            },
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.download_outlined),
          label: const UiText('Exportar'),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => InvoiceExportCatalog(
              workspace: _canEdit ? _templateWorkspace : null,
              cachedTemplates: _startupProfile?.templates,
              invoices: _startupProfile?.invoices ?? _issued,
              onChanged: () => unawaited(_syncNow()),
            ),
          ),
        ),
      ],
    ),
  );

  Future<void> _checkGuideTemplate() async {
    try {
      final templates = await _templateWorkspace?.templates() ?? [];
      if (mounted &&
          _guiding &&
          _guideStep == GuideStep.template &&
          templates.any(
            (item) =>
                item.kind == TemplateKind.whatsapp &&
                !isDefaultTemplate(item.id),
          )) {
        _guideTo(GuideStep.send);
      }
    } on Exception {
      if (mounted)
        _notice('No se pudieron revisar las plantillas de WhatsApp.');
    }
  }

  bool _exportingInvoices = false;

  bool get _canExportPdf =>
      !kIsWeb &&
      _startupProfile == null &&
      !_demo &&
      _connection.allowsEdits &&
      !_profileRequired &&
      widget.workspace != null;

  Stream<({String name, Uint8List bytes})> _exportPdfs(
    Workspace workspace,
    List<IssuedInvoice> invoices,
  ) async* {
    for (final invoice in invoices) {
      final id = invoice.id;
      yield (
        name: invoicePdfFilename(
          issuer: taxIdDigits(id.issuer),
          documentType: id.documentType,
          pointOfSale: id.pointOfSale,
          number: id.number,
        ),
        bytes: await workspace.invoicePdf(invoice),
      );
    }
  }

  Future<void> _exportInvoices(
    InvoiceExportFormat format,
    InvoiceExportDestination destination,
    List<IssuedInvoice> invoices,
  ) async {
    if (_exportingInvoices) return;
    final workspace = widget.workspace;
    final templates = _startupProfile?.templates;
    final templateWorkspace = _templateWorkspace;
    setState(() => _exportingInvoices = true);
    try {
      if (format == InvoiceExportFormat.pdf) {
        if (_canExportPdf &&
            await saveInvoiceExport(
              format,
              pdfs: _exportPdfs(workspace!, invoices),
            ) &&
            mounted) {
          _notice('Exportación guardada.');
          if (_guiding && _guideStep == GuideStep.export) _endGuide();
        }
        return;
      }
      final saved = await (templates ?? templateWorkspace?.templates()) ?? [];
      if (!mounted) return;
      final template = activeInvoiceExportTemplate(format, saved);
      final text = invoiceExportText(
        format,
        InvoiceExportTemplate.decode(template.body)!,
        invoices,
        destination: destination,
      );
      if (destination == InvoiceExportDestination.clipboard) {
        final parts = invoiceClipboardParts(text).toList();
        if (parts.length == 1 && !kIsWeb) {
          try {
            await Clipboard.setData(ClipboardData(text: parts.single));
            if (mounted) {
              _notice('Copiado al portapapeles.');
              if (_guiding && _guideStep == GuideStep.export) _endGuide();
            }
          } catch (_) {
            if (mounted) _notice('No se pudo copiar al portapapeles.');
          }
        } else {
          await showInvoiceClipboardParts(context, parts);
        }
      } else if (await saveInvoiceExport(format, text: text) && mounted) {
        _notice('Exportación guardada.');
        if (_guiding && _guideStep == GuideStep.export) _endGuide();
      }
    } on WorkspaceFailure catch (failure) {
      if (mounted) _notice(failure.message);
    } catch (error) {
      _diagnostics.record('Exportación: falló (${error.runtimeType}).');
      if (mounted) _notice('No se pudo exportar los comprobantes.');
    } finally {
      if (mounted) setState(() => _exportingInvoices = false);
    }
  }

  bool _openingInvoicePdf = false;

  Future<void> _showInvoicePdf(IssuedInvoice invoice) async {
    final workspace = widget.workspace;
    if (workspace == null || _openingInvoicePdf) return;
    final label = invoiceIssueLabel(invoice.id.documentType);
    final canOpen =
        AndroidDocuments.isAvailable ||
        !kIsWeb &&
            const {
              TargetPlatform.macOS,
              TargetPlatform.linux,
              TargetPlatform.windows,
            }.contains(defaultTargetPlatform);
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: CopyableText(child: UiText('$label ${invoice.formattedNumber}')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('Descargar PDF'),
          ),
          if (canOpen)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const UiText('Abrir PDF'),
            ),
        ],
      ),
    );
    if (open == null || !mounted || _openingInvoicePdf) return;
    _openingInvoicePdf = true;
    final filename = invoicePdfFilename(
      issuer: invoice.id.issuer,
      documentType: invoice.id.documentType,
      pointOfSale: invoice.id.pointOfSale,
      number: invoice.id.number,
    );
    final name = widget.demoMode ? 'DEMO-$filename' : filename;
    var stage = 'generación';
    Future<Uint8List> generate() async {
      _diagnostics.record('PDF: iniciando generación.');
      final bytes = await workspace.invoicePdf(invoice);
      _diagnostics.record(
        'PDF: generado correctamente (${bytes.length} bytes).',
      );
      return bytes;
    }

    try {
      if (AndroidDocuments.isAvailable) {
        final bytes = await generate();
        if (!mounted) return;
        stage = open ? 'apertura' : 'descarga';
        final result = open
            ? await AndroidDocuments.openPdf(name, bytes)
            : await AndroidDocuments.save(name, 'application/pdf', bytes);
        if (mounted && open && !result) {
          _notice('No se encontró un visor de PDF. Podés descargar el PDF.');
        } else if (mounted && !open && result) {
          _notice('PDF guardado.');
        }
        return;
      }
      if (open) {
        final bytes = await generate();
        stage = 'apertura';
        if (defaultTargetPlatform == TargetPlatform.macOS) {
          await const MethodChannel('arcade/window')
              .invokeMethod<void>('showPDF', bytes);
          return;
        }
        final root = await getTemporaryDirectory();
        final directory = await root.createTemp('arcade-pdf-');
        final location = '${directory.path}/$name';
        await XFile.fromData(
          bytes,
          mimeType: 'application/pdf',
        ).saveTo(location);
        if (await launchUrl(Uri.file(location))) return;
        if (mounted) {
          _notice('No se pudo abrir el visor. Podés descargar el PDF.');
        }
        return;
      }
      stage = 'descarga';
      final destination = await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'PDF',
            extensions: ['pdf'],
            uniformTypeIdentifiers: ['com.adobe.pdf'],
          ),
        ],
      );
      if (destination == null) return;
      stage = 'generación';
      final bytes = await generate();
      stage = 'descarga';
      await XFile.fromData(
        bytes,
        mimeType: 'application/pdf',
      ).saveTo(destination.path);
      if (mounted) _notice('PDF guardado.');
    } on WorkspaceFailure catch (error) {
      _diagnostics.record('PDF: falló la $stage (WorkspaceFailure).');
      if (mounted) _notice(error.message);
    } on PlatformException catch (error) {
      _diagnostics.record('PDF: falló la $stage (PlatformException).');
      if (!mounted) return;
      if (error.code == 'DOCUMENT' && error.message != null) {
        _notice(error.message!);
      } else {
        _notice(_pdfFailureMessage(stage));
      }
    } catch (error) {
      _diagnostics.record('PDF: falló la $stage (${error.runtimeType}).');
      if (mounted) _notice(_pdfFailureMessage(stage));
    } finally {
      _openingInvoicePdf = false;
    }
  }

  static String _pdfFailureMessage(String stage) => switch (stage) {
    'apertura' => 'El PDF se generó, pero no se pudo abrir. Podés descargarlo.',
    'descarga' => 'No se pudo guardar el PDF.',
    _ => 'No se pudo generar el PDF. Revisá el registro de diagnóstico.',
  };

  Future<void> _configureInvoiceLogo() async {
    final workspace = widget.workspace;
    if (workspace == null) return;
    final choose = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Logo del comprobante'),
        content: const UiText('Elegí una imagen SVG, PNG o JPEG.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('Quitar logo'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('Elegir imagen'),
          ),
        ],
      ),
    );
    if (!mounted || choose == null) return;
    try {
      if (!choose) {
        await workspace.setInvoiceLogo(null);
        if (mounted) _notice('Logo eliminado.');
        return;
      }
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Logo SVG, PNG o JPEG',
            extensions: ['svg', 'png', 'jpg', 'jpeg'],
            uniformTypeIdentifiers: [
              'public.svg-image',
              'public.png',
              'public.jpeg',
            ],
          ),
        ],
      );
      if (file == null) return;
      if (await file.length() > 2 * 1024 * 1024) {
        throw const WorkspaceFailure('El logo debe pesar hasta 2 MB.');
      }
      await workspace.setInvoiceLogo((
        bytes: await file.readAsBytes(),
        svg: file.name.toLowerCase().endsWith('.svg'),
      ));
      if (mounted) {
        _notice('Logo del comprobante guardado en este dispositivo.');
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } on Exception {
      if (mounted) _notice('No se pudo guardar el logo del comprobante.');
    }
  }

  Future<void> _savePdfPreview() async {
    try {
      if (AndroidDocuments.isAvailable) {
        final preview = await sampleInvoicePdf(
          logo: await widget.workspace?.invoiceLogo(),
        );
        final bytes = await preview.render();
        if (mounted &&
            await AndroidDocuments.save(
              'ARCAde-Factura-B-ejemplo.pdf',
              'application/pdf',
              bytes,
            ) &&
            mounted) {
          _notice('PDF de ejemplo guardado.');
        }
        return;
      }

      final destination = await getSaveLocation(
        suggestedName: 'ARCAde-Factura-B-ejemplo.pdf',
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'PDF',
            extensions: ['pdf'],
            uniformTypeIdentifiers: ['com.adobe.pdf'],
          ),
        ],
      );
      if (destination == null) return;
      final preview = await sampleInvoicePdf(
        logo: await widget.workspace?.invoiceLogo(),
      );
      final bytes = await preview.render();
      await XFile.fromData(
        bytes,
        mimeType: 'application/pdf',
      ).saveTo(destination.path);
      if (mounted) _notice('PDF de ejemplo guardado.');
    } on Exception {
      if (mounted) _notice('No se pudo guardar el PDF de ejemplo.');
    }
  }

  Future<void> _refreshRecoveredCertificateDetails(
    Workspace workspace,
    ArcaCertificateStatus certificate,
  ) async {
    final account = _connection.account;
    final configured = await workspace.hasIssuerDetails();
    int? point;
    try {
      point = await workspace.arcadeBillingPoint();
    } on WorkspaceFailure {
      // A recovered certificate can have pending point-of-sale setup.
    }
    if (!mounted ||
        account != _connection.account ||
        _verifiedArca != certificate)
      return;
    setState(() {
      _issuerDetailsConfigured = configured;
      _configuredArcadePoint = point;
      if (point != null) _credits = _track(workspace.creditBalances());
    });
    _loadInitialInvoices();
  }

  void _checkArcaCertificate() {
    final workspace = widget.workspace;
    if (workspace == null || !_connection.allowsEdits) return;
    setState(() => _startArcaCheck(workspace));
  }

  void _startArcaCheck(
    Workspace workspace, {
    bool allowCertificateDownload = false,
  }) {
    final followingSetupGuide =
        _guiding && _visibleSection == _Section.settings;
    _verifiedArca = null;
    _issuerDetailsConfigured = null;
    _configuredArcadePoint = null;
    _checkingArcaCertificate = true;
    _diagnostics.record('ARCA: verificando el certificado.');
    final check = _arcaCertificate = _track(workspace.checkArcaCertificate());
    unawaited(
      check.then<void>(
        (status) async {
          if (!mounted || !identical(check, _arcaCertificate)) return;
          setState(() {
            _verifiedArca = status;
            final cached = _startupProfile;
            if (status != null && cached?.cuit == status.cuit) {
              _issued ??= cached?.invoices;
              if (_section == _Section.products) {
                _products = _track(workspace.products());
              }
            }
            _startupProfile = null;
          });
          _loadInitialInvoices();

          int? point;
          bool? issuerDetailsConfigured;
          if (status != null) {
            try {
              issuerDetailsConfigured = await workspace.hasIssuerDetails();
            } on Exception {
              _diagnostics.record(
                'ARCA: no se pudo leer la configuración del emisor.',
              );
            }
          }
          if (status != null && _connection.status == ConnectionStatus.linked) {
            try {
              point = await workspace.arcadeBillingPoint();
            } on Exception {
              // The certificate is valid even if PVEL setup still needs attention.
            }
          }
          if (!mounted || !identical(check, _arcaCertificate)) return;
          setState(() {
            _configuredArcadePoint = point;
            if (point != null) _credits = _track(workspace.creditBalances());
            _issuerDetailsConfigured = issuerDetailsConfigured;
            _checkingArcaCertificate = false;
            if (status != null &&
                allowCertificateDownload &&
                _diagnostics.enabled) {
              _canDownloadCertificate = true;
            }
          });
          if (point != null && widget.demoMode) {
            await _startDemoPractice(advance: false);
          }
          if (mounted &&
              identical(check, _arcaCertificate) &&
              _guiding &&
              point != null &&
              (followingSetupGuide ||
                  _guideProgress.index > GuideStep.backup.index)) {
            _guideTo(_guideProgress);
            if (_guideStep == GuideStep.template) await _checkGuideTemplate();
          }
          _diagnostics.record(
            status == null
                ? 'ARCA: certificado válido ausente.'
                : 'ARCA: certificado verificado.',
          );
        },
        onError: (Object _, StackTrace _) {
          if (mounted && identical(check, _arcaCertificate)) {
            setState(() {
              _checkingArcaCertificate = false;
              _startupProfile = null;
            });
            _diagnostics.record('ARCA: falló la verificación del certificado.');
          }
        },
      ),
    );
  }

  Future<void> _removeArcaCertificate() async {
    final workspace = widget.workspace;
    if (workspace == null || !_diagnostics.enabled || _arcaDialogOpen) return;
    _arcaDialogOpen = true;
    try {
      if (!await _confirmCsvChange(
            'Eliminar certificado de ARCA',
            'Se borrarán de forma permanente la clave, el certificado de este equipo y todos los respaldos del perfil activo en Drive. El certificado seguirá vigente en ARCA.',
            'Eliminar certificado',
          ) ||
          !mounted ||
          !_diagnostics.enabled)
        return;

      setState(() => _removingCertificate = true);
      try {
        await workspace.removeArcaCertificate();
        if (mounted)
          _notice('Certificado local y respaldos de Drive eliminados.');
        _diagnostics.record(
          'ARCA: certificado local y respaldos de Drive eliminados.',
        );
      } on WorkspaceFailure catch (failure) {
        _diagnostics.record('ARCA: ${failure.message}');
        if (mounted) _notice(failure.message);
      } finally {
        if (mounted) {
          setState(() {
            _removingCertificate = false;
            _verifiedArca = null;
            _arcaCertificate = null;
            _canDownloadCertificate = false;
            _issued = null;
            _credits = null;
          });
        }
      }
    } finally {
      _arcaDialogOpen = false;
    }
  }

  Future<void> _configureArcaCertificate() async {
    final workspace = widget.workspace;
    if (workspace == null ||
        _checking ||
        _arcaDialogOpen ||
        _connection.status != ConnectionStatus.linked) {
      return;
    }
    final allowCertificateDownload = _diagnostics.enabled;
    _arcaDialogOpen = true;
    _diagnosticCode = '';
    var attempted = false;
    var pointSkipped = false;
    final folder = await showDialog<Uri>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ArcaCertificateDialog<Uri>(
        demo: widget.demoMode,
        existingCuit: _verifiedArca?.cuit,
        fixedCuit: _profiles?.activeProfile,
        offerDriveBackup: true,
        configure: (cuit, password, backupToDrive) async {
          attempted = true;
          _diagnostics.record('ARCA: solicitando certificado.');
          try {
            final folder = await workspace.configureArcaCertificate(
              cuit,
              password,
              backupToDrive: backupToDrive,
              confirmIssuerDetails: _confirmIssuerDetails,
              selectPointOfSale: (addresses, activities) async {
                final selection = await _selectPointOfSaleDetails(
                  addresses,
                  activities,
                );
                pointSkipped = selection == null;
                return selection;
              },
            );
            _diagnostics.record('ARCA: certificado guardado.');
            return folder;
          } catch (_) {
            _diagnostics.record('ARCA: error al solicitar el certificado.');
            rethrow;
          }
        },
      ),
    ).whenComplete(() => _arcaDialogOpen = false);
    if (!mounted || !attempted) return;
    setState(
      () => _startArcaCheck(
        workspace,
        allowCertificateDownload: allowCertificateDownload,
      ),
    );
    if (folder != null) {
      setState(() => _authorizationBackups = null);
      _notice(
        pointSkipped
            ? 'Certificado guardado. El punto ARCAde quedó pendiente.'
            : 'Configuración de ARCA completada.',
      );
    }
  }

  Future<void> _editIssuerDetails() async {
    final workspace = widget.workspace;
    if (workspace == null || _arcaDialogOpen) return;
    _arcaDialogOpen = true;
    try {
      await workspace.editIssuerDetails(_confirmIssuerDetails, (
        cuit,
        signIn,
      ) async {
        if (!mounted) return;
        await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ArcaCertificateDialog<bool>(
            existingCuit: cuit,
            title: 'Consultar datos del emisor',
            description: 'Ingresá tu clave fiscal para consultar los datos del emisor en ARCA.',
            configure: (_, password, _) async {
              await signIn(password);
              return true;
            },
          ),
        );
      });
      final configured = await workspace.hasIssuerDetails();
      if (mounted) setState(() => _issuerDetailsConfigured = configured);
    } catch (_) {
      if (mounted) _notice('No se pudieron guardar los datos del emisor.');
    } finally {
      _arcaDialogOpen = false;
    }
  }

  Future<IssuerDetails?> _confirmIssuerDetails(IssuerDetails suggestion) async {
    if (!mounted) return null;
    final form = GlobalKey<FormState>();
    var activityStart = suggestion.activityStart;
    var grossIncome = suggestion.grossIncome;
    return showDialog<IssuerDetails>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Datos del emisor'),
        scrollable: true,
        content: Form(
          key: form,
          child: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const UiText(
                  'Confirmá los datos que aparecerán en el PDF. Si ARCA informa solo un mes, se sugiere el día 1.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: activityStart,
                  decoration: const InputDecoration(
                    label: UiText('Fecha de inicio de actividades'),
                    hint: UiText('DD/MM/AAAA'),
                  ),
                  onSaved: (value) => activityStart = value!.trim(),
                  validator: (value) {
                    final fields = RegExp(r'^([0-9]{2})/([0-9]{2})/([0-9]{4})$')
                        .firstMatch(value?.trim() ?? '');
                    if (fields != null) {
                      final day = int.parse(fields[1]!);
                      final month = int.parse(fields[2]!);
                      final year = int.parse(fields[3]!);
                      final date = DateTime(year, month, day);
                      if (year > 0 &&
                          date.year == year &&
                          date.month == month &&
                          date.day == day &&
                          !date.isAfter(DateTime.now()))
                        return null;
                    }
                    return 'Ingresá una fecha válida (DD/MM/AAAA).';
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: grossIncome,
                  maxLength: 80,
                  decoration: const InputDecoration(
                    label: UiText('Ingresos Brutos'),
                    hint: UiText('Régimen, condición o número de inscripción'),
                  ),
                  onSaved: (value) => grossIncome = value!.trim(),
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? 'Ingresá la condición o el número de inscripción.'
                      : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Más tarde'),
          ),
          FilledButton(
            onPressed: () {
              final state = form.currentState!;
              if (!state.validate()) return;
              state.save();
              Navigator.pop(context, (
                activityStart: activityStart,
                grossIncome: grossIncome,
              ));
            },
            child: const UiText('Guardar'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCertificateRevocation() async {
    if (widget.demoMode) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const UiText('Cómo dar de baja un certificado'),
          content: const UiText(
            'El certificado de demostración se puede quitar desde Configuración.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const UiText('Cerrar'),
            ),
          ],
        ),
      );
      return;
    }
    final openContact = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Cómo dar de baja un certificado'),
        scrollable: true,
        content: CopyableText(
          child: const UiText(
            'Para solicitar instrucciones de baja de un certificado de Web Services, consultá a ARCA por su canal de producción: sri@arca.gob.ar.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('Cerrar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('Contacto oficial de ARCA'),
          ),
        ],
      ),
    );
    if (mounted && openContact == true) {
      await _openDrive(
        Uri.https('www.arca.gob.ar', '/ws/'),
        'No se pudo abrir el portal de ARCA.',
      );
    }
  }

  Future<void> _downloadArcaCertificate() async {
    final workspace = widget.workspace;
    if (workspace == null ||
        !_canDownloadCertificate ||
        !_diagnostics.enabled ||
        _requiresSetup) {
      return;
    }
    final name = widget.demoMode
        ? 'ARCAde-Demo-certificado.zip'
        : 'ARCAde-certificado.zip';
    try {
      if (AndroidDocuments.isAvailable) {
        final bytes = await workspace.exportArcaCertificate();
        if (!mounted || !_canDownloadCertificate || !_diagnostics.enabled)
          return;
        if (await AndroidDocuments.save(name, 'application/zip', bytes) &&
            mounted) {
          _notice('Certificado exportado.');
        }
        return;
      }

      final destination = await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'ZIP',
            extensions: ['zip'],
            uniformTypeIdentifiers: ['public.zip-archive'],
          ),
        ],
      );
      if (!mounted ||
          destination == null ||
          !_canDownloadCertificate ||
          !_diagnostics.enabled) {
        return;
      }
      final bytes = await workspace.exportArcaCertificate();
      if (!mounted || !_canDownloadCertificate || !_diagnostics.enabled) return;
      await XFile.fromData(
        bytes,
        mimeType: 'application/zip',
      ).saveTo(destination.path);
      if (mounted) _notice('Certificado exportado.');
    } on Exception {
      if (mounted) _notice('No se pudo exportar el certificado.');
    }
  }

  Future<void> _openDrive(Uri url, String errorMessage) async {
    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw StateError(errorMessage);
      }
    } catch (_) {
      if (mounted) _notice(errorMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final sideMargin = width >= 720 ? 10.0 : 5.0;
    final compactToolbar = width < 500;
    final updates = widget.releaseUpdates;
    if (updates != null) _presentUpdateNotice(updates);
    final isSettings = _visibleSection == _Section.settings;
    if (!_updateNoticeOpen &&
        !_guidePrompt &&
        widget.initialGuide == null &&
        widget.onGuideChanged != null &&
        !_guiding &&
        _canSwitchMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.initialGuide == null &&
            !_guiding &&
            !_guidePrompt &&
            !_guideStarted)
          unawaited(_chooseGuideMode());
      });
    }
    final guideStep = _guideStep;
    final selection = _invoiceSelection;
    final guidedInvoiceSelection =
        selection != null &&
            (selection.exporting
                ? guideStep == GuideStep.export
                : guideStep == GuideStep.send)
        ? selection
        : null;
    final overview = _isOverview(guideStep);
    final lastOverview =
        guideStep == _availableOverview.lastOrNull ||
        _availableOverview.isEmpty;
    final guideSection = switch (guideStep) {
      GuideStep.invoice ||
      GuideStep.send ||
      GuideStep.export => _Section.invoices,
      GuideStep.bulk => _Section.bulk,
      GuideStep.template => _Section.templates,
      _ => _Section.settings,
    };
    final content = SafeArea(
      top: false,
      child: NotificationListener<Notification>(
        onNotification: (notification) {
          if (notification is ScrollNotification ||
              notification is SizeChangedLayoutNotification) {
            _guideOverlay.currentState?.measure();
          }
          return false;
        },
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            key: PageStorageKey(_visibleSection),
            padding: EdgeInsets.symmetric(horizontal: sideMargin, vertical: 5),
            child: ValueListenableBuilder<List<CatalogConflict>>(
              valueListenable: _catalogConflicts,
              builder: (context, conflicts, _) {
                final section = Column(
                  mainAxisAlignment: isSettings && _profileRequired
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (conflicts.isNotEmpty && _canEdit)
                      Center(
                        child: FilledButton.tonalIcon(
                          onPressed: _showCatalogConflicts,
                          icon: const Icon(Icons.sync_problem),
                          label: UiText(
                            '${uiWords(context, 'Cambios por revisar')} (${conflicts.length})',
                          ),
                        ),
                      ),
                    _buildSection(),
                  ],
                );
                return Card(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (viewport.maxHeight - 10).clamp(
                        0.0,
                        double.infinity,
                      ),
                    ),
                    child: isSettings
                        ? section
                        : Padding(
                            padding: EdgeInsets.all(width >= 720 ? 24 : 14),
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 1100),
                                child: section,
                              ),
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    return AbsorbPointer(
      absorbing: _switchingMode,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Scaffold(
            backgroundColor: Theme.of(context).colorScheme.scrim,
            appBar: AppBar(
              titleSpacing: 6,
              leadingWidth: 108,
              centerTitle: true,
              title: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondary,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Image(
                    image: AssetImage('assets/arcade-mark.png'),
                    width: 22,
                    height: 22,
                    semanticLabel: 'ARCAde',
                  ),
                ),
              ),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(20),
                ),
              ),
              leading: switch (_profiles) {
                final profiles? => Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 5),
                    child: KeyedSubtree(
                      key: _guideTargets[GuideStep.profile],
                      child: _profileSelector(profiles),
                    ),
                  ),
                ),
                null => null,
              },
              bottom: isSettings && compactToolbar && updates?.installed != null
                  ? PreferredSize(
                      preferredSize: const Size.fromHeight(36),
                      child: SizedBox(
                        height: 36,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: ReleaseUpdateAction(updates!, compact: true),
                          ),
                        ),
                      ),
                    )
                  : null,
              actions: [
                if (isSettings) ...[
                  if (!compactToolbar && updates != null)
                    ReleaseUpdateAction(updates, compact: width < 700),
                  PopupMenuButton<String>(
                    tooltip: uiWords(context, 'Idioma'),
                    enabled: !_savingConfiguration,
                    initialValue: widget.language,
                    onSelected: (language) =>
                        _changePreferences(language: language),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'es', child: _LanguageOption('es')),
                      PopupMenuItem(value: 'en', child: _LanguageOption('en')),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: compactToolbar ? 38 : 62,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _LanguageOption(
                            widget.language,
                            dropdown: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (isSettings)
                  IconButton(
                    tooltip: uiWords(context, 'Guía de inicio'),
                    style: compactToolbar
                        ? IconButton.styleFrom(
                            minimumSize: const Size(38, 44),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          )
                        : null,
                    onPressed: () {
                      if (_guiding) {
                        _endGuide(paused: true);
                      } else if (!_guideStarted &&
                          widget.initialGuide == null &&
                          widget.onDemoModeChanged != null) {
                        unawaited(_chooseGuideMode());
                      } else {
                        _practice = _resumePractice;
                        _guideTo(_guideProgress);
                        if (_guideStep == GuideStep.template)
                          unawaited(_checkGuideTemplate());
                      }
                    },
                    icon: const Icon(Icons.help_outline),
                  ),
                if (isSettings && widget.onDemoModeChanged != null)
                  IconButton(
                    tooltip: uiWords(
                      context,
                      widget.demoMode
                          ? 'Desactivar modo demo'
                          : 'Activar modo demo',
                    ),
                    isSelected: widget.demoMode,
                    onPressed: _canSwitchMode
                        ? () => _toggleDemo(!widget.demoMode)
                        : null,
                    style: IconButton.styleFrom(
                      minimumSize: compactToolbar ? const Size(38, 44) : null,
                      padding: compactToolbar ? EdgeInsets.zero : null,
                      tapTargetSize: compactToolbar
                          ? MaterialTapTargetSize.shrinkWrap
                          : null,
                      foregroundColor: widget.demoMode
                          ? Theme.of(context).colorScheme.onPrimaryContainer
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                      backgroundColor: widget.demoMode
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                    ),
                    icon: const Icon(Icons.science_outlined),
                    selectedIcon: const Icon(Icons.science),
                  ),
                if (!isSettings)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: ((width - 66) / 2).clamp(0.0, 220.0),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Chip(
                          avatar: Icon(
                            (_demo || widget.demoMode)
                                ? Icons.science_outlined
                                : Icons.cloud_outlined,
                            size: 17,
                          ),
                          label: UiText(
                            (_demo || widget.demoMode)
                                ? 'Demostración'
                                : _switchingProfile ||
                                      (_checkingArcaCertificate &&
                                          _section == _Section.invoices)
                                ? 'Cargando perfil'
                                : _checking
                                ? 'Verificando'
                                : _connection.status.label,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            body: content,
            bottomNavigationBar: _requiresSetup && _startupProfile == null
                ? null
                : _WorkspaceNavigation(
                    selected: _visibleSection,
                    expanded: _showMoreSections,
                    onSelect: _select,
                    onExpand: () =>
                        setState(() => _showMoreSections = !_showMoreSections),
                  ),
          ),
          if (_guiding &&
              !_restoringAtStartup &&
              _visibleSection == guideSection)
            GuideOverlay(
              key: _guideOverlay,
              target: overview && !_availableOverview.contains(guideStep)
                  ? null
                  : guideStep == GuideStep.bulk && _bulkGuideHasClients
                  ? _bulkGuideCell
                  : guidedInvoiceSelection != null
                  ? guidedInvoiceSelection.ready
                        ? _invoiceConfirmationTarget
                        : _invoiceSelectionTarget
                  : _guideTargets[guideStep],
              message: _demo
                  ? 'Creá un borrador de ejemplo y usá Simular emisión en Borradores.'
                  : guidedInvoiceSelection != null
                  ? guidedInvoiceSelection.exporting
                        ? 'Seleccioná los comprobantes que querés exportar y tocá Confirmar.'
                        : 'Seleccioná los comprobantes que querés enviar y tocá Confirmar.'
                  : guideStep == GuideStep.bulk && _bulkGuideHasClients
                  ? _practicedDouble
                        ? 'Tocá tres veces la celda para copiar su valor a todos los grupos.'
                        : _practicedTriple
                        ? 'Tocá dos veces la celda para copiar su valor dentro del grupo.'
                        : 'Elegí un producto en la primera celda y probá el doble y el triple toque.'
                  : null,
              step: guideStep,
              onPause: () => _endGuide(paused: true),
              continueLabel:
                  _demo ||
                      guideStep == GuideStep.bulk ||
                      (overview && lastOverview && !widget.demoMode)
                  ? 'Finalizar'
                  : 'Continuar',
              onContinue: _demo
                  ? _endGuide
                  : overview
                  ? _seedingDemo
                        ? null
                        : _continueOverview
                  : switch (guideStep) {
                      GuideStep.bulk when _practice => _endGuide,
                      _ => null,
                    },
              onSkip: overview && !lastOverview && !_seedingDemo
                  ? _finishOverview
                  : null,
              onPractice: overview && !widget.demoMode && !_demo
                  ? () {
                      _practice = true;
                      _guideTo(GuideStep.invoice);
                    }
                  : null,
            ),
        ],
      ),
    );
  }

  Future<List<Product>> _products = Future.value(const []);
  String _productQuery = '';
  String _clientQuery = '';
  String _draftQuery = '';

  Widget _buildSection() {
    return switch (_visibleSection) {
      _Section.clients => _Clients(
        clients: _startupProfile?.clients ?? _clients,
        groups: _startupProfile?.groups ?? _clientGroups,
        query: _clientQuery,
        onQuery: (value) => setState(() => _clientQuery = value),
        demo: _demo,
        onNew: !_demo && _canEdit ? _newClient : null,
        onNewGroup: !_demo && _canEdit ? _newClientGroup : null,
        review: (id) => _reviewRecord('clients', id),
        onEdit: !_demo && _canEdit ? _editClient : null,
        onDelete: !_demo && _canEdit ? _deleteClient : null,
      ),
      _Section.bulk => BulkBilling(
        key: ValueKey(_practice),
        selectionKey: _guideTargets[GuideStep.bulk],
        guideCellKey: _bulkGuideCell,
        onGuideSelection: _guiding && _guideStep == GuideStep.bulk
            ? (count) => setState(() => _bulkGuideHasClients = count >= 2)
            : null,
        onGuideTap: _guiding ? _bulkGuideTap : null,
        workspace: widget.workspace,
        loadCachedCatalog: _startupProfile?.loadBillingCatalog,
        statisticsEnabled: _useBillingStatistics,
        onIssue:
            !_practice &&
                _canEdit &&
                _connection.status == ConnectionStatus.linked
            ? _issueBulk
            : null,
      ),
      _Section.products => _Products(
        products: _startupProfile?.products ?? _products,
        query: _productQuery,
        onQuery: (value) => setState(() => _productQuery = value),
        onNew: !_demo && _canEdit ? () => _editProduct() : null,
        onNewGroup: !_demo && _canEdit ? _newProductGroup : null,
        onEdit: !_demo && _canEdit ? _editProduct : null,
        onDelete: !_demo && _canEdit ? _deleteProduct : null,
        review: (id) => _reviewRecord('products', id),
      ),
      _Section.drafts => _Drafts(
        onNew: _canEdit ? _newDraft : null,
        list: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              initialValue: _draftQuery,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                label: UiText('Buscar por cliente, CUIT/CUIL o ítem'),
              ),
              onChanged: (value) => setState(() => _draftQuery = value),
            ),
            const SizedBox(height: 12),
            _draftList(),
          ],
        ),
        demo: _demo,
      ),
      _Section.templates => _templateCategories(),
      _Section.invoices => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_canEdit)
            Center(
              child: FilledButton.icon(
                key: _guideTargets[GuideStep.invoice],
                onPressed: () => _newDraft(startWithBilling: true),
                icon: const Icon(Icons.add),
                label: const UiText('Nuevo comprobante'),
              ),
            ),
          const SizedBox(height: 20),
          InvoiceSearch(
            key: ValueKey(_startupProfile?.cuit ?? _profiles?.activeProfile),
            invoices: _startupProfile?.invoices ?? _issued,
            onRefresh: _startupProfile != null
                ? null
                : _demo
                ? _refreshIssued
                : _refreshInvoicesNow,
            credits: _credits,
            whatsappKey: _guideTargets[GuideStep.send],
            selectionKey: _invoiceSelectionTarget,
            confirmationKey: _invoiceConfirmationTarget,
            onSelectionChanged: (selection) {
              if (_invoiceSelection == selection) return;
              setState(() => _invoiceSelection = selection);
            },
            exportKey: _guideTargets[GuideStep.export],
            onEmail: widget.demoMode && (_gmailLinked || _guiding)
                ? (invoices) => _simulateDelivery(invoices, TemplateKind.email)
                : _startupProfile == null &&
                      _gmailLinked &&
                      !_gmailBusy &&
                      _connection.status == ConnectionStatus.linked
                ? _offerInvoiceEmail
                : null,
            onWhatsApp: widget.demoMode && (_demoWhatsApp || _guiding)
                ? (invoices) =>
                      _simulateDelivery(invoices, TemplateKind.whatsapp)
                : _startupProfile == null &&
                      _configuredWhatsApp != null &&
                      !_whatsappBusy
                ? _offerInvoiceWhatsApp
                : null,
            canSendEmail: widget.demoMode ? null : _canSendInvoiceEmail,
            canSendWhatsApp: widget.demoMode ? null : _canSendInvoiceWhatsApp,
            onExport: _exportInvoices,
            exporting: _exportingInvoices,
            canExportPdf: _canExportPdf,
            onPdf:
                _startupProfile == null &&
                    !_demo &&
                    _connection.allowsEdits &&
                    !_profileRequired
                ? _showInvoicePdf
                : null,
            onCreditNote:
                _startupProfile == null &&
                    !_demo &&
                    _connection.status == ConnectionStatus.linked
                ? _creditFromInvoice
                : null,
          ),
        ],
      ),
      _Section.settings => _Settings(
        driveKey: _guideTargets[GuideStep.drive]!,
        arcaKey: _guideTargets[GuideStep.arca]!,
        overviewKey: _guideTargets[GuideStep.settings]!,
        backupKey: _guideTargets[GuideStep.backup]!,
        demo: _demo,
        demoMode: widget.demoMode,
        preferences:
            !_profileRequired &&
                ((widget.workspace is ConfigurableWorkspace &&
                        _connection.status == ConnectionStatus.linked) ||
                    (_statisticsWorkspace != null && _connection.allowsEdits))
            ? Column(
                children: [
                  if (widget.workspace is ConfigurableWorkspace &&
                      _connection.status == ConnectionStatus.linked)
                    SwitchListTile(
                      title: const UiText('Precio c/IVA'),
                      subtitle: const UiText(
                        'Preferencia del catálogo. En comprobantes C se usa el precio final ingresado.',
                      ),
                      value: _priceIncludesVat,
                      onChanged: _savingConfiguration
                          ? null
                          : (value) =>
                                _changePreferences(priceIncludesVat: value),
                    ),
                  if (widget.workspace is ConfigurableWorkspace &&
                      _connection.status == ConnectionStatus.linked)
                    SwitchListTile(
                      title: const UiText(
                        'Mostrar SKU como código en comprobantes',
                      ),
                      value: _includeSkuOnInvoice,
                      onChanged: _savingConfiguration
                          ? null
                          : (value) =>
                                _changePreferences(includeSkuOnInvoice: value),
                    ),
                  if (_statisticsWorkspace != null && _connection.allowsEdits)
                    SwitchListTile(
                      key: _guideTargets[GuideStep.statistics],
                      title: const UiText(
                        'Utilizar estadísticas para optimizar el uso',
                      ),
                      subtitle: const UiText(
                        'Sugiere clientes y productos usando el historial de facturación de este perfil.',
                      ),
                      value: _useBillingStatistics,
                      onChanged: _savingConfiguration
                          ? null
                          : _changeBillingStatistics,
                    ),
                ],
              )
            : null,
        syncPanel: _demo || _profileRequired || !_connection.allowsEdits
            ? null
            : _SyncPanel(
                key: _guideTargets[GuideStep.sync],
                interval: _syncInterval,
                syncing: _syncJob != null,
                message: _syncMessage,
                onChange: _setSyncInterval,
                onSync: _syncNow,
              ),
        connection: _connection,
        gmailPanel:
            !_profileRequired &&
                _gmailWorkspace != null &&
                (_gmailLinked || _connection.status == ConnectionStatus.linked)
            ? OutlinedButton(
                onPressed: _gmailBusy || _checking
                    ? null
                    : _changeGmailConnection,
                child: UiText(
                  _gmailLinked ? 'Desvincular Gmail' : 'Configurar Gmail',
                  textAlign: TextAlign.center,
                ),
              )
            : null,
        whatsappPanel: _profileRequired
            ? null
            : widget.demoMode && _connection.allowsEdits
            ? OutlinedButton(
                onPressed: () async {
                  if (_demoWhatsApp) {
                    setState(() => _demoWhatsApp = false);
                  } else if (await showDemoWhatsAppPairing(context) &&
                      mounted) {
                    setState(() => _demoWhatsApp = true);
                  }
                },
                child: UiText(
                  _demoWhatsApp
                      ? 'Desvincular WhatsApp'
                      : 'Configurar WhatsApp',
                  textAlign: TextAlign.center,
                ),
              )
            : _whatsappPairingWorkspace == null
            ? null
            : _whatsAppSettings(_whatsappPairingWorkspace!),
        onForceWhatsAppUnlink:
            _diagnostics.enabled &&
                !_checking &&
                !_whatsappBusy &&
                !_changingWhatsApp &&
                _whatsappPairingWorkspace != null
            ? () => _unlinkWhatsApp(_whatsappPairingWorkspace!, force: true)
            : null,
        googleAuthorization: switch (widget.workspace) {
          GoogleBrowserAuthorization authorization =>
            authorization.pendingGoogleAuthorization,
          _ => null,
        },
        checking: _checking,
        configured: widget.workspace?.isConfigured ?? false,
        onLink: _linkGoogle,
        onDisconnect: _gmailBusy || _whatsappBusy || _changingWhatsApp
            ? null
            : () => _checkGoogle(widget.workspace?.disconnect),
        onCopyDiagnostics: _diagnostics.enabled ? _copyDiagnostics : null,
        onRemoveCertificate:
            _diagnostics.enabled &&
                !_profileRequired &&
                !_checking &&
                !_checkingArcaCertificate &&
                !_removingCertificate &&
                _connection.status == ConnectionStatus.linked
            ? _removeArcaCertificate
            : null,
        onDownloadCertificate:
            _canDownloadCertificate && _diagnostics.enabled && !_requiresSetup
            ? _downloadArcaCertificate
            : null,
        canUseWorkspace: !_requiresSetup,
        onSavePdfPreview: _savePdfPreview,
        onConfigureInvoiceLogo: _configureInvoiceLogo,
        onExportBackup: _exportingBackup || _maintainingCsv
            ? null
            : _exportDriveBackup,
        onImportBackup: _exportingBackup || _maintainingCsv
            ? null
            : _importDriveBackup,
        onClearLocalCsv:
            _diagnostics.enabled &&
                !_profileRequired &&
                _connection.allowsEdits &&
                !_exportingBackup &&
                !_maintainingCsv
            ? _clearLocalCsv
            : null,
        arcaCertificate: _arcaCertificate,
        profileRequired: _profileRequired,
        arcadePoint: _configuredArcadePoint,
        onCheckArca: _checkArcaCertificate,
        onConfigureArca: _configureArcaCertificate,
        onEditIssuerDetails: _issuerDetailsConfigured == false
            ? _editIssuerDetails
            : null,
        onCertificateRevocation: _showCertificateRevocation,
        authorizationBackups: _loadAuthorizationBackups(),
        onDeleteArcaBackup: _deletingAuthorizationBackup
            ? null
            : () => _deleteAuthorizationBackup(arca: true),
      ),
    };
  }

  Future<ArcaPointOfSaleSelection?> _selectPointOfSaleDetails(
    List<ArcaPointOfSaleOption> addresses,
    List<ArcaPointOfSaleOption> activities,
  ) async {
    if (!mounted) return null;
    String? address;
    String? activity;
    return showDialog<ArcaPointOfSaleSelection>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const UiText('Crear punto de venta ARCAde'),
          scrollable: true,
          content: SizedBox(
            width: 640,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _pointOptionField(
                  'Domicilio',
                  addresses,
                  (value) => update(() => address = value),
                ),
                const SizedBox(height: 12),
                _pointOptionField(
                  'Actividad',
                  activities,
                  (value) => update(() => activity = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const UiText('Cancelar'),
            ),
            FilledButton(
              onPressed: address == null || activity == null
                  ? null
                  : () => Navigator.pop(context, (
                      address: address!,
                      activity: activity!,
                    )),
              child: const UiText('Crear en ARCA'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pointOptionField(
    String label,
    List<ArcaPointOfSaleOption> options,
    ValueChanged<String?> onChanged,
  ) => DropdownButtonFormField<String>(
    isExpanded: true,
    isDense: false,
    itemHeight: null,
    decoration: InputDecoration(label: UiText(label)),
    items: [
      for (final option in options)
        DropdownMenuItem(
          value: option.id,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: UiText(option.label, softWrap: true),
          ),
        ),
    ],
    onChanged: onChanged,
  );

  Future<void> _issueBulk(
    List<BulkInvoice> invoices,
    void Function(int index, InvoiceIssueResult result) onIssued,
  ) async {
    final workspace = widget.workspace;
    if (workspace == null ||
        _practice ||
        !_canEdit ||
        _bulkIssuing ||
        _foregroundIssuance)
      return;
    _bulkIssuing = true;
    var issued = 0;
    String? pendingPublication;
    final emailable = <IssuedInvoice>[];
    try {
      await _syncJob;
      if (!mounted) return;
      await workspace.arcadeBillingPoint();
      final requiresVat = await workspace.invoicesRequireVat();
      if (!mounted) return;
      final prepared =
          <
            ({
              BulkInvoice invoice,
              String address,
              ReceiverVatSelection vat,
              bool reviewVat,
            })
          >[];
      final vatIds = <int?>[];
      for (final invoice in invoices) {
        final client = invoice.draft.client;
        final receiver = await workspace.invoiceReceiverDetails(client);
        final vat = await workspace.invoiceCVat(client.taxId);
        if (!mounted) return;
        final hasDocument = client.taxId?.trim().isNotEmpty == true;
        final initialVat =
            vat.detected ??
            vat.suggested ??
            (!hasDocument
                ? vat.options.where((option) => option.id == 5).firstOrNull
                : null);
        vatIds.add(initialVat?.id);
        prepared.add((
          invoice: invoice,
          address: receiver.address,
          vat: vat,
          reviewVat: initialVat == null || (hasDocument && vat.detected == null),
        ));
      }

      final rates = List<InvoiceVatRate?>.filled(prepared.length, null);
      if (requiresVat || prepared.any((row) => row.reviewVat)) {
        final selected = await showDialog<bool>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
              title: const UiText('Revisar IVA del lote'),
              scrollable: true,
              content: SizedBox(
                width: 520,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    for (final (index, row) in prepared.indexed)
                      if (row.reviewVat || requiresVat) ...[
                        Text(
                          row.invoice.draft.client.name,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (row.reviewVat) ...[
                          if (row.vat.manualSelectionReason case final reason?)
                            UiText(reason),
                          DropdownButtonFormField<int>(
                            initialValue: vatIds[index],
                            isExpanded: true,
                            isDense: false,
                            itemHeight: null,
                            decoration: const InputDecoration(
                              label: UiText('IVA del receptor'),
                            ),
                            items: [
                              for (final option in row.vat.options)
                                DropdownMenuItem(
                                  value: option.id,
                                  child: UiText(option.label, softWrap: true),
                                ),
                            ],
                            onChanged: (id) => update(() => vatIds[index] = id),
                          ),
                        ],
                        if (requiresVat)
                          InvoiceVatRateField(
                            onChanged: (rate) =>
                                update(() => rates[index] = rate),
                          ),
                      ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const UiText('Volver'),
                ),
                FilledButton(
                  onPressed:
                      vatIds.contains(null) ||
                          (requiresVat && rates.contains(null))
                      ? null
                      : () => Navigator.pop(context, true),
                  child: const UiText('Continuar'),
                ),
              ],
            ),
          ),
        );
        if (!mounted || selected != true) return;
      }
      final totals = <Money>[];
      for (final (index, row) in prepared.indexed) {
        final draft = row.invoice.draft;
        final total =
            rates[index]?.amounts(draft, inclusive: _priceIncludesVat).total ??
            draft.subtotal;
        if (draft.client.taxId?.trim().isNotEmpty != true &&
            consumerFinalRequiresIdentification(total)) {
          _notice(finalConsumerIdentificationMessage);
          return;
        }
        totals.add(total);
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: UiText(
            widget.demoMode
                ? 'Confirmar lote de demostración'
                : 'Confirmar lote en producción',
            textAlign: TextAlign.center,
          ),
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          scrollable: true,
          content: SizedBox(
            width: 520,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, row) in prepared.indexed) ...[
                  if (index > 0) const Divider(height: 32),
                  InvoicePreview(
                    draft: row.invoice.draft,
                    documentType: !requiresVat
                        ? 11
                        : regularInvoiceClass(vatIds[index]!) == 'A'
                        ? 1
                        : 6,
                    vatRate: rates[index],
                    priceIncludesVat: _priceIncludesVat,
                    total: totals[index],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const UiText('Volver'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: UiText(widget.demoMode ? 'Simular emisión' : 'Confirmar'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      for (final (index, row) in prepared.indexed) {
        final result = await workspace.issueInvoiceC(row.invoice.draft, (
          vatId: vatIds[index]!,
          vatRate: rates[index],
          concept: row.invoice.dates.concept,
          issuedOn: BillingPeriodSelection.format(row.invoice.dates.issuedOn),
          period: row.invoice.dates.period,
          receiverAddress: row.address,
          saleTerms: row.invoice.saleTerms,
        ), monthOffset: row.invoice.dates.monthlyOffset);
        if (!mounted) break;
        onIssued(index, result);
        issued++;
        if (result.invoice case final invoice?) {
          emailable.add(invoice);
        } else {
          pendingPublication = result.message;
          break;
        }
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) _notice(error.message);
    } on ArcaProtocolException catch (error) {
      if (mounted) _notice(error.message);
    } on ArcaServiceException catch (error) {
      if (mounted) _notice(error.toString());
    } on Exception {
      if (mounted) {
        _notice(
          'No se pudo completar la emisión. Revisá el registro de diagnóstico.',
        );
      }
    } finally {
      _bulkIssuing = false;
      if (mounted && issued > 0) {
        final completed = issued == invoices.length;
        if (completed) {
          _openIssuedInvoices(workspace);
        } else {
          setState(_reloadLocal);
        }
        if (pendingPublication != null) {
          _notice(pendingPublication);
        } else if (completed) {
          _notice(
            widget.demoMode
                ? 'Lote de demostración emitido.'
                : 'Lote emitido.',
          );
        }
        await _offerInvoiceDelivery(emailable);
        if (mounted) unawaited(_syncNow());
      }
    }
  }

  Future<void> _billDraft(InvoiceDraft draft) async {
    final workspace = widget.workspace;
    if (workspace == null || !_canEdit || _issuing.contains(draft)) return;
    setState(() => _issuing.add(draft));
    try {
      final result = await _issueInvoiceC(workspace, draft);
      if (mounted && result != null) await _showIssuedInvoice(result);
    } finally {
      if (mounted) setState(() => _issuing.remove(draft));
    }
  }

  void _openIssuedInvoices(Workspace? workspace) {
    setState(() {
      _reloadLocal();
      _section = _Section.invoices;
      _showMoreSections = false;
      _invoiceSelection = null;
      _bulkGuideHasClients = false;
      if (workspace != null) {
        _issued = _track(workspace.cachedInvoices());
        _credits = _track(workspace.creditBalances());
      }
    });
    if (workspace == null) _refreshIssued();
  }

  Future<void> _showIssuedInvoice(InvoiceIssueResult result) async {
    final workspace = widget.workspace;
    _openIssuedInvoices(workspace);
    _notice(result.message);
    if (result.invoice case final invoice?) {
      await _offerInvoiceDelivery([invoice], individual: true);
    }
    if (mounted && workspace != null) unawaited(_syncNow());
  }

  Widget _draftList() {
    return FutureBuilder<List<InvoiceDraft>>(
      future: _startupProfile?.drafts ?? _drafts,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const _Notice(
            icon: Icons.error_outline,
            title: 'No se pudieron cargar los borradores',
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final drafts = _demo
            ? snapshot.data!
                  .where((draft) => !_demoIssuance.isAuthorized(draft))
                  .toList()
            : snapshot.data!;
        final query = _draftQuery.trim();
        final matches = query.isEmpty
            ? drafts
            : drafts
                  .where(
                    (draft) =>
                        matchesSearch(query, [
                          draft.client.name,
                          draft.client.taxId,
                          for (final item in draft.items) item.description,
                        ]) ||
                        matchesTaxId(query, draft.client.taxId),
                  )
                  .toList();
        if (query.isNotEmpty && matches.isEmpty) {
          return const UiText(
            'No hay borradores que coincidan con la búsqueda.',
          );
        }
        if (drafts.isEmpty) {
          return const _Notice(
            icon: Icons.receipt_long_outlined,
            title: 'Todavía no hay borradores',
            description: 'Los borradores que prepares aparecerán acá.',
          );
        }
        return Column(
          children: [
            for (final draft in matches)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    title: CopyableText(
                      child: Text(
                        draft.items.map((item) => item.description).join(', '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CopyableText(
                          child: Text(
                            draft.creditNoteFor == null
                                ? draft.client.name
                                : '${draft.client.name} · Nota de crédito',
                          ),
                        ),
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: _canEdit
                                  ? () => _newDraft(original: draft)
                                  : null,
                              child: const UiText('Editar'),
                            ),
                            TextButton(
                              onPressed: _canEdit
                                  ? () => _deleteDraft(draft)
                                  : null,
                              child: const UiText('Eliminar'),
                            ),
                          ],
                        ),
                        if (_demo)
                          TextButton(
                            onPressed: _issuing.contains(draft)
                                ? null
                                : () => _issueDemo(draft),
                            child: const UiText('Simular emisión'),
                          )
                        else if (_connection.status == ConnectionStatus.linked)
                          TextButton(
                            onPressed: _canEdit && !_issuing.contains(draft)
                                ? () => _billDraft(draft)
                                : null,
                            child: const UiText('Facturar'),
                          ),
                      ],
                    ),
                    trailing: CopyableText(
                      child: Text(
                        draft.subtotal.display,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

extension on ConnectionStatus {
  String get label => switch (this) {
    ConnectionStatus.unlinked => 'Sin vincular',
    ConnectionStatus.linked => 'Vinculada',
    ConnectionStatus.offline => 'Sin conexión',
    ConnectionStatus.blocked => 'Acceso bloqueado',
  };
}

class _WorkspaceNavigation extends StatelessWidget {
  const _WorkspaceNavigation({
    required this.selected,
    required this.expanded,
    required this.onSelect,
    required this.onExpand,
  });

  final _Section selected;
  final bool expanded;
  final ValueChanged<_Section> onSelect;
  final VoidCallback onExpand;

  static const _primary = [
    _Section.clients,
    _Section.invoices,
    _Section.settings,
  ];
  static const _secondary = [
    _Section.drafts,
    _Section.products,
    _Section.bulk,
    _Section.templates,
  ];

  double _primaryLabelWidth(BuildContext context) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.localeOf(context),
      maxLines: 1,
    );
    var width = 0.0;
    final style = DefaultTextStyle.of(context).style
        .merge(Theme.of(context).textTheme.labelMedium);
    for (final section in _primary) {
      painter.text = TextSpan(
        text: uiWords(context, section.label),
        style: style,
      );
      painter.layout();
      if (painter.width > width) width = painter.width;
    }
    painter.dispose();
    return width.ceilToDouble();
  }

  Widget _destination(
    BuildContext context,
    _Section section, {
    double? labelWidth,
  }) {
    final theme = Theme.of(context);
    final active = selected == section;
    final foreground = theme.colorScheme.onPrimary;
    final primary = labelWidth != null;
    final label = UiText(
      section.label,
      textAlign: TextAlign.center,
      maxLines: primary ? 1 : 2,
      softWrap: !primary,
      overflow: primary ? TextOverflow.visible : TextOverflow.ellipsis,
      style: theme.textTheme.labelMedium?.copyWith(color: foreground),
    );
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        child: InkWell(
          onTap: () => onSelect(section),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: active
                        ? theme.colorScheme.secondary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Icon(section.icon, size: 21, color: foreground),
                  ),
                ),
                const SizedBox(height: 2),
                if (primary)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(width: labelWidth, child: label),
                  )
                else
                  label,
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelWidth = _primaryLabelWidth(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(5, 0, 5, 4),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints.tightFor(
            width: MediaQuery.sizeOf(context).width - 10,
          ),
          child: Material(
            color: colors.primary,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (expanded) ...[
                  Row(
                    children: [
                      for (final section in _secondary)
                        _destination(context, section),
                    ],
                  ),
                  Divider(
                    height: 1,
                    color: colors.onPrimary.withValues(alpha: .22),
                  ),
                ],
                Row(
                  children: [
                    for (final section in _primary)
                      _destination(context, section, labelWidth: labelWidth),
                    IconButton(
                      tooltip: uiWords(
                        context,
                        expanded ? 'Ocultar opciones' : 'Más opciones',
                      ),
                      onPressed: onExpand,
                      icon: Icon(
                        expanded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_up,
                      ),
                      color: colors.onPrimary,
                      style: _secondary.contains(selected)
                          ? IconButton.styleFrom(
                              backgroundColor: colors.secondary,
                            )
                          : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Clients extends StatelessWidget {
  const _Clients({
    required this.clients,
    required this.groups,
    required this.demo,
    required this.query,
    required this.onQuery,
    this.onNew,
    this.onNewGroup,
    this.onEdit,
    this.onDelete,
    required this.review,
  });

  final Future<List<Client>> clients;
  final Future<List<List<String>>> groups;
  final bool demo;
  final String query;
  final ValueChanged<String> onQuery;
  final VoidCallback? onNew;
  final VoidCallback? onNewGroup;
  final VoidCallback? Function(String id) review;
  final ValueChanged<Client>? onEdit;
  final ValueChanged<Client>? onDelete;

  bool _samePath(List<String> left, List<String> right) =>
      left.length == right.length &&
      left.indexed.every((entry) => entry.$2 == right[entry.$1]);

  List<Widget> _list(
    BuildContext context,
    List<Client> clients,
    List<List<String>> groups,
    List<String> parent,
  ) => [
    for (final group in groups)
      if (group.length == parent.length + 1 &&
          _samePath(group.take(parent.length).toList(), parent))
        ExpansionTile(
          key: PageStorageKey(jsonEncode(group)),
          leading: const Icon(Icons.folder_outlined),
          title: Text(group.last),
          childrenPadding: const EdgeInsets.only(left: 12),
          children: _list(context, clients, groups, group),
        ),
    for (final client in clients)
      if (query.trim().isNotEmpty || _samePath(client.group, parent))
        Card(
          child: ListTile(
            leading: const Icon(Icons.person_outline),
            title: Row(
              children: [
                Expanded(child: CopyableText(child: Text(client.name))),
                if (review(client.id) case final onReview?)
                  CatalogConflictButton(onReview),
              ],
            ),
            subtitle: CopyableText(
              child: Text(
                [
                  client.taxId,
                  client.email,
                  client.mobile,
                  if (query.trim().isNotEmpty && client.group.isNotEmpty)
                    client.group.join(' / '),
                ].nonNulls.join(' · '),
              ),
            ),
            trailing: onEdit == null
                ? null
                : PopupMenuButton<String>(
                    tooltip: uiWords(context, 'Opciones de ${client.name}'),
                    onSelected: (value) {
                      if (value == 'edit') {
                        onEdit?.call(client);
                      } else {
                        onDelete?.call(client);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: UiText('Editar')),
                      PopupMenuItem(value: 'delete', child: UiText('Eliminar')),
                    ],
                  ),
          ),
        ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onNew != null || onNewGroup != null) ...[
          Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onNew != null)
                  FilledButton.icon(
                    onPressed: onNew,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: const Icon(Icons.add),
                    label: const UiText('Nuevo cliente'),
                  ),
                if (onNewGroup != null)
                  OutlinedButton.icon(
                    onPressed: onNewGroup,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const UiText('Nuevo grupo'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextFormField(
          initialValue: query,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            label: UiText('Buscar por nombre, CUIT/CUIL, contacto o grupo'),
          ),
          onChanged: onQuery,
        ),
        const SizedBox(height: 12),
        FutureBuilder<List<Client>>(
          future: clients,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const _Notice(
                icon: Icons.error_outline,
                title: 'No se pudieron cargar los clientes.',
              );
            }
            final data = snapshot.data;
            if (data == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return FutureBuilder<List<List<String>>>(
              future: groups,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const _Notice(
                    icon: Icons.error_outline,
                    title: 'No se pudieron cargar los grupos.',
                  );
                }
                final paths = snapshot.data;
                if (paths == null)
                  return const Center(child: CircularProgressIndicator());
                if (data.isEmpty && paths.isEmpty) {
                  return const _Notice(
                    icon: Icons.people_outline,
                    title: 'Todavía no hay clientes',
                  );
                }
                if (query.trim().isNotEmpty) {
                  final matches = data
                      .where(
                        (client) =>
                            matchesSearch(query, [
                              client.name,
                              client.taxId,
                              client.email,
                              client.mobile,
                              ...client.group,
                            ]) ||
                            matchesTaxId(query, client.taxId),
                      )
                      .toList();
                  if (matches.isEmpty)
                    return const UiText(
                      'No hay clientes que coincidan con la búsqueda.',
                    );
                  return Column(
                    children: _list(context, matches, const [], const []),
                  );
                }
                return Column(children: _list(context, data, paths, const []));
              },
            );
          },
        ),
      ],
    );
  }
}

class _Products extends StatelessWidget {
  const _Products({
    required this.products,
    required this.query,
    required this.onQuery,
    this.onNew,
    this.onNewGroup,
    this.onEdit,
    this.onDelete,
    required this.review,
  });

  final Future<List<Product>> products;
  final String query;
  final ValueChanged<String> onQuery;
  final VoidCallback? onNew;
  final VoidCallback? onNewGroup;
  final VoidCallback? Function(String id) review;
  final ValueChanged<Product>? onEdit;
  final ValueChanged<Product>? onDelete;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (onNew != null)
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: onNew,
              icon: const Icon(Icons.add),
              label: const UiText('Nuevo producto'),
            ),
            if (onNewGroup != null)
              OutlinedButton(
                onPressed: onNewGroup,
                child: const UiText('Nuevo grupo de productos'),
              ),
          ],
        ),
      const SizedBox(height: 12),
      TextFormField(
        initialValue: query,
        onChanged: onQuery,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          label: UiText('Buscar por descripción o SKU'),
        ),
      ),
      const SizedBox(height: 12),
      FutureBuilder<List<Product>>(
        future: products,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final error = snapshot.error;
            return Center(
              child: Text(
                error is WorkspaceFailure
                    ? error.message
                    : 'No se pudo sincronizar el catálogo de productos.',
              ),
            );
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final matches =
              snapshot.requireData
                  .where(
                    (product) => matchesSearch(query, [
                      product.description,
                      product.sku,
                      product.groupName,
                    ]),
                  )
                  .toList()
                ..sort(
                  (a, b) => a.description.toLowerCase().compareTo(
                    b.description.toLowerCase(),
                  ),
                );
          if (matches.isEmpty)
            return const Center(
              child: UiText('No hay productos para mostrar.'),
            );
          return Column(
            children: [
              for (final product in matches)
                RecordCard(
                  key: ValueKey(product.id),
                  child: ListTile(
                    title: Row(
                      children: [
                        Expanded(
                          child: CopyableText(child: Text(product.description)),
                        ),
                        if (review(product.id.toString()) case final onReview?)
                          CatalogConflictButton(onReview),
                      ],
                    ),
                    subtitle: CopyableText(
                      child: Text(
                        [
                          if (product.groupName case final group?) group,
                          if (product.sku case final sku?) sku,
                          '${product.unitPrice.display} ARS',
                        ].join(' · '),
                      ),
                    ),
                    trailing: onEdit == null && onDelete == null
                        ? null
                        : PopupMenuButton<bool>(
                            tooltip: uiWords(context, 'Opciones del producto'),
                            onSelected: (edit) => edit
                                ? onEdit?.call(product)
                                : onDelete?.call(product),
                            itemBuilder: (_) => [
                              if (onEdit != null)
                                const PopupMenuItem(
                                  value: true,
                                  child: UiText('Editar'),
                                ),
                              if (onDelete != null)
                                const PopupMenuItem(
                                  value: false,
                                  child: UiText('Eliminar'),
                                ),
                            ],
                          ),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _ProductDialog extends StatefulWidget {
  const _ProductDialog(
    this.product, {
    required this.priceIncludesVat,
    required this.groups,
  });
  final Map<String, String> groups;
  final bool priceIncludesVat;
  final Product? product;

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  final _form = GlobalKey<FormState>();
  String _description = '';
  String? _sku;
  Money? _price;
  String? _groupId;

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    return AlertDialog(
      title: UiText(product == null ? 'Nuevo producto' : 'Editar producto'),
      scrollable: true,
      content: Form(
        key: _form,
        child: SizedBox(
          width: 390,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                autofocus: true,
                initialValue: product?.description,
                maxLength: 100,
                decoration: const InputDecoration(label: UiText('Descripción')),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Ingresá una descripción.'
                    : null,
                onSaved: (value) => _description = value!.trim(),
              ),
              TextFormField(
                initialValue: product?.sku,
                decoration: const InputDecoration(
                  label: UiText('SKU (opcional)'),
                ),
                onSaved: (value) {
                  final code = value?.trim();
                  _sku = code == null || code.isEmpty ? null : code;
                },
              ),
              if (widget.groups.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: widget.groups.containsKey(product?.groupId)
                      ? product!.groupId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(label: UiText('Grupo')),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: UiText('Sin grupo'),
                    ),
                    for (final group in widget.groups.entries)
                      DropdownMenuItem(
                        value: group.key,
                        child: Text(
                          group.value,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (_) {},
                  onSaved: (value) => _groupId = value == '' ? null : value,
                ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: product?.unitPrice.display.replaceFirst(
                  r'$ ',
                  '',
                ),
                decoration: InputDecoration(
                  label: UiText(
                    widget.priceIncludesVat
                        ? 'Precio unitario con IVA (ARS)'
                        : 'Precio unitario (ARS)',
                  ),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) => Money.tryParse(value ?? '') == null
                    ? 'Ingresá un precio válido.'
                    : null,
                onSaved: (value) => _price = Money.tryParse(value!),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final form = _form.currentState!;
            if (!form.validate()) return;
            form.save();
            Navigator.pop(context, (
              description: _description,
              price: _price!,
              sku: _sku,
              groupId: _groupId,
            ));
          },
          child: const UiText('Guardar producto'),
        ),
      ],
    );
  }
}

class _Drafts extends StatelessWidget {
  const _Drafts({required this.onNew, required this.list, required this.demo});
  final VoidCallback? onNew;
  final Widget list;
  final bool demo;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onNew != null) ...[
          Center(
            child: FilledButton.icon(
              onPressed: onNew,
              icon: const Icon(Icons.add),
              label: const UiText('Nuevo borrador'),
            ),
          ),
          const SizedBox(height: 12),
        ],
        UiText(
          demo
              ? 'Los borradores de demostración se conservan durante esta sesión.'
              : 'Los borradores quedan guardados en este dispositivo.',
        ),
        const SizedBox(height: 20),
        list,
      ],
    );
  }
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption(this.language, {this.dropdown = false});

  final String language;
  final bool dropdown;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      CustomPaint(size: const Size(18, 12), painter: _LanguageFlag(language)),
      Text(language.toUpperCase()),
      if (dropdown) const Icon(Icons.arrow_drop_down, size: 16),
    ],
  );
}

class _LanguageFlag extends CustomPainter {
  const _LanguageFlag(this.language);

  final String language;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final english = language == 'en';
    canvas.drawRect(
      Offset.zero & size,
      paint..color = english ? Colors.white : const Color(0xffaa151b),
    );
    if (english) {
      paint.color = const Color(0xffce1126);
      canvas.drawRect(
        Rect.fromLTWH(0, size.height * .4, size.width, size.height * .2),
        paint,
      );
      canvas.drawRect(
        Rect.fromLTWH(size.width * .43, 0, size.width * .14, size.height),
        paint,
      );
    } else {
      canvas.drawRect(
        Rect.fromLTWH(0, size.height / 4, size.width, size.height / 2),
        paint..color = const Color(0xfff1bf00),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LanguageFlag oldDelegate) =>
      oldDelegate.language != language;
}

class _SyncPanel extends StatefulWidget {
  const _SyncPanel({
    super.key,
    required this.interval,
    required this.syncing,
    required this.message,
    required this.onChange,
    required this.onSync,
  });

  final SyncInterval interval;
  final bool syncing;
  final String? message;
  final ValueChanged<SyncInterval> onChange;
  final VoidCallback onSync;

  @override
  State<_SyncPanel> createState() => _SyncPanelState();
}

class _SyncPanelState extends State<_SyncPanel> {
  late final _amount = TextEditingController(
    text: _displayAmount(widget.interval.amount),
  );
  late var _unit = widget.interval.unit;

  String _displayAmount(int amount) =>
      amount == defaultSyncInterval.amount ? '' : '$amount';

  @override
  void didUpdateWidget(covariant _SyncPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.interval != widget.interval) {
      if (int.tryParse(_amount.text) != widget.interval.amount) {
        _amount.text = _displayAmount(widget.interval.amount);
      }
      _unit = widget.interval.unit;
    }
  }

  void _save() {
    final amount = _amount.text.isEmpty
        ? defaultSyncInterval.amount
        : int.tryParse(_amount.text);
    if (amount == null || amount < 1) return;
    final interval = (amount: amount, unit: _unit);
    if (interval != widget.interval) widget.onChange(interval);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.bodyMedium;
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 6,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: UiText('Sincronizar Drive cada', style: textStyle),
              ),
            ),
            SizedBox(
              width: 58,
              child: Semantics(
                label: uiWords(context, 'Cantidad'),
                child: TextField(
                  controller: _amount,
                  style: textStyle,
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    hintText: '${defaultSyncInterval.amount}',
                    hintStyle: textStyle?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    counterText: '',
                  ),
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => _save(),
                  onSubmitted: (_) => _save(),
                ),
              ),
            ),
            DropdownButtonHideUnderline(
              child: DropdownButton<SyncUnit>(
                value: _unit,
                isDense: true,
                iconSize: 16,
                style: textStyle,
                items: const [
                  DropdownMenuItem(
                    value: SyncUnit.seconds,
                    child: _SyncUnitLabel(SyncUnit.seconds, 's'),
                  ),
                  DropdownMenuItem(
                    value: SyncUnit.minutes,
                    child: _SyncUnitLabel(SyncUnit.minutes, 'm'),
                  ),
                  DropdownMenuItem(
                    value: SyncUnit.hours,
                    child: _SyncUnitLabel(SyncUnit.hours, 'h'),
                  ),
                  DropdownMenuItem(
                    value: SyncUnit.days,
                    child: _SyncUnitLabel(SyncUnit.days, 'd'),
                  ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _unit = value);
                  _save();
                },
              ),
            ),
            IconButton(
              tooltip: uiWords(
                context,
                widget.syncing ? 'Sincronizando…' : 'Sincronizar ahora',
              ),
              onPressed: widget.syncing
                  ? null
                  : () {
                      _save();
                      widget.onSync();
                    },
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              icon: widget.syncing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
            ),
          ],
        ),
        if (widget.message case final message?)
          UiText(message, textAlign: TextAlign.center),
      ],
    );
  }
}

class _SyncUnitLabel extends StatelessWidget {
  const _SyncUnitLabel(this.unit, this.abbreviation);

  final SyncUnit unit;
  final String abbreviation;

  @override
  Widget build(BuildContext context) =>
      Text(abbreviation, semanticsLabel: uiWords(context, unit.label));
}

class _Settings extends StatelessWidget {
  const _Settings({
    required this.driveKey,
    required this.arcaKey,
    required this.overviewKey,
    required this.backupKey,
    required this.syncPanel,
    required this.gmailPanel,
    required this.whatsappPanel,
    required this.googleAuthorization,
    required this.preferences,
    required this.demo,
    required this.demoMode,
    required this.connection,
    required this.checking,
    required this.configured,
    required this.onLink,
    required this.onDisconnect,
    required this.onCopyDiagnostics,
    required this.onDownloadCertificate,
    required this.onRemoveCertificate,
    required this.onExportBackup,
    required this.onImportBackup,
    required this.onClearLocalCsv,
    required this.onForceWhatsAppUnlink,
    required this.onSavePdfPreview,
    required this.onConfigureInvoiceLogo,
    required this.canUseWorkspace,
    required this.arcaCertificate,
    required this.profileRequired,
    required this.arcadePoint,
    required this.onCheckArca,
    required this.onConfigureArca,
    required this.onEditIssuerDetails,
    required this.onCertificateRevocation,
    required this.authorizationBackups,
    required this.onDeleteArcaBackup,
  });

  final Widget? syncPanel;
  final Widget? gmailPanel;
  final Widget? whatsappPanel;
  final ValueListenable<Uri?>? googleAuthorization;
  final Widget? preferences;
  final GlobalKey driveKey;
  final GlobalKey arcaKey;
  final GlobalKey overviewKey;
  final GlobalKey backupKey;
  final bool demo;
  final bool demoMode;
  final WorkspaceConnection connection;
  final bool checking;
  final bool configured;
  final VoidCallback onLink;
  final VoidCallback? onDisconnect;
  final VoidCallback? onCopyDiagnostics;
  final VoidCallback? onDownloadCertificate;
  final VoidCallback? onRemoveCertificate;
  final VoidCallback? onExportBackup;
  final VoidCallback? onImportBackup;
  final VoidCallback? onClearLocalCsv;
  final VoidCallback? onForceWhatsAppUnlink;
  final VoidCallback onSavePdfPreview;
  final VoidCallback onConfigureInvoiceLogo;
  final bool canUseWorkspace;
  final Future<ArcaCertificateStatus?>? arcaCertificate;
  final bool profileRequired;
  final int? arcadePoint;
  final VoidCallback onCheckArca;
  final VoidCallback onConfigureArca;
  final VoidCallback? onEditIssuerDetails;
  final VoidCallback onCertificateRevocation;
  final Future<({bool arca, bool whatsapp})>? authorizationBackups;
  final VoidCallback? onDeleteArcaBackup;

  Widget _panel(
    BuildContext context,
    Widget child, {
    double padding = 16,
    Color? color,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: color ?? colors.surface,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: Padding(
        padding: EdgeInsets.all(padding),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onCopyDiagnostics != null ||
            onDownloadCertificate != null ||
            onRemoveCertificate != null ||
            onClearLocalCsv != null ||
            onForceWhatsAppUnlink != null)
          _panel(
            context,
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (onCopyDiagnostics case final copy?)
                  TextButton.icon(
                    onPressed: copy,
                    icon: const Icon(Icons.copy_outlined),
                    label: const UiText('Copiar registro de diagnóstico'),
                  ),
                if (onDownloadCertificate case final download?)
                  TextButton.icon(
                    onPressed: download,
                    icon: const Icon(Icons.download_outlined),
                    label: const UiText('Descargar certificado y clave'),
                  ),
                if (onRemoveCertificate case final remove?)
                  TextButton.icon(
                    onPressed: remove,
                    icon: const Icon(Icons.delete_outline),
                    label: const UiText('Eliminar certificado de ARCA'),
                  ),
                if (onClearLocalCsv case final clear?)
                  TextButton.icon(
                    onPressed: clear,
                    icon: const Icon(Icons.cleaning_services_outlined),
                    label: const UiText('Limpiar datos locales'),
                  ),
                if (onForceWhatsAppUnlink case final unlink?)
                  TextButton.icon(
                    onPressed: unlink,
                    icon: const Icon(Icons.link_off),
                    label: const UiText('Forzar desvinculación de WhatsApp'),
                  ),
              ],
            ),
          ),
        if (demo)
          _panel(
            context,
            const ListTile(
              title: UiText(
                'Cuenta de Google sin vincular',
                textAlign: TextAlign.center,
              ),
              subtitle: UiText(
                'En esta demo se trabaja con datos ficticios.',
                textAlign: TextAlign.center,
              ),
            ),
            padding: 0,
          )
        else
          SizeChangedLayoutNotifier(
            child: Column(
              key: driveKey,
              children: [
                _panel(
                  context,
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      UiText(
                        demoMode ? 'Google Drive simulado' : 'Google Drive',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w400),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      CopyableText(
                        child: UiText(
                          connection.account == null
                              ? connection.status.label
                              : '${connection.status.label} · ${connection.account}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      if (connection.message case final message?)
                        CopyableText(
                          child: UiText(message, textAlign: TextAlign.center),
                        ),
                      if (checking) ...[
                        const SizedBox(height: 12),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 8),
                        const UiText(
                          'Procesando la solicitud de Google…',
                          textAlign: TextAlign.center,
                        ),
                      ] else ...[
                        const SizedBox(height: 12),
                        if (!configured) ...[
                          const UiText(
                            'Esta compilación necesita la configuración OAuth de escritorio de ARCAde.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                        ],
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            if (connection.status != ConnectionStatus.linked &&
                                connection.status != ConnectionStatus.offline)
                              FilledButton(
                                onPressed: configured ? onLink : null,
                                child: UiText(
                                  connection.account == null
                                      ? 'Vincular cuenta de Google'
                                      : 'Reconectar cuenta',
                                ),
                              ),
                            if (connection.canDisconnect)
                              TextButton(
                                onPressed: onDisconnect,
                                child: const UiText(
                                  'Desvincular de este dispositivo',
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (googleAuthorization case final authorization?)
                  ValueListenableBuilder<Uri?>(
                    valueListenable: authorization,
                    builder: (context, url, _) => url == null
                        ? const SizedBox.shrink()
                        : _panel(
                            context,
                            Column(
                              children: [
                                const UiText(
                                  'Si el navegador no se abre, copiá el enlace y pegalo en otro navegador.',
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.copy),
                                  label: const UiText(
                                    'Copiar enlace de Google',
                                  ),
                                  onPressed: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: url.toString()),
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: UiText('Enlace copiado'),
                                            ),
                                          );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                  ),
              ],
            ),
          ),
        if (!demo && !profileRequired && connection.allowsEdits) ...[
          _panel(
            context,
            FutureBuilder<ArcaCertificateStatus?>(
              future: arcaCertificate,
              builder: (context, snapshot) {
                final status = arcaCertificate == null ? null : snapshot.data;
                final title = UiText(
                  'Certificado de ARCA',
                  textAlign: TextAlign.center,
                );
                final deleteBackup = FutureBuilder<({bool arca, bool whatsapp})>(
                  future: authorizationBackups,
                  builder: (context, backup) =>
                      backup.connectionState == ConnectionState.done &&
                          backup.data?.arca == true
                      ? TextButton(
                          onPressed: onDeleteArcaBackup,
                          child: const UiText('Eliminar copia de Drive'),
                        )
                      : const SizedBox.shrink(),
                );
                if (checking ||
                    snapshot.connectionState == ConnectionState.waiting) {
                  return ListTile(
                    key: arcaKey,
                    title: title,
                    subtitle: const UiText(
                      'Verificando el certificado…',
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                if (snapshot.hasError) {
                  final error = snapshot.error;
                  return ListTile(
                    key: arcaKey,
                    title: title,
                    subtitle: UiText(
                      error is WorkspaceFailure
                          ? error.message
                          : 'No se pudo verificar el certificado.',
                      textAlign: TextAlign.center,
                    ),
                    onTap: onCheckArca,
                  );
                }
                if (status != null &&
                    status.expiresAt.isAfter(DateTime.now())) {
                  final date = MaterialLocalizations.of(context)
                      .formatShortDate(status.expiresAt);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ListTile(
                        title: title,
                        subtitle: CopyableText(
                          child: UiText(
                            'Disponible para ${status.cuit} · Vence el $date'
                            '${arcadePoint == null ? '' : ' · ARCAde ${arcadePoint.toString().padLeft(5, '0')}'}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          children: [
                            deleteBackup,
                            TextButton(
                              onPressed: onCertificateRevocation,
                              child: const UiText(
                                'Cómo dar de baja un certificado',
                              ),
                            ),
                            if (arcadePoint != null &&
                                connection.status == ConnectionStatus.linked &&
                                onEditIssuerDetails != null)
                              TextButton(
                                onPressed: onEditIssuerDetails,
                                child: const UiText('Datos del emisor'),
                              ),
                            if (connection.status == ConnectionStatus.linked &&
                                arcadePoint == null)
                              TextButton(
                                key: arcaKey,
                                onPressed: onConfigureArca,
                                child: const UiText('Configurar ARCA'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                }
                if (connection.status == ConnectionStatus.offline) {
                  return ListTile(
                    key: arcaKey,
                    title: title,
                    subtitle: const UiText(
                      'Conectate a internet para recuperar o configurar el certificado.',
                      textAlign: TextAlign.center,
                    ),
                  );
                }
                return Column(
                  children: [
                    ListTile(
                      key: arcaKey,
                      title: title,
                      subtitle: const UiText('Configurar ARCA', textAlign: TextAlign.center),
                      onTap: onConfigureArca,
                    ),
                    deleteBackup,
                  ],
                );
              },
            ),
            padding: 0,
          ),
        ],
        if (gmailPanel != null || whatsappPanel != null)
          KeyedSubtree(
            key: overviewKey,
            child: _panel(
              context,
              Column(
                children: [
                  UiText(
                    'Configurar métodos de envío',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w400),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButtonTheme(
                    data: OutlinedButtonThemeData(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 54),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        if (gmailPanel case final gmail?)
                          Expanded(child: gmail),
                        if (gmailPanel != null && whatsappPanel != null)
                          const SizedBox(width: 8),
                        if (whatsappPanel case final whatsapp?)
                          Expanded(child: whatsapp),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

        if (preferences != null)
          _panel(
            context,
            preferences!,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
          ),
        if (syncPanel case final panel?)
          _panel(
            context,
            panel,
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
          ),
        if (connection.status == ConnectionStatus.linked && !profileRequired)
          _panel(
            context,
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: backupKey,
                  onPressed: onExportBackup,
                  icon: const Icon(Icons.download_outlined),
                  label: const UiText('Exportar respaldo ZIP'),
                ),
                OutlinedButton.icon(
                  onPressed: onImportBackup,
                  icon: const Icon(Icons.upload_outlined),
                  label: const UiText('Importar respaldo ZIP'),
                ),
              ],
            ),
          ),
        if (!demo &&
            canUseWorkspace &&
            connection.status == ConnectionStatus.linked)
          _panel(
            context,
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: onConfigureInvoiceLogo,
                  icon: const Icon(Icons.image_outlined),
                  label: const UiText('Logo del comprobante'),
                ),
                TextButton.icon(
                  onPressed: onSavePdfPreview,
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const UiText('Descargar PDF de ejemplo'),
                ),
              ],
            ),
          ),
        _panel(
          context,
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Icons.warning_amber_rounded),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => _DataRemovalGuide(demo: demoMode),
              ),
              label: const UiText('Cómo eliminar mis datos'),
            ),
          ),
        ),
      ],
    );
  }
}

class _DataRemovalGuide extends StatelessWidget {
  const _DataRemovalGuide({required this.demo});

  final bool demo;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      titlePadding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      title: const ColoredBox(
        color: Color(0xffb42318),
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.white),
              SizedBox(height: 8),
              UiText(
                'Peligro: eliminación manual de datos',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: CopyableText(
            child: UiText(
              demo
                  ? 'Los perfiles y respaldos simulados están en la carpeta demo del almacenamiento de ARCAde. Para borrar toda la demo, cerrá ARCAde y eliminá esa carpeta.'
                  : 'Datos ocultos. En Google Drive desde una computadora, verificá tu cuenta y abrí Configuración, Administrar aplicaciones, ARCAde y Opciones. Si aparece “Eliminar datos ocultos de la aplicación”, revisá el aviso de Google. Este paso elimina la configuración y los respaldos ocultos de forma definitiva.\n\n'
                        'Copias locales. Revisá por separado los CSV, PDF y respaldos exportados de cada dispositivo. Conservar una copia recuperable permite regenerar los comprobantes. Borrar archivos no anula comprobantes autorizados por ARCA.',
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('Cerrar'),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => UiText(
    label,
    style: Theme.of(context).textTheme.headlineMedium
        ?.copyWith(fontWeight: FontWeight.w800),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.title, this.description});
  final IconData icon;
  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiText(title, style: Theme.of(context).textTheme.titleMedium),
                  if (description != null) ...[
                    const SizedBox(height: 4),
                    UiText(description!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
