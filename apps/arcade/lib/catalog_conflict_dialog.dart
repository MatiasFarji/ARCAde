import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'storage/catalog_sync.dart';
import 'ui_words.dart';

typedef CatalogConflictChoice = ({List<String>? row});

class CatalogConflictButton extends StatelessWidget {
  const CatalogConflictButton(this.onPressed, {super.key});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: uiWords(context, 'Revisar cambios'),
    onPressed: onPressed,
    icon: Icon(Icons.sync_problem, color: Theme.of(context).colorScheme.error),
  );
}

String catalogTableLabel(String table) => switch (table) {
  'clients' => 'Clientes',
  'products' => 'Productos',
  _ => 'Plantillas',
};

Future<CatalogConflictChoice?> showCatalogConflict(
  BuildContext context,
  CatalogConflict conflict, {
  Map<String, String> groupNames = const {},
}) => showDialog<CatalogConflictChoice>(
  context: context,
  builder: (_) => LayoutBuilder(
    builder: (_, constraints) => _CatalogConflictDialog(
      conflict,
      groupNames: groupNames,
      width: math.min(640.0, math.max(180.0, constraints.maxWidth - 80)),
    ),
  ),
);

class _CatalogConflictDialog extends StatefulWidget {
  const _CatalogConflictDialog(
    this.conflict, {
    required this.width,
    required this.groupNames,
  });
  final Map<String, String> groupNames;
  final double width;
  final CatalogConflict conflict;

  @override
  State<_CatalogConflictDialog> createState() => _CatalogConflictDialogState();
}

class _CatalogConflictDialogState extends State<_CatalogConflictDialog> {
  final _choices = <int, int>{};
  int? _wholeChoice;
  CatalogConflict get _conflict => widget.conflict;
  late final _versions = <List<String>?>[
    _conflict.localDeleted ? null : _conflict.local,
    if (_conflict.remote.isEmpty) null else ..._conflict.remote,
  ];

  List<(String, String)> _fields(List<String> row) {
    switch (_conflict.table) {
      case 'clients':
        if (row[2] == 'grupo') {
          return [('Grupo', (jsonDecode(row[6]) as List).join(' / '))];
        }
        return [
          ('Nombre o razón social', row[1]),
          ('Domicilio', row[3]),
          ('Email', row[4]),
          ('Celular', row[5]),
          ('Grupo', widget.groupNames[row[6]] ?? row[6]),
          if (row.length >= 13)
            (
              'Tipo de persona',
              switch (row[12]) {
                'individual' => 'Persona física',
                'company' => 'Persona jurídica',
                _ => '',
              },
            ),
          if (row.length >= 12) ...[
            ('Nombres', row[10]),
            ('Apellidos', row[11]),
          ],
          if (row.length >= 10) ...[
            (
              'Género',
              switch (row.elementAtOrNull(7)) {
                'masculine' => 'Masculino',
                'feminine' => 'Femenino',
                _ => '',
              },
            ),
            ('Titulación', row.elementAtOrNull(8) ?? ''),
            ('Zona horaria', row.elementAtOrNull(9) ?? ''),
          ],
        ];
      case 'products':
        if (row[2] == 'grupo') return [('Grupo', row[1])];
        return [
          ('Descripción', row[1]),
          ('Precio', '${row[2]} ARS'),
          ('SKU', row[3]),
          ('Grupo', widget.groupNames[row[4]] ?? row[4]),
        ];
      default:
        final data = jsonDecode(row[3]);
        final config = data is Map ? Map.of(data) : null;
        final subject = config?.remove('subject')?.toString() ?? '';
        final body = config?.remove('body')?.toString() ?? '';
        final kind = config?.remove('kind')?.toString() ?? '';
        return [
          ('Alias', row[1]),
          ('Asunto', subject),
          ('Texto de la plantilla', body),
          ('Tipo de plantilla', kind),
          ('Configuración de la plantilla', jsonEncode(config ?? data)),
          ('Logo', row[4]),
          ('Firma', row[5]),
        ];
    }
  }

  String _source(BuildContext context, int index) {
    if (index == 0) return uiWords(context, 'En este dispositivo');
    final drive = uiWords(context, 'En Drive');
    if (_versions.length > 2) return '$drive $index';
    final modified = DateTime.tryParse(_conflict.modifiedAt.singleOrNull ?? '');
    if (modified == null) return drive;
    final local = modified.toLocal();
    final format = MaterialLocalizations.of(context);
    final date = format.formatCompactDate(local);
    final time = format.formatTimeOfDay(TimeOfDay.fromDateTime(local));
    return '$drive · $date $time';
  }

  List<int> get _columns => switch (_conflict.table) {
    'clients' => [
      1,
      3,
      4,
      5,
      6,
      if (_conflict.local.length >= 13) 12,
      if (_conflict.local.length >= 12) ...[10, 11],
      if (_conflict.local.length >= 10) ...[7, 8, 9],
    ],
    'products' => [1, 2, 3, 4],
    _ => [1],
  };

  bool get _mergeFields =>
      _versions.every((row) => row != null) &&
      (_conflict.table == 'templates' || _conflict.local[2] != 'grupo') &&
      (_conflict.table != 'templates' ||
          _versions.every((row) {
            final data = jsonDecode(row![3]);
            return data is Map &&
                data['subject'] is String &&
                data['body'] is String;
          }));

  List<String>? _selectedRow(bool merge) {
    if (!merge) return _versions[_wholeChoice!];
    final merged = [..._versions.first!];
    List<String> source(int field) => _versions[_choices[field] ?? 0]!;
    for (final (index, column) in _columns.indexed) {
      merged[column] = source(index)[column];
    }
    if (_conflict.table == 'templates') {
      final config = Map<String, dynamic>.from(jsonDecode(merged[3]) as Map);
      for (final (index, key) in ['subject', 'body'].indexed) {
        config[key] = (jsonDecode(source(index + 1)[3]) as Map)[key];
      }
      merged[3] = jsonEncode(config);
      final version = _versions
          .map((row) => int.tryParse(row![2]) ?? 0)
          .reduce((left, right) => left > right ? left : right);
      merged[2] = '${version + 1}';
    }
    return merged;
  }

  Widget _cell(Widget child, {VoidCallback? select, bool selected = false}) {
    return TableCell(
      verticalAlignment: TableCellVerticalAlignment.top,
      child: Material(
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : Colors.transparent,
        child: InkWell(
          onTap: select,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: select == null
                ? child
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        selected
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 16,
                      ),
                      const SizedBox(width: 5),
                      Expanded(child: child),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sample = _fields(_conflict.local);
    final values = [
      for (final row in _versions)
        row == null ? null : _fields(row).map((field) => field.$2).toList(),
    ];
    final differences = [
      for (final (index, _) in sample.indexed)
        if (values.map((row) => row?[index]).toSet().length > 1) index,
    ];
    final merge =
        _mergeFields &&
        differences.isNotEmpty &&
        (_conflict.table != 'templates' ||
            differences.every((field) => field < 3));
    final versionsPresent = _versions.every((row) => row != null);
    final onlyRevision =
        differences.isEmpty &&
        versionsPresent &&
        _conflict.table == 'templates';
    final heading = Theme.of(context).textTheme.labelLarge;
    return AlertDialog(
      title: const UiText('Revisar cambios'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      scrollable: true,
      content: SizedBox(
        width: widget.width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _conflict.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            UiText(
              merge
                  ? 'Elegí qué valor querés guardar en cada campo.'
                  : 'Elegí qué versión querés conservar.',
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: math.max(widget.width, 88.0 + 96.0 * _versions.length),
                child: Table(
                  columnWidths: const {0: FlexColumnWidth(0.85)},
                  border: TableBorder(
                    horizontalInside: BorderSide(
                      color: Theme.of(context).dividerColor,
                    ),
                    verticalInside: BorderSide(
                      color: Theme.of(context).dividerColor,
                    ),
                  ),
                  children: [
                    TableRow(
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                      ),
                      children: [
                        _cell(UiText('Campo', style: heading)),
                        for (final (index, _) in _versions.indexed)
                          _cell(Text(_source(context, index), style: heading)),
                      ],
                    ),
                    if (!versionsPresent)
                      TableRow(
                        children: [
                          _cell(UiText('Estado', style: heading)),
                          for (final row in _versions)
                            _cell(
                              UiText(
                                row == null
                                    ? 'Registro eliminado'
                                    : 'Registro disponible',
                              ),
                            ),
                        ],
                      ),
                    for (final field in differences)
                      if (versionsPresent ||
                          values.nonNulls.any((row) => row[field].isNotEmpty))
                        TableRow(
                          children: [
                            _cell(UiText(sample[field].$1, style: heading)),
                            for (final (index, row) in values.indexed)
                              _cell(
                                Text(
                                  row?[field].isNotEmpty == true
                                      ? row![field]
                                      : '—',
                                ),
                                selected: merge && _choices[field] == index,
                                select: merge
                                    ? () => setState(
                                        () => _choices[field] = index,
                                      )
                                    : null,
                              ),
                          ],
                        ),
                    if (onlyRevision)
                      TableRow(
                        children: [
                          _cell(
                            UiText('Versión de la plantilla', style: heading),
                          ),
                          for (final row in _versions) _cell(Text(row![2])),
                        ],
                      ),
                    if (!merge)
                      TableRow(
                        children: [
                          _cell(const SizedBox.shrink()),
                          for (final (index, _) in _versions.indexed)
                            _cell(
                              UiText(
                                'Conservar',
                                key: ValueKey(('keep', index)),
                              ),
                              selected: _wholeChoice == index,
                              select: () =>
                                  setState(() => _wholeChoice = index),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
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
          onPressed:
              (merge
                  ? differences.every(_choices.containsKey)
                  : _wholeChoice != null)
              ? () => Navigator.pop(context, (row: _selectedRow(merge)))
              : null,
          child: const UiText('Guardar versión elegida'),
        ),
      ],
    );
  }
}
