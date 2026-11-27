import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'arca_certificate.dart';
import 'src/soap_client.dart';
import 'src/point_of_sale.dart';

typedef ArcaIssuerTax = ({
  String id,
  String period,
  String description,
  bool active,
});

final class ArcaCertificatePortal {
  ArcaCertificatePortal(this.client, {this.trace});

  final http.Client client;
  final void Function(String)? trace;
  final _cookies = <String, Map<String, Cookie>>{};
  static const _auth = 'https://auth.afip.gob.ar';
  static const _portal = 'https://portalcf.cloud.afip.gob.ar';
  static const _admin = 'https://serviciosweb.afip.gob.ar';
  static const _login = '$_auth/contribuyente_/login.xhtml';
  static const _relations = '$_admin/ClaveFiscal/AdminRel';
  static const _constanciaService = 'ws://ws_sr_constancia_inscripcion';
  static const _services = {
    'ws://ws_sr_padron_a13': 'Padrón A13',
    'ws://wsfe': 'Facturación Electrónica (WSFE)',
    _constanciaService: 'Constancia de Inscripción',
  };
  static const _aliasList = '$_admin/clavefiscal/adminrel/verCertificado.aspx';
  static const _newAlias =
      '$_admin/clavefiscal/adminrel/agregarCertificado.aspx';
  static const _detail = '$_admin/clavefiscal/adminrel/detalleCertificado.aspx';
  static const _renew =
      '$_admin/clavefiscal/adminrel/agregarNuevoCertificado.aspx';
  static const _hosts = {
    'auth.afip.gob.ar',
    'portalcf.cloud.afip.gob.ar',
    'serviciosweb.afip.gob.ar',
    'fes.afip.gob.ar',
  };

  Future<String> issue({
    required String cuit,
    required String password,
    required String csr,
    required Future<bool> Function(String) matches,
    bool resume = false,
    Future<void> Function(String)? beforeServiceAuthorization,
    SelectArcaPointOfSale? selectPointOfSale,
    Future<void> Function(int)? onPointOfSaleVerified,
    Future<void> Function(List<ArcaIssuerTax>)? onIssuerTaxes,
  }) async {
    try {
      trace?.call('ARCA portal: iniciando acceso con clave fiscal.');
      final pem = await _issue(cuit, password, csr, matches, resume);
      if (beforeServiceAuthorization != null) {
        await beforeServiceAuthorization(pem);
        await _authorizeServices(cuit);
        if (selectPointOfSale != null) {
          try {
            final point = await _ensurePointOfSale(cuit, selectPointOfSale);
            if (point != null) await onPointOfSaleVerified?.call(point);
          } on ArcaProtocolException catch (error) {
            trace?.call('ARCA PVEL: ${error.message}');
            throw ArcaProtocolException(
              'El certificado quedó guardado. ${error.message}',
            );
          }
        }
      }
      if (onIssuerTaxes != null) {
        await onIssuerTaxes(await _readIssuerTaxes(cuit));
      }
      return pem;
    } finally {
      _cookies.clear();
      trace?.call('ARCA portal: cookies de la sesión descartadas localmente.');
    }
  }

  Future<String> _issue(
    String cuit,
    String password,
    String csr,
    Future<bool> Function(String) matches,
    bool resume,
  ) async {
    await _signIn(cuit, password);
    await _openService(
      cuit,
      'arfe_certificado',
      '$_admin/claveFiscal/adminRel/default.aspx',
    );
    await _page('$_admin/claveFiscal/adminRel/selectAuthority.aspx');

    var list = await _page(_aliasList);
    var target = _aliasTarget(list);
    if (target == null) {
      final form = await _page(_newAlias);
      await _upload(_newAlias, form, csr, {
        'txtAliasCertificado': arcadeCertificateAlias,
        ..._imageClick('cmdIngresar'),
      }, expected: _aliasList);
      list = await _page(_aliasList);
      target = _aliasTarget(list);
      if (target == null) {
        throw const ArcaProtocolException(
          'ARCA todavía no muestra el alias arcade.',
        );
      }
      await _select(list, target);
    } else {
      await _select(list, target);
      if (resume) {
        final found = await _downloadMatching(matches);
        if (found != null) return found;
      }
      final details = await _page(_detail);
      final form = await _submit(_detail, {
        ..._hidden(details),
        ..._imageClick('cmdIngresar'),
      });
      await _upload(
        _renew,
        form,
        csr,
        _imageClick('cmdIngresar'),
        expected: _detail,
      );
    }

    final pem = await _downloadMatching(matches);
    if (pem == null) {
      throw const ArcaProtocolException(
        'ARCA todavía no devolvió un certificado que corresponda a la solicitud.',
      );
    }
    return pem;
  }

  Future<void> _signIn(String cuit, String password) async {
    final start = await _page(_login);
    _checkChallenge(start);
    final session = _cookies['auth.afip.gob.ar']?['JSESSIONID']?.value;
    if (session == null || !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(session)) {
      throw const ArcaProtocolException('ARCA no inició una sesión de acceso.');
    }
    final identify = await _submit('$_login;jsessionid=$session', {
      'F1': 'F1',
      'F1:username': cuit,
      'F1:btnSiguiente': 'Siguiente',
      'javax.faces.ViewState': _field(start, 'javax.faces.ViewState'),
    });
    _checkChallenge(identify);
    final passwordPage = await _submit(
      '$_auth/contribuyente_/loginClave.xhtml',
      {
        'F1': 'F1',
        'F1:captcha': _value(identify, 'F1:captcha') ?? '',
        'F1:username': cuit,
        'F1:password': password,
        'F1:btnIngresar': 'Ingresar',
        'javax.faces.ViewState': _field(identify, 'javax.faces.ViewState'),
      },
    );
    _checkChallenge(passwordPage);
    final jwt = _value(passwordPage, 'jwt');
    if (jwt == null) {
      throw const ArcaProtocolException(
        'ARCA no aceptó el inicio de sesión. Revisá las credenciales o ingresá al portal para verificar tu cuenta.',
      );
    }
    trace?.call('ARCA portal: autenticación aceptada.');
    await _submit('$_portal/portal/login', {'jwt': jwt}, origin: _auth);
  }

  Future<int?> configurePointOfSale({
    required String cuit,
    required String password,
    required SelectArcaPointOfSale? select,
    bool authorizeServices = false,
    Future<void> Function(List<ArcaIssuerTax>)? onIssuerTaxes,
  }) async {
    try {
      await _signIn(cuit, password);
      if (authorizeServices) await _authorizeServices(cuit);
      final point = select == null
          ? null
          : await _ensurePointOfSale(cuit, select);
      if (onIssuerTaxes != null) {
        await onIssuerTaxes(await _readIssuerTaxes(cuit));
      }
      return point;
    } on ArcaProtocolException catch (error) {
      trace?.call('ARCA PVEL: ${error.message}');
      rethrow;
    } finally {
      _cookies.clear();
    }
  }

  Future<List<ArcaIssuerTax>> issuerTaxes({
    required String cuit,
    required String password,
  }) async {
    try {
      await _signIn(cuit, password);
      return await _readIssuerTaxes(cuit);
    } finally {
      _cookies.clear();
      trace?.call('ARCA portal: cookies de la sesión descartadas localmente.');
    }
  }

  Future<List<ArcaIssuerTax>> _readIssuerTaxes(String cuit) async {
    try {
      final response = await _send(
        http.Request('GET', Uri.parse('$_portal/portal/api/impuestos/$cuit'))
          ..headers['Accept'] = 'application/json',
      );
      final payload = jsonDecode(utf8.decode(response.bodyBytes));
      if (payload is! Map ||
          payload['errorId'] != null ||
          payload['data'] is! List) {
        throw const FormatException('Listado de impuestos inválido.');
      }
      final taxes = <ArcaIssuerTax>[
        for (final row in payload['data'] as List)
          if (row is Map && row['id'] != null && row['descripcion'] is String)
            (
              id: row['id'].toString(),
              period: row['periodo']?.toString() ?? '',
              description: row['descripcion'] as String,
              active: row['activo'] == true,
            ),
      ];
      trace?.call(
        'ARCA portal: impuestos del emisor consultados (${taxes.length} registros).',
      );
      return taxes;
    } on Exception catch (error) {
      trace?.call(
        'ARCA portal: no se pudo leer impuestos del emisor (${error.runtimeType}).',
      );
      return const [];
    }
  }

  Future<http.Response> _openService(
    String cuit,
    String service,
    String url,
  ) async {
    final label = switch (service) {
      'arfe_certificado' => 'Administrador de Certificados Digitales',
      'adminrel' => 'Administrador de Relaciones',
      'pvel' => 'Administración de Puntos de Venta y Domicilios',
      _ => 'servicio seleccionado',
    };
    final endpoint = '$_portal/portal/api/servicios/$cuit/servicio/$service';
    trace?.call('ARCA portal: solicitando acceso a $label.');
    final http.Response authorization;
    try {
      final action = service == 'arfe_certificado'
          ? await _certificateAuthorizationAction(endpoint, cuit)
          : 'autorizacion';
      authorization = await _send(
        http.Request('GET', Uri.parse('$endpoint/$action'))
          ..headers['Accept'] = 'application/json',
      );
    } on ArcaProtocolException catch (failure) {
      trace?.call('ARCA portal: falló el acceso a $label. ${failure.message}');
      throw ArcaProtocolException(
        'No se pudo abrir $label. ${failure.message} '
        'Verificá que el servicio esté disponible para ese CUIT en Mi ARCA.',
      );
    }
    final Object? sso;
    try {
      sso = jsonDecode(authorization.body);
    } on FormatException {
      throw const ArcaProtocolException(
        'ARCA no habilitó el acceso al servicio seleccionado.',
      );
    }
    if (sso is! Map || sso['token'] is! String || sso['sign'] is! String) {
      throw const ArcaProtocolException(
        'ARCA no habilitó el acceso al servicio seleccionado.',
      );
    }
    return _send(
      _form(url, {
        'token': sso['token'] as String,
        'sign': sso['sign'] as String,
      }, origin: _portal),
      follow: false,
    );
  }

  Future<String> _certificateAuthorizationAction(
    String endpoint,
    String cuit,
  ) async {
    final uri = Uri.parse(endpoint);
    final response = await _send(
      http.Request('GET', uri)..headers['Accept'] = 'application/json',
    );
    final info = _parseCertificateServiceResponse(response);
    final service = info['servicio'];
    if (service is! Map || service['serviceName'] != 'arfe_certificado') {
      throw const ArcaProtocolException(
        'ARCA devolvió información de un servicio distinto.',
      );
    }
    if (info['adherido'] == true) {
      trace?.call(
        'ARCA portal: Administración de Certificados Digitales ya adherida.',
      );
      return 'autorizacion';
    }
    if (info['adherido'] != false || service['pedible'] != true) {
      throw const ArcaProtocolException(
        'ARCA no ofrece la adhesión a Administración de Certificados Digitales para esta cuenta.',
      );
    }
    trace?.call(
      'ARCA portal: incorporando Administración de Certificados Digitales.',
    );
    final relation = _parseCertificateServiceResponse(
      await _send(
        http.Request('POST', uri)
          ..headers['Accept'] = 'application/json'
          ..headers['Origin'] = _portal,
        follow: false,
      ),
    );
    final addedService = relation['servicio'];
    if (addedService is! Map ||
        addedService['serviceName'] != 'arfe_certificado' ||
        relation['cuitRepresentado'].toString() != cuit ||
        relation['cuitRepresentante'].toString() != cuit ||
        relation['cuitDador'].toString() != cuit) {
      throw const ArcaProtocolException(
        'ARCA no confirmó la adhesión del servicio para el CUIT ingresado.',
      );
    }
    trace?.call(
      'ARCA portal: adhesión a Administración de Certificados Digitales confirmada.',
    );
    return 'autorizacionAdherido';
  }

  static Map<String, dynamic> _parseCertificateServiceResponse(
    http.Response response,
  ) {
    try {
      final result = jsonDecode(response.body);
      if (result is Map<String, dynamic>) return result;
    } on FormatException {
      // Do not include portal content in errors or diagnostic messages.
    }
    throw const ArcaProtocolException(
      'ARCA devolvió una respuesta inesperada al verificar la adhesión.',
    );
  }

  static const _pvel = 'https://fes.afip.gob.ar/pvel/jsp';
  static const _pointName = 'ARCAde';
  static const _wsfeModes = {'MAW', 'RAW'};

  Future<int?> _ensurePointOfSale(
    String cuit,
    SelectArcaPointOfSale select,
  ) async {
    trace?.call('ARCA PVEL: verificando los puntos de venta.');
    final handoff = await _openService(cuit, 'pvel', '$_pvel/index.jsp');
    final next = handoff.headers['location'];
    if (handoff.statusCode != 302 || next == null) {
      throw const ArcaProtocolException(
        'ARCA no abrió el servicio de puntos de venta.',
      );
    }
    final selector = await _page(_pvelUrl(next).toString());
    final choices = selector.querySelectorAll(
      'form[name="seleccionaEmpresaForm"] .btn_empresa',
    );
    if (choices.isEmpty) {
      _requirePvelOwner(selector, cuit);
    } else {
      final matched = choices.where(
        (item) => (item.attributes['value'] ?? '')
            .replaceAll(RegExp(r'[^0-9]'), '')
            .contains(cuit),
      );
      final choice = matched.length == 1
          ? matched.single
          : (choices.length == 1 ? choices.single : null);
      final index = RegExp(r"""\.value\s*=\s*['"]([0-9]+)['"]""")
          .firstMatch(choice?.attributes['onclick'] ?? '')?[1];
      if (index == null) {
        throw const ArcaProtocolException(
          'Elegí el contribuyente en el servicio de Puntos de Venta de ARCA.',
        );
      }
      final menu = await _page(
        Uri.parse('$_pvel/setearContribuyente.do')
            .replace(queryParameters: {'idContribuyente': index})
            .toString(),
      );
      _requirePvelOwner(menu, cuit);
    }

    final page = await _page('$_pvel/abmPuntosVenta.do');
    _requirePvelOwner(page, cuit);
    var points = await _pvelPoints(cuit);
    if (_arcadePoint(points) case final existing?) {
      trace?.call('ARCA PVEL: punto ARCAde habilitado encontrado.');
      return existing;
    }

    final rawModes = RegExp(r'sistemasAltaPV\s*=\s*(\[[^;]*?\])\s*;')
        .firstMatch(page.outerHtml)?[1];
    final modes = rawModes == null ? null : jsonDecode(rawModes);
    final supported = {
      if (modes is List)
        for (final mode in modes.whereType<Map>())
          if (_wsfeModes.contains(mode['clave'])) mode['clave'] as String,
    };
    if (supported.length != 1) {
      throw const ArcaProtocolException(
        'ARCA no mostró una modalidad Web Services disponible para este CUIT.',
      );
    }
    final addresses = _pvelOptions(page, 'codTipoDomicilio');
    final activities = _pvelOptions(page, 'idActividad');
    trace?.call(
      'ARCA PVEL: opciones de alta (domicilios: ${addresses.length}, '
      'actividades: ${activities.length}).',
    );
    if (addresses.isEmpty || activities.isEmpty) {
      throw const ArcaProtocolException(
        'ARCA requiere un domicilio y una actividad declarados para configurar el punto ARCAde.',
      );
    }
    final selection = await select(addresses, activities);
    if (selection == null) return null;
    if (!addresses.any((item) => item.id == selection.address) ||
        !activities.any((item) => item.id == selection.activity)) {
      throw const ArcaProtocolException(
        'El domicilio o la actividad ya no están disponibles.',
      );
    }
    points = await _pvelPoints(cuit);
    if (_arcadePoint(points) case final existing?) return existing;
    final occupied = {
      for (final point in points) int.tryParse('${point['pveNro']}'),
    };
    final number = Iterable<int>.generate(
      99998,
      (index) => index + 1,
    ).firstWhere((candidate) => !occupied.contains(candidate), orElse: () => 0);
    if (number == 0) {
      throw const ArcaProtocolException(
        'ARCA no tiene un número de punto de venta libre.',
      );
    }

    trace?.call('ARCA PVEL: solicitando el alta del punto ARCAde.');
    final response = await _pvelPost('altaPuntoVenta.do', {
      'pveNro': '$number',
      'pveNombreFantasia': _pointName,
      'pveDominio': '',
      'sisCodigo': supported.single,
      'codTipoDomicilio': selection.address,
      'idActividad': selection.activity,
    });
    if (response['rta'] != 'ok') {
      throw const ArcaProtocolException(
        'ARCA rechazó el alta del punto ARCAde. Revisá la configuración en el portal.',
      );
    }
    final verified = _arcadePoint(await _pvelPoints(cuit));
    if (verified == null) {
      throw const ArcaProtocolException(
        'ARCA aceptó el alta, pero el punto ARCAde todavía no aparece habilitado.',
      );
    }
    trace?.call('ARCA PVEL: punto ARCAde habilitado después del alta.');
    return verified;
  }

  static Uri _pvelUrl(String value) {
    final uri = Uri.parse('$_pvel/index.jsp').resolve(value);
    if (uri.scheme != 'https' ||
        uri.host != 'fes.afip.gob.ar' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/pvel/jsp/')) {
      throw const ArcaProtocolException(
        'ARCA devolvió una redirección inesperada para Puntos de Venta.',
      );
    }
    return uri;
  }

  static void _requirePvelOwner(Document page, String cuit) {
    final owner = page
        .querySelectorAll('#encabezado_usuario tr')
        .where(
          (row) =>
              (row.querySelector('th')?.text ?? '').contains('Representando a'),
        )
        .firstOrNull
        ?.querySelector('td')
        ?.text
        .trim();
    if (owner == null || !owner.startsWith('$cuit ')) {
      throw const ArcaProtocolException(
        'El CUIT representado en Puntos de Venta no coincide con el certificado.',
      );
    }
  }

  static List<ArcaPointOfSaleOption> _pvelOptions(
    Document page,
    String field,
  ) => [
    for (final option in page.querySelectorAll(
      'select#frmAlta_$field option, '
      'form#frmAlta select[name="$field"] option, '
      'select.formData[name="$field"] option',
    ))
      if (option.attributes['value'] case final value? when value.isNotEmpty)
        (id: value, label: option.attributes['title'] ?? option.text.trim()),
  ];

  Future<Map<String, dynamic>> _pvelPost(
    String action,
    Map<String, String> fields,
  ) async {
    final response = await _send(
      _form('$_pvel/$action', {...fields, 'rt': 'A'})
        ..headers['X-Requested-With'] = 'XMLHttpRequest'
        ..headers['Accept'] = 'application/json',
    );
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      throw const FormatException();
    } on FormatException {
      throw const ArcaProtocolException(
        'ARCA devolvió una respuesta inesperada de Puntos de Venta.',
      );
    }
  }

  Future<List<Map<String, dynamic>>> _pvelPoints(String cuit) async {
    final points = <Map<String, dynamic>>[];
    for (var page = 1; ; page++) {
      final response = await _pvelPost('consultaPuntosVenta.do', {
        'title': 'Listado de Puntos de Venta / Emisi&oacute;n',
        if (page > 1) 'page[number]': '$page',
      });
      final data = response['data'];
      if (response['rta'] != 'ok' || data is! Map) {
        trace?.call(
          'ARCA PVEL: el listado no devolvió una respuesta de éxito con datos.',
        );
        throw const ArcaProtocolException(
          'ARCA no devolvió el listado completo de puntos de venta.',
        );
      }
      final rows = data['pageList'];
      final count = int.tryParse('${data['maxRecords']}');
      final reportsCompleteFirstPage =
          page == 1 &&
          data['maxPages'] == null &&
          count != null &&
          rows is List &&
          count == rows.length;
      final maxPages = reportsCompleteFirstPage
          ? 1
          : int.tryParse('${data['maxPages']}');
      final pageNumber = int.tryParse('${data['pageNumber']}');
      if (page == 1 &&
          count == 0 &&
          (rows == null || (rows is List && rows.isEmpty))) {
        trace?.call(
          'ARCA PVEL: el listado confirma que el CUIT no tiene puntos de venta.',
        );
        return points;
      }
      if (rows is! List ||
          rows.isEmpty ||
          maxPages == null ||
          maxPages < 1 ||
          (page > 1 && pageNumber == null) ||
          (pageNumber != null && pageNumber != page)) {
        trace?.call(
          'ARCA PVEL: listado incompleto (filas: ${rows is List ? rows.length : 'ausentes'}, '
          'total: ${count ?? 'ausente'}, páginas: ${maxPages ?? 'ausentes'}).',
        );
        throw const ArcaProtocolException(
          'ARCA no devolvió el listado completo de puntos de venta.',
        );
      }
      for (final row in rows) {
        if (row is! Map<String, dynamic> ||
            '${row['cuit']}' != cuit ||
            int.tryParse('${row['pveNro']}') == null) {
          throw const ArcaProtocolException(
            'ARCA devolvió un punto de venta inesperado.',
          );
        }
        points.add(row);
      }
      if (page >= maxPages) {
        if (count != null && points.length != count) {
          throw const ArcaProtocolException(
            'La cantidad de puntos de venta recibida no coincide con el total informado por ARCA.',
          );
        }
        return points;
      }
    }
  }

  static int? _arcadePoint(List<Map<String, dynamic>> points) {
    final eligible = points
        .where(
          (point) =>
              '${point['nombreFantasia']}'.trim().toLowerCase() ==
                  _pointName.toLowerCase() &&
              _wsfeModes.contains(point['sisCodigo']) &&
              point['esBaja'] == 'N' &&
              point['estaBloqueado'] == 'N',
        )
        .toList();
    if (eligible.length > 1) {
      throw const ArcaProtocolException(
        'Hay más de un punto ARCAde habilitado en ARCA. Dejá uno solo y verificá de nuevo.',
      );
    }
    return eligible.isEmpty ? null : int.parse('${eligible.single['pveNro']}');
  }

  Future<void> _authorizeServices(String cuit) async {
    final failures = <String>[];
    String describe(Exception error) => switch (error) {
      ArcaProtocolException(:final message) => message,
      TimeoutException() => 'Se agotó el tiempo de espera.',
      http.ClientException() => 'Falló la conexión con el portal.',
      _ => 'No se pudo interpretar la respuesta del portal.',
    };

    Document? authority;
    try {
      await _openService(cuit, 'adminrel', '$_relations/default.aspx');
      authority = await _page('$_relations/selectAuthority.aspx');
    } on Exception catch (error) {
      trace?.call(
        'ARCA portal: Administrador de Relaciones sin confirmar. ${describe(error)}',
      );
    }

    final sessionOpened = authority != null;
    for (final entry in _services.entries) {
      final label = entry.value;
      final required = entry.key != _constanciaService;
      if (!sessionOpened) {
        if (required) failures.add(label);
        continue;
      }
      try {
        trace?.call('ARCA portal: iniciando autorización de $label.');
        final landing = authority;
        authority = null;
        final main = landing?.querySelector('[name="cmdNuevaRelacion"]') != null
            ? landing!
            : await _page('$_relations/main.aspx');
        await _authorizeService(cuit, entry.key, label, main);
      } on Exception catch (error) {
        if (required) failures.add(label);
        trace?.call(
          'ARCA portal: $label, autorización sin confirmar. ${describe(error)}',
        );
      }
    }
    if (failures.isNotEmpty) {
      throw ArcaProtocolException(
        'El certificado quedó guardado. ARCA no confirmó el permiso de '
        '${failures.join(' y ')}. Revisá la relación desde Autorizar servicios en Configuración.',
      );
    }
  }

  Future<void> _authorizeService(
    String cuit,
    String serviceId,
    String label,
    Document main,
  ) async {
    final relation = '$_relations/relationAdd.aspx';
    final initial = await _submit('$_relations/main.aspx', {
      ..._hidden(main),
      ..._imageClick('cmdNuevaRelacion'),
    });
    _requireRepresented(initial, cuit);
    await _submit(relation, {
      ..._hidden(initial),
      ..._imageClick('cmdBuscarServicio'),
    });

    final selectedUri = Uri.parse(relation).replace(
      queryParameters: {'representado': cuit, 'servicename': serviceId},
    );
    final service = await _page(selectedUri.toString());
    _requireRepresented(service, cuit);
    _requireService(service, serviceId);
    final candidates = await _submit(selectedUri.toString(), {
      ..._hidden(service),
      ..._imageClick('cmdBuscarUsuario'),
    });

    const computerField = 'cboComputadoresAdministrados';
    final expected = base64.encode(
      utf8.encode('$cuit:$arcadeCertificateAlias'),
    );
    final option = candidates
        .querySelectorAll('select[name="$computerField"] option')
        .where(
          (item) =>
              item.attributes['value'] == expected &&
              item.text.trim().toLowerCase() == arcadeCertificateAlias,
        )
        .firstOrNull;
    if (option == null) {
      throw const ArcaProtocolException(
        'ARCA no mostró el computador fiscal arcade.',
      );
    }
    final userSearch = Uri.parse('$_relations/userSearch.aspx')
        .replace(
          queryParameters: {'representado': cuit, 'serviceName': serviceId},
        )
        .toString();
    final selected = await _submit(userSearch, {
      ..._hidden(candidates),
      '__EVENTTARGET': computerField,
      '__EVENTARGUMENT': '',
      computerField: expected,
      'txtRepresentante': '',
    });
    if (selected
            .querySelector('select[name="$computerField"] option[selected]')
            ?.attributes['value'] !=
        expected) {
      throw const ArcaProtocolException(
        'ARCA no confirmó el computador fiscal seleccionado.',
      );
    }
    final confirmation = await _submit(userSearch, {
      ..._hidden(selected),
      '__EVENTTARGET': '',
      '__EVENTARGUMENT': '',
      computerField: expected,
      ..._imageClick('cmdSeleccionarServicio'),
    });
    _requireRepresented(confirmation, cuit);
    _requireService(confirmation, serviceId);
    final representative =
        confirmation.querySelector('#lblRepresentante')?.text ?? '';
    if (!representative.toLowerCase().contains('computador fiscal') ||
        !RegExp(r'\barcade\b', caseSensitive: false).hasMatch(representative) ||
        !representative.replaceAll(RegExp(r'[^0-9]'), '').contains(cuit)) {
      throw const ArcaProtocolException(
        'ARCA devolvió un representante distinto.',
      );
    }
    final confirmUri = selectedUri.replace(
      queryParameters: {
        'representado': cuit,
        'serviceName': serviceId,
        'representante': expected,
      },
    );
    final receipt = await _submit(confirmUri.toString(), {
      ..._hidden(confirmation),
      ..._imageClick('cmdGenerarRelacion'),
    });
    final portalMessage = (receipt.querySelector('#lblMensaje')?.text ?? '')
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (RegExp(r'^la autorizaci[oó]n(?:\s*:[^<>]*)?\s+ya existe[.!]?$')
            .hasMatch(portalMessage) &&
        (!portalMessage.contains('ws://') ||
            (portalMessage.contains('-$serviceId-') &&
                portalMessage.contains('($cuit-$arcadeCertificateAlias)')))) {
      trace?.call(
        'ARCA portal: $label, ARCA respondió «La autorización ya existe».',
      );
      return;
    }
    if (portalMessage.isNotEmpty) {
      final reason = portalMessage.contains('no debe ser igual al autorizado')
          ? 'El dador de la autorización no debe ser igual al autorizado.'
          : 'El portal mostró un mensaje de error al confirmar la relación.';
      throw ArcaProtocolException(reason);
    }

    final result = receipt.outerHtml;
    if (!result.contains('formularioF3283E.aspx') ||
        !result.contains('aceptada=True') ||
        !result.contains('|$serviceId|') ||
        !result.contains(expected)) {
      throw const ArcaProtocolException(
        'ARCA no devolvió la constancia de autorización.',
      );
    }
    trace?.call(
      'ARCA portal: $label, autorización confirmada mediante constancia F.3283/E.',
    );
  }

  static void _requireRepresented(Document page, String cuit) {
    final options = page.querySelectorAll('#cboRepresentado option');
    final owner =
        page.querySelector('#cboRepresentado option[selected]') ??
        (options.length == 1 ? options.single : null);
    if (owner?.attributes['value'] != cuit) {
      throw const ArcaProtocolException(
        'ARCA devolvió un CUIT representado distinto.',
      );
    }
  }

  static void _requireService(Document page, String serviceId) {
    final action = page.querySelector('form#_ctl0')?.attributes['action'];
    final query = action == null ? null : Uri.tryParse(action)?.queryParameters;
    if ((query?['servicename'] ?? query?['serviceName']) != serviceId) {
      throw const ArcaProtocolException(
        'ARCA devolvió un servicio distinto del solicitado.',
      );
    }
  }

  Future<void> _select(Document list, String target) async {
    final page = await _submit(_aliasList, {
      ..._hidden(list),
      '__EVENTTARGET': target,
      '__EVENTARGUMENT': '',
    });
    _field(page, '__VIEWSTATE');
  }

  Future<void> _upload(
    String url,
    Document page,
    String csr,
    Map<String, String> fields, {
    required String expected,
  }) async {
    trace?.call('ARCA portal: cargando solicitud de certificado.');

    final request = http.MultipartRequest('POST', Uri.parse(url))
      ..headers['Origin'] = _admin
      ..fields.addAll({..._hidden(page), ...fields})
      ..files.add(
        http.MultipartFile.fromString(
          'archivo',
          csr,
          filename: 'arcade.csr',
          contentType: MediaType('application', 'pkcs10'),
        ),
      );
    final http.Response response;
    try {
      response = await _send(request, follow: false);
    } on TimeoutException {
      throw const ArcaProtocolException(
        'ARCA no confirmó la carga. La solicitud local quedó guardada para verificar al reintentar.',
      );
    } on http.ClientException {
      throw const ArcaProtocolException(
        'La respuesta de ARCA se interrumpió. La solicitud local quedó guardada para verificar al reintentar.',
      );
    }
    final location = response.headers['location'];
    if (response.statusCode != 302 ||
        location == null ||
        Uri.parse(url).resolve(location).path.toLowerCase() !=
            Uri.parse(expected).path.toLowerCase()) {
      throw const ArcaProtocolException(
        'ARCA rechazó la carga del certificado. Revisá el alias y el estado de la cuenta en el portal.',
      );
    }
  }

  Future<String?> _downloadMatching(
    Future<bool> Function(String) matches,
  ) async {
    var details = await _page(_detail);
    final targets = details
        .querySelectorAll('input[alt="Descargar"][name]')
        .map((item) => item.attributes['name']!)
        .toList();
    for (final target in targets.reversed.take(20)) {
      final response = await _send(
        _form(_detail, {..._hidden(details), ..._imageClick(target)}),
      );
      final pem = _certificatePem(response);
      if (pem != null && await matches(pem)) return pem;
      details = await _page(_detail);
    }
    return null;
  }

  Future<Document> _page(String url) async =>
      html.parse((await _send(http.Request('GET', Uri.parse(url)))).body);

  Future<Document> _submit(
    String url,
    Map<String, String> fields, {
    String? origin,
  }) async =>
      html.parse((await _send(_form(url, fields, origin: origin))).body);

  http.Request _form(String url, Map<String, String> fields, {String? origin}) {
    final uri = Uri.parse(url);
    return http.Request('POST', uri)
      ..headers['Origin'] = origin ?? uri.origin
      ..bodyFields = fields;
  }

  Future<http.Response> _send(
    http.BaseRequest initial, {
    bool follow = true,
  }) async {
    var request = initial;
    for (var redirects = 0; redirects <= 8; redirects++) {
      final uri = request.url;
      if (uri.scheme != 'https' ||
          !_hosts.contains(uri.host) ||
          uri.port != 443 ||
          uri.userInfo.isNotEmpty) {
        throw const ArcaProtocolException(
          'ARCA devolvió una redirección fuera del portal esperado.',
        );
      }
      request.followRedirects = false;
      final cookies = _cookies[uri.host]?.values ?? const <Cookie>[];
      final cookieHeader = cookies
          .where(
            (cookie) =>
                cookie.path == null || uri.path.startsWith(cookie.path!),
          )
          .map((cookie) => '${cookie.name}=${cookie.value}')
          .join('; ');
      if (cookieHeader.isNotEmpty) request.headers['Cookie'] = cookieHeader;
      final http.Response response;
      try {
        response = await (() async {
          return http.Response.fromStream(await client.send(request));
        })().timeout(const Duration(seconds: 35));
      } on Exception catch (error) {
        trace?.call(
          'ARCA portal: ${request.method} ${uri.host} interrumpido (${error.runtimeType}).',
        );
        rethrow;
      }
      final setCookie = response.headers['set-cookie'];
      if (setCookie != null) {
        final jar = _cookies.putIfAbsent(uri.host, () => {});
        for (final item in setCookie.split(RegExp(r',\s*(?=[^,;\s=]+=)'))) {
          try {
            final cookie = Cookie.fromSetCookieValue(item);
            if (cookie.maxAge == 0 || cookie.value.isEmpty) {
              jar.remove(cookie.name);
            } else {
              jar[cookie.name] = cookie;
            }
          } on FormatException {
            // Ignore malformed cookies returned alongside the session cookie.
          }
        }
      }
      final status = response.statusCode;
      final location = response.headers['location'];
      if (follow && location != null && {301, 302, 303}.contains(status)) {
        request = http.Request('GET', uri.resolve(location));
        continue;
      }
      if (status < 200 || status >= 400 || (follow && status >= 300)) {
        throw ArcaProtocolException(
          'El portal de ARCA respondió HTTP $status. Revisá el trámite antes de reintentar.',
        );
      }
      return response;
    }
    throw const ArcaProtocolException(
      'El portal de ARCA redirigió demasiadas veces.',
    );
  }
}

String? _value(Document page, String name) {
  for (final input in page.querySelectorAll('input[name]')) {
    if (input.attributes['name'] == name) {
      final value = input.attributes['value'];
      if (value != null && value.isNotEmpty) return value;
    }
  }
  return null;
}

String _field(Document page, String name) =>
    _value(page, name) ??
    (throw const ArcaProtocolException(
      'ARCA cambió el formulario o requiere completar el acceso en su portal.',
    ));

Map<String, String> _hidden(Document page) {
  _field(page, '__VIEWSTATE');
  return {
    for (final input in page.querySelectorAll('input[type="hidden"][name]'))
      input.attributes['name']!: input.attributes['value'] ?? '',
    '__VIEWSTATE': _field(page, '__VIEWSTATE'),
  };
}

Map<String, String> _imageClick(String name) => {
  '$name.x': '6',
  '$name.y': '11',
};

String? _aliasTarget(Document page) {
  for (final row in page.querySelectorAll('tr')) {
    final name = row.children
        .where((item) => item.localName == 'td')
        .firstOrNull
        ?.text
        .trim()
        .toLowerCase();
    if (name != arcadeCertificateAlias) continue;
    final link =
        row.querySelector('th a[href*="__doPostBack"]')?.attributes['href'] ??
        '';
    return RegExp(r"__doPostBack\('([^']+)'").firstMatch(link)?[1];
  }
  return null;
}

void _checkChallenge(Document page) {
  final challenge = page.querySelectorAll('input, iframe').any((element) {
    final name = (element.attributes['name'] ?? '').toLowerCase();
    final source = (element.attributes['src'] ?? '').toLowerCase();
    final hidden = element.attributes['type'] == 'hidden';
    return element.attributes['autocomplete'] == 'one-time-code' ||
        source.contains('captcha') ||
        (!hidden && (name.contains('captcha') || name.endsWith(':otp')));
  });
  if (challenge) {
    throw const ArcaProtocolException(
      'ARCA exige una verificación adicional. Completala en el portal oficial.',
    );
  }
}

String? _certificatePem(http.Response response) {
  final sample = response.body.trim();
  final pem = RegExp(
    r'-----BEGIN CERTIFICATE-----[\s\S]+?-----END CERTIFICATE-----',
  ).firstMatch(sample)?.group(0);
  if (pem != null) return '$pem\n';
  if (response.bodyBytes.isEmpty || response.bodyBytes.first != 0x30)
    return null;
  final der = base64Encode(response.bodyBytes);
  return '-----BEGIN CERTIFICATE-----\n'
      '${RegExp(r'.{1,64}').allMatches(der).map((match) => match[0]).join('\n')}\n'
      '-----END CERTIFICATE-----\n';
}
