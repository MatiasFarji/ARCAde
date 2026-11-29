import 'package:arcade/message_template.dart';
import 'package:billing_domain/billing_domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const client = Client(
    id: 'client',
    name: 'DE LA CRUZ, MARÍA ELENA',
    gender: ClientGender.feminine,
    title: 'Dra.',
    timeZone: 'Europe/Madrid',
  );

  test(
    'normalizes stored placeholders to constants and keeps nested functions',
    () {
      expect(
        normalizeMessageTemplateConstants(
          r'$(trim($(titulacion) {{first_name}} {{apellido}})) {{otra}} {{nombre}}XYZ',
        ),
        r'$(trim($TITULACION $NOMBRE $APELLIDO)) {{otra}} {{nombre}}XYZ',
      );
    },
  );

  test('renders nested functions and both naming syntaxes', () {
    expect(
      renderInvoiceEmail(
        r'$(uppercase($(lowercase({{nombre}}{{apellido}}))))',
        client,
      ),
      'MARÍA ELENADE LA CRUZ',
    );
    expect(
      renderInvoiceEmail(
        r'$(capitalize({{first_name}} {{last_name}})) · $(titulacion)',
        client,
      ),
      'María Elena De La Cruz · Dra.',
    );
    expect(
      renderInvoiceEmail(r'$(capitalize(ÁLVARO-mARÍA (IV)))', client),
      'Álvaro-María (Iv)',
    );
    expect(
      renderInvoiceEmail(
        r'$(unknown({{nombre}})) · $(uppercase(texto)',
        client,
      ),
      r'$(unknown({{nombre}})) · $(uppercase(texto)',
    );
  });

  test(
    'adapts known treatments, preserves case and allows explicit variants',
    () {
      expect(
        renderInvoiceEmail(r'$(genderize(Estimado DR.), {{nombre}}', client),
        r'$(genderize(Estimado DR.), {{nombre}}',
      );
      expect(
        renderInvoiceEmail(
          r'$(genderize(Estimado DR.)) · $(genderize(juez|jueza))',
          client,
        ),
        'Estimada DRA. · jueza',
      );
      const masculine = Client(
        id: 'client',
        name: 'José',
        gender: ClientGender.masculine,
      );
      expect(renderInvoiceEmail(r'$(genderize(Doctora))', masculine), 'Doctor');
      const unspecified = Client(id: 'client', name: 'Alex');
      expect(
        renderInvoiceEmail(
          r'$(genderize(Estimado {{nombre}}))$(titulacion)',
          unspecified,
        ),
        'Estimado Alex',
      );
    },
  );

  test(
    'uses structured names and selects the first variant without gender',
    () {
      const recipient = Client(
        id: 'customer',
        name: 'GARCÍA LÓPEZ ANA MARÍA',
        firstName: 'ANA MARÍA',
        lastName: 'GARCÍA LÓPEZ',
        title: 'Dra.',
      );
      expect(
        renderInvoiceEmail(
          r'$(genderize(Estimado|Estimada)) {{nombre}} {{apellido}}',
          recipient,
        ),
        'Estimado ANA MARÍA GARCÍA LÓPEZ',
      );
      const invalid =
          r'Factura $(genderize($(titulacion)) $(capitalize({{apellido}}))';
      const valid =
          r'Factura $(genderize($(titulacion))) $(capitalize({{apellido}}))';
      expect(hasInvalidMessageFunction(invalid), isTrue);
      expect(hasInvalidMessageFunction(valid), isFalse);
      expect(renderInvoiceEmail(valid, recipient), 'Factura Dra. García López');
    },
  );

  test(
    'trims a group with optional titulation without collapsing internal spaces',
    () {
      const withoutTitle = Client(id: 'customer', name: 'Ana De la Cruz');
      const text = r'Hola $(trim($TITULACION $(uppercase($APELLIDO))))';
      expect(renderInvoiceEmail(text, withoutTitle), 'Hola DE LA CRUZ');
      expect(renderInvoiceEmail(text, client), 'Hola Dra. DE LA CRUZ');
      expect(renderInvoiceEmail(r'$(trim( a  b ))', client), 'a  b');
    },
  );

  test('branches on the registered person type without splitting a company name', () {
    const company = Client(
      id: 'company',
      name: 'Estudio García y Asociados SRL',
      personType: ClientPersonType.company,
    );
    const person = Client(
      id: 'person',
      name: 'Ana María De la Cruz',
      firstName: 'Ana María',
      lastName: 'De la Cruz',
      personType: ClientPersonType.individual,
    );
    const template =
        r'$(if($JURIDICA | $RAZONSOCIAL | $(genderize(Estimado|Estimada)) $NOMBRE $APELLIDO))';
    expect(
      renderInvoiceEmail(r'$(if(juridica | Empresa | Persona))', company),
      'Empresa',
    );
    expect(
      renderInvoiceEmail(
        r'$(if($FISICA | Persona | $(if($JURIDICA | Empresa | Sin tipo))))',
        company,
      ),
      'Empresa',
    );
    expect(hasInvalidMessageFunction(template), isFalse);
    expect(renderInvoiceEmail(template, company), company.name);
    expect(
      renderInvoiceEmail(template, person),
      'Estimado Ana María De la Cruz',
    );
    expect(
      renderInvoiceEmail(r'{{nombre}}/{{apellido}}/$(razonsocial)', company),
      '//${company.name}',
    );
    expect(renderInvoiceEmail(r'$(razonsocial)', person), isEmpty);
    expect(
      renderInvoiceEmail(
        r'$(if($DESCONOCIDA | Pendiente | Verificado))',
        client,
      ),
      'Pendiente',
    );
    expect(
      hasInvalidMessageFunction(r'$(if($JURIDICA | solo una rama))'),
      isTrue,
    );
    expect(hasInvalidMessageFunction(r'$(if(empresa | sí | no))'), isTrue);
  });

  test('chooses the greeting at the recipient local time with DST', () {
    expect(
      renderInvoiceEmail(
        '{{saludo}}',
        client,
        sentAt: DateTime.utc(2026, 7, 1, 10),
      ),
      'Buenas tardes',
    );
    expect(
      renderInvoiceEmail(
        r'$(saludo)',
        client,
        sentAt: DateTime.utc(2026, 1, 1, 10),
      ),
      'Buenos días',
    );
    const unspecified = Client(id: 'client', name: 'Alex');
    expect(
      renderInvoiceEmail(
        r'$(saludo)',
        unspecified,
        sentAt: DateTime.utc(2026, 7, 1, 23),
      ),
      'Buenas noches',
    );
  });
}
