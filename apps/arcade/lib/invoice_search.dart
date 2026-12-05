import 'dart:async';

import 'package:arca_client/arca_client.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';

import 'invoice_index.dart';
import 'invoice_export.dart';
import 'record_card.dart';
import 'workspace.dart';

typedef _ExportInvoices = Future<void> Function(
  InvoiceExportFormat format,
  InvoiceExportDestination destination,
  List<IssuedInvoice> invoices,
);

class InvoiceSearch extends StatelessWidget {
  const InvoiceSearch({
    super.key,
    required this.invoices,
    required this.onRefresh,
    this.onPdf,
    this.onEmail,
    this.onWhatsApp,
    this.canSendEmail,
    this.canSendWhatsApp,
    this.whatsappKey,
    this.selectionKey,
    this.confirmationKey,
    this.onSelectionChanged,
    this.exportKey,
    this.onExport,
    this.canExportPdf = false,
    this.exporting = false,
    this.onCreditNote,
    this.credits,
  });

  final Future<InvoiceIndex>? invoices;
  final VoidCallback? onRefresh;
  final ValueChanged<IssuedInvoice>? onPdf;
  final Future<void> Function(List<IssuedInvoice>)? onEmail;
  final Future<void> Function(List<IssuedInvoice>)? onWhatsApp;
  final Future<bool> Function(IssuedInvoice)? canSendEmail;
  final Future<bool> Function(IssuedInvoice)? canSendWhatsApp;
  final _ExportInvoices? onExport;
  final Key? whatsappKey;
  final Key? selectionKey;
  final Key? confirmationKey;
  final ValueChanged<InvoiceSelection?>? onSelectionChanged;
  final Key? exportKey;
  final bool canExportPdf;
  final bool exporting;
  final ValueChanged<IssuedInvoice>? onCreditNote;
  final Future<CreditBalanceSnapshot>? credits;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (invoices == null)
        Center(child: _refreshButton())
      else
        FutureBuilder<InvoiceIndex>(
          future: invoices,
          builder: (context, snapshot) {
            final refreshing = snapshot.connectionState != ConnectionState.done;
            if (refreshing && !snapshot.hasData) {
              return const LinearProgressIndicator();
            }
            if (!refreshing && snapshot.hasError) {
              final error = snapshot.error;
              return Column(
                children: [
                  _refreshButton(),
                  UiText(
                    error is WorkspaceFailure
                        ? error.message
                        : 'No se pudieron descargar los comprobantes.',
                    textAlign: TextAlign.center,
                  ),
                ],
              );
            }
            final index = snapshot.requireData;
            return _InvoicePages(
              index: index,
              refreshing: refreshing,
              refreshButton: _refreshButton(),
              onPdf: onPdf,
              onEmail: onEmail,
              onWhatsApp: onWhatsApp,
              canSendEmail: canSendEmail,
              canSendWhatsApp: canSendWhatsApp,
              whatsappKey: whatsappKey,
              selectionKey: selectionKey,
              confirmationKey: confirmationKey,
              onSelectionChanged: onSelectionChanged,
              exportKey: exportKey,
              onExport: onExport,
              canExportPdf: canExportPdf,
              exporting: exporting,
              onCreditNote: onCreditNote,
              credits: credits,
            );
          },
        ),
    ],
  );
  Widget _refreshButton() => TextButton.icon(
    onPressed: onRefresh,
    icon: const Icon(Icons.refresh),
    label: const UiText('Actualizar facturas'),
  );
}

class _InvoicePages extends StatefulWidget {
  const _InvoicePages({
    super.key,
    required this.index,
    required this.refreshing,
    required this.refreshButton,
    this.onPdf,
    this.onEmail,
    this.onWhatsApp,
    this.canSendEmail,
    this.canSendWhatsApp,
    this.whatsappKey,
    this.selectionKey,
    this.confirmationKey,
    this.onSelectionChanged,
    this.exportKey,
    this.onExport,
    this.canExportPdf = false,
    this.exporting = false,
    this.onCreditNote,
    this.credits,
  });

  final InvoiceIndex index;
  final bool refreshing;
  final Widget refreshButton;
  final ValueChanged<IssuedInvoice>? onPdf;
  final Future<void> Function(List<IssuedInvoice>)? onEmail;
  final Future<void> Function(List<IssuedInvoice>)? onWhatsApp;
  final Future<bool> Function(IssuedInvoice)? canSendEmail;
  final Future<bool> Function(IssuedInvoice)? canSendWhatsApp;
  final _ExportInvoices? onExport;
  final Key? whatsappKey;
  final Key? selectionKey;
  final Key? confirmationKey;
  final ValueChanged<InvoiceSelection?>? onSelectionChanged;
  final Key? exportKey;
  final bool canExportPdf;
  final bool exporting;
  final ValueChanged<IssuedInvoice>? onCreditNote;
  final Future<CreditBalanceSnapshot>? credits;

  @override
  State<_InvoicePages> createState() => _InvoicePagesState();
}

enum _SendVia { email, whatsapp, export }

typedef InvoiceSelection = ({bool exporting, bool ready});

class _InvoicePagesState extends State<_InvoicePages> {
  final _cursors = [0];
  final _query = TextEditingController();
  var _sort = InvoiceSort.number;
  bool _ascending = false;
  bool _showSort = false;
  var _filter = InvoiceFilter();
  _SendVia? _sendVia;
  InvoiceExportFormat? _exportFormat;
  var _exportDestination = InvoiceExportDestination.file;
  final _sendSelection = <String, IssuedInvoice>{};
  Object? _selectionRequest;
  bool _allMatchesSelected = false;

  bool get _selectionBusy =>
      _selectionRequest != null || (_debounce?.isActive ?? false);

  bool _hasFiscalPdf(IssuedInvoice invoice) =>
      !invoice.simulated &&
      const {1, 3, 6, 8, 11, 13}.contains(invoice.id.documentType);

  bool _canSelect(IssuedInvoice invoice, Set<String>? eligible) =>
      (_sendVia == _SendVia.export &&
          _exportFormat != InvoiceExportFormat.pdf) ||
      (_hasFiscalPdf(invoice) && (eligible?.contains(invoice.key) ?? true));

  Future<bool> Function(IssuedInvoice)? get _deliveryCheck =>
      switch (_sendVia) {
        _SendVia.email => widget.canSendEmail,
        _SendVia.whatsapp => widget.canSendWhatsApp,
        _ => null,
      };

  Future<Set<String>?> _eligibleRecipients(
    InvoicePage page,
    Future<bool> Function(IssuedInvoice)? check,
  ) async {
    if (check == null) return null;
    final keys = await Future.wait([
      for (final invoice in page.invoices.where(_hasFiscalPdf))
        check(invoice).then((eligible) => eligible ? invoice.key : null),
    ]);
    return keys.nonNulls.toSet();
  }

  bool _actionAvailable(_SendVia via) => switch (via) {
    _SendVia.email => widget.onEmail != null,
    _SendVia.whatsapp => widget.onWhatsApp != null,
    _SendVia.export =>
      widget.onExport != null &&
          (_exportFormat != InvoiceExportFormat.pdf || widget.canExportPdf),
  };

  Future<void> _confirmSend() async {
    final via = _sendVia;
    final format = _exportFormat;
    if (via == null || _sendSelection.isEmpty || _selectionBusy) return;
    final selected = _sendSelection.values.toList();
    final exportDestination = _exportDestination;
    _cancelSelection();
    switch (via) {
      case _SendVia.email:
        await widget.onEmail?.call(selected);
      case _SendVia.whatsapp:
        await widget.onWhatsApp?.call(selected);
      case _SendVia.export:
        await widget.onExport?.call(format!, exportDestination, selected);
    }
  }

  Future<void> _selectExport(InvoiceExportFormat format) async {
    final destination = format == InvoiceExportFormat.pdf
        ? InvoiceExportDestination.file
        : await showDialog<InvoiceExportDestination>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(format.label),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const UiText('Cancelar'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(
                    context,
                    InvoiceExportDestination.clipboard,
                  ),
                  child: const UiText('Copiar al portapapeles'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(context, InvoiceExportDestination.file),
                  child: const UiText('Exportar como archivo'),
                ),
              ],
            ),
          );
    if (!mounted || destination == null) return;
    setState(() {
      _clearSendSelection();
      _sendVia = _SendVia.export;
      _exportFormat = format;
      _exportDestination = destination;
      _page = _pageWithRecipients();
    });
  }

  void _cancelSelection() {
    setState(() {
      _clearSendSelection();
      _page = _pageWithRecipients();
    });
  }

  void _clearSendSelection() {
    _sendVia = null;
    _exportFormat = null;
    _resetSelectedInvoices();
  }

  void _resetSelectedInvoices() {
    _sendSelection.clear();
    _selectionRequest = null;
    _allMatchesSelected = false;
  }

  void _selectInvoices(Iterable<IssuedInvoice> invoices, bool selected) {
    setState(() {
      _allMatchesSelected = false;
      for (final invoice in invoices) {
        if (selected) {
          _sendSelection[invoice.key] = invoice;
        } else {
          _sendSelection.remove(invoice.key);
        }
      }
    });
  }

  Widget? _invoiceSelectionButton(
    IssuedInvoice invoice,
    Set<String>? eligible,
  ) {
    if (_sendVia == null || !_canSelect(invoice, null)) return null;
    if (!_canSelect(invoice, eligible)) {
      final colors = Theme.of(context).colorScheme;
      return Tooltip(
        message: uiWords(
          context,
          _sendVia == _SendVia.email
              ? 'Cliente sin correo válido'
              : 'Cliente sin teléfono válido',
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.errorContainer,
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(Icons.remove, size: 16, color: colors.onErrorContainer),
          ),
        ),
      );
    }
    return Checkbox(
      value: _sendSelection.containsKey(invoice.key),
      onChanged: _selectionBusy
          ? null
          : (value) => _selectInvoices([invoice], value == true),
    );
  }

  Future<void> _selectAllMatches(
    InvoicePage visiblePage,
    Set<String>? visibleEligible,
  ) async {
    final request = Object();
    final index = widget.index;
    final filter = _filter;
    final visibleCursor = _cursors.last;
    final check = _deliveryCheck;
    setState(() => _selectionRequest = request);
    final matches = <String, IssuedInvoice>{};
    try {
      int? cursor = 0;
      while (cursor != null) {
        final page = cursor == visibleCursor
            ? visiblePage
            : await index.page(filter, cursor: cursor);
        if (!mounted || _selectionRequest != request) return;
        final eligible = cursor == visibleCursor
            ? visibleEligible
            : await _eligibleRecipients(page, check);
        if (!mounted || _selectionRequest != request) return;
        for (final invoice in page.invoices.where(
          (row) => _canSelect(row, eligible),
        )) {
          matches[invoice.key] = invoice;
        }
        cursor = page.nextCursor;
      }
      setState(() {
        _sendSelection
          ..clear()
          ..addAll(matches);
        _allMatchesSelected = true;
        _selectionRequest = null;
      });
    } on Object {
      if (!mounted || _selectionRequest != request) return;
      setState(() => _selectionRequest = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: UiText('No se pudieron seleccionar todos los comprobantes.'),
        ),
      );
    }
  }

  Timer? _debounce;
  late Future<InvoicePage> _invoicePage = widget.index.page(_filter);
  late Future<({InvoicePage page, Set<String>? eligible})> _page =
      _pageWithRecipients();

  Future<({InvoicePage page, Set<String>? eligible})>
  _pageWithRecipients() async {
    final check = _deliveryCheck;
    final page = await _invoicePage;
    return (page: page, eligible: await _eligibleRecipients(page, check));
  }

  @override
  void didUpdateWidget(covariant _InvoicePages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sendVia case final via? when !_actionAvailable(via)) {
      _clearSendSelection();
      if (identical(oldWidget.index, widget.index)) {
        _page = _pageWithRecipients();
      }
    }
    if (identical(oldWidget.index, widget.index)) return;
    _resetSelectedInvoices();
    _cursors
      ..clear()
      ..add(0);
    _invoicePage = widget.index.page(_filter);
    _page = _pageWithRecipients();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _filterChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _applyFilters);
    if (_sendVia != null) setState(_resetSelectedInvoices);
  }

  void _applyFilters() {
    _debounce?.cancel();
    _resetSelectedInvoices();
    _cursors
      ..clear()
      ..add(0);
    _filter = InvoiceFilter(
      query: _query.text,
      sort: _sort == InvoiceSort.number && !_ascending ? null : _sort,
      ascending: _ascending,
    );
    _loadPage();
  }

  void _loadPage() {
    setState(() {
      _invoicePage = widget.index.page(_filter, cursor: _cursors.last);
      _page = _pageWithRecipients();
      unawaited(_page.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    });
  }

  Widget _sendButton(_SendVia via, String label, Widget icon) => IconButton(
    tooltip: uiWords(context, label),
    icon: icon,
    style: _actionStyle(selected: _sendVia == via),
    isSelected: _sendVia == via,
    onPressed: _sendVia == via
        ? null
        : () {
            setState(() {
              _clearSendSelection();
              _sendVia = via;
              _page = _pageWithRecipients();
            });
          },
  );

  ButtonStyle _actionStyle({bool selected = false}) {
    final colors = Theme.of(context).colorScheme;
    return IconButton.styleFrom(
      foregroundColor: colors.onPrimary,
      backgroundColor: selected ? colors.secondary : colors.primary,
      disabledForegroundColor: selected ? colors.onSecondary : null,
      disabledBackgroundColor: selected ? colors.secondary : null,
      iconSize: 20,
    );
  }

  InvoiceSelection? _reportedSelection;

  bool get _guidedSelection =>
      _sendVia == _SendVia.whatsapp || _sendVia == _SendVia.export;

  void _reportSelection() {
    final selection = _guidedSelection
        ? (
            exporting: _sendVia == _SendVia.export,
            ready: _sendSelection.isNotEmpty,
          )
        : null;
    if (selection == _reportedSelection) return;
    _reportedSelection = selection;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reportedSelection == selection) {
        widget.onSelectionChanged?.call(selection);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _reportSelection();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.index.offline)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: UiText(
              'Sin conexión a Google. Consultando la última copia local.',
            ),
          ),
        Center(child: widget.refreshButton),
        if (widget.refreshing || widget.exporting)
          const LinearProgressIndicator(),
        TextField(
          controller: _query,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            label: const UiText('Buscar por número, cliente o CUIT/CUIL'),
            labelStyle: Theme.of(context).textTheme.bodySmall,
          ),
          onChanged: _filterChanged,
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            if (widget.onWhatsApp != null)
              KeyedSubtree(
                key: widget.whatsappKey,
                child: _sendButton(
                  _SendVia.whatsapp,
                  'Enviar comprobantes por WhatsApp',
                  // Monochrome WhatsApp mark from Simple Icons.
                  const ImageIcon(AssetImage('assets/whatsapp/logo.png')),
                ),
              ),
            if (widget.onExport != null)
              PopupMenuButton<InvoiceExportFormat>(
                key: widget.exportKey,
                tooltip: uiWords(context, 'Exportar comprobantes'),
                icon: const Icon(Icons.download_outlined),
                style: _actionStyle(),
                enabled: !widget.exporting,
                onSelected: _selectExport,
                itemBuilder: (context) => [
                  for (final format in InvoiceExportFormat.values)
                    PopupMenuItem(
                      value: format,
                      enabled:
                          format != InvoiceExportFormat.pdf ||
                          widget.canExportPdf,
                      child: Text(format.label),
                    ),
                ],
              ),
            if (widget.onEmail != null)
              _sendButton(
                _SendVia.email,
                'Enviar comprobantes por email',
                const Icon(Icons.email_outlined),
              ),
            IconButton(
              tooltip: uiWords(context, 'Ordenar comprobantes'),
              isSelected: _showSort,
              style: _actionStyle(selected: _showSort),
              onPressed: () => setState(() => _showSort = !_showSort),
              icon: const Icon(Icons.sort_by_alpha),
            ),
          ],
        ),
        if (_showSort) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<InvoiceSort>(
                  key: const ValueKey('invoice-sort'),
                  isExpanded: true,
                  initialValue: _sort,
                  decoration: const InputDecoration(
                    label: UiText('Ordenar por'),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: InvoiceSort.number,
                      child: UiText('Número'),
                    ),
                    DropdownMenuItem(
                      value: InvoiceSort.date,
                      child: UiText('Fecha'),
                    ),
                    DropdownMenuItem(
                      value: InvoiceSort.amount,
                      child: UiText('Monto'),
                    ),
                    DropdownMenuItem(
                      value: InvoiceSort.name,
                      child: UiText('Nombre'),
                    ),
                    DropdownMenuItem(
                      value: InvoiceSort.taxId,
                      child: UiText('CUIT/CUIL'),
                    ),
                  ],
                  onChanged: (value) {
                    _sort = value!;
                    _applyFilters();
                  },
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 110,
                child: DropdownButtonFormField<bool>(
                  key: const ValueKey('invoice-sort-direction'),
                  isExpanded: true,
                  initialValue: _ascending,
                  decoration: const InputDecoration(),
                  items: [
                    DropdownMenuItem(
                      value: false,
                      child: Text(
                        'Z → A',
                        semanticsLabel: uiWords(context, 'Descendente'),
                      ),
                    ),
                    DropdownMenuItem(
                      value: true,
                      child: Text(
                        'A → Z',
                        semanticsLabel: uiWords(context, 'Ascendente'),
                      ),
                    ),
                  ],
                  onChanged: (value) {
                    _ascending = value!;
                    _applyFilters();
                  },
                ),
              ),
            ],
          ),
        ],
        if (_sendVia != null) ...[
          const SizedBox(height: 8),
          if (_exportFormat case final format?) Text(format.label),
          Text(
            _sendSelection.isEmpty
                ? uiWords(
                    context,
                    _sendVia == _SendVia.export
                        ? 'Seleccioná los comprobantes para exportar.'
                        : 'Seleccioná los comprobantes para enviar.',
                  )
                : '${uiWords(context, 'Comprobantes seleccionados')}: ${_sendSelection.length}',
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                key: _guidedSelection ? widget.confirmationKey : null,
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                ),
                onPressed: _sendSelection.isEmpty || _selectionBusy
                    ? null
                    : _confirmSend,
                child: const UiText('Confirmar'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHigh,
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                ),
                onPressed: _cancelSelection,
                child: const UiText('Cancelar'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        FutureBuilder<({InvoicePage page, Set<String>? eligible})>(
          future: _page,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              final error = snapshot.error;
              return UiText(
                error is WorkspaceFailure
                    ? error.message
                    : 'No se pudo leer la copia local de comprobantes.',
              );
            }
            final (:page, :eligible) = snapshot.requireData;
            final selectable = _sendVia == null
                ? const <IssuedInvoice>[]
                : page.invoices
                      .where((row) => _canSelect(row, eligible))
                      .toList();
            final selectedOnPage = selectable
                .where((invoice) => _sendSelection.containsKey(invoice.key))
                .length;
            final pageSelected =
                selectable.isNotEmpty && selectedOnPage == selectable.length;
            return FutureBuilder<CreditBalanceSnapshot>(
              future: widget.credits,
              builder: (context, creditSnapshot) => Column(
                key: _guidedSelection ? widget.selectionKey : null,
                children: [
                  if (page.invoices.isEmpty)
                    const UiText(
                      'No hay comprobantes que coincidan con la búsqueda.',
                    ),
                  if (selectable.isNotEmpty)
                    CheckboxListTile(
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const UiText(
                        'Seleccionar todos los de esta página',
                      ),
                      tristate: true,
                      value: pageSelected
                          ? true
                          : selectedOnPage == 0
                          ? false
                          : null,
                      onChanged: _selectionBusy
                          ? null
                          : (_) => _selectInvoices(selectable, !pageSelected),
                    ),
                  if (_selectionRequest != null)
                    const LinearProgressIndicator()
                  else if (pageSelected &&
                      !_allMatchesSelected &&
                      (_cursors.length > 1 || page.nextCursor != null))
                    TextButton(
                      onPressed: _selectionBusy
                          ? null
                          : () => _selectAllMatches(page, eligible),
                      child: const UiText(
                        '¿Seleccionar todos los comprobantes que coinciden con el filtro?',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final invoice in page.invoices)
                    RecordCard(
                      key: ValueKey(invoice.key),
                      child: ListTile(
                        leading: _invoiceSelectionButton(invoice, eligible),
                        title: CopyableText(
                          child: Text(invoice.formattedNumber),
                        ),
                        subtitle: CopyableText(
                          child: Text(
                            '${invoice.customer} · ${uiWords(context, _documentLabel(invoice.id.documentType))}'
                            '${invoice.simulated ? ' · ${uiWords(context, 'Simulada')}' : ''}'
                            '${_invoiceDetails(context, invoice)}',
                          ),
                        ),
                        trailing: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            CopyableText(child: Text(invoice.total.display)),
                            if (widget.onPdf != null && _hasFiscalPdf(invoice))
                              IconButton(
                                tooltip: uiWords(
                                  context,
                                  'Ver o descargar PDF',
                                ),
                                icon: const Icon(Icons.picture_as_pdf_outlined),
                                onPressed: () => widget.onPdf!(invoice),
                              ),
                            if (widget.onCreditNote != null &&
                                creditSnapshot.connectionState ==
                                    ConnectionState.done &&
                                _canCredit(invoice, creditSnapshot.data))
                              IconButton(
                                tooltip: uiWords(
                                  context,
                                  'Generar nota de crédito',
                                ),
                                icon: const Icon(
                                  Icons.assignment_return_outlined,
                                ),
                                onPressed: () => widget.onCreditNote!(invoice),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (_cursors.length > 1 || page.nextCursor != null)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                          onPressed: _cursors.length == 1
                              ? null
                              : () {
                                  _cursors.removeLast();
                                  _loadPage();
                                },
                          child: const UiText('Anterior'),
                        ),
                        UiText('Página ${_cursors.length}'),
                        TextButton(
                          onPressed: switch (page.nextCursor) {
                            final cursor? => () {
                              _cursors.add(cursor);
                              _loadPage();
                            },
                            null => null,
                          },
                          child: const UiText('Siguiente'),
                        ),
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  String _invoiceDetails(BuildContext context, IssuedInvoice invoice) {
    final date = invoice.issuedAt;
    final local = date?.toUtc().subtract(const Duration(hours: 3));
    final taxId = invoice.receiverTaxId?.trim() ?? '';
    return [
      if (local != null)
        MaterialLocalizations.of(context).formatShortDate(local),
      if (taxId.isNotEmpty) taxId,
    ].map((value) => ' · $value').join();
  }

  bool _canCredit(IssuedInvoice invoice, CreditBalanceSnapshot? snapshot) {
    if (snapshot == null ||
        invoice.simulated ||
        !snapshot.invoiceTypes.contains(invoice.id.documentType) ||
        invoice.id.issuer != snapshot.issuer) {
      return false;
    }
    final reference = (
      documentType: invoice.id.documentType,
      pointOfSale: invoice.id.pointOfSale,
      number: invoice.id.number,
    );
    final credited = snapshot.totals[reference];
    if (credited == null && snapshot.totals.containsKey(reference)) {
      return false;
    }
    return (credited ?? BigInt.zero) < invoice.total.cents;
  }
}

String _documentLabel(int type) => switch (type) {
  1 => 'Factura A',
  3 => 'Nota de crédito A',
  6 => 'Factura B',
  8 => 'Nota de crédito B',
  11 => 'Factura C',
  13 => 'Nota de crédito C',
  19 => 'Factura E',
  21 => 'Nota de crédito E',
  51 => 'Factura M',
  53 => 'Nota de crédito M',
  195 => 'Factura T',
  197 => 'Nota de crédito T',
  201 => 'Factura de Crédito Electrónica A',
  203 => 'Nota de crédito electrónica MiPyME A',
  206 => 'Factura de Crédito Electrónica B',
  208 => 'Nota de crédito electrónica MiPyME B',
  211 => 'Factura de Crédito Electrónica C',
  213 => 'Nota de crédito electrónica MiPyME C',
  _ => 'Tipo $type',
};
