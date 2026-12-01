import 'onboarding.dart';
import 'invoice_c_dialog.dart';
import 'billing_period_fields.dart';

import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';
import 'search_matching.dart';
import 'workspace.dart';
import 'billing_statistics.dart';

import 'client_lookup.dart';
import 'client_search/dateas_provider.dart';
import 'demo/demo_examples.dart';
import 'client_name_lookup.dart';
import 'client_details_dialog.dart';

class DraftEditor extends StatefulWidget {
  const DraftEditor({
    super.key,
    required this.clients,
    required this.demo,
    this.products = const [],
    this.original,
    this.prefill,
    this.padron,
    this.trace,
    this.issue,
    this.billingSetup,
    this.loadReceiver,
    this.issuePrepared,
    this.clientGroups = const [],
    this.billingStatistics,
    this.saveClient,
    this.guided = false,
    this.rehearsal = false,
    this.onGuidePause,
  });

  final List<Client> clients;
  final List<List<String>> clientGroups;
  final Future<void> Function(Client)? saveClient;
  final List<Product> products;
  final Future<BillingStatistics> Function()? billingStatistics;
  final InvoiceDraft? original;
  final InvoiceDraft? prefill;
  final bool demo;
  final bool guided;
  final bool rehearsal;
  final VoidCallback? onGuidePause;
  final PadronService? padron;
  final void Function(String)? trace;
  final Future<bool> Function(InvoiceDraft)? issue;
  final InvoiceBillingSetup? billingSetup;
  final Future<InvoiceReceiverData> Function(Client)? loadReceiver;
  final Future<bool> Function(InvoiceDraft, InvoiceCDetails)? issuePrepared;

  @override
  State<DraftEditor> createState() => _DraftEditorState();
}

class _DraftEditorState extends State<DraftEditor> {
  final _form = GlobalKey<FormState>();
  late final _lines = [
    if (_initial case final original?)
      for (final item in original.items)
        _DraftLine(
          sourceItem: item,
          products: widget.products,
          lockedSource: widget.prefill != null,
        )
    else
      _DraftLine(),
  ];
  InvoiceDraft? get _initial => widget.original ?? widget.prefill;
  late bool _credit = _initial?.creditNoteFor != null;
  late int _associatedType = _initial?.creditNoteFor?.documentType ?? 11;
  late final _associatedPoint = TextEditingController(
    text: _initial?.creditNoteFor?.pointOfSale.toString(),
  );
  late final _associatedNumber = TextEditingController(
    text: _initial?.creditNoteFor?.number.toString(),
  );
  late final _clients = [...widget.clients, unidentifiedFinalConsumer];
  Client? _client;
  InvoiceReceiverInput? _receiver;
  final _receiverTarget = GlobalKey();
  int _clientFieldVersion = 0;

  String _clientLabel(Client client) =>
      client.id == unidentifiedFinalConsumer.id
      ? uiWords(context, 'Consumidor final sin identificar')
      : client.name;
  BillingStatistics? _statistics;
  late final List<String?> _initialFields;
  final _guideOverlay = GlobalKey<GuideOverlayState>();
  final _clientTarget = GlobalKey();
  final _productTarget = GlobalKey();
  final _issueTarget = GlobalKey();
  bool _guidePaused = false;
  bool _guideUsedSelectedClient = false;

  bool get _guideNeedsClient {
    if (_client == null) return true;
    if (!widget.demo || _guideUsedSelectedClient) return false;
    return demoPracticeClients.any(
      (example) => !_clients.any((client) => client.taxId == example.taxId),
    );
  }

  bool _confirmingExit = false;
  bool _issuing = false;

  @override
  void initState() {
    super.initState();
    if (_initial case final original?) {
      final existing = _clients
          .where((value) => value.id == original.client.id)
          .firstOrNull;
      if (existing == null) _clients.add(original.client);
      _client = widget.prefill != null
          ? original.client
          : existing ?? original.client;
    }
    _initialFields = _fields;
    widget.billingStatistics?.call().then<void>((value) {
      if (!mounted) return;
      setState(() {
        _statistics = value;
        _suggestProduct();
      });
    }, onError: (Object _, StackTrace _) {});
  }

  List<Product> get _rankedProducts {
    final statistics = _statistics;
    final client = _client;
    return statistics == null || client == null
        ? widget.products
        : rankBillingProducts(statistics, client, widget.products);
  }

  void _suggestProduct() {
    final statistics = _statistics;
    final client = _client;
    if (statistics == null ||
        client == null ||
        _credit ||
        _initial != null ||
        _lines.length != 1 ||
        _lines.first.description.text.isNotEmpty ||
        _lines.first.price.text.isNotEmpty)
      return;
    final best = _rankedProducts.firstOrNull;
    if (best != null && billingProductCount(statistics, client, best) > 0) {
      _lines.first.select(best);
    }
  }

  void _selectClient(Client? client) {
    setState(() {
      _receiver = null;
      _client = client;
      _suggestProduct();
    });
  }

  List<String?> get _fields => [
    _client?.id,
    _credit.toString(),
    if (_credit) ...[
      _associatedType.toString(),
      _associatedPoint.text,
      _associatedNumber.text,
    ],
    for (final line in _lines) ...[
      line.product?.id.toString(),
      line.description.text,
      line.quantity.text,
      line.price.text,
      line.sku.text,
    ],
  ];

  Future<void> _leave() async {
    if (_confirmingExit || _issuing) return;
    if (widget.prefill != null ||
        widget.rehearsal ||
        listEquals(_initialFields, _fields)) {
      Navigator.pop(context);
      return;
    }
    _confirmingExit = true;
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('¿Guardar como borrador?'),
        content: const UiText('Podés retomar el comprobante desde Borradores.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Seguir editando'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const UiText('Descartar cambios'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('Guardar borrador'),
          ),
        ],
      ),
    );
    _confirmingExit = false;
    if (!mounted || save == null) return;
    if (save) {
      _submit();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    _associatedPoint.dispose();
    _associatedNumber.dispose();
    super.dispose();
  }

  Money? get _subtotal {
    Money? total;
    for (final line in _lines) {
      final item = line.item;
      if (item == null) return null;
      final subtotal = item.subtotal;
      total = total == null ? subtotal : total + subtotal;
    }
    return total;
  }

  Future<void> _lookup(PadronService padron, {bool byName = false}) async {
    final found = await showDialog<Client>(
      context: context,
      builder: (_) => byName
          ? ClientNameLookup(
              padron: padron,
              providers: widget.demo
                  ? const [DemoClientNameProvider()]
                  : const [DateasProvider()],
            )
          : ClientLookup(
              padron: padron,
              trace: widget.trace,
              offerNameLookup: false,
            ),
    );
    if (!mounted || found == null) return;
    final existing = _clients
        .where((client) => client.taxId == found.taxId)
        .firstOrNull;
    if (existing != null) {
      setState(() => _clientFieldVersion++);
      _selectClient(existing);
      return;
    }
    final client = await showClientDetails(context, found, widget.clientGroups);
    if (!mounted || client == null) return;
    try {
      if (!widget.rehearsal) await widget.saveClient?.call(client);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: UiText('No se pudo guardar el cliente.')),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _clients.add(client);
      _receiver = null;
      _client = client;
      _clientFieldVersion++;
      _suggestProduct();
    });
  }

  InvoiceDraft? _validatedDraft() {
    if (!_form.currentState!.validate()) return null;
    return InvoiceDraft.withItems(
      client: _client!,
      localId: widget.original?.localId,
      creditNoteFor: _credit
          ? (
              documentType: _associatedType,
              pointOfSale: int.parse(_associatedPoint.text.trim()),
              number: int.parse(_associatedNumber.text.trim()),
            )
          : null,
      templateId: _initial?.templateId,
      templateVersion: _initial?.templateVersion,
      items: [for (final line in _lines) line.item!],
    );
  }

  void _submit() {
    final draft = _validatedDraft();
    if (draft != null) Navigator.pop(context, draft);
  }

  Future<void> _issue() async {
    if (_issuing) return;
    final draft = _validatedDraft();
    if (draft == null) return;
    setState(() => _issuing = true);
    try {
      final setup = widget.billingSetup;
      final receiver = _receiver;
      final bool issued;
      if (!_credit && setup != null && widget.issuePrepared != null) {
        if (receiver == null ||
            receiver.vatId == null ||
            (receiver.requiresVat && receiver.vatRate == null))
          return;
        issued = await widget.issuePrepared!(draft, (
          vatId: receiver.vatId!,
          vatRate: receiver.vatRate,
          concept: setup.dates.concept,
          issuedOn: BillingPeriodSelection.format(setup.dates.issuedOn),
          period: setup.dates.period,
          receiverAddress: receiver.address,
          saleTerms: setup.saleTerms,
        ));
      } else {
        issued = await widget.issue!(draft);
      }
      if (mounted && issued) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final needsClient = widget.guided && _guideNeedsClient;
    final needsProduct = _lines.first.item == null;
    final receiver = _receiver;
    final needsReceiver =
        !_credit &&
        widget.loadReceiver != null &&
        (receiver == null ||
            receiver.vatId == null ||
            (receiver.requiresVat && receiver.vatRate == null));
    return PopScope<InvoiceDraft>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Scaffold(
            appBar: AppBar(
              leading: BackButton(onPressed: _leave),
              title: UiText(
                widget.prefill != null
                    ? 'Nota de crédito'
                    : widget.original == null
                    ? 'Nuevo comprobante'
                    : 'Editar borrador',
              ),
            ),
            body: SafeArea(
              child: NotificationListener<ScrollNotification>(
                onNotification: (_) {
                  _guideOverlay.currentState?.measure();
                  return false;
                },
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 650),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Form(
                            key: _form,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (widget.prefill == null) ...[
                                  UiText(
                                    'Datos del comprobante',
                                    style: text.titleLarge,
                                  ),
                                  if (widget.demo)
                                    const UiText(
                                      'Usá datos ficticios en esta demostración.',
                                    ),
                                  const SizedBox(height: 20),
                                  DropdownButtonFormField<bool>(
                                    initialValue: _credit,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      label: UiText('Tipo de comprobante'),
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                        value: false,
                                        child: UiText('Factura'),
                                      ),
                                      DropdownMenuItem(
                                        value: true,
                                        child: UiText('Nota de crédito'),
                                      ),
                                    ],
                                    onChanged: widget.prefill == null
                                        ? (value) =>
                                              setState(() => _credit = value!)
                                        : null,
                                  ),
                                  const SizedBox(height: 16),
                                  if (_credit) ...[
                                    DropdownButtonFormField<int>(
                                      initialValue: _associatedType,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        label: UiText(
                                          'Tipo de factura asociada',
                                        ),
                                      ),
                                      items: const [
                                        DropdownMenuItem(
                                          value: 1,
                                          child: UiText('Factura A'),
                                        ),
                                        DropdownMenuItem(
                                          value: 6,
                                          child: UiText('Factura B'),
                                        ),
                                        DropdownMenuItem(
                                          value: 11,
                                          child: UiText('Factura C'),
                                        ),
                                      ],
                                      onChanged: widget.prefill == null
                                          ? (value) => setState(
                                              () => _associatedType = value!,
                                            )
                                          : null,
                                    ),
                                    if (_associatedType != 11)
                                      UiText(
                                        _associatedType == 1
                                            ? 'Ingresá los importes a acreditar sin IVA.'
                                            : 'Ingresá los importes a acreditar con IVA incluido.',
                                      ),
                                    const SizedBox(height: 12),
                                    _referenceField(
                                      _associatedPoint,
                                      'Punto de venta de la factura original',
                                      99999,
                                    ),
                                    const SizedBox(height: 12),
                                    _referenceField(
                                      _associatedNumber,
                                      'Número de la factura original',
                                      99999999,
                                    ),
                                    const SizedBox(height: 16),
                                  ],
                                  Column(
                                    key: _clientTarget,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Autocomplete<Client>(
                                        key: ValueKey(_clientFieldVersion),
                                        initialValue: TextEditingValue(
                                          text: _client == null
                                              ? ''
                                              : _clientLabel(_client!),
                                        ),
                                        displayStringForOption: _clientLabel,
                                        optionsBuilder: (value) =>
                                            _clients.where(
                                              (client) =>
                                                  matchesSearch(value.text, [
                                                    _clientLabel(client),
                                                    client.taxId,
                                                  ]) ||
                                                  matchesTaxId(
                                                    value.text,
                                                    client.taxId,
                                                  ),
                                            ),
                                        onSelected: _selectClient,
                                        fieldViewBuilder:
                                            (
                                              context,
                                              controller,
                                              focus,
                                              submit,
                                            ) => TextFormField(
                                              controller: controller,
                                              focusNode: focus,
                                              decoration: const InputDecoration(
                                                label: UiText('Cliente'),
                                                suffixIcon: Icon(Icons.search),
                                              ),
                                              onChanged: (_) {
                                                if (_client != null)
                                                  _selectClient(null);
                                              },
                                              onFieldSubmitted: (_) => submit(),
                                              validator: (_) => _client == null
                                                  ? uiWords(
                                                      context,
                                                      'Elegí un cliente.',
                                                    )
                                                  : null,
                                            ),
                                      ),
                                      if (widget.padron case final padron?)
                                        Align(
                                          alignment: Alignment.centerLeft,
                                          child: TextButton(
                                            onPressed: () => _lookup(padron),
                                            child: const UiText(
                                              'Buscar cliente por DNI o CUIT/CUIL',
                                            ),
                                          ),
                                        ),
                                      if (widget.padron case final padron?)
                                        Align(
                                          alignment: Alignment.centerLeft,
                                          child: TextButton(
                                            onPressed: () =>
                                                _lookup(padron, byName: true),
                                            child: const UiText(
                                              clientNameLookupLabel,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (_client case final client?
                                      when !_credit &&
                                          widget.loadReceiver != null)
                                    Padding(
                                      key: _receiverTarget,
                                      padding: const EdgeInsets.only(top: 12),
                                      child: InvoiceReceiverEditor(
                                        key: ObjectKey(client),
                                        load: () =>
                                            widget.loadReceiver!(client),
                                        onChanged: (value) {
                                          if (mounted &&
                                              identical(_client, client)) {
                                            setState(() => _receiver = value);
                                          }
                                        },
                                      ),
                                    ),
                                ],
                                for (final line in _lines)
                                  _lineFields(context, line),
                                if (widget.prefill == null)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () => setState(
                                        () => _lines.add(_DraftLine()),
                                      ),
                                      icon: const Icon(Icons.add),
                                      label: const UiText('Agregar ítem'),
                                    ),
                                  ),
                                if (widget.prefill == null &&
                                    (!_credit || _associatedType == 11))
                                  const Padding(
                                    padding: EdgeInsets.only(top: 8),
                                    child: UiText(
                                      'En comprobantes C, el precio ingresado es final y el IVA no se discrimina.',
                                    ),
                                  ),
                                const Divider(),
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    UiText('Subtotal', style: text.titleMedium),
                                    Text(
                                      _subtotal?.display ?? '—',
                                      style: text.titleMedium,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 20),
                                FilledButton(
                                  key: _issueTarget,
                                  onPressed:
                                      _issuing ||
                                          (_client != null && needsReceiver)
                                      ? null
                                      : widget.issue == null
                                      ? _submit
                                      : _issue,
                                  child: UiText(
                                    _issuing
                                        ? 'Procesando…'
                                        : widget.issue != null
                                        ? (_credit
                                              ? switch (_associatedType) {
                                                  1 =>
                                                    'Emitir Nota de crédito A',
                                                  6 =>
                                                    'Emitir Nota de crédito B',
                                                  _ =>
                                                    'Emitir Nota de crédito C',
                                                }
                                              : widget.rehearsal
                                              ? 'Revisar emisión'
                                              : 'Emitir factura')
                                        : widget.original == null
                                        ? 'Agregar borrador'
                                        : 'Guardar cambios',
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
              ),
            ),
          ),
          if (widget.guided && !_guidePaused)
            GuideOverlay(
              key: _guideOverlay,
              target: needsClient
                  ? _clientTarget
                  : needsProduct
                  ? _productTarget
                  : needsReceiver
                  ? _receiverTarget
                  : _issueTarget,
              step: GuideStep.invoice,
              message: needsClient
                  ? widget.demo
                        ? 'Buscá Mercado Libre por CUIT o BBVA por nombre y guardá los clientes para el lote.'
                        : 'Buscá por CUIT o nombre. También podés elegir Consumidor final sin identificar.'
                  : needsProduct
                  ? 'Elegí un producto del catálogo o completá el concepto, la cantidad y el precio.'
                  : needsReceiver
                  ? 'Elegí la condición del receptor.'
                  : 'Revisá los datos y continuá con la emisión.',
              detail: needsClient && widget.demo
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SelectableText(
                        demoPracticeClients.first.taxId!,
                        style: text.titleMedium,
                      ),
                    )
                  : null,
              onPause: () {
                setState(() => _guidePaused = true);
                widget.onGuidePause?.call();
              },
              continueLabel: 'Usar este cliente',
              onContinue: needsClient && _client != null
                  ? () => setState(() => _guideUsedSelectedClient = true)
                  : null,
            ),
        ],
      ),
    );
  }

  Widget _referenceField(
    TextEditingController controller,
    String label,
    int max,
  ) => TextFormField(
    controller: controller,
    readOnly: widget.prefill != null,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(label: UiText(label)),
    validator: (value) {
      final number = int.tryParse(value?.trim() ?? '');
      return number == null || number < 1 || number > max
          ? uiWords(context, 'Ingresá un número válido.')
          : null;
    },
  );

  Widget _lineFields(BuildContext context, _DraftLine line) {
    final quantity = TextFormField(
      controller: line.quantity,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(label: UiText('Cantidad')),
      onChanged: (_) => setState(() {}),
      validator: (value) {
        final entered = Quantity.tryParse(value!);
        if (entered == null) {
          return uiWords(
            context,
            'Usá un valor mayor a 0 con hasta 3 decimales.',
          );
        }
        final source = line.sourceItem;
        if (widget.prefill != null &&
            source != null &&
            entered.thousandths > source.quantity.thousandths) {
          return uiWords(
            context,
            'La cantidad supera la facturada en este ítem.',
          );
        }
        return null;
      },
    );
    final price = TextFormField(
      controller: line.price,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(label: UiText('Precio unitario (ARS)')),
      onChanged: (_) => setState(() {}),
      validator: (value) {
        if (Money.tryParse(value!) == null) {
          return uiWords(context, 'Ingresá un importe con hasta 2 decimales.');
        }
        final source = line.sourceItem;
        final subtotal = line.item?.subtotal;
        if (widget.prefill != null &&
            source != null &&
            subtotal != null &&
            (subtotal.cents > source.subtotal.cents ||
                line.item!.unitPrice.cents > source.unitPrice.cents)) {
          return uiWords(
            context,
            'El importe supera el total facturado de este ítem.',
          );
        }
        return null;
      },
    );
    return Padding(
      key: ObjectKey(line),
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        key: identical(line, _lines.first) ? _productTarget : null,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_lines.length > 1)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: uiWords(context, 'Quitar ítem'),
                onPressed: () {
                  setState(() => _lines.remove(line));
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => line.dispose(),
                  );
                },
                icon: const Icon(Icons.close),
              ),
            ),
          if (widget.prefill == null && widget.products.isNotEmpty) ...[
            DropdownButtonFormField<Product>(
              key: ValueKey(line.product?.id),
              initialValue: line.product,
              isExpanded: true,
              decoration: const InputDecoration(
                label: UiText('Producto del catálogo'),
              ),
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: UiText('Nuevo producto'),
                ),
                for (final product in _rankedProducts)
                  DropdownMenuItem(
                    value: product,
                    child: Text(product.description),
                  ),
              ],
              onChanged: (product) => setState(() => line.select(product)),
            ),
            const SizedBox(height: 16),
          ],
          TextFormField(
            controller: line.description,
            readOnly: widget.prefill != null,
            maxLength: 100,
            decoration: const InputDecoration(label: UiText('Concepto')),
            validator: (value) => value!.trim().isEmpty
                ? uiWords(context, 'Ingresá un concepto.')
                : null,
          ),
          LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth < 460
                ? Column(
                    children: [quantity, const SizedBox(height: 16), price],
                  )
                : Row(
                    children: [
                      Expanded(child: quantity),
                      const SizedBox(width: 16),
                      Expanded(child: price),
                    ],
                  ),
          ),
          if (widget.prefill == null &&
              !widget.demo &&
              line.product == null) ...[
            const SizedBox(height: 16),
            TextFormField(
              controller: line.sku,
              decoration: const InputDecoration(
                label: UiText('SKU (opcional)'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DraftLine {
  _DraftLine({
    this.sourceItem,
    List<Product> products = const [],
    this.lockedSource = false,
  }) {
    final item = sourceItem;
    if (item == null) return;
    product = products.where((value) => value.id == item.productId).firstOrNull;
    description.text = item.description;
    final units = item.quantity.thousandths.toString().padLeft(4, '0');
    quantity.text =
        '${units.substring(0, units.length - 3)},${units.substring(units.length - 3)}';
    price.text = item.unitPrice.display.substring(2);
    sku.text = item.sku ?? '';
  }

  final InvoiceItem? sourceItem;
  final bool lockedSource;

  final description = TextEditingController();
  final quantity = TextEditingController(text: '1');
  final price = TextEditingController();
  final sku = TextEditingController();
  Product? product;

  void select(Product? value) {
    product = value;
    if (value == null) {
      description.clear();
      price.clear();
      sku.clear();
      return;
    }
    description.text = value.description;
    price.text = value.unitPrice.display.substring(2);
    sku.text = value.sku ?? '';
  }

  InvoiceItem? get item {
    final quantityValue = Quantity.tryParse(quantity.text);
    final unitPrice = Money.tryParse(price.text);
    if (quantityValue == null || unitPrice == null) return null;
    return InvoiceItem(
      description: description.text.trim(),
      quantity: quantityValue,
      unitPrice: unitPrice,
      productId: lockedSource ? sourceItem?.productId : product?.id,
      sku: sku.text.trim(),
      updateCatalogPrice:
          !lockedSource && product?.unitPrice.cents != unitPrice.cents,
    );
  }

  void dispose() {
    description.dispose();
    quantity.dispose();
    price.dispose();
    sku.dispose();
  }
}
