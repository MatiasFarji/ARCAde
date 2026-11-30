import 'dart:convert';

import 'package:arca_client/arca_client.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'email_templates.dart';
import 'invoice_export.dart';
import 'invoice_index.dart';
import 'ui_words.dart';
import 'workspace.dart';

class InvoiceExportCatalog extends StatefulWidget {
  const InvoiceExportCatalog({
    super.key,
    required this.workspace,
    required this.cachedTemplates,
    required this.invoices,
    required this.onChanged,
  });

  final TemplateWorkspace? workspace;
  final Future<List<DocumentTemplate>>? cachedTemplates;
  final Future<InvoiceIndex>? invoices;
  final VoidCallback onChanged;

  @override
  State<InvoiceExportCatalog> createState() => _InvoiceExportCatalogState();
}

class _InvoiceExportCatalogState extends State<InvoiceExportCatalog> {
  late Future<List<DocumentTemplate>> _saved = _read();
  bool _busy = false;
  String? _error;

  Future<List<DocumentTemplate>> _read() async =>
      await (widget.cachedTemplates ?? widget.workspace?.templates()) ?? [];

  Future<void> _save(DocumentTemplate template) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace!.saveTemplate(template);
      if (!mounted) return;
      setState(() => _saved = _read());
      widget.onChanged();
    } on WorkspaceFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo guardar la plantilla.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(
    InvoiceExportFormat format, [
    DocumentTemplate? old,
  ]) async {
    final template = await showDialog<DocumentTemplate>(
      context: context,
      builder: (_) => _ExportTemplateEditor(
        format: format,
        initial: old,
        invoices: widget.invoices,
      ),
    );
    if (mounted && template != null) await _save(template);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const UiText('Exportar'),
    scrollable: true,
    content: SizedBox(
      width: 500,
      child: FutureBuilder<List<DocumentTemplate>>(
        future: _saved,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const UiText('No se pudieron cargar las plantillas.');
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final saved = snapshot.requireData;
          final canEdit = widget.workspace != null && !_busy;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error case final error?) UiText(error),
              for (final format in InvoiceExportFormat.textFormats) ...[
                Text(
                  format.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final template in invoiceExportTemplates(format, saved))
                  ListTile(
                    title: Text(template.label),
                    subtitle:
                        template.id ==
                            activeInvoiceExportTemplate(format, saved).id
                        ? const UiText('Predeterminada')
                        : null,
                    trailing: Wrap(
                      children: [
                        if (template.id != defaultTemplateId(format.kind!))
                          IconButton(
                            icon: const Icon(Icons.edit_outlined),
                            tooltip: uiWords(context, 'Editar plantilla'),
                            onPressed: canEdit
                                ? () => _edit(format, template)
                                : null,
                          ),
                        if (template.id !=
                            activeInvoiceExportTemplate(format, saved).id)
                          IconButton(
                            icon: const Icon(Icons.star_outline),
                            tooltip: uiWords(
                              context,
                              'Usar como predeterminada',
                            ),
                            onPressed: canEdit
                                ? () => _save((
                                    id: defaultTemplateId(format.kind!)!,
                                    kind: format.kind!,
                                    label: 'Default',
                                    subject: template.id,
                                    body: const InvoiceExportTemplate()
                                        .encode(),
                                  ))
                                : null,
                          ),
                      ],
                    ),
                  ),
                if (widget.workspace != null)
                  TextButton.icon(
                    onPressed: canEdit ? () => _edit(format) : null,
                    icon: const Icon(Icons.add),
                    label: const UiText('Nueva plantilla'),
                  ),
                const Divider(),
              ],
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
    ],
  );
}

class _ExportTemplateEditor extends StatefulWidget {
  const _ExportTemplateEditor({
    required this.format,
    required this.initial,
    required this.invoices,
  });

  final InvoiceExportFormat format;
  final DocumentTemplate? initial;
  final Future<InvoiceIndex>? invoices;

  @override
  State<_ExportTemplateEditor> createState() => _ExportTemplateEditorState();
}

class _ExportTemplateEditorState extends State<_ExportTemplateEditor> {
  final _form = GlobalKey<FormState>();
  late String _label = widget.initial?.label ?? '';
  late final _configuration =
      InvoiceExportTemplate.decode(widget.initial?.body ?? '') ??
      const InvoiceExportTemplate();
  late bool _headers = _configuration.headers;
  late final _excludedKeys = {..._configuration.excludedKeys};
  late final _names = {
    for (final key in invoiceExportKeys) key: _configuration.name(key),
  };
  String? _error;
  bool _previewing = false;

  Future<void> _preview() async {
    final form = _form.currentState!;
    if (!form.validate()) return;
    form.save();
    final configuration = InvoiceExportTemplate(
      headers: _headers,
      names: Map.of(_names),
      excludedKeys: Set.of(_excludedKeys),
    );
    if (configuration.includedKeys.isEmpty) {
      setState(() => _error = 'Seleccioná al menos un campo.');
      return;
    }
    if (!configuration.validFor(widget.format)) {
      setState(
        () => _error = widget.format == InvoiceExportFormat.xml
            ? 'Usá nombres XML válidos y distintos para las etiquetas.'
            : 'Usá nombres distintos para cada campo.',
      );
      return;
    }
    setState(() {
      _error = null;
      _previewing = true;
    });
    try {
      final index = await widget.invoices;
      final page = await index?.page(InvoiceFilter(sort: InvoiceSort.date));
      if (!mounted) return;
      final invoice = page?.invoices.firstOrNull;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            '${uiWords(context, 'Vista previa de exportación')} · ${widget.format.label}',
          ),
          scrollable: true,
          content: SizedBox(
            width: 500,
            child: invoice == null
                ? const UiText(
                    'Todavía no hay comprobantes para la vista previa.',
                  )
                : _ExportPreview(
                    format: widget.format,
                    template: configuration,
                    invoice: invoice,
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
        ),
      );
      if (mounted && confirmed == true) {
        Navigator.pop(context, (
          id: widget.initial?.id ?? '',
          kind: widget.format.kind!,
          label: _label,
          subject: '',
          body: configuration.encode(),
        ));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error = 'No se pudo cargar el comprobante para la vista previa.',
        );
      }
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      '${uiWords(context, widget.initial == null ? 'Nueva plantilla' : 'Editar plantilla')} · ${widget.format.label}',
    ),
    scrollable: true,
    content: SizedBox(
      width: 500,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            TextFormField(
              initialValue: _label,
              maxLength: 80,
              decoration: const InputDecoration(label: UiText('Alias')),
              validator: (value) => (value ?? '').trim().isEmpty
                  ? uiWords(context, 'Completá este campo.')
                  : null,
              onSaved: (value) => _label = value!.trim(),
            ),
            if (widget.format == InvoiceExportFormat.csv)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const UiText('Incluir cabeceras'),
                value: _headers,
                onChanged: (value) => setState(() => _headers = value!),
              ),
            for (final key in invoiceExportKeys)
              Row(
                spacing: 12,
                children: [
                  Checkbox(
                    key: ValueKey('export-field-$key'),
                    semanticLabel: '${uiWords(context, 'Incluir campo')} $key',
                    value: !_excludedKeys.contains(key),
                    onChanged: _previewing
                        ? null
                        : (included) => setState(() {
                            if (included == true) {
                              _excludedKeys.remove(key);
                            } else {
                              _excludedKeys.add(key);
                            }
                          }),
                  ),
                  Expanded(
                    child: TextFormField(
                      initialValue: _names[key],
                      enabled: !_previewing && !_excludedKeys.contains(key),
                      decoration: InputDecoration(
                        labelText: key,
                        counterText: '',
                      ),
                      maxLength: 80,
                      onSaved: (value) => _names[key] = value!.trim(),
                    ),
                  ),
                ],
              ),
            if (_error case final error?) UiText(error),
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
        onPressed: _previewing ? null : _preview,
        child: const UiText('Vista previa'),
      ),
    ],
  );
}

class _ExportPreview extends StatelessWidget {
  const _ExportPreview({
    required this.format,
    required this.template,
    required this.invoice,
  });

  final InvoiceExportFormat format;
  final InvoiceExportTemplate template;
  final IssuedInvoice invoice;

  List<TextSpan> _highlight(String code, RegExp syntax, ColorScheme colors) {
    final spans = <TextSpan>[];
    var offset = 0;
    for (final match in syntax.allMatches(code)) {
      spans.add(TextSpan(text: code.substring(offset, match.start)));
      final isKey =
          format == InvoiceExportFormat.xml ||
          (match.end < code.length && code[match.end] == ':');
      spans.add(
        TextSpan(
          text: match[0],
          style: TextStyle(
            color: isKey ? colors.primary : colors.tertiary,
            fontWeight: isKey ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      );
      offset = match.end;
    }
    spans.add(TextSpan(text: code.substring(offset)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fields = template.fields(invoice);
    final code = format == InvoiceExportFormat.json
        ? const JsonEncoder.withIndent('  ').convert([fields])
        : format == InvoiceExportFormat.xml
        ? invoiceExportText(format, template, [invoice]).join().trimRight()
        : null;
    final syntax = format == InvoiceExportFormat.xml
        ? RegExp(r'<[^>]+>')
        : RegExp(r'"(?:[^"\\]|\\.)*"');
    final codeStyle = TextStyle(
      fontFamily: 'monospace',
      height: 1.55,
      color: colors.onSurface,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          invoice.formattedNumber,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: code == null
              ? _CsvPreviewScroll(
                  child: Table(
                    defaultColumnWidth: const IntrinsicColumnWidth(),
                    border: TableBorder.symmetric(
                      inside: BorderSide(color: colors.outlineVariant),
                    ),
                    children: [
                      if (template.headers)
                        TableRow(
                          decoration: BoxDecoration(
                            color: colors.secondaryContainer,
                          ),
                          children: [
                            for (final key in fields.keys)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  key,
                                  style: TextStyle(
                                    color: colors.onSecondaryContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      TableRow(
                        children: [
                          for (final value in fields.values)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: SelectableText(value),
                            ),
                        ],
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText.rich(
                      TextSpan(
                        style: codeStyle,
                        children: _highlight(code, syntax, colors),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _CsvPreviewScroll extends StatefulWidget {
  const _CsvPreviewScroll({required this.child});

  final Widget child;

  @override
  State<_CsvPreviewScroll> createState() => _CsvPreviewScrollState();
}

class _CsvPreviewScrollState extends State<_CsvPreviewScroll> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return Scrollbar(
      controller: _controller,
      thumbVisibility: true,
      interactive: true,
      scrollbarOrientation: ScrollbarOrientation.bottom,
      child: ScrollConfiguration(
        behavior: behavior.copyWith(
          scrollbars: false,
          dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
        ),
        child: SingleChildScrollView(
          key: const ValueKey('csv-preview-scroll'),
          controller: _controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 12),
          child: widget.child,
        ),
      ),
    );
  }
}

Future<void> showInvoiceClipboardParts(
  BuildContext context,
  List<String> parts,
) => showDialog<void>(
  context: context,
  builder: (_) => AlertDialog(
    title: const UiText('Copiar al portapapeles'),
    content: SizedBox(
      width: 440,
      height: parts.length > 5 ? 320 : 56.0 * parts.length + 64,
      child: Column(
        children: [
          if (parts.length > 1)
            const UiText('Pegá las partes en orden, sin agregar separadores.'),
          Expanded(
            child: ListView.builder(
              itemCount: parts.length,
              itemBuilder: (context, index) => ListTile(
                title: UiText(
                  parts.length == 1 ? 'Copiar' : 'Copiar parte ${index + 1}',
                ),
                leading: const Icon(Icons.copy_outlined),
                onTap: () async {
                  try {
                    await Clipboard.setData(ClipboardData(text: parts[index]));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: UiText('Copiado al portapapeles.'),
                      ),
                    );
                  } catch (_) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: UiText('No se pudo copiar al portapapeles.'),
                      ),
                    );
                  }
                },
              ),
            ),
          ),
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
);
