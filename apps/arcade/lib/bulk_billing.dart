import 'dart:async';

import 'package:billing_domain/billing_domain.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'billing_statistics.dart';
import 'billing_period_fields.dart';
import 'record_card.dart';
import 'search_matching.dart';
import 'ui_words.dart';
import 'workspace.dart';

enum _Cell {
  products,
  quantities,
  prices,
  concept,
  start,
  end,
  due,
  servicePeriod,
  duePeriod,
  saleTerms,
}

const _servicePresets = [
  (-1, 'Mes', 'Mes anterior'),
  (0, 'Mes', 'Mes actual'),
  (1, 'Mes', 'Mes siguiente'),
  (-1, 'Semana', 'Semana anterior'),
  (0, 'Semana', 'Semana actual'),
  (1, 'Semana', 'Semana siguiente'),
  (-1, 'Día', 'Día anterior'),
  (0, 'Día', 'Día actual'),
  (1, 'Día', 'Día siguiente'),
];

const _duePresets = [
  (0, 'Día', 'Hoy'),
  (1, 'Día', 'Día siguiente'),
  (0, 'Semana', 'Fin de semana actual'),
  (1, 'Semana', 'Fin de la próxima semana'),
  (0, 'Mes', 'Fin de mes actual'),
  (1, 'Mes', 'Fin del próximo mes'),
];

typedef BulkInvoice = ({
  InvoiceDraft draft,
  BillingPeriodSelection dates,
  String saleTerms,
});

typedef BulkIssue = Future<void> Function(
  List<BulkInvoice> invoices,
  void Function(int index, String result) onIssued,
);

class BulkBilling extends StatefulWidget {
  const BulkBilling({
    super.key,
    required this.workspace,
    required this.statisticsEnabled,
    required this.onIssue,
    this.loadCachedCatalog,
    this.selectionKey,
    this.onGuideTap,
    this.guideCellKey,
    this.onGuideSelection,
  });

  final Workspace? workspace;
  final bool statisticsEnabled;
  final BulkIssue? onIssue;
  final Key? selectionKey;
  final Key? guideCellKey;
  final ValueChanged<int>? onGuideSelection;
  final void Function(int taps, int clients)? onGuideTap;
  final Future<(List<Client>, List<Product>)> Function()? loadCachedCatalog;

  @override
  State<BulkBilling> createState() => _BulkBillingState();
}

class _BulkBillingState extends State<BulkBilling> {
  final _count = TextEditingController();
  final _tableScroll = ScrollController();
  late final _catalog = _loadCatalog();
  BillingStatistics _statistics = const BillingStatistics();
  Future<void>? _statisticsReady;
  final _rows = <_BillingRow>[];
  Timer? _tapTimer;
  (_BillingRow, _Cell)? _tapTarget;
  int _tapCount = 0;
  bool _working = false;
  final _issuedOn = billingIssueDate();
  bool _selecting = false;
  String? _countError;

  Future<(List<Client>, List<Product>)> _loadCatalog() async {
    if (widget.loadCachedCatalog case final load?) return load();
    final workspace = widget.workspace;
    if (workspace == null) return (const <Client>[], const <Product>[]);
    if (workspace is BillingStatisticsWorkspace && widget.statisticsEnabled) {
      _statisticsReady = (workspace as BillingStatisticsWorkspace)
          .billingStatistics()
          .then<void>((data) {
            if (mounted && widget.statisticsEnabled)
              setState(() => _statistics = data);
          }, onError: (Object _, StackTrace _) {});
    }
    return (await workspace.clients(), await workspace.products());
  }

  @override
  void dispose() {
    _tapTimer?.cancel();
    _count.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  void _moveTable(int direction) {
    if (!_tableScroll.hasClients) return;
    final position = _tableScroll.position;
    final target =
        (position.pixels + direction * position.viewportDimension * .75).clamp(
          0.0,
          position.maxScrollExtent,
        );
    _tableScroll.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  int _customerCount(Client client) =>
      _statistics.customers[billingCustomerKey(client.id, client.taxId)] ?? 0;

  List<Product> _rankProducts(Client client, List<Product> products) =>
      rankBillingProducts(_statistics, client, products);

  Future<void> _selectClients(
    List<Client> clients,
    List<Product> products,
  ) async {
    final requested = int.tryParse(_count.text);
    if (requested == null || requested < 1 || requested > clients.length) {
      setState(() => _countError = 'Ingresá una cantidad válida de clientes.');
      return;
    }
    if (_rows.any((row) => row.result != null)) {
      final reset = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const UiText('¿Preparar otro lote?'),
          content: const UiText(
            'Los comprobantes ya autorizados siguen en Comprobantes.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const UiText('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const UiText('Continuar'),
            ),
          ],
        ),
      );
      if (reset != true || !mounted) return;
    }
    setState(() {
      _selecting = true;
      _countError = null;
    });
    try {
      await _statisticsReady;
      if (!mounted) return;
      final ranked = [...clients]
        ..sort((a, b) {
          final count = widget.statisticsEnabled
              ? _customerCount(b).compareTo(_customerCount(a))
              : 0;
          return count == 0
              ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
              : count;
        });
      final existing = {
        for (final row in _rows)
          if (row.client.id != unidentifiedFinalConsumer.id) row.client.id: row,
      };
      final anonymousRows = [
        for (final row in _rows)
          if (row.client.id == unidentifiedFinalConsumer.id) row,
      ];
      final chosen = await showDialog<Set<String>>(
        context: context,
        builder: (_) => _BulkClientDialog(
          count: requested,
          customers: ranked,
          selected:
              existing.isNotEmpty && !_rows.any((row) => row.result != null)
              ? existing.keys.take(requested).toSet()
              : widget.statisticsEnabled
              ? ranked.take(requested).map((client) => client.id).toSet()
              : {},
        ),
      );
      if (chosen == null || !mounted) return;
      setState(() {
        final keepAnonymous = !_rows.any((row) => row.result != null);
        _rows.clear();
        for (final group in _customerGroups(
          ranked.where((client) => chosen.contains(client.id)),
        ).values) {
          for (final client in group) {
            final previous = existing[client.id];
            final suggested = widget.statisticsEnabled
                ? _statistics.concepts[billingCustomerKey(
                    client.id,
                    client.taxId,
                  )]
                : null;
            final dates = previous != null && previous.result == null
                ? previous.dates
                : BillingPeriodSelection(
                    issuedOn: _issuedOn,
                    concept: suggested ?? 1,
                    due: _issuedOn,
                  ).withPreset(-1, 'Mes');
            final row = _BillingRow(client, dates);
            if (previous != null && previous.result == null) {
              row.items = previous.items;
              row.saleTerms = previous.saleTerms;
            } else if (widget.statisticsEnabled) {
              final best = _rankProducts(client, products).firstOrNull;
              if (best != null &&
                  billingProductCount(_statistics, client, best) > 0) {
                row.items = [_catalogItem(best)];
              }
            }
            _rows.add(row);
          }
        }
        if (keepAnonymous) _rows.addAll(anonymousRows);
      });
      widget.onGuideSelection?.call(chosen.length);
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  void _addUnidentifiedConsumer() {
    setState(() {
      _rows.add(
        _BillingRow(
          unidentifiedFinalConsumer,
          BillingPeriodSelection(
            issuedOn: _issuedOn,
            due: _issuedOn,
          ).withPreset(-1, 'Mes'),
        ),
      );
    });
  }

  InvoiceItem _catalogItem(Product product) => InvoiceItem(
    description: product.description,
    quantity: Quantity.tryParse('1')!,
    unitPrice: product.unitPrice,
    productId: product.id,
    sku: product.sku,
    updateCatalogPrice: false,
  );

  void _registerTap(
    _BillingRow row,
    _Cell cell,
    List<Product> products, {
    BuildContext? anchor,
  }) {
    void apply(int taps) {
      if (taps > 1) {
        _copyCell(row, cell, allGroups: taps == 3);
        widget.onGuideTap?.call(taps, _rows.length);
      } else if (anchor != null) {
        unawaited(_chooseSelector(row, cell, anchor));
      } else {
        unawaited(_editCell(row, cell, products));
      }
    }

    if (_working || row.result != null) return;
    if (_tapTarget != (row, cell)) {
      _tapTimer?.cancel();
      _tapTarget = (row, cell);
      _tapCount = 0;
    }
    _tapCount++;
    _tapTimer?.cancel();
    if (_tapCount == 3) {
      _tapTarget = null;
      _tapCount = 0;
      apply(3);
      return;
    }
    final delay = Duration(milliseconds: anchor == null ? 340 : 500);
    _tapTimer = Timer(delay, () {
      final taps = _tapCount;
      _tapTarget = null;
      _tapCount = 0;
      if (!mounted || _working || row.result != null) return;
      apply(taps);
    });
  }

  static const _concepts = {
    1: 'Productos',
    2: 'Servicios',
    3: 'Productos y servicios',
  };

  DateTime? _cellDate(_BillingRow row, _Cell cell) => switch (cell) {
    _Cell.start => row.dates.start,
    _Cell.end => row.dates.end,
    _Cell.due || _Cell.duePeriod => row.dates.due,
    _ => null,
  };

  void _setDate(_BillingRow row, _Cell cell, DateTime value) {
    row.dates = switch (cell) {
      _Cell.start => row.dates.copyWith(start: value, clearPreset: true),
      _Cell.end => row.dates.copyWith(end: value, clearPreset: true),
      _Cell.due || _Cell.duePeriod => row.dates.copyWith(due: value),
      _ => row.dates,
    };
  }

  DateTime _dueForPreset(_BillingRow row, (int, String) preset) =>
      row.dates.withPreset(preset.$1, preset.$2).end!;

  Future<void> _chooseSelector(
    _BillingRow row,
    _Cell cell,
    BuildContext anchor,
  ) async {
    if (!anchor.mounted) return;
    final button = anchor.findRenderObject() as RenderBox;
    final overlay =
        Navigator.of(anchor).overlay!.context.findRenderObject() as RenderBox;
    final bounds =
        button.localToGlobal(Offset.zero, ancestor: overlay) & button.size;
    final position = RelativeRect.fromSize(bounds, overlay.size);
    if (cell == _Cell.saleTerms) {
      final term = await showMenu<String>(
        context: anchor,
        position: position,
        initialValue: row.saleTerms,
        items: [
          for (final term in invoiceSaleTerms)
            PopupMenuItem(value: term, child: UiText(term)),
        ],
      );
      if (mounted && term != null && row.result == null) {
        setState(() => row.saleTerms = term);
      }
      return;
    }
    final payment = cell == _Cell.duePeriod;
    final preset = await showMenu<(int, String)>(
      context: anchor,
      position: position,
      items: [
        for (final (offset, unit, label)
            in payment ? _duePresets : _servicePresets)
          PopupMenuItem(value: (offset, unit), child: UiText(label)),
      ],
    );
    if (!mounted || preset == null || row.result != null) return;
    setState(() {
      if (payment) {
        _setDate(row, _Cell.due, _dueForPreset(row, preset));
      } else {
        row.dates = row.dates.withPreset(preset.$1, preset.$2);
      }
    });
  }

  Future<void> _editCell(
    _BillingRow row,
    _Cell cell,
    List<Product> products,
  ) async {
    if (cell == _Cell.concept) {
      final chosen = await showDialog<int>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const UiText('Concepto'),
          children: [
            for (final entry in _concepts.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, entry.key),
                child: UiText(entry.value),
              ),
          ],
        ),
      );
      if (mounted && chosen != null && row.result == null) {
        setState(() => row.dates = row.dates.copyWith(concept: chosen));
      }
      return;
    }
    if (cell == _Cell.start || cell == _Cell.end || cell == _Cell.due) {
      final issued = row.dates.issuedOn;
      final selected = await showDatePicker(
        context: context,
        initialDate: _cellDate(row, cell) ?? issued,
        firstDate: cell == _Cell.due ? issued : DateTime(issued.year - 1),
        lastDate: DateTime(issued.year + 2),
      );
      if (mounted && selected != null && row.result == null) {
        setState(() => _setDate(row, cell, selected));
      }
      return;
    }
    await _editRow(row, products);
  }

  void _copyCell(_BillingRow source, _Cell cell, {required bool allGroups}) {
    final group = _groupKey(source.client);
    setState(() {
      for (final row in _rows.skip(_rows.indexOf(source) + 1)) {
        if (row.result != null || !allGroups && _groupKey(row.client) != group)
          continue;
        if (cell == _Cell.saleTerms) {
          row.saleTerms = source.saleTerms;
          continue;
        }
        if (cell == _Cell.concept) {
          row.dates = row.dates.copyWith(concept: source.dates.concept);
          continue;
        }
        if (cell == _Cell.start ||
            cell == _Cell.end ||
            cell == _Cell.due ||
            cell == _Cell.duePeriod ||
            cell == _Cell.servicePeriod) {
          if (!row.dates.includesServices) continue;
          if (cell == _Cell.servicePeriod) {
            final dates = source.dates;
            row.dates = row.dates.copyWith(
              start: dates.start,
              end: dates.end,
              offset: dates.offset,
              unit: dates.unit,
              clearPreset: dates.offset == null,
            );
          } else if (_cellDate(source, cell) case final date?) {
            _setDate(row, cell, date);
          }
          continue;
        }
        if (source.items.isEmpty) continue;
        row.items = switch (cell) {
          _Cell.products => [...source.items],
          _Cell.quantities || _Cell.prices => [
            for (final (index, item) in row.items.indexed)
              if (index < source.items.length)
                InvoiceItem(
                  description: item.description,
                  quantity: cell == _Cell.quantities
                      ? source.items[index].quantity
                      : item.quantity,
                  unitPrice: cell == _Cell.prices
                      ? source.items[index].unitPrice
                      : item.unitPrice,
                  productId: item.productId,
                  sku: item.sku,
                  updateCatalogPrice: false,
                )
              else
                item,
          ],
          _ => row.items,
        };
      }
    });
  }

  Future<void> _editRow(_BillingRow row, List<Product> products) async {
    final edited = await showDialog<List<InvoiceItem>>(
      context: context,
      builder: (_) => _BulkItemsDialog(
        row: row,
        products: widget.statisticsEnabled
            ? _rankProducts(row.client, products)
            : products,
      ),
    );
    if (edited != null && mounted && row.result == null) {
      setState(() => row.items = edited);
    }
  }

  Future<void> _issue() async {
    final issue = widget.onIssue;
    if (_working || issue == null) return;
    final pending = _rows.where((row) => row.result == null).toList();
    if (pending.isEmpty ||
        pending.any((row) => row.items.isEmpty || !row.dates.valid))
      return;
    _tapTimer?.cancel();
    _tapTarget = null;
    _tapCount = 0;
    setState(() => _working = true);
    try {
      await issue(
        [
          for (final row in pending)
            (
              draft: InvoiceDraft.withItems(
                client: row.client,
                items: row.items,
              ),
              dates: row.dates,
              saleTerms: row.saleTerms,
            ),
        ],
        (index, result) {
          if (mounted) setState(() => pending[index].result = result);
        },
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<(List<Client>, List<Product>)>(
    future: _catalog,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return const UiText('No se pudieron cargar clientes y productos.');
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final (clients, products) = snapshot.requireData;
      final waiting = _rows.where((row) => row.result == null).toList();
      final showDates = _rows.any((row) => row.dates.includesServices);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: SizedBox(
              key: widget.selectionKey,
              width: 420,
              child: Column(
                children: [
                  if (clients.isNotEmpty) ...[
                    TextField(
                      controller: _count,
                      enabled: !_working && !_selecting,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        label: const UiText('Cantidad de clientes a facturar'),
                        error: _countError == null
                            ? null
                            : UiText(_countError!),
                      ),
                      onSubmitted: (_) {
                        if (!_working && !_selecting)
                          _selectClients(clients, products);
                      },
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonal(
                      onPressed: _working || _selecting
                          ? null
                          : () => _selectClients(clients, products),
                      child: const UiText('Seleccionar clientes'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  OutlinedButton.icon(
                    onPressed: _working || _selecting
                        ? null
                        : _addUnidentifiedConsumer,
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const UiText(
                      'Agregar consumidor final sin identificar',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_rows.isNotEmpty) ...[
            const SizedBox(height: 16),
            const UiText(
              'Un toque edita. Dos copian a las filas siguientes del grupo. Tres copian a todas las filas siguientes.',
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final minimumWidth = showDates ? 1630.0 : 960.0;
                final width = constraints.maxWidth < minimumWidth
                    ? minimumWidth
                    : constraints.maxWidth;
                final desktop = switch (defaultTargetPlatform) {
                  TargetPlatform.linux ||
                  TargetPlatform.macOS ||
                  TargetPlatform.windows => true,
                  _ => false,
                };
                final behavior = ScrollConfiguration.of(context);
                final scrollView = SingleChildScrollView(
                  key: const ValueKey('bulk-billing-table'),
                  controller: _tableScroll,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        _tableRow([
                          const Expanded(flex: 3, child: UiText('Cliente')),
                          const Expanded(flex: 4, child: UiText('Productos')),
                          const Expanded(flex: 2, child: UiText('Cantidad')),
                          const Expanded(
                            flex: 2,
                            child: UiText('Precio unitario (ARS)'),
                          ),
                          const Expanded(flex: 3, child: UiText('Concepto')),
                          if (showDates) ...[
                            const Expanded(flex: 2, child: UiText('Desde')),
                            const Expanded(flex: 2, child: UiText('Hasta')),
                            const Expanded(
                              flex: 3,
                              child: UiText('Períodos facturados'),
                            ),
                            const Expanded(
                              flex: 2,
                              child: UiText('Vencimiento de pago'),
                            ),
                            const Expanded(
                              flex: 3,
                              child: UiText('Períodos de vencimiento'),
                            ),
                          ],
                          const Expanded(
                            flex: 3,
                            child: UiText('Condición de venta'),
                          ),
                          const Expanded(flex: 2, child: UiText('Total')),
                        ]),
                        for (final (index, row) in _rows.indexed) ...[
                          if (index == 0 ||
                              _groupKey(_rows[index - 1].client) !=
                                  _groupKey(row.client))
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  10,
                                  12,
                                  6,
                                ),
                                child: UiText(
                                  _groupLabel(row.client),
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                            ),
                          RecordCard(
                            child: _tableRow([
                              Expanded(
                                flex: 3,
                                child:
                                    row.client.id ==
                                        unidentifiedFinalConsumer.id
                                    ? Row(
                                        children: [
                                          const Expanded(
                                            child: UiText(
                                              'Consumidor final sin identificar',
                                            ),
                                          ),
                                          if (row.result == null)
                                            IconButton(
                                              tooltip: uiWords(
                                                context,
                                                'Quitar fila',
                                              ),
                                              onPressed: _working || _selecting
                                                  ? null
                                                  : () => setState(
                                                      () => _rows.remove(row),
                                                    ),
                                              icon: const Icon(Icons.close),
                                            ),
                                        ],
                                      )
                                    : Text(row.client.name),
                              ),
                              _cell(
                                row,
                                _Cell.products,
                                products,
                                row.items
                                    .map((item) => item.description)
                                    .join('\n'),
                                4,
                              ),
                              _cell(
                                row,
                                _Cell.quantities,
                                products,
                                row.items
                                    .map(
                                      (item) =>
                                          bulkQuantityLabel(item.quantity),
                                    )
                                    .join('\n'),
                                2,
                              ),
                              _cell(
                                row,
                                _Cell.prices,
                                products,
                                row.items
                                    .map((item) => item.unitPrice.display)
                                    .join('\n'),
                                2,
                              ),
                              _cell(
                                row,
                                _Cell.concept,
                                products,
                                _concepts[row.dates.concept]!,
                                3,
                              ),
                              if (showDates) ...[
                                for (final cell in [_Cell.start, _Cell.end])
                                  if (row.dates.includesServices)
                                    _cell(
                                      row,
                                      cell,
                                      products,
                                      _dateLabel(_cellDate(row, cell)),
                                      2,
                                    )
                                  else
                                    const Expanded(flex: 2, child: Text('—')),
                                _periodShortcuts(row, products, payment: false),
                                if (row.dates.includesServices)
                                  _cell(
                                    row,
                                    _Cell.due,
                                    products,
                                    _dateLabel(row.dates.due),
                                    2,
                                  )
                                else
                                  const Expanded(flex: 2, child: Text('—')),
                                _periodShortcuts(row, products, payment: true),
                              ],
                              _tableSelector(
                                row,
                                _Cell.saleTerms,
                                products,
                                row.saleTerms,
                              ),
                              Expanded(
                                flex: 2,
                                child: UiText(
                                  row.result != null ? 'Autorizado' : row.total,
                                ),
                              ),
                            ]),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
                final table = ScrollConfiguration(
                  behavior: behavior.copyWith(
                    dragDevices: {
                      ...behavior.dragDevices,
                      PointerDeviceKind.touch,
                      if (desktop) PointerDeviceKind.mouse,
                    },
                  ),
                  child: scrollView,
                );
                if (!desktop || width <= constraints.maxWidth) return table;
                return Focus(
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                      return KeyEventResult.ignored;
                    }
                    final direction = switch (event.logicalKey) {
                      LogicalKeyboardKey.arrowLeft => -1,
                      LogicalKeyboardKey.arrowRight => 1,
                      _ => 0,
                    };
                    if (direction == 0) return KeyEventResult.ignored;
                    _moveTable(direction);
                    return KeyEventResult.handled;
                  },
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                            key: const ValueKey('bulk-table-left'),
                            tooltip: '←',
                            onPressed: () => _moveTable(-1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            key: const ValueKey('bulk-table-right'),
                            tooltip: '→',
                            onPressed: () => _moveTable(1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                      table,
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            if (waiting.any((row) => !row.dates.valid))
              const UiText(
                'Revisá desde, hasta y vencimiento en las filas que incluyen servicios.',
              ),
            if (waiting.length != _rows.length)
              UiText(
                'Comprobantes autorizados en el lote: ${_rows.length - waiting.length}',
              ),
            if (_working)
              LinearProgressIndicator(
                value: (_rows.length - waiting.length) / _rows.length,
              ),
            Center(
              child: FilledButton(
                onPressed:
                    _working ||
                        widget.onIssue == null ||
                        waiting.isEmpty ||
                        waiting.any(
                          (row) => row.items.isEmpty || !row.dates.valid,
                        )
                    ? null
                    : _issue,
                child: UiText(
                  _working ? 'Procesando…' : 'Revisar y facturar lote',
                ),
              ),
            ),
          ],
        ],
      );
    },
  );

  String _dateLabel(DateTime? date) => date == null
      ? 'Elegir fecha'
      : MaterialLocalizations.of(context).formatShortDate(date);

  Widget _periodShortcuts(
    _BillingRow row,
    List<Product> products, {
    required bool payment,
  }) {
    final presets = payment ? _duePresets : _servicePresets;
    final current = presets.where((preset) {
      return payment
          ? row.dates.due == _dueForPreset(row, (preset.$1, preset.$2))
          : row.dates.offset == preset.$1 && row.dates.unit == preset.$2;
    }).firstOrNull;
    return row.dates.includesServices
        ? _tableSelector(
            row,
            payment ? _Cell.duePeriod : _Cell.servicePeriod,
            products,
            current?.$3 ?? 'Personalizado',
          )
        : const Expanded(flex: 3, child: Text('—'));
  }

  Widget _tableSelector(
    _BillingRow row,
    _Cell cell,
    List<Product> products,
    String label,
  ) => Expanded(
    flex: 3,
    child: Builder(
      builder: (anchor) => TextButton(
        key: row.cellKey(cell),
        onPressed: _working || row.result != null
            ? null
            : () => _registerTap(row, cell, products, anchor: anchor),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: UiText(label)),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    ),
  );

  Widget _cell(
    _BillingRow row,
    _Cell cell,
    List<Product> products,
    String label,
    int flex,
  ) => Expanded(
    flex: flex,
    child: InkWell(
      key: row.cellKey(cell),
      onTap: _working || row.result != null
          ? null
          : () => _registerTap(row, cell, products),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        key: cell == _Cell.products && identical(row, _rows.first)
            ? widget.guideCellKey
            : null,
        padding: const EdgeInsets.all(8),
        child: UiText(
          label.isEmpty && cell == _Cell.products
              ? 'Agregar productos'
              : label.isEmpty
              ? '—'
              : label,
        ),
      ),
    ),
  );

  Widget _tableRow(List<Widget> cells) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Row(children: cells),
  );
}

class _BillingRow {
  _BillingRow(this.client, this.dates);
  final Client client;
  Key cellKey(_Cell cell) => client.id == unidentifiedFinalConsumer.id
      ? ValueKey((this, cell.name))
      : ValueKey((client.id, cell.name));

  BillingPeriodSelection dates;
  String saleTerms = invoiceSaleTerms.first;
  List<InvoiceItem> items = [];
  String? result;
  String get total => items
      .fold(Money.tryParse('0')!, (total, item) => total + item.subtotal)
      .display;
}

String _groupKey(Client client) => client.group.join('\u0000');
String _groupLabel(Client client) =>
    client.group.isEmpty ? 'Sin grupo' : client.group.join(' / ');

Map<String, List<Client>> _customerGroups(Iterable<Client> customers) {
  final groups = <String, List<Client>>{};
  for (final client in customers) {
    (groups[_groupKey(client)] ??= []).add(client);
  }
  return groups;
}

String bulkQuantityLabel(Quantity value) {
  final parts = value.thousandths.toString().padLeft(4, '0');
  return '${parts.substring(0, parts.length - 3)},${parts.substring(parts.length - 3)}';
}

class _BulkClientDialog extends StatefulWidget {
  const _BulkClientDialog({
    required this.count,
    required this.customers,
    required this.selected,
  });
  final int count;
  final List<Client> customers;
  final Set<String> selected;

  @override
  State<_BulkClientDialog> createState() => _BulkClientDialogState();
}

class _BulkClientDialogState extends State<_BulkClientDialog> {
  late final _selected = {...widget.selected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final groups = _customerGroups(
      widget.customers.where(
        (client) =>
            matchesSearch(_query, [
              client.name,
              client.taxId,
              ...client.group,
            ]) ||
            matchesTaxId(_query, client.taxId),
      ),
    );
    return AlertDialog(
      title: const UiText('Seleccionar clientes'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                label: UiText('Buscar por nombre, CUIT/CUIL o grupo'),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 10),
            Text('${_selected.length} / ${widget.count}'),
            for (final clients in groups.values) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: UiText(_groupLabel(clients.first)),
              ),
              for (final client in clients)
                CheckboxListTile(
                  value: _selected.contains(client.id),
                  title: Text(client.name),
                  subtitle: Text(client.taxId ?? ''),
                  onChanged:
                      !_selected.contains(client.id) &&
                          _selected.length == widget.count
                      ? null
                      : (active) => setState(() {
                          if (active == true) {
                            _selected.add(client.id);
                          } else {
                            _selected.remove(client.id);
                          }
                        }),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('Cancelar'),
        ),
        FilledButton(
          onPressed: _selected.length == widget.count
              ? () => Navigator.pop(context, _selected)
              : null,
          child: const UiText('Continuar'),
        ),
      ],
    );
  }
}

class _BulkItemsDialog extends StatefulWidget {
  const _BulkItemsDialog({required this.row, required this.products});
  final _BillingRow row;
  final List<Product> products;

  @override
  State<_BulkItemsDialog> createState() => _BulkItemsDialogState();
}

class _BulkItemsDialogState extends State<_BulkItemsDialog> {
  final _form = GlobalKey<FormState>();
  final _retired = <_BulkLine>[];
  late final _lines = [
    if (widget.row.items.isEmpty)
      _BulkLine(null)
    else
      for (final item in widget.row.items) _BulkLine(item),
  ];

  @override
  void dispose() {
    for (final line in [..._lines, ..._retired]) {
      line.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.row.client.name),
    scrollable: true,
    content: SizedBox(
      width: 500,
      child: Form(
        key: _form,
        child: Column(
          children: [
            for (final line in _lines)
              Padding(
                key: ObjectKey(line),
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        if (widget.products.isNotEmpty)
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue:
                                  widget.products.any(
                                    (product) => product.id == line.productId,
                                  )
                                  ? line.productId
                                  : null,
                              decoration: const InputDecoration(
                                label: UiText('Producto del catálogo'),
                              ),
                              items: [
                                for (final product in widget.products)
                                  DropdownMenuItem(
                                    value: product.id,
                                    child: Text(
                                      product.description,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (id) {
                                if (id != null)
                                  line.load(
                                    widget.products.firstWhere(
                                      (product) => product.id == id,
                                    ),
                                  );
                              },
                            ),
                          ),
                        if (_lines.length > 1)
                          IconButton(
                            tooltip: uiWords(context, 'Quitar ítem'),
                            onPressed: () => setState(() {
                              _lines.remove(line);
                              _retired.add(line);
                            }),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: line.description,
                      maxLength: 100,
                      decoration: const InputDecoration(
                        label: UiText('Descripción'),
                        counterText: '',
                      ),
                      validator: (value) => value!.trim().isEmpty
                          ? uiWords(context, 'Ingresá una descripción.')
                          : null,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: line.quantity,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              label: UiText('Cantidad'),
                            ),
                            validator: (value) =>
                                Quantity.tryParse(value!) == null
                                ? uiWords(context, 'Ingresá un número válido.')
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            controller: line.price,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              label: UiText('Precio unitario (ARS)'),
                            ),
                            validator: (value) => Money.tryParse(value!) == null
                                ? uiWords(context, 'Ingresá un precio válido.')
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            TextButton.icon(
              onPressed: () => setState(() => _lines.add(_BulkLine(null))),
              icon: const Icon(Icons.add),
              label: const UiText('Agregar ítem'),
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
          if (_form.currentState!.validate())
            Navigator.pop(context, [for (final line in _lines) line.value]);
        },
        child: const UiText('Guardar'),
      ),
    ],
  );
}

class _BulkLine {
  _BulkLine(InvoiceItem? item)
    : description = TextEditingController(text: item?.description),
      quantity = TextEditingController(
        text: item == null ? '1' : bulkQuantityLabel(item.quantity),
      ),
      price = TextEditingController(
        text: item?.unitPrice.display.replaceFirst(r'$ ', ''),
      ),
      productId = item?.productId,
      sku = item?.sku;
  final TextEditingController description, quantity, price;
  String? productId;
  String? sku;

  void load(Product product) {
    productId = product.id;
    sku = product.sku;
    description.text = product.description;
    price.text = product.unitPrice.display.replaceFirst(r'$ ', '');
  }

  InvoiceItem get value => InvoiceItem(
    description: description.text.trim(),
    quantity: Quantity.tryParse(quantity.text)!,
    unitPrice: Money.tryParse(price.text)!,
    productId: productId,
    sku: sku,
    updateCatalogPrice: false,
  );

  void dispose() {
    description.dispose();
    quantity.dispose();
    price.dispose();
  }
}
