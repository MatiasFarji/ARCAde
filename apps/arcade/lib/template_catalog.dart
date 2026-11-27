import 'package:material_ui/material_ui.dart';

import 'email_templates.dart';
import 'catalog_conflict_dialog.dart';
import 'storage/catalog_sync.dart';

import 'package:flutter/foundation.dart';

import 'ui_words.dart';
import 'workspace.dart';

class TemplateCatalog extends StatefulWidget {
  const TemplateCatalog({
    super.key,
    required this.kind,
    required this.title,
    required this.language,
    required this.workspace,
    required this.onChanged,
    this.cachedTemplates,
    this.conflicts,
    this.onReviewConflict,
  });

  final TemplateKind kind;
  final String title;
  final String language;
  final TemplateWorkspace? workspace;
  final Future<List<DocumentTemplate>>? cachedTemplates;
  final VoidCallback onChanged;
  final ValueListenable<List<CatalogConflict>>? conflicts;
  final Future<void> Function(CatalogConflict)? onReviewConflict;

  @override
  State<TemplateCatalog> createState() => _TemplateCatalogState();
}

class _TemplateCatalogState extends State<TemplateCatalog> {
  late Future<List<DocumentTemplate>> _templates = _read();
  bool _busy = false;
  String? _error;

  Future<List<DocumentTemplate>> _read() async => templatesForKind(
    widget.kind,
    widget.language,
    await (widget.cachedTemplates ?? widget.workspace?.templates()) ?? const [],
  );

  Future<void> _change(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
      if (!mounted) return;
      final refreshed = _read();
      setState(() {
        _templates = refreshed;
      });
      widget.onChanged();
    } on WorkspaceFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } on Exception {
      if (mounted) setState(() => _error = 'No se pudo guardar la plantilla.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([DocumentTemplate? existing]) async {
    final workspace = widget.workspace;
    if (workspace == null || _busy) return;
    final template = await showDialog<DocumentTemplate>(
      context: context,
      builder: (_) => _TemplateEditor(
        kind: widget.kind,
        language: widget.language,
        initial: existing,
      ),
    );
    if (mounted && template != null) {
      await _change(() => workspace.saveTemplate(template));
    }
  }

  Future<void> _delete(DocumentTemplate template) async {
    final workspace = widget.workspace;
    if (workspace == null || _busy || template.id == defaultEmailTemplateId)
      return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Eliminar plantilla'),
        content: Text(template.label),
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
    if (mounted && confirmed == true) {
      await _change(() => workspace.deleteTemplate(template.id));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: UiText(widget.title),
    scrollable: true,
    content: SizedBox(
      width: 500,
      child: FutureBuilder<List<DocumentTemplate>>(
        future: _templates,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const UiText('No se pudieron cargar las plantillas.');
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final templates = snapshot.requireData;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _VariableHelp(
                language: widget.language,
                hasSubject: widget.kind == TemplateKind.email,
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: UiText(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (templates.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: UiText('Todavía no hay plantillas de este tipo.'),
                ),
              for (final template in templates)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Row(
                    children: [
                      Expanded(child: Text(template.label)),
                      if (widget.conflicts case final list?)
                        ValueListenableBuilder<List<CatalogConflict>>(
                          valueListenable: list,
                          builder: (context, conflicts, _) {
                            final conflict = conflicts
                                .where(
                                  (entry) =>
                                      entry.table == 'templates' &&
                                      entry.id == template.id,
                                )
                                .firstOrNull;
                            if (conflict == null ||
                                widget.onReviewConflict == null)
                              return const SizedBox.shrink();
                            return CatalogConflictButton(() async {
                              await widget.onReviewConflict!(conflict);
                              if (mounted) setState(() => _templates = _read());
                            });
                          },
                        ),
                    ],
                  ),
                  subtitle: Text(
                    template.subject.isNotEmpty
                        ? template.subject
                        : template.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: widget.workspace != null && !_busy
                      ? () => _edit(template)
                      : null,
                  trailing: widget.workspace == null
                      ? null
                      : Wrap(
                          children: [
                            IconButton(
                              tooltip: uiWords(context, 'Editar plantilla'),
                              onPressed: _busy ? null : () => _edit(template),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            if (template.id != defaultEmailTemplateId)
                              IconButton(
                                tooltip: uiWords(context, 'Eliminar plantilla'),
                                onPressed: _busy
                                    ? null
                                    : () => _delete(template),
                                icon: const Icon(Icons.delete_outline),
                              ),
                          ],
                        ),
                ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const UiText('Cerrar'),
      ),
      if (widget.workspace != null)
        FilledButton(
          onPressed: _busy ? null : () => _edit(),
          child: const UiText('Nueva plantilla'),
        ),
    ],
  );
}

class _VariableHelp extends StatelessWidget {
  const _VariableHelp({required this.language, required this.hasSubject});
  final String language;
  final bool hasSubject;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      UiText(
        hasSubject
            ? 'Usá estas variables en el asunto o el texto para insertar el nombre del cliente.'
            : 'Usá estas variables en el texto para insertar el nombre del cliente.',
      ),
      const SizedBox(height: 4),
      SelectableText(
        language == 'en'
            ? '{{first_name}} {{last_name}}'
            : '{{nombre}} {{apellido}}',
      ),
    ],
  );
}

class _TemplateEditor extends StatelessWidget {
  const _TemplateEditor({
    required this.kind,
    required this.language,
    required this.initial,
  });

  final TemplateKind kind;
  final String language;
  final DocumentTemplate? initial;

  @override
  Widget build(BuildContext context) {
    final form = GlobalKey<FormState>();
    var alias = initial?.label ?? '';
    var subject = initial?.subject ?? '';
    var body = initial?.body ?? '';
    String? requiredText(String? value) => value?.trim().isNotEmpty == true
        ? null
        : uiWords(context, 'Completá este campo.');
    return AlertDialog(
      title: UiText(initial == null ? 'Nueva plantilla' : 'Editar plantilla'),
      scrollable: true,
      content: SizedBox(
        width: 500,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: alias,
                decoration: const InputDecoration(label: UiText('Alias')),
                maxLength: 80,
                validator: requiredText,
                onSaved: (value) => alias = value!.trim(),
              ),
              if (kind == TemplateKind.email)
                TextFormField(
                  initialValue: subject,
                  decoration: const InputDecoration(label: UiText('Asunto')),
                  maxLength: 150,
                  validator: requiredText,
                  onSaved: (value) => subject = value!.trim(),
                ),
              TextFormField(
                initialValue: body,
                decoration: const InputDecoration(
                  label: UiText('Texto de la plantilla'),
                ),
                minLines: 4,
                maxLines: 8,
                maxLength: 5000,
                validator: requiredText,
                onSaved: (value) => body = value!.trim(),
              ),
              const SizedBox(height: 8),
              _VariableHelp(
                language: language,
                hasSubject: kind == TemplateKind.email,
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
            Navigator.pop(context, (
              id: initial?.id ?? '',
              kind: kind,
              label: alias,
              subject: subject,
              body: body,
            ));
          },
          child: const UiText('Guardar'),
        ),
      ],
    );
  }
}
