import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';

import 'client_name_lookup.dart';
import 'client_search/dateas_provider.dart';
import 'client_search/name_search_provider.dart';
import 'ui_words.dart';

class ClientLookup extends StatefulWidget {
  const ClientLookup({
    super.key,
    required this.padron,
    this.trace,
    this.offerNameLookup = true,
    this.nameProviders = const [DateasProvider()],
  });

  final PadronService padron;
  final bool offerNameLookup;
  final List<ClientNameProvider> nameProviders;
  final void Function(String)? trace;

  @override
  State<ClientLookup> createState() => _ClientLookupState();
}

class _ClientLookupState extends State<ClientLookup> {
  final _document = TextEditingController();
  List<Client> _results = const [];
  Client? _selected;
  String? _message;
  bool _loading = false;

  @override
  void dispose() {
    _document.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final input = _document.text.trim();
    final isDni = RegExp(r'^[0-9]{7,8}$').hasMatch(input);
    final isTaxId = RegExp(r'^(?:[0-9]{11}|[0-9]{2}-[0-9]{8}-[0-9])$')
        .hasMatch(input);
    if (!isDni && !isTaxId) {
      setState(
        () => _message =
            'Ingresá un DNI de 7 u 8 dígitos o un CUIT/CUIL de 11 dígitos.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _results = const [];
      _selected = null;
      _message = null;
    });
    final kind = isDni ? 'DNI' : 'CUIT/CUIL';
    final timer = Stopwatch()..start();
    widget.trace?.call(
      'Clientes: consulta por $kind${widget.padron.simulated ? " (simulada)" : ""}.',
    );
    try {
      final results = isDni
          ? await widget.padron.findByDni(input)
          : await widget.padron.findByTaxId(input.replaceAll('-', ''));
      widget.trace?.call(
        'Clientes: ${results.length} resultados (${timer.elapsedMilliseconds} ms).',
      );
      if (!mounted) return;
      setState(() {
        _results = results;
        _selected = results.length == 1 ? results.single : null;
        _message = results.isEmpty
            ? (isDni
                  ? 'El padrón no encontró ese DNI.'
                  : 'El padrón no encontró ese CUIT/CUIL.')
            : null;
      });
    } on ArcaProtocolException catch (failure) {
      widget.trace?.call(
        'Clientes: ARCA rechazó la consulta o devolvió una respuesta inesperada (${timer.elapsedMilliseconds} ms).',
      );
      if (mounted) setState(() => _message = failure.message);
    } catch (_) {
      widget.trace?.call(
        'Clientes: falló la consulta (${timer.elapsedMilliseconds} ms).',
      );
      if (mounted) {
        setState(
          () => _message = 'No se pudo consultar el padrón. Volvé a intentar.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _searchByName() async {
    final client = await showDialog<Client>(
      context: context,
      builder: (_) => ClientNameLookup(
        padron: widget.padron,
        providers: widget.nameProviders,
      ),
    );
    if (mounted && client != null) Navigator.pop(context, client);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const UiText('Buscar cliente por DNI o CUIT/CUIL'),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.padron.simulated)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: UiText('Padrón simulado. Probá con 10000001 o 10000002.'),
            ),
          TextField(
            controller: _document,
            enabled: !_loading,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            decoration: const InputDecoration(label: UiText('DNI o CUIT/CUIL')),
            onSubmitted: (_) {
              if (!_loading) _search();
            },
            onChanged: (_) => setState(() {
              _selected = null;
              _results = const [];
              _message = null;
            }),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _loading ? null : _search,
            child: const UiText('Buscar en padrón'),
          ),
          if (widget.offerNameLookup)
            TextButton(
              onPressed: _loading ? null : _searchByName,
              child: const UiText(clientNameLookupLabel),
            ),
          if (_loading) const LinearProgressIndicator(),
          if (_message case final message?) UiText(message),
          if (_results.length > 1)
            const UiText('Elegí el CUIT/CUIL del cliente.'),
          for (final client in _results)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(client.name),
              subtitle: Text(
                [client.taxId, client.address].nonNulls.join(' · '),
              ),
              selected: _selected == client,
              leading: Icon(
                _selected == client
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              onTap: () => setState(() => _selected = client),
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
        onPressed: _selected == null
            ? null
            : () => Navigator.pop(context, _selected),
        child: const UiText('Usar cliente'),
      ),
    ],
  );
}
