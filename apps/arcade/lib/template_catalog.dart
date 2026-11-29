import 'package:material_ui/material_ui.dart';
import 'package:billing_domain/billing_domain.dart';

import 'email_templates.dart';
import 'message_template.dart';
import 'message_template_preview.dart';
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
      builder: (_) => _TemplateEditor(kind: widget.kind, initial: existing),
    );
    if (mounted && template != null) {
      await _change(() => workspace.saveTemplate(template));
    }
  }

  Future<void> _delete(DocumentTemplate template) async {
    final workspace = widget.workspace;
    if (workspace == null || _busy || isDefaultTemplate(template.id)) return;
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
    title: Row(
      children: [
        Expanded(child: UiText(widget.title)),
        if (_supportsMessages(widget.kind)) const _TemplateHelpButton(),
      ],
    ),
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
                            if (!isDefaultTemplate(template.id))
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

bool _supportsMessages(TemplateKind kind) =>
    kind == TemplateKind.email || kind == TemplateKind.whatsapp;

class _TemplateHelpButton extends StatelessWidget {
  const _TemplateHelpButton();

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.help_outline),
    tooltip: uiWords(context, 'Ayuda de plantillas'),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Ayuda de plantillas'),
        scrollable: true,
        content: SizedBox(
          width: 580,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const UiText(
                r'Constantes · Insertan texto o representan una condición. Empiezan con $.',
              ),
              const UiText(
                r'Funciones · Transforman o eligen texto. Se escriben como $(funcion(texto)) y se pueden anidar.',
              ),
              const SizedBox(height: 20),
              const UiText('Ejemplo'),
              const SizedBox(height: 6),
              _TemplateHelpExample(),
              const SizedBox(height: 20),
              const _TemplateHelpTable('Constantes', [
                (r'$NOMBRE', 'Nombres del cliente.'),
                (r'$APELLIDO', 'Apellidos del cliente.'),
                (
                  r'$RAZONSOCIAL',
                  'Razón social completa de una persona jurídica.',
                ),
                (
                  r'$TITULACION',
                  'Título del cliente, como Dra. Puede quedar vacío.',
                ),
                (
                  r'$SALUDO',
                  'Saludo según la hora local del cliente. Usa la hora argentina si no hay zona horaria.',
                ),
                (
                  r'$FISICA',
                  'El padrón identifica al cliente como persona física.',
                ),
                (
                  r'$JURIDICA',
                  'El padrón identifica al cliente como persona jurídica.',
                ),
                (
                  r'$DESCONOCIDA',
                  'La ficha todavía no tiene un tipo informado por el padrón.',
                ),
              ]),
              const SizedBox(height: 16),
              const _TemplateHelpTable('Funciones', [
                (r'$(uppercase(texto))', 'Convierte el texto a mayúsculas.'),
                (r'$(lowercase(texto))', 'Convierte el texto a minúsculas.'),
                (
                  r'$(capitalize(texto))',
                  'Pone en mayúscula la inicial de cada palabra y en minúscula el resto.',
                ),
                (
                  r'$(trim(texto))',
                  'Quita los espacios al principio y al final.',
                ),
                (
                  r'$(genderize(texto))',
                  'Adapta tratamientos frecuentes al género. Podés escribir dos variantes separadas por |. Si el género está vacío, se usa la primera variante o se conserva el texto cuando hay una sola.',
                ),
                (
                  r'$(if(condición | sí | no))',
                  'Elige la primera alternativa si la condición es verdadera. Si es falsa, elige la segunda.',
                ),
              ]),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cerrar'),
          ),
        ],
      ),
    ),
  );
}

class _TemplateHelpExample extends StatelessWidget {
  static const _template =
      r'Factura para $(if($JURIDICA | $(uppercase($RAZONSOCIAL)) | $(trim($TITULACION $(capitalize($NOMBRE $APELLIDO)))))).';

  @override
  Widget build(BuildContext context) {
    const client = Client(
      id: 'help-example',
      name: 'ANA MARÍA GARCÍA LÓPEZ',
      firstName: 'ANA MARÍA',
      lastName: 'GARCÍA LÓPEZ',
      title: 'Dra.',
      personType: ClientPersonType.individual,
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SelectableText(
              _template,
              style: TextStyle(fontFamily: 'monospace'),
            ),
            const SizedBox(height: 12),
            const UiText('Resultado para Ana María García López'),
            SelectableText(renderInvoiceEmail(_template, client)),
          ],
        ),
      ),
    );
  }
}

class _TemplateHelpTable extends StatelessWidget {
  const _TemplateHelpTable(this.title, this.rows);
  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiText(title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        Table(
          columnWidths: const {
            0: FractionColumnWidth(0.46),
            1: FlexColumnWidth(),
          },
          border: TableBorder(
            horizontalInside: BorderSide(
              color: theme.colorScheme.outlineVariant,
            ),
          ),
          children: [
            for (final (syntax, description) in rows)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 6,
                    ),
                    child: SelectableText(
                      syntax,
                      style: const TextStyle(fontFamily: 'monospace'),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 6,
                    ),
                    child: UiText(description),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({required this.kind, required this.initial});

  final TemplateKind kind;
  final DocumentTemplate? initial;

  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  final _form = GlobalKey<FormState>();
  late String _alias = widget.initial?.label ?? '';
  late final _subject = _TemplateTextController(
    _editorText(widget.initial?.subject ?? ''),
  );
  late final _body = _TemplateTextController(
    _editorText(widget.initial?.body ?? ''),
  );

  String _editorText(String text) => _supportsMessages(widget.kind)
      ? normalizeMessageTemplateConstants(text)
      : text;

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _review() async {
    final form = _form.currentState!;
    if (!form.validate()) return;
    form.save();
    final template = (
      id: widget.initial?.id ?? '',
      kind: widget.kind,
      label: _alias,
      subject: _editorText(_subject.text.trim()),
      body: _editorText(_body.text.trim()),
    );
    if (_supportsMessages(widget.kind)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _MessageTemplateReview(template: template),
      );
      if (!mounted || confirmed != true) return;
    }
    Navigator.pop(context, template);
  }

  @override
  Widget build(BuildContext context) {
    String? requiredText(String? value) => value?.trim().isNotEmpty == true
        ? null
        : uiWords(context, 'Completá este campo.');
    String? messageText(String? value) {
      final error = requiredText(value);
      if (error != null) return error;
      return _supportsMessages(widget.kind) && hasInvalidMessageFunction(value!)
          ? uiWords(
              context,
              'Revisá la sintaxis de las funciones y sus paréntesis.',
            )
          : null;
    }

    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: UiText(
              widget.initial == null ? 'Nueva plantilla' : 'Editar plantilla',
            ),
          ),
          if (_supportsMessages(widget.kind)) const _TemplateHelpButton(),
        ],
      ),
      scrollable: true,
      content: SizedBox(
        width: 500,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: _alias,
                decoration: const InputDecoration(label: UiText('Alias')),
                maxLength: 80,
                validator: requiredText,
                onSaved: (value) => _alias = value!.trim(),
              ),
              if (widget.kind == TemplateKind.email)
                TextFormField(
                  controller: _subject,
                  decoration: const InputDecoration(label: UiText('Asunto')),
                  maxLength: 150,
                  validator: messageText,
                ),
              TextFormField(
                controller: _body,
                decoration: const InputDecoration(
                  label: UiText('Texto de la plantilla'),
                ),
                minLines: 4,
                maxLines: 8,
                maxLength: 5000,
                validator: messageText,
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
          onPressed: _review,
          child: UiText(
            _supportsMessages(widget.kind) ? 'Vista previa' : 'Guardar',
          ),
        ),
      ],
    );
  }
}

class _MessageTemplateReview extends StatefulWidget {
  const _MessageTemplateReview({required this.template});
  final DocumentTemplate template;

  @override
  State<_MessageTemplateReview> createState() => _MessageTemplateReviewState();
}

class _MessageTemplateReviewState extends State<_MessageTemplateReview> {
  ClientGender? _gender = ClientGender.feminine;
  ClientPersonType? _personType = ClientPersonType.individual;

  @override
  Widget build(BuildContext context) {
    final (first, title) = switch (_gender) {
      ClientGender.feminine => ('Ana María', 'Dra.'),
      ClientGender.masculine => ('Juan Martín', 'Dr.'),
      null => ('Alex', ''),
    };
    final company = _personType == ClientPersonType.company;
    final sample = Client(
      id: 'template-example',
      name: company ? 'Estudio García y Asociados SRL' : '$first García López',
      firstName: company ? null : first,
      lastName: company ? null : 'García López',
      personType: _personType,
      gender: company ? null : _gender,
      title: company ? null : title,
    );
    return AlertDialog(
      title: const UiText('Vista previa de plantilla'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _personType?.name ?? '',
              decoration: const InputDecoration(
                label: UiText('Tipo de persona'),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'individual',
                  child: UiText('Persona física'),
                ),
                DropdownMenuItem(
                  value: 'company',
                  child: UiText('Persona jurídica'),
                ),
                DropdownMenuItem(value: '', child: UiText('Sin consultar')),
              ],
              onChanged: (value) => setState(
                () => _personType = ClientPersonType.values
                    .where((type) => type.name == value)
                    .firstOrNull,
              ),
            ),
            if (!company)
              DropdownButtonFormField<String>(
                initialValue: _gender?.name ?? '',
                decoration: const InputDecoration(
                  label: UiText('Género del ejemplo'),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'feminine',
                    child: UiText('Femenino'),
                  ),
                  DropdownMenuItem(
                    value: 'masculine',
                    child: UiText('Masculino'),
                  ),
                  DropdownMenuItem(value: '', child: UiText('Sin especificar')),
                ],
                onChanged: (value) => setState(
                  () => _gender = ClientGender.values
                      .where((gender) => gender.name == value)
                      .firstOrNull,
                ),
              ),
            const SizedBox(height: 12),
            renderMessagePreview(widget.template, sample),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('Volver'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const UiText('Guardar'),
        ),
      ],
    );
  }
}

class _TemplateTextController extends TextEditingController {
  _TemplateTextController(String text) : super(text: text);

  static final _tokens = RegExp(
    [
      r'\{\{(?:' +
          legacyMessagePlaceholders.join('|') +
          r')(?![a-z_])(?:\}\})?',
      r'\$\((?:' +
          legacyDollarMessagePlaceholders.join('|') +
          r')(?![a-z_])\)?',
      r'(\$\((?:' + messageTemplateFunctions.join('|') + r')(?=\(|$)\(?)',
      '(${messageTemplateConstants.map(RegExp.escape).join('|')})(?![A-Za-z_0-9])',
    ].join('|'),
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (withComposing &&
        value.isComposingRangeValid &&
        !value.composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: true,
      );
    }
    final colors = Theme.of(context).colorScheme;
    final children = <TextSpan>[];
    var offset = 0;
    for (final match in _tokens.allMatches(text)) {
      children.add(TextSpan(text: text.substring(offset, match.start)));
      final token = match[0]!;
      children.add(
        TextSpan(
          text: token,
          style: TextStyle(
            color: match[1] != null
                ? colors.tertiary
                : match[2] != null
                ? colors.secondary
                : colors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      offset = match.end;
    }
    children.add(TextSpan(text: text.substring(offset)));
    return TextSpan(style: style, children: children);
  }
}
