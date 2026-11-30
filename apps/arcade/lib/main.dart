import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';

import 'arcade_app.dart';
import 'diagnostics.dart';
import 'platforms/workspace_factory.dart';
import 'release_updates.dart';
import 'workspace.dart';

export 'arcade_app.dart' show ArcadeApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const defaultDemo = bool.fromEnvironment('ARCADE_DEMO');
  var demo = defaultDemo;
  if (supportsDemoMode) {
    try {
      demo = await readDemoMode() ?? defaultDemo;
    } on Exception {
      // A damaged demo preference must not open a production workspace.
      demo = true;
    }
  }
  String? guide;
  if (supportsDemoMode) {
    try {
      guide = await readGuideState();
    } on Exception {
      guide = 'paused';
    }
  }
  runApp(_ArcadeMode(initialDemo: demo, initialGuide: guide));
}

class _ArcadeMode extends StatefulWidget {
  const _ArcadeMode({required this.initialDemo, required this.initialGuide});

  final bool initialDemo;
  final String? initialGuide;

  @override
  State<_ArcadeMode> createState() => _ArcadeModeState();
}

class _ArcadeModeState extends State<_ArcadeMode> {
  late bool _demo = widget.initialDemo;
  late Diagnostics _diagnostics = Diagnostics();
  late Workspace? _workspace = createWorkspace(_diagnostics, demo: _demo);
  late String? _guide = widget.initialGuide;

  void _setGuide(String state) {
    _guide = state;
    unawaited(
      saveGuideState(state).catchError((Object error) {
        _diagnostics.record('Guía: no se pudo guardar el progreso.');
      }),
    );
  }

  final _sample = DemoDraftRepository();
  late final _updates = ReleaseUpdates(
    trace: (message) => _diagnostics.record(message),
  );

  @override
  void initState() {
    super.initState();
    unawaited(_updates.check());
  }

  @override
  void dispose() {
    _updates.dispose();
    super.dispose();
  }

  Future<void> _setDemo(bool enabled) async {
    await saveDemoMode(enabled);
    if (!mounted) return;
    final diagnostics = Diagnostics();
    if (_diagnostics.enabled) diagnostics.enable();
    final workspace = createWorkspace(diagnostics, demo: enabled);
    setState(() {
      _demo = enabled;
      _diagnostics = diagnostics;
      _workspace = workspace;
    });
  }

  @override
  Widget build(BuildContext context) => ArcadeApp(
    key: ValueKey(_demo),
    repository: _workspace ?? _sample,
    workspace: _workspace,
    diagnostics: _diagnostics,
    releaseUpdates: _updates,
    systemLanguage: PlatformDispatcher.instance.locale.languageCode,
    padron: _workspace == null ? const DemoPadronService() : null,
    demoMode: _demo && _workspace != null,
    initialGuide: _guide,
    onGuideChanged: supportsDemoMode ? _setGuide : null,
    onDemoModeChanged: supportsDemoMode ? _setDemo : null,
  );
}
