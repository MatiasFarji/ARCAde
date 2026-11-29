import 'dart:convert';

import 'package:arca_client/arca_client.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _wsaa = 'http://wsaa.view.sua.dvadac.desein.afip.gov';
const _wsfe = 'http://ar.gov.afip.dif.FEV1/';
const _padron = 'http://a13.soap.ws.server.puc.sr/';

http.Response _soap(String namespace, String wrapper, String content) =>
    http.Response.bytes(
      utf8.encode('''
<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"
    xmlns:svc="$namespace">
  <soap:Body><svc:$wrapper>$content</svc:$wrapper></soap:Body>
</soap:Envelope>
'''),
      200,
    );

http.Response _ticket() => _soap(_wsaa, 'loginCmsResponse', '''
<loginCmsReturn><![CDATA[<loginTicketResponse>
  <header><expirationTime>2027-01-01T10:00:00Z</expirationTime></header>
  <credentials><token>test-token</token><sign>test-signature</sign></credentials>
</loginTicketResponse>]]></loginCmsReturn>
''');

final _clock = DateTime.utc(2027, 1, 1, 9);

void main() {
  test('sums authorized partial credits and reads only new numbers', () async {
    final queried = <int>[];
    final client = MockClient((request) async {
      if (request.url.host == 'wsaa.afip.gov.ar') return _ticket();
      final number = int.parse(
        RegExp(r'<svc:CbteNro>(\d+)</svc:CbteNro>')
            .firstMatch(request.body)![1]!,
      );
      queried.add(number);
      return _soap(_wsfe, 'FECompConsultarResponse', '''
<FECompConsultarResult><ResultGet>
<PtoVta>6</PtoVta><CbteTipo>13</CbteTipo><CbteDesde>$number</CbteDesde><CbteHasta>$number</CbteHasta>
<CodAutorizacion>12345678901234</CodAutorizacion><ImpTotal>${number == 1 ? '40.00' : '60.00'}</ImpTotal>
<CbtesAsoc><CbteAsoc><Tipo>11</Tipo><PtoVta>3</PtoVta><Nro>42</Nro></CbteAsoc></CbtesAsoc>
</ResultGet></FECompConsultarResult>
''');
    });
    final wsfe = WsfeClient(
      WsaaClient(
        ArcaSoapClient(
          httpClient: client,
          environment: ArcaEnvironment.production,
        ),
        _Signer(),
        clock: () => _clock,
      ),
      '20100000017',
    );
    const invoice = (documentType: 11, pointOfSale: 3, number: 42);
    expect(
      await wsfe.creditedCents(creditPoint: 6, invoice: invoice, through: 1),
      BigInt.from(4000),
    );
    expect(
      await wsfe.creditedCents(creditPoint: 6, invoice: invoice, through: 2),
      BigInt.from(10000),
    );
    expect(
      await wsfe.creditedCents(
        creditPoint: 6,
        invoice: (documentType: 11, pointOfSale: 3, number: 43),
        through: 2,
      ),
      BigInt.zero,
    );
    expect(queried, [1, 2]);
  });

  for (final isCredit in [false, true]) {
    test('requests an authorized C document, credit note: $isCredit', () async {
      final type = isCredit ? 13 : 11;
      final client = MockClient((request) async {
        if (request.url.host == 'wsaa.afip.gov.ar') return _ticket();
        expect(request.body, contains('<svc:CbteTipo>$type</svc:CbteTipo>'));
        expect(request.body, contains('<svc:Concepto>2</svc:Concepto>'));
        expect(
          request.body,
          contains('<svc:FchServDesde>20270101</svc:FchServDesde>'),
        );
        expect(request.body, contains('<svc:ImpNeto>12.30</svc:ImpNeto>'));
        expect(request.body, contains('<svc:ImpIVA>0.00</svc:ImpIVA>'));
        expect(
          request.body,
          contains(
            '<svc:CondicionIVAReceptorId>5</svc:CondicionIVAReceptorId>',
          ),
        );
        if (isCredit) {
          expect(request.body, contains('<svc:CbtesAsoc>'));
          expect(request.body, contains('<svc:Tipo>11</svc:Tipo>'));
          expect(request.body, contains('<svc:Nro>40</svc:Nro>'));
        } else {
          expect(request.body, isNot(contains('CbtesAsoc')));
        }
        return _soap(_wsfe, 'FECAESolicitarResponse', '''
<FECAESolicitarResult>
 <FeCabResp><Cuit>20100000017</Cuit><PtoVta>6</PtoVta><CbteTipo>$type</CbteTipo><CantReg>1</CantReg><Resultado>A</Resultado></FeCabResp>
 <FeDetResp><FECAEDetResponse><Concepto>2</Concepto><DocTipo>80</DocTipo><DocNro>20100000017</DocNro><CbteDesde>42</CbteDesde><CbteHasta>42</CbteHasta><Resultado>A</Resultado><CAE>12345678901234</CAE><CAEFchVto>20270111</CAEFchVto></FECAEDetResponse></FeDetResp>
</FECAESolicitarResult>
''');
      });
      final wsaa = WsaaClient(
        ArcaSoapClient(
          httpClient: client,
          environment: ArcaEnvironment.production,
        ),
        _Signer(),
        clock: () => _clock,
      );
      expect(
        await WsfeClient(wsaa, '20100000017').requestInvoiceC(
          pointOfSale: 6,
          number: 42,
          receiver: const Client(
            id: 'one',
            name: 'Receptor',
            taxId: '20100000017',
          ),
          receiverVatId: 5,
          total: Money.tryParse('12.30')!,
          issuedOn: '20270101',
          concept: 2,
          creditNoteFor: isCredit
              ? (documentType: 11, pointOfSale: 3, number: 40)
              : null,
          servicePeriod: (
            start: '20270101',
            end: '20270101',
            paymentDue: '20270101',
          ),
        ),
        (cae: '12345678901234', expiresOn: '20270111'),
      );
    });
  }

  test('reads the issuer identity from Constancia de Inscripción', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'wsaa.afip.gov.ar') return _ticket();
      expect(request.url.path, endsWith('/personaServiceA5'));
      return _soap(
        'http://a5.soap.ws.server.puc.sr/',
        'getPersona_v2Response',
        '''
<personaReturn><datosGenerales>
<idPersona>20100000017</idPersona><nombre>Ana</nombre><apellido>Ejemplo</apellido>
<domicilioFiscal><direccion>Calle 123</direccion><codPostal>1414</codPostal></domicilioFiscal>
</datosGenerales></personaReturn>
''',
      );
    });
    final padron = ArcaPadronClient(
      WsaaClient(
        ArcaSoapClient(
          httpClient: client,
          environment: ArcaEnvironment.production,
        ),
        _Signer(),
        clock: () => _clock,
      ),
      '20100000017',
    );
    final issuer = await padron.fiscalIdentity('20100000017');
    expect(issuer?.name, 'Ana Ejemplo');
    expect(issuer?.firstName, 'Ana');
    expect(issuer?.lastName, 'Ejemplo');
    expect(issuer?.address, startsWith('Calle 123'));
    expect(await padron.fiscalIdentity('20100000018'), isNull);
  });

  test('VAT fallback includes only options for the requested class', () async {
    var tickets = 0;
    String? category;
    final client = MockClient((request) async {
      if (request.url.host == 'wsaa.afip.gov.ar') {
        if (++tickets != 2) return _ticket();
        return http.Response('''
<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/">
<soap:Body><soap:Fault><faultcode>coe.notAuthorized</faultcode></soap:Fault></soap:Body>
</soap:Envelope>
''', 500);
      }
      if (request.url.path.endsWith('/personaServiceA5')) {
        if (category != null) {
          return _soap(
            'http://a5.soap.ws.server.puc.sr/',
            'getPersona_v2Response',
            '''
<personaReturn>
<datosGenerales><idPersona>20100000017</idPersona><estadoClave>ACTIVO</estadoClave></datosGenerales>
<datosMonotributo>
<categoriaMonotributo><descripcionCategoria>$category</descripcionCategoria><idImpuesto>20</idImpuesto></categoriaMonotributo>
<impuesto><descripcionImpuesto>MONOTRIBUTO</descripcionImpuesto><estadoImpuesto>AC</estadoImpuesto><idImpuesto>20</idImpuesto></impuesto>
</datosMonotributo>
<datosRegimenGeneral><impuesto><estadoImpuesto>NA</estadoImpuesto><idImpuesto>5190</idImpuesto></impuesto></datosRegimenGeneral>
</personaReturn>
''',
          );
        }
        return _soap(
          'http://a5.soap.ws.server.puc.sr/',
          'getPersona_v2Response',
          '''
<personaReturn><errorConstancia>
<error>La clave  no registra Apellido y/o Nombre informados</error>
<idPersona>20100000017</idPersona>
</errorConstancia></personaReturn>
''',
        );
      }
      expect(request.body, contains('<svc:ClaseCmp>C</svc:ClaseCmp>'));
      return _soap(_wsfe, 'FEParamGetCondicionIvaReceptorResponse', '''
<FEParamGetCondicionIvaReceptorResult><ResultGet>
<CondicionIvaReceptor><Id>5</Id><Desc>Consumidor Final</Desc><Cmp_Clase>C</Cmp_Clase></CondicionIvaReceptor>
<CondicionIvaReceptor><Id>6</Id><Desc>Responsable Monotributo</Desc><Cmp_Clase>C</Cmp_Clase></CondicionIvaReceptor>
<CondicionIvaReceptor><Id>1</Id><Desc>Responsable Inscripto</Desc><Cmp_Clase>A</Cmp_Clase></CondicionIvaReceptor>
</ResultGet></FEParamGetCondicionIvaReceptorResult>
''');
    });
    final wsaa = WsaaClient(
      ArcaSoapClient(
        httpClient: client,
        environment: ArcaEnvironment.production,
      ),
      _Signer(),
      clock: () => _clock,
    );
    final result = await WsfeClient(
      wsaa,
      '20100000017',
    ).receiverVatSelection(invoiceClass: 'C', receiverTaxId: null);
    expect(result.options, [(id: 5, label: 'Consumidor Final')]);
    expect(result.detected, isNull);
    expect(result.suggested, (id: 5, label: 'Consumidor Final'));
    expect(result.manualSelectionReason, contains('no tiene un CUIT'));
    final denied = await WsfeClient(
      wsaa,
      '20100000017',
    ).receiverVatSelection(invoiceClass: 'C', receiverTaxId: '20100000017');
    expect(denied.options, [
      (id: 5, label: 'Consumidor Final'),
      (id: 6, label: 'Responsable Monotributo'),
    ]);
    expect(denied.detected, isNull);
    expect(denied.suggested, isNull);
    expect(denied.manualSelectionReason, contains('Constancia de Inscripción'));
    expect(denied.manualSelectionReason, contains('coe.notAuthorized'));
    final incomplete = await WsfeClient(
      wsaa,
      '20100000017',
    ).receiverVatSelection(invoiceClass: 'C', receiverTaxId: '20100000017');
    expect(incomplete.detected, isNull);
    expect(incomplete.suggested, (id: 5, label: 'Consumidor Final'));
    expect(incomplete.options, denied.options);
    expect(incomplete.manualSelectionReason, contains('nombre o apellido'));
    category = 'A LOCACIONES DE SERVICIOS';
    final monotributo = await WsfeClient(
      wsaa,
      '20100000017',
    ).receiverVatSelection(invoiceClass: 'C', receiverTaxId: '20100000017');
    expect(monotributo.detected, (id: 6, label: 'Responsable Monotributo'));
    category = 'MONOTRIBUTO SOCIAL';
    final special = await WsfeClient(
      wsaa,
      '20100000017',
    ).receiverVatSelection(invoiceClass: 'C', receiverTaxId: '20100000017');
    expect(special.detected, isNull);
  });

  test('sends a class C invoice without receiver ID below the limit', () async {
    var authorizations = 0;
    final client = MockClient((request) async {
      if (request.url.host == 'wsaa.afip.gov.ar') return _ticket();
      authorizations++;
      for (final (tag, value) in [
        ('CbteTipo', '11'),
        ('DocTipo', '99'),
        ('DocNro', '0'),
        ('CondicionIVAReceptorId', '5'),
        ('ImpTotal', '9999999.99'),
        ('ImpNeto', '9999999.99'),
        ('ImpIVA', '0.00'),
      ]) {
        expect(request.body, contains('<svc:$tag>$value</svc:$tag>'));
      }
      return _soap(_wsfe, 'FECAESolicitarResponse', '''
<FECAESolicitarResult>
<FeCabResp><Cuit>20100000017</Cuit><PtoVta>6</PtoVta><CbteTipo>11</CbteTipo><CantReg>1</CantReg><Resultado>A</Resultado></FeCabResp>
<FeDetResp><FECAEDetResponse><Concepto>1</Concepto><DocTipo>99</DocTipo><DocNro>0</DocNro><CbteDesde>1</CbteDesde><CbteHasta>1</CbteHasta><Resultado>A</Resultado><CAE>12345678901234</CAE><CAEFchVto>20270111</CAEFchVto></FECAEDetResponse></FeDetResp>
</FECAESolicitarResult>
''');
    });
    final billing = WsfeClient(
      WsaaClient(
        ArcaSoapClient(
          httpClient: client,
          environment: ArcaEnvironment.production,
        ),
        _Signer(),
        clock: () => _clock,
      ),
      '20100000017',
    );
    Future<InvoiceCAuthorization> issue(String total) =>
        billing.requestInvoiceC(
          pointOfSale: 6,
          number: 1,
          receiver: const Client(id: 'consumer', name: 'Consumidor final'),
          receiverVatId: 5,
          total: Money.tryParse(total)!,
          issuedOn: '20270101',
          concept: 1,
        );
    expect((await issue('9999999.99')).cae, '12345678901234');
    await expectLater(issue('10000000.00'), throwsArgumentError);
    expect(authorizations, 1);
  });

  test(
    'sends invoices and credit notes A and B with the WSFE VAT breakdown',
    () async {
      final draft = InvoiceDraft(
        client: const Client(id: '1', name: 'Receptor', taxId: '20100000017'),
        description: 'Producto',
        quantity: Quantity.tryParse('1')!,
        unitPrice: Money.tryParse('121')!,
      );
      final rate = InvoiceVatRate.standard;
      final included = rate.amounts(draft, inclusive: true);
      final excluded = rate.amounts(draft, inclusive: false);
      expect(included.net, BigInt.from(10000));
      expect(included.tax, BigInt.from(2100));
      expect(included.total.cents, BigInt.from(12100));
      expect(excluded.total.cents, BigInt.from(14641));

      for (final (vatId, sourceType, isCredit) in [
        (1, 1, false),
        (6, 1, false),
        (5, 6, false),
        (4, 6, false),
        (1, 1, true),
        (5, 6, true),
      ]) {
        final expectedType = isCredit
            ? creditNoteTypes[sourceType]!
            : sourceType;
        final docNumber = vatId == 5 ? '0' : '20100000017';
        final docType = vatId == 5 ? 99 : 80;
        final client = MockClient((request) async {
          if (request.url.host == 'wsaa.afip.gov.ar') return _ticket();
          for (final (tag, value) in [
            ('CbteTipo', '$expectedType'),
            ('DocTipo', '$docType'),
            ('DocNro', docNumber),
            ('CondicionIVAReceptorId', '$vatId'),
            ('ImpTotal', '121.00'),
            ('ImpNeto', '100.00'),
            ('ImpIVA', '21.00'),
            ('Id', '5'),
            ('BaseImp', '100.00'),
            ('Importe', '21.00'),
          ]) {
            expect(request.body, contains('<svc:$tag>$value</svc:$tag>'));
          }
          if (isCredit) {
            expect(request.body, contains('<svc:Tipo>$sourceType</svc:Tipo>'));
            expect(request.body, contains('<svc:Nro>42</svc:Nro>'));
          } else {
            expect(request.body, isNot(contains('CbtesAsoc')));
          }
          return _soap(_wsfe, 'FECAESolicitarResponse', '''
<FECAESolicitarResult>
<FeCabResp><Cuit>20100000017</Cuit><PtoVta>6</PtoVta><CbteTipo>$expectedType</CbteTipo><CantReg>1</CantReg><Resultado>A</Resultado></FeCabResp>
<FeDetResp><FECAEDetResponse><Concepto>1</Concepto><DocTipo>$docType</DocTipo><DocNro>$docNumber</DocNro><CbteDesde>1</CbteDesde><CbteHasta>1</CbteHasta><Resultado>A</Resultado><CAE>12345678901234</CAE><CAEFchVto>20270111</CAEFchVto></FECAEDetResponse></FeDetResp>
</FECAESolicitarResult>
''');
        });
        final billing = WsfeClient(
          WsaaClient(
            ArcaSoapClient(
              httpClient: client,
              environment: ArcaEnvironment.production,
            ),
            _Signer(),
            clock: () => _clock,
          ),
          '20100000017',
        );
        final approval = await billing.requestInvoiceC(
          pointOfSale: 6,
          number: 1,
          receiver: vatId == 5
              ? const Client(id: '2', name: 'Consumidor final')
              : draft.client,
          receiverVatId: vatId,
          total: included.total,
          issuedOn: '20270101',
          concept: 1,
          invoiceType: expectedType,
          creditNoteFor: isCredit
              ? (documentType: sourceType, pointOfSale: 6, number: 42)
              : null,
          vatRate: rate,
          net: included.net,
          vat: included.tax,
        );
        expect(approval.cae, '12345678901234');
      }
    },
  );

  test(
    'tracks separate credit balances for equal A and B invoice numbers',
    () async {
      final wsfe = WsfeClient(
        WsaaClient(
          ArcaSoapClient(
            environment: ArcaEnvironment.production,
            httpClient: MockClient((request) async {
              if (request.url.host == 'wsaa.afip.gov.ar') return _ticket();
              final type = int.parse(
                RegExp(r'<svc:CbteTipo>(\d+)</svc:CbteTipo>')
                    .firstMatch(request.body)![1]!,
              );
              return _soap(_wsfe, 'FECompConsultarResponse', '''
<FECompConsultarResult><ResultGet>
<PtoVta>6</PtoVta><CbteTipo>$type</CbteTipo><CbteDesde>1</CbteDesde><CbteHasta>1</CbteHasta>
<CodAutorizacion>12345678901234</CodAutorizacion><ImpTotal>${type == 3 ? '10.00' : '20.00'}</ImpTotal>
<CbtesAsoc><CbteAsoc><Tipo>${creditSourceTypes[type]}</Tipo><PtoVta>6</PtoVta><Nro>1</Nro></CbteAsoc></CbtesAsoc>
</ResultGet></FECompConsultarResult>
''');
            }),
          ),
          _Signer(),
          clock: () => _clock,
        ),
        '20100000017',
      );
      for (final (type, cents) in [(1, 1000), (6, 2000)]) {
        expect(
          await wsfe.creditedCents(
            creditPoint: 6,
            invoice: (documentType: type, pointOfSale: 6, number: 1),
            through: 1,
          ),
          BigInt.from(cents),
        );
      }
      expect(formattedCreditReference(6, 1), '000006-00000001');
    },
  );

  test('lists only active CAE points of sale in production', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'wsaa.afip.gov.ar') return _ticket();
      expect(request.body, contains('FEParamGetPtosVenta'));
      expect(request.body, isNot(contains('FECAESolicitar')));
      return _soap(_wsfe, 'FEParamGetPtosVentaResponse', '''
<FEParamGetPtosVentaResult><ResultGet>
<PtoVenta><Nro>5</Nro><EmisionTipo>CAE</EmisionTipo><Bloqueado>N</Bloqueado></PtoVenta>
<PtoVenta><Nro>2</Nro><EmisionTipo>CAE</EmisionTipo><Bloqueado>N</Bloqueado></PtoVenta>
<PtoVenta><Nro>3</Nro><EmisionTipo>CAE</EmisionTipo><Bloqueado>S</Bloqueado></PtoVenta>
<PtoVenta><Nro>1</Nro><EmisionTipo>CAEA</EmisionTipo><Bloqueado>N</Bloqueado></PtoVenta>
<PtoVenta><Nro>4</Nro><EmisionTipo>CAE</EmisionTipo><Bloqueado>N</Bloqueado><FchBaja>20260101</FchBaja></PtoVenta>
<PtoVenta><Nro>6</Nro><EmisionTipo>CAE - Monotributo</EmisionTipo><Bloqueado>N</Bloqueado><FchBaja>NULL</FchBaja></PtoVenta>
<PtoVenta><Nro>7</Nro><EmisionTipo>CAE - Monotributo</EmisionTipo><Bloqueado>N</Bloqueado><FchBaja>20261122</FchBaja></PtoVenta>
</ResultGet></FEParamGetPtosVentaResult>
''');
    });
    final wsaa = WsaaClient(
      ArcaSoapClient(
        httpClient: client,
        environment: ArcaEnvironment.production,
      ),
      _Signer(),
      clock: () => _clock,
    );
    expect(await WsfeClient(wsaa, '20100000017').caePointsOfSale(), [2, 5, 6]);
  });

  test('reports a WSAA authorization fault on HTTP 500 without exposing its detail', () async {
    final messages = <String>[];
    final httpClient = MockClient(
      (request) async => http.Response(
        '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/">'
        '<soap:Body><soap:Fault><faultcode>ns:coe.notAuthorized</faultcode>'
        '<faultstring>sensitive-person-data</faultstring></soap:Fault></soap:Body></soap:Envelope>',
        500,
      ),
    );
    final padron = ArcaPadronClient(
      WsaaClient(
        ArcaSoapClient(httpClient: httpClient, trace: messages.add),
        _Signer(),
        clock: () => _clock,
      ),
      '20100000017',
    );
    await expectLater(
      padron.findByTaxId('20100000025'),
      throwsA(
        isA<ArcaProtocolException>().having(
          (exception) => exception.message,
          'message',
          contains('coe.notAuthorized'),
        ),
      ),
    );
    final log = messages.join(' ');
    expect(log, contains('ws_sr_padron_a13'));
    expect(log, contains('SOAP Fault coe.notAuthorized (HTTP 500)'));
    expect(log, isNot(contains('sensitive-person-data')));
    expect(log, isNot(contains('20100000025')));
  });

  test(
    'loads SOAP 1.1 operations and all referenced input and output types',
    () {
      expect(arcaSoapContracts.length, 5);
      expect(arcaSoapContracts[ArcaService.wsfe]!.operations.length, 22);
      expect(arcaSoapContracts[ArcaService.wsfex]!.operations.length, 19);
      for (final contract in arcaSoapContracts.values) {
        expect(Uri.parse(contract.homologationUrl).scheme, 'https');
        expect(Uri.parse(contract.productionUrl).scheme, 'https');
        for (final operation in contract.operations.values) {
          expect(contract.types.containsKey(operation.inputType), isTrue);
          expect(contract.types.containsKey(operation.outputType), isTrue);
        }
        for (final field in contract.types.values.expand((fields) => fields)) {
          expect(
            field.type.startsWith('xsd:') ||
                contract.types.containsKey(field.type),
            isTrue,
          );
        }
      }
    },
  );

  test(
    'requires declared SOAP fields without sending invalid requests',
    () async {
      final soap = ArcaSoapClient(
        httpClient: MockClient((_) async {
          fail('No deben llegar datos inválidos a ARCA');
        }),
      );
      await expectLater(
        soap.call(ArcaService.wsaa, 'loginCms'),
        throwsArgumentError,
      );
      await expectLater(
        soap.call(ArcaService.wsfe, 'FECompUltimoAutorizado', {
          'PtoVta': 1,
          'notInWsdl': 'unexpected',
        }),
        throwsArgumentError,
      );
    },
  );

  test('serializes CAE details in schema order with exact decimals', () async {
    final soap = ArcaSoapClient(
      httpClient: MockClient((request) async {
        final body = request.body;
        expect(
          body,
          contains(
            '<svc:CondicionIVAReceptorId>5</svc:CondicionIVAReceptorId>',
          ),
        );
        expect(body, contains('<svc:ImpTotal>12.30</svc:ImpTotal>'));
        expect(RegExp('<svc:FECAEDetRequest>').allMatches(body), hasLength(2));
        expect(
          body.indexOf('<svc:Concepto>'),
          lessThan(body.indexOf('<svc:ImpTotal>')),
        );
        return _soap(
          _wsfe,
          'FECAESolicitarResponse',
          '<FECAESolicitarResult/>',
        );
      }),
    );
    Map<String, Object?> detail(int number) => {
      'ImpTotal': '12.30',
      'CondicionIVAReceptorId': 5,
      'ImpIVA': '0.00',
      'DocNro': '20100000017',
      'Concepto': 1,
      'DocTipo': 80,
      'CbteDesde': number,
      'CbteHasta': number,
      'ImpNeto': '12.30',
      'ImpTrib': '0.00',
      'ImpTotConc': '0.00',
      'ImpOpEx': '0.00',
    };
    final response = await soap.call(ArcaService.wsfe, 'FECAESolicitar', {
      'FeCAEReq': {
        'FeCabReq': {'CantReg': 2, 'PtoVta': 1, 'CbteTipo': 11},
        'FeDetReq': {
          'FECAEDetRequest': [detail(41), detail(42)],
        },
      },
    });
    expect(response.name.local, 'FECAESolicitarResponse');
  });

  test(
    'signs a WSFE login ticket, reuses it and reads the fiscal number',
    () async {
      final signer = _Signer();
      var loginCount = 0;
      final httpClient = MockClient((request) async {
        expect(request.url.scheme, 'https');
        if (request.url.host == 'wsaahomo.afip.gov.ar') {
          loginCount++;
          expect(request.followRedirects, isFalse);
          expect(request.headers['soapaction'], '""');
          expect(request.body, contains('<svc:in0>AQID</svc:in0>'));
          return _ticket();
        }
        expect(request.url.host, 'wswhomo.afip.gov.ar');
        expect(
          request.headers['soapaction'],
          '"${_wsfe}FECompUltimoAutorizado"',
        );
        expect(request.body, contains('<svc:Token>test-token</svc:Token>'));
        expect(request.body, contains('<svc:PtoVta>1</svc:PtoVta>'));
        return _soap(_wsfe, 'FECompUltimoAutorizadoResponse', '''
<FECompUltimoAutorizadoResult>
  <PtoVta>1</PtoVta><CbteTipo>11</CbteTipo><CbteNro>42</CbteNro>
</FECompUltimoAutorizadoResult>
''');
      });
      final wsaa = WsaaClient(
        ArcaSoapClient(httpClient: httpClient),
        signer,
        clock: () => _clock,
      );
      final wsfe = WsfeClient(wsaa, '20100000017');
      expect(
        await Future.wait([
          wsfe.lastAuthorized(pointOfSale: 1, documentType: 11),
          wsfe.lastAuthorized(pointOfSale: 1, documentType: 11),
        ]),
        [42, 42],
      );
      expect(loginCount, 1);
      expect(signer.requests.single, contains('<service>wsfe</service>'));
    },
  );

  test('A13 returns every matching identity, keeping fiscal domicile', () async {
    final signer = _Signer();
    final httpClient = MockClient((request) async {
      if (request.url.host == 'wsaahomo.afip.gov.ar') return _ticket();
      expect(request.headers['soapaction'], '""');
      expect(
        request.body,
        contains('<cuitRepresentada>20100000017</cuitRepresentada>'),
      );
      if (request.body.contains('<svc:getIdPersonaListByDocumento>')) {
        expect(request.body, contains('<documento>10000002</documento>'));
        return _soap(_padron, 'getIdPersonaListByDocumentoResponse', '''
<idPersonaListReturn>
  <idPersona>20100000025</idPersona><idPersona>23100000024</idPersona>
</idPersonaListReturn>
''');
      }
      final id = RegExp(r'<idPersona>([0-9]+)</idPersona>')
          .firstMatch(request.body)![1];
      final isCompany = id == '23100000024';
      final identity = isCompany
          ? '<tipoPersona>JURIDICA</tipoPersona><razonSocial>Estudio García SRL</razonSocial>'
          : '<tipoPersona>FISICA</tipoPersona><nombre>Ejemplo María</nombre><apellido>De la Cruz</apellido>';
      return _soap(_padron, 'getPersonaResponse', '''
<personaReturn><persona>
  <idPersona>$id</idPersona>$identity
  <domicilio><tipoDomicilio>LEGAL</tipoDomicilio><direccion>Otro domicilio</direccion></domicilio>
  <domicilio><tipoDomicilio>FISCAL</tipoDomicilio><direccion>Calle 123</direccion><localidad>Prueba</localidad></domicilio>
</persona></personaReturn>
''');
    });
    final wsaa = WsaaClient(
      ArcaSoapClient(httpClient: httpClient),
      signer,
      clock: () => _clock,
    );
    final clients = await ArcaPadronClient(
      wsaa,
      '20100000017',
    ).findByDni('10000002');
    expect(clients.map((client) => client.taxId), [
      '20100000025',
      '23100000024',
    ]);
    expect(clients.first.name, 'Ejemplo María De la Cruz');
    expect(clients.first.firstName, 'Ejemplo María');
    expect(clients.first.lastName, 'De la Cruz');
    expect(clients.first.personType, ClientPersonType.individual);
    expect(clients.last.name, 'Estudio García SRL');
    expect(clients.last.firstName, isNull);
    expect(clients.last.lastName, isNull);
    expect(clients.last.personType, ClientPersonType.company);
    expect(clients.first.address, 'Calle 123, Prueba');
    expect(
      signer.requests.single,
      contains('<service>ws_sr_padron_a13</service>'),
    );
  });
}

final class _Signer implements CmsSigner {
  final requests = <String>[];

  @override
  Future<List<int>> sign(List<int> content) async {
    requests.add(utf8.decode(content));
    return [1, 2, 3];
  }
}
