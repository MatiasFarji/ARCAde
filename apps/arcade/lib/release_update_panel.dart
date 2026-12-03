import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'platforms/android/documents.dart';
import 'release_manifest.dart';
import 'release_updates.dart';
import 'ui_words.dart';

class ReleaseUpdateAction extends StatelessWidget {
  const ReleaseUpdateAction(this.updates, {super.key, this.compact = false});

  final ReleaseUpdates updates;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final installed = updates.installed;
    final release = updates.latest;
    if (installed == null) return const SizedBox.shrink();
    final version = Text(
      'v$installed',
      style: Theme.of(context).textTheme.bodySmall,
      maxLines: 1,
      softWrap: false,
    );
    final label = compact
        ? ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 56),
            child: FittedBox(fit: BoxFit.scaleDown, child: version),
          )
        : version;
    if (release == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Center(child: label),
      );
    }
    return Tooltip(
      message: uiWords(context, 'Actualización disponible'),
      child: TextButton.icon(
        onPressed: () {
          updates.markNoticePresented(release);
          _showRelease(context, updates, release);
        },
        icon: const Icon(Icons.sync, size: 18),
        iconAlignment: IconAlignment.end,
        label: label,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
      ),
    );
  }
}

Future<void> showReleaseUpdateNotice(
  BuildContext context,
  ReleaseUpdates updates,
  PublishedRelease release,
) => _showRelease(context, updates, release, notice: true);

Future<void> _showRelease(
  BuildContext context,
  ReleaseUpdates updates,
  PublishedRelease release, {
  bool notice = false,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  barrierColor: notice ? const Color(0xbb091422) : null,
  builder: (context) => PopScope(
    canPop: false,
    child: Dialog(
      clipBehavior: Clip.antiAlias,
      constraints: BoxConstraints(
        maxWidth: 560,
        maxHeight: MediaQuery.sizeOf(context).height * .80,
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notice)
            ColoredBox(
              color: Theme.of(context).colorScheme.primary,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    const Icon(
                      Icons.system_update_alt,
                      color: Color(0xffffd477),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        uiWords(context, 'Actualización disponible'),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ReleaseHeading(updates, release),
                  const SizedBox(height: 12),
                  _ReleaseChanges(release),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: _UpdateDownload(
              updates,
              release,
              onInstallerOpened: () {
                if (context.mounted &&
                    ModalRoute.isCurrentOf(context) == true) {
                  Navigator.pop(context);
                }
              },
              secondary: TextButton(
                onPressed: () => Navigator.pop(context),
                child: UiText(notice ? 'Ahora no' : 'Cancelar'),
              ),
              footer: notice
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () {
                          updates.dismiss(release);
                          Navigator.pop(context);
                        },
                        child: const UiText('No volver a mostrar esta versión'),
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    ),
  ),
);

class _ReleaseHeading extends StatelessWidget {
  const _ReleaseHeading(this.updates, this.release);

  final ReleaseUpdates updates;
  final PublishedRelease release;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'ARCAde ${release.version}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (updates.installed != null)
        Text('${uiWords(context, 'Versión instalada')} ${updates.installed}'),
    ],
  );
}

class _ReleaseChanges extends StatelessWidget {
  const _ReleaseChanges(this.release);

  final PublishedRelease release;

  @override
  Widget build(BuildContext context) {
    final changes = release.manifest?.changes ?? const [];
    if (changes.isEmpty) {
      return release.notes.isEmpty
          ? const UiText('Esta versión no incluye notas de cambios.')
          : Text(release.notes);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final kind in ReleaseChangeKind.values)
          if (changes.any((change) => change.kind == kind)) ...[
            const SizedBox(height: 8),
            Text(
              uiWords(context, kind.label),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final change in changes)
              if (change.kind == kind) Text('• ${change.summary}'),
          ],
      ],
    );
  }
}

class _UpdateDownload extends StatefulWidget {
  const _UpdateDownload(
    this.updates,
    this.release, {
    super.key,
    this.onInstallerOpened,
    this.secondary,
    this.footer,
  });

  final ReleaseUpdates updates;
  final PublishedRelease release;
  final VoidCallback? onInstallerOpened;
  final Widget? secondary;
  final Widget? footer;

  @override
  State<_UpdateDownload> createState() => _UpdateDownloadState();
}

class _UpdateDownloadState extends State<_UpdateDownload> {
  http.Client? _client;
  File? _installer;
  double? _progress;
  bool _opening = false;
  String? _error;
  bool get _usesMacUpdater => !kIsWeb && Platform.isMacOS;

  Future<void> _update(ReleaseAsset asset) async {
    if (!_usesMacUpdater) {
      await (_installer == null ? _download() : _openInstaller());
      return;
    }

    setState(() {
      _opening = true;
      _error = null;
    });
    bool started = false;
    try {
      started =
          await const MethodChannel('arcade/window').invokeMethod<bool>(
            'startUpdate',
            {'version': widget.release.version.toString(), 'asset': asset.name},
          ) ??
          false;
    } on Exception {
      // Older local builds can lack the macOS update helper.
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      if (!started) _error = 'No se pudo iniciar la actualización de macOS.';
    });
  }

  Future<void> _download() async {
    final client = widget.updates.openDownloadClient();
    setState(() {
      _client = client;
      _progress = null;
      _error = null;
    });
    try {
      final file = await widget.updates.download(
        widget.release,
        client: client,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (!mounted ||
          (widget.onInstallerOpened != null &&
              ModalRoute.isCurrentOf(context) != true)) {
        await file.parent.delete(recursive: true);
        return;
      }
      setState(() => _installer = file);
      await _openInstaller();
    } on Exception {
      if (mounted) {
        setState(() => _error = 'No se pudo descargar la actualización.');
      }
    } finally {
      client.close();
      if (mounted) setState(() => _client = null);
    }
  }

  Future<void> _openInstaller() async {
    final file = _installer!;
    setState(() {
      _opening = true;
      _error = null;
    });
    var opened = false;
    try {
      opened = AndroidDocuments.isAvailable
          ? await const MethodChannel('arcade/android_updates')
                    .invokeMethod<bool>('openInstaller', file.path) ??
                false
          : await launchUrl(file.uri, mode: LaunchMode.externalApplication);
    } on Exception {
      // The completed download is available for a retry.
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      if (!opened) _error = 'No se pudo abrir el instalador.';
    });
    if (opened) widget.onInstallerOpened?.call();
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asset = widget.updates.installerFor(widget.release);
    final installingOnMac = _usesMacUpdater && _opening;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (asset == null)
          const UiText(
            'No hay un instalador disponible para este dispositivo.',
          ),
        if (_client != null) ...[
          const UiText('Descargando actualización…'),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: _progress),
        ],
        if (installingOnMac) ...[
          const UiText('Instalando actualización…'),
          const SizedBox(height: 6),
          const LinearProgressIndicator(),
        ],
        if (_error case final message?) UiText(message),
        if (_installer case final file?
            when _error != null && !AndroidDocuments.isAvailable)
          SelectableText(file.path, maxLines: 2),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            if (!installingOnMac) ?widget.secondary,
            FilledButton(
              onPressed: asset == null || _client != null || _opening
                  ? null
                  : () => _update(asset),
              child: UiText(_error == null ? 'Actualizar' : 'Reintentar'),
            ),
          ],
        ),
        if (!installingOnMac) ?widget.footer,
      ],
    );
  }
}

class ReleaseUpdateGate extends StatelessWidget {
  const ReleaseUpdateGate(this.updates, {super.key});

  final ReleaseUpdates updates;

  @override
  Widget build(BuildContext context) {
    final required = updates.requiredRelease!;
    final latest = updates.latest;
    final release =
        updates.installerFor(required) == null &&
            latest != null &&
            latest.version.compareTo(required.version) >= 0 &&
            updates.installerFor(latest) != null
        ? latest
        : required;
    final checking = updates.status == ReleaseCheckStatus.checking;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const UiText('Actualización obligatoria'),
                      _ReleaseHeading(updates, release),
                      const UiText(
                        'Instalá esta versión o una posterior para volver a usar ARCAde.',
                      ),
                      _ReleaseChanges(release),
                      if (updates.status == ReleaseCheckStatus.unavailable)
                        const UiText(
                          'No se pudieron consultar las actualizaciones.',
                        ),
                      const SizedBox(height: 12),
                      _UpdateDownload(
                        key: ValueKey(release.version.toString()),
                        updates,
                        release,
                        secondary: OutlinedButton(
                          onPressed: checking ? null : updates.check,
                          child: const UiText('Buscar actualizaciones'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
