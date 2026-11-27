import 'dart:convert';
import 'dart:math';

import 'package:xml/xml.dart';

import 'soap_client.dart';
import 'soap_contract.dart';

abstract interface class CmsSigner {
  Future<List<int>> sign(List<int> content);
}

final class WsaaTicket {
  const WsaaTicket(this.token, this.signature, this.expiresAt);

  final String token;
  final String signature;
  final DateTime expiresAt;

  Map<String, Object?> wsfeAuth(String cuit) => {
    'Token': token,
    'Sign': signature,
    'Cuit': cuit,
  };

  Map<String, Object?> padronAuth(String cuit) => {
    'token': token,
    'sign': signature,
    'cuitRepresentada': cuit,
  };
}

final class WsaaClient {
  WsaaClient(this.soap, this.signer, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final ArcaSoapClient soap;
  final CmsSigner signer;
  final DateTime Function() _clock;
  static final _random = Random.secure();
  final _tickets = <ArcaService, WsaaTicket>{};
  final _requests = <ArcaService, Future<WsaaTicket>>{};

  Future<WsaaTicket> ticket(ArcaService service) async {
    if (service.ticketService == null) {
      throw ArgumentError('WSAA requiere el nombre de un servicio de negocio.');
    }
    final now = _clock().toUtc();
    final cached = _tickets[service];
    if (cached != null &&
        cached.expiresAt.isAfter(now.add(const Duration(minutes: 1)))) {
      soap.trace?.call(
        'WSAA: reutilizando ticket de ${service.ticketService}.',
      );
      return cached;
    }
    return _requests[service] ??= _requestTicket(service, now).whenComplete(() {
      _requests.remove(service);
    });
  }

  Future<WsaaTicket> _requestTicket(ArcaService service, DateTime now) async {
    final builder = XmlBuilder();
    builder.element(
      'loginTicketRequest',
      attributes: {'version': '1.0'},
      nest: () {
        builder.element(
          'header',
          nest: () {
            builder.element('uniqueId', nest: _random.nextInt(4294967296));
            builder.element(
              'generationTime',
              nest: now.subtract(const Duration(minutes: 2)).toIso8601String(),
            );
            builder.element(
              'expirationTime',
              nest: now.add(const Duration(minutes: 5)).toIso8601String(),
            );
          },
        );
        builder.element('service', nest: service.ticketService);
      },
    );

    soap.trace?.call('WSAA: firmando solicitud de ${service.ticketService}.');
    final List<int> cms;
    try {
      cms = await signer.sign(
        utf8.encode(builder.buildDocument().toXmlString()),
      );
    } catch (_) {
      soap.trace?.call(
        'WSAA: falló la firma local para ${service.ticketService}.',
      );
      rethrow;
    }
    if (cms.isEmpty) {
      throw const ArcaProtocolException('La firma CMS está vacía.');
    }
    final result = await soap.call(ArcaService.wsaa, 'loginCms', {
      'in0': base64Encode(cms),
    });
    final ticketXml = parseArcaXml(
      result.requireChild('loginCmsReturn').innerText,
    ).rootElement;
    final expiration = DateTime.tryParse(
      ticketXml.requireChild('header').fieldText('expirationTime') ?? '',
    );
    final credentials = ticketXml.requireChild('credentials');
    final token = credentials.fieldText('token');
    final signature = credentials.fieldText('sign');
    if (ticketXml.name.local != 'loginTicketResponse' ||
        expiration == null ||
        !expiration.isAfter(_clock().toUtc()) ||
        token == null ||
        token.isEmpty ||
        signature == null ||
        signature.isEmpty) {
      throw const ArcaProtocolException(
        'WSAA devolvió un ticket inválido o vencido.',
      );
    }
    final ticket = WsaaTicket(token, signature, expiration);
    _tickets[service] = ticket;
    soap.trace?.call('WSAA: ticket emitido para ${service.ticketService}.');
    return ticket;
  }
}
