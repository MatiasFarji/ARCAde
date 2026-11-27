import 'dart:io';

import 'package:arca_client/arca_client.dart';
import 'package:arca_client/openssl_cms_signer.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.isNotEmpty &&
      !(arguments.length == 1 && arguments.single == '--dummy')) {
    stderr.writeln('Uso: dart run arca_client:homologation [--dummy]');
    exitCode = 2;
    return;
  }
  final client = http.Client();
  try {
    final soap = ArcaSoapClient(httpClient: client);
    if (arguments.isNotEmpty) {
      final response = await soap.call(ArcaService.wsfe, 'FEDummy');
      final result = response.childElements.firstOrNull;
      final status = {
        for (final element in result?.childElements ?? const <XmlElement>[])
          element.name.local: element.innerText.trim(),
      };
      const services = ['AppServer', 'DbServer', 'AuthServer'];
      if (!services.every((service) => status[service] == 'OK')) {
        throw const ArcaProtocolException(
          'WSFEv1 homologación no reportó todos los servicios disponibles.',
        );
      }
      stdout.writeln('WSFEv1 homologación: servicios disponibles.');
      return;
    }

    final env = Platform.environment;
    String requiredVariable(String name) {
      final value = env[name];
      if (value == null || value.trim().isEmpty) {
        throw ArgumentError(
          'Configurá $name para esta prueba de homologación.',
        );
      }
      return value;
    }

    int positiveVariable(String name) {
      final value = int.tryParse(requiredVariable(name));
      if (value == null || value <= 0)
        throw ArgumentError('$name debe ser un entero positivo.');
      return value;
    }

    final pointOfSale = positiveVariable('ARCADE_ARCA_TEST_POINT_OF_SALE');
    final documentType = positiveVariable('ARCADE_ARCA_TEST_DOCUMENT_TYPE');
    final cuit = requiredVariable('ARCADE_ARCA_TEST_CUIT');
    final signer = OpenSslCmsSigner(
      certificatePath: requiredVariable('ARCADE_ARCA_TEST_CERT'),
      keyPath: requiredVariable('ARCADE_ARCA_TEST_KEY'),
      passphrase: env['ARCADE_ARCA_TEST_KEY_PASSPHRASE'],
      executable: env['ARCADE_OPENSSL'] ?? 'openssl',
    );
    final number = await WsfeClient(
      WsaaClient(soap, signer),
      cuit,
    ).lastAuthorized(pointOfSale: pointOfSale, documentType: documentType);
    stdout.writeln(
      'WSFEv1 homologación. Último comprobante autorizado: $number.',
    );
  } on ArcaProtocolException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  } on ArcaServiceException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  } on ArgumentError catch (error) {
    stderr.writeln(error.message);
    exitCode = 2;
  } on Exception {
    stderr.writeln('No se pudo completar la consulta de homologación.');
    exitCode = 1;
  } finally {
    client.close();
  }
}
