import 'dart:convert';

import 'package:billing_domain/billing_domain.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';

Future<Client?> showClientDetails(
  BuildContext context,
  Client client,
  List<List<String>> groups, {
  bool editing = false,
}) {
  final form = GlobalKey<FormState>();
  var name = client.name;
  var address = client.address;
  var email = client.email;
  var mobile = client.mobile;
  var group = client.group;
  return showDialog<Client>(
    context: context,
    builder: (context) => AlertDialog(
      title: UiText(editing ? 'Editar cliente' : 'Datos del nuevo cliente'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CopyableText(child: UiText('CUIT/CUIL ${client.taxId ?? ''}')),
              TextFormField(
                initialValue: name,
                decoration: const InputDecoration(
                  label: UiText('Nombre o razón social'),
                ),
                validator: (value) => value!.trim().isEmpty
                    ? uiWords(context, 'Ingresá el nombre.')
                    : null,
                onSaved: (value) => name = value!.trim(),
              ),
              TextFormField(
                initialValue: address,
                decoration: const InputDecoration(label: UiText('Domicilio')),
                onSaved: (value) => address = value?.trim(),
              ),
              TextFormField(
                initialValue: email,
                decoration: const InputDecoration(
                  label: UiText('Email (opcional)'),
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  final text = value!.trim();
                  return text.isEmpty ||
                          RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)
                      ? null
                      : uiWords(context, 'Ingresá un email válido.');
                },
                onSaved: (value) => email = value?.trim(),
              ),
              TextFormField(
                initialValue: mobile,
                decoration: const InputDecoration(
                  label: UiText('Celular (opcional)'),
                ),
                keyboardType: TextInputType.phone,
                onSaved: (value) => mobile = value?.trim(),
              ),
              const SizedBox(height: 12),
              ClientGroupField(
                groups: groups,
                initialPath: group,
                emptyLabel: 'Sin grupo',
                label: 'Grupo',
                onChanged: (value) => group = value,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const UiText('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final state = form.currentState!;
            if (!state.validate()) return;
            state.save();
            Navigator.pop(
              context,
              Client(
                id: client.id,
                taxId: client.taxId,
                name: name,
                address: address,
                email: email,
                mobile: mobile,
                group: group,
              ),
            );
          },
          child: const UiText('Guardar cliente'),
        ),
      ],
    ),
  );
}

class ClientGroupField extends StatelessWidget {
  const ClientGroupField({
    super.key,
    required this.groups,
    required this.emptyLabel,
    required this.label,
    required this.onChanged,
    this.initialPath = const [],
  });

  final List<List<String>> groups;
  final List<String> initialPath;
  final String emptyLabel;
  final String label;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final paths = {for (final group in groups) jsonEncode(group): group};
    final initial = jsonEncode(initialPath);
    return DropdownButtonFormField<String>(
      initialValue: paths.containsKey(initial) ? initial : '',
      isExpanded: true,
      decoration: InputDecoration(label: UiText(label)),
      items: [
        DropdownMenuItem(value: '', child: UiText(emptyLabel)),
        for (final path in paths.entries)
          DropdownMenuItem(
            value: path.key,
            child: Text(
              path.value.join(' / '),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) => onChanged(paths[value] ?? const []),
    );
  }
}
