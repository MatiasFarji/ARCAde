import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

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
    if (release == null)
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Center(child: label),
      );
    return Tooltip(
      message: uiWords(context, 'Actualización disponible'),
      child: TextButton.icon(
        onPressed: () => _openRelease(context, release),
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

class ReleaseUpdatePanel extends StatelessWidget {
  const ReleaseUpdatePanel(this.updates, {super.key});

  final ReleaseUpdates updates;

  @override
  Widget build(BuildContext context) {
    final release = updates.requiredRelease ?? updates.latest;
    final required = updates.requiredRelease != null;
    final checking = updates.status == ReleaseCheckStatus.checking;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              uiWords(
                context,
                required ? 'Actualización obligatoria' : 'Actualizaciones',
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (updates.installed != null)
              Text(
                '${uiWords(context, 'Versión instalada')} ${updates.installed}',
              ),
            if (required)
              const UiText(
                'Instalá esta versión o una posterior para volver a usar ARCAde.',
              ),
            if (release != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'ARCAde ${release.version}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            if (release != null)
              for (final kind in ReleaseChangeKind.values)
                ..._changes(context, release, kind),
            if (checking)
              const UiText('Buscando actualizaciones…')
            else if (updates.status == ReleaseCheckStatus.unavailable)
              const UiText('No se pudieron consultar las actualizaciones.')
            else if (release == null)
              const UiText('Tenés la última versión.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (release != null)
                  FilledButton(
                    onPressed: () => _openRelease(context, release),
                    child: const UiText('Descargar desde GitHub'),
                  ),
                OutlinedButton(
                  onPressed: checking ? null : updates.check,
                  child: const UiText('Buscar actualizaciones'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _changes(
    BuildContext context,
    PublishedRelease release,
    ReleaseChangeKind kind,
  ) {
    final entries = release.manifest?.changes
        .where((change) => change.kind == kind)
        .toList();
    if (entries == null || entries.isEmpty) return const [];
    return [
      const SizedBox(height: 8),
      Text(
        uiWords(context, kind.label),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      for (final change in entries) Text('• ${change.summary}'),
    ];
  }
}

Future<void> _openRelease(
  BuildContext context,
  PublishedRelease release,
) async {
  var opened = false;
  try {
    opened = await launchUrl(release.url, mode: LaunchMode.externalApplication);
  } on Exception {
    // Show the trusted release address so it can be opened manually.
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: SelectableText(release.url.toString()),
        duration: const Duration(seconds: 12),
      ),
    );
  }
}

class ReleaseUpdateGate extends StatelessWidget {
  const ReleaseUpdateGate(this.updates, {super.key});

  final ReleaseUpdates updates;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: updates.requiredRelease == null
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      UiText('Buscando actualizaciones…'),
                    ],
                  )
                : ReleaseUpdatePanel(updates),
          ),
        ),
      ),
    ),
  );
}
