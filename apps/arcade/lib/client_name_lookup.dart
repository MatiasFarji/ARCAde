import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';

import 'client_search/dateas_provider.dart';
import 'client_search/name_search_provider.dart';
import 'ui_words.dart';

const clientNameLookupLabel = 'Buscar cliente por Nombre / Razón social (Beta)';

class ClientNameLookup extends StatefulWidget {
  const ClientNameLookup({
    super.key,
    required this.padron,
    this.providers = const [DateasProvider()],
  }) : assert(providers.length > 0);

  final PadronService padron;
  final List<ClientNameProvider> providers;

  @override
  State<ClientNameLookup> createState() => _ClientNameLookupState();
}

class _ClientNameLookupState extends State<ClientNameLookup> {
  static const _pageSize = 10;
  final _name = TextEditingController();
  final _scroll = ScrollController();
  final _matches = <ClientNameMatch>[];
  final _seen = <String>{};
  final _details = <String, Client>{};
  late var _provider = widget.providers.first;
  String? _query;
  String? _cursor;
  String? _message;
  ClientNameMatch? _selected;
  var _visible = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _selecting = false;
  bool _providerFailed = false;

  bool get _busy => _loading || _selecting;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _name.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_busy && !_providerFailed && _scroll.position.extentAfter < 120) {
      _loadMore();
    }
  }

  void _reset() {
    _query = null;
    _cursor = null;
    _selected = null;
    _matches.clear();
    _seen.clear();
    _visible = 0;
    _hasMore = false;
    _providerFailed = false;
    _message = null;
  }

  void _search() {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final query = _name.text.trim();
    setState(() {
      _reset();
      if (query.isEmpty) {
        _message = 'Ingresá un nombre o razón social.';
      } else {
        _query = query;
        _hasMore = true;
      }
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _loadMore();
  }

  Future<void> _loadMore() async {
    final query = _query;
    if (_busy || query == null || (!_hasMore && _visible == _matches.length)) {
      return;
    }
    final limit = _visible + _pageSize;
    setState(() {
      _loading = true;
      _providerFailed = false;
      _message = null;
    });
    try {
      while (_matches.length < limit && _hasMore) {
        final page = await _provider.search(query, cursor: _cursor);
        if (!mounted) return;
        _matches.addAll(page.matches.where((match) => _seen.add(match.taxId)));
        _hasMore = page.nextCursor != null && page.nextCursor != _cursor;
        _cursor = page.nextCursor;
      }
      setState(() {
        _visible = _matches.length < limit ? _matches.length : limit;
        if (_visible == 0) _message = 'No se encontraron coincidencias.';
      });
    } on Exception {
      if (mounted) {
        setState(() => _providerFailed = true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<Client?> _findClient(ClientNameMatch match) async {
    if (_details[match.taxId] case final cached?) return cached;
    final clients = await widget.padron.findByTaxId(match.taxId);
    final client = clients
        .where((client) => client.taxId == match.taxId)
        .firstOrNull;
    if (client != null) _details[match.taxId] = client;
    return client;
  }

  Future<void> _showDetails(ClientNameMatch match) async {
    Future<Client?>? details;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(match.name),
        scrollable: true,
        content: FutureBuilder<Client?>(
          future: details ??= _findClient(match),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return const UiText('No se pudo consultar el padrón.');
            }
            final address = snapshot.data?.address?.trim() ?? '';
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(match.taxId),
                const UiText('Domicilio fiscal'),
                if (address.isEmpty)
                  const UiText('El padrón no informó un domicilio fiscal.')
                else
                  Text(address),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<void> _useClient(ClientNameMatch selected) async {
    setState(() {
      _selecting = true;
      _message = null;
    });
    try {
      final client = await _findClient(selected);
      if (!mounted) return;
      if (client != null) {
        Navigator.pop(context, client);
      } else {
        setState(() => _message = 'El padrón no encontró ese CUIT/CUIL.');
      }
    } on Exception {
      if (mounted) setState(() => _message = 'No se pudo consultar el padrón.');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Widget _result(ClientNameMatch match) {
    final location = [
      match.locality,
      match.province,
    ].where((part) => part.isNotEmpty).toSet().join(', ');
    final age = match.age;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      selected: identical(_selected, match),
      leading: Icon(
        identical(_selected, match)
            ? Icons.radio_button_checked
            : Icons.radio_button_unchecked,
      ),
      title: Text(match.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              match.taxId,
              if (age != null)
                '${match.approximateAge ? '≈' : ''}$age ${uiWords(context, 'años')}',
              if (location.isNotEmpty) location,
            ].join(' · '),
          ),
          TextButton(
            onPressed: _busy ? null : () => _showDetails(match),
            child: const UiText('Ver más detalles'),
          ),
        ],
      ),
      onTap: _busy ? null : () => setState(() => _selected = match),
    );
  }

  Widget _searchFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DropdownButtonFormField<ClientNameProvider>(
        initialValue: _provider,
        isExpanded: true,
        decoration: const InputDecoration(
          label: UiText('Proveedor de terceros'),
        ),
        items: [
          for (final provider in widget.providers)
            DropdownMenuItem(value: provider, child: Text(provider.name)),
        ],
        onChanged: _busy || widget.providers.length == 1
            ? null
            : (provider) => setState(() {
                _provider = provider!;
                _reset();
              }),
      ),
      const SizedBox(height: 8),
      const UiText(
        'Esta funcionalidad utiliza un proveedor de terceros para la búsqueda.',
        style: TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _name,
        enabled: !_busy,
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          label: UiText('Nombre / Razón social'),
        ),
        onChanged: (_) => setState(_reset),
        onSubmitted: (_) => _search(),
      ),
      TextButton(
        onPressed: _busy ? null : _search,
        child: const UiText('Buscar'),
      ),
      if (_visible == 0 && _message != null) UiText(_message!),
      if (_visible == 0 && _providerFailed)
        const UiText('No se pudo consultar el proveedor.'),
      if (_loading && _visible == 0) const LinearProgressIndicator(),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final showFooter =
        _visible > 0 && (_loading || _hasMore || _visible < _matches.length);
    return AlertDialog(
      title: const UiText(clientNameLookupLabel),
      content: SizedBox(
        width: 480,
        height: MediaQuery.sizeOf(context).height * .48,
        child: ListView.builder(
          controller: _scroll,
          itemCount: 1 + _visible + (showFooter ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == 0) return _searchFields();
            if (index <= _visible) return _result(_matches[index - 1]);
            if (_loading) return const LinearProgressIndicator();
            return Column(
              children: [
                if (_providerFailed)
                  const UiText('No se pudo consultar el proveedor.'),
                TextButton(
                  onPressed: _busy ? null : _loadMore,
                  child: const UiText('Cargar más resultados'),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        if (_selecting) const LinearProgressIndicator(),
        if (_visible > 0 && _message != null) UiText(_message!),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('Cancelar'),
        ),
        FilledButton(
          onPressed: _busy || _selected == null
              ? null
              : () => _useClient(_selected!),
          child: const UiText('Usar cliente'),
        ),
      ],
    );
  }
}
