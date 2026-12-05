import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';
import 'demo/demo_identity.dart';
import 'demo/demo_examples.dart';

import 'workspace.dart';
import 'workspace_profiles.dart';

class ProfileDialog extends StatefulWidget {
  const ProfileDialog({
    super.key,
    required this.workspace,
    this.cuit,
    this.delete = false,
    this.change = false,
    this.onSetDefault,
    this.requirePassword = true,
    this.demo = false,
  });

  final WorkspaceProfiles workspace;
  final String? cuit;
  final bool delete;
  final bool change;
  final Future<void> Function(String password)? onSetDefault;
  final bool requirePassword;
  final bool demo;

  @override
  State<ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<ProfileDialog> {
  bool get _creating => widget.cuit == null;
  late final _cuit = TextEditingController(text: widget.cuit);
  final _password = TextEditingController();
  final _replacement = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _assignPassword = false;

  @override
  void dispose() {
    _cuit.dispose();
    _password.dispose();
    _replacement.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final cuit = _cuit.text.trim();
    if (!isProfileCuit(cuit)) {
      setState(() => _error = 'Ingresá los 11 dígitos del CUIT/CUIL.');
      return;
    }
    if (widget.demo && !isDemoCuit(cuit)) {
      setState(
        () => _error =
            'Ingresá un CUIT/CUIL con prefijo y dígito verificador válidos.',
      );
      return;
    }
    if (_creating && _assignPassword && _password.text.isEmpty) {
      setState(() => _error = 'Ingresá una contraseña.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.onSetDefault case final save?) {
        await save(_password.text);
        if (mounted) Navigator.pop(context, true);
        return;
      }
      final state = widget.change
          ? await widget.workspace.changeProfilePassword(
              cuit,
              _password.text,
              _replacement.text,
            )
          : widget.delete
          ? await widget.workspace.deleteProfile(cuit, _password.text)
          : _creating
          ? await widget.workspace.createProfile(
              cuit,
              _assignPassword ? _password.text : '',
            )
          : await widget.workspace.switchProfile(cuit, _password.text);
      if (mounted) Navigator.pop(context, state);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: UiText(
        widget.onSetDefault != null
            ? 'Usar este perfil al abrir'
            : widget.change
            ? 'Cambiar contraseña'
            : widget.delete
            ? 'Eliminar perfil'
            : _creating
            ? 'Nuevo perfil'
            : 'Abrir perfil',
      ),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.delete)
              const UiText(
                'El perfil dejará de aparecer en el selector. Sus archivos quedarán archivados.',
              ),
            TextField(
              controller: _cuit,
              enabled: !_busy && widget.cuit == null,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                label: const UiText('CUIT/CUIL'),
                helperText: widget.demo && widget.cuit == null
                    ? '${uiWords(context, 'CUIT de ejemplo')}: $demoProfileCuit'
                    : null,
              ),
            ),
            if (widget.demo)
              ValueListenableBuilder(
                valueListenable: _cuit,
                builder: (context, value, _) => isDemoCuit(value.text)
                    ? Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(demoName(value.text)),
                      )
                    : const SizedBox.shrink(),
              ),
            if (_creating)
              SwitchListTile(
                title: const UiText('Asignar una contraseña'),
                contentPadding: EdgeInsets.zero,
                value: _assignPassword,
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        _assignPassword = value;
                        _error = null;
                        if (!value) _password.clear();
                      }),
              ),
            if (_creating ? _assignPassword : widget.requirePassword)
              TextField(
                controller: _password,
                enabled: !_busy,
                autofocus: widget.cuit != null,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  label: UiText(
                    widget.change
                        ? 'Contraseña actual'
                        : 'Contraseña del perfil',
                  ),
                  helper: UiText(
                    _creating
                        ? 'Si ya existía, ingresá su contraseña anterior.'
                        : 'Dejala vacía si el perfil no usa contraseña.',
                  ),
                ),
                onSubmitted: widget.delete || widget.change
                    ? null
                    : (_) => _submit(),
              ),
            if (widget.change)
              TextField(
                controller: _replacement,
                enabled: !_busy,
                autofocus: !widget.requirePassword,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  label: UiText('Nueva contraseña'),
                  helper: UiText('Dejala vacía para quitar la contraseña.'),
                ),
                onSubmitted: (_) => _submit(),
              ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Procesando perfil',
                  ),
                ),
              ),
            if (_error case final error?) UiText(error),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const UiText('Cancelar'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: UiText(
            widget.onSetDefault != null
                ? 'Confirmar'
                : widget.change
                ? 'Guardar contraseña'
                : widget.delete
                ? 'Eliminar perfil'
                : _creating
                ? 'Crear perfil'
                : 'Abrir perfil',
          ),
        ),
      ],
    ),
  );
}
