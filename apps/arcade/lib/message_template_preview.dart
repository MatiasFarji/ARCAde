import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';

import 'email_templates.dart';
import 'message_template.dart' show hasInvalidMessageFunction;
import 'ui_words.dart';

bool canPreviewMessage(DocumentTemplate template) =>
    !hasInvalidMessageFunction(template.subject) &&
    !hasInvalidMessageFunction(template.body);

Widget renderMessagePreview(DocumentTemplate template, Client client) {
  if (!canPreviewMessage(template)) {
    return const UiText(
      'Corregí la sintaxis de la plantilla antes de enviarla.',
    );
  }
  final instant = DateTime.now();
  final subject = renderInvoiceEmail(template.subject, client, sentAt: instant);
  final body = renderInvoiceEmail(template.body, client, sentAt: instant);
  return Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (template.kind == TemplateKind.email) ...[
            const UiText('Asunto'),
            SelectableText(
              subject,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const Divider(),
          ],
          SelectableText(body),
        ],
      ),
    ),
  );
}
