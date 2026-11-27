import 'package:billing_domain/billing_domain.dart';

enum TemplateKind { invoice, email, whatsapp }

const defaultEmailTemplateId = '00000000-0000-7000-8000-000000000001';

typedef DocumentTemplate = ({
  String id,
  TemplateKind kind,
  String label,
  String subject,
  String body,
});

DocumentTemplate defaultEmailTemplate(String language) => (
  id: defaultEmailTemplateId,
  kind: TemplateKind.email,
  label: 'Default',
  subject: language == 'en' ? 'Your invoice' : 'Tu comprobante',
  body: language == 'en'
      ? 'Hello {{first_name}} {{last_name}},\n\nYour document is attached.\n\nThank you.'
      : 'Hola {{nombre}} {{apellido}},\n\nTe enviamos el comprobante adjunto.\n\nGracias.',
);

List<DocumentTemplate> templatesForKind(
  TemplateKind kind,
  String language,
  Iterable<DocumentTemplate> saved,
) {
  final templates = saved.where((template) => template.kind == kind).toList()
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  if (kind != TemplateKind.email) return templates;
  final preferred = templates.indexWhere(
    (template) => template.id == defaultEmailTemplateId,
  );
  return [
    preferred < 0
        ? defaultEmailTemplate(language)
        : templates.removeAt(preferred),
    ...templates,
  ];
}

String renderInvoiceEmail(String template, Client client) {
  final name = client.name.trim();
  final comma = name.indexOf(',');
  final parts = name.split(RegExp(r'\s+'));
  final first = comma < 0 ? parts.first : name.substring(comma + 1).trim();
  final last = comma < 0
      ? parts.skip(1).join(' ')
      : name.substring(0, comma).trim();
  return template
      .replaceAllMapped(
        RegExp(r'\{\{(nombre|apellido|first_name|last_name)\}\}'),
        (match) => switch (match[1]) {
          'nombre' || 'first_name' => first,
          _ => last,
        },
      )
      .replaceAll(' ,', ',');
}

bool validInvoiceEmail(String value) =>
    RegExp(
      r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$",
    ).hasMatch(value) &&
    !value.contains(RegExp(r'[\r\n]'));
