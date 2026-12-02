import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';

class AuthorizationBackupCheckbox extends StatelessWidget {
  const AuthorizationBackupCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    value: value,
    onChanged: onChanged,
    title: const UiText('Guardar copia de la autorización en Google Drive'),
    subtitle: const UiText(
      'Permite usar esta autorización en tus otros dispositivos sin volver a vincular.',
    ),
  );
}
