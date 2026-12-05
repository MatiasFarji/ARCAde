import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';

import 'arca_request_progress.dart';
import 'workspace.dart';
import 'authorization_backup_checkbox.dart';

final class ArcaCertificateDialog<T extends Object> extends StatefulWidget {
  const ArcaCertificateDialog({
    super.key,
    required this.configure,
    this.existingCuit,
    this.fixedCuit,
    this.title = 'Configurar ARCA',
    this.description,
    this.demo = false,
    this.offerDriveBackup = false,
  });

  final Future<T?> Function(String, String, bool) configure;
  final String? existingCuit;
  final String? fixedCuit;
  final String title;
  final String? description;
  final bool demo;
  final bool offerDriveBackup;

  @override
  State<ArcaCertificateDialog<T>> createState() =>
      _ArcaCertificateDialogState<T>();
}

class _ArcaCertificateDialogState<T extends Object>
    extends State<ArcaCertificateDialog<T>> {
  late final _cuit = TextEditingController(
    text: widget.fixedCuit ?? widget.existingCuit,
  );
  bool get _hasExistingCertificate => widget.existingCuit != null;
  final _password = TextEditingController();
  bool _busy = false;
  bool _backupToDrive = false;
  late final _progress = ArcaRequestProgress(
    widget.description != null
        ? 8
        : widget.existingCuit == null
        ? 75
        : 55,
  );
  String? _error;

  @override
  void dispose() {
    _progress.dispose();
    _cuit.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final cuit = _cuit.text;
    final password = widget.demo ? 'demo' : _password.text;
    if (!RegExp(r'^[0-9]{11}$').hasMatch(cuit) || password.isEmpty) {
      setState(
        () => _error = 'Ingresá tu CUIT de 11 dígitos y la clave fiscal.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _password.clear();
    });
    try {
      final folder = await _progress.run(
        () => widget.configure(cuit, password, _backupToDrive),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      Navigator.pop(context, folder);
    } on WorkspaceFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: UiText(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 390,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.description case final description?)
              UiText(description)
            else
              for (final permission in const [
                'Administración de Certificados Digitales',
                'Padrón A5 (Constancia de Inscripción)',
                'Padrón A13',
                'Facturación Electrónica (WSFE)',
                'Administración de Puntos de Venta y Domicilios',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  '),
                      Flexible(child: UiText(permission)),
                    ],
                  ),
                ),
            const SizedBox(height: 16),
            TextField(
              controller: _cuit,
              enabled:
                  !_busy &&
                  !_hasExistingCertificate &&
                  widget.fixedCuit == null,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(label: UiText('CUIT')),
            ),
            const SizedBox(height: 12),
            if (widget.demo)
              const UiText('Esta operación usa un certificado de demostración.')
            else
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  label: UiText('Clave fiscal'),
                ),
                onSubmitted: (_) {
                  if (!_busy) _submit();
                },
              ),
            if (widget.offerDriveBackup)
              AuthorizationBackupCheckbox(
                value: _backupToDrive,
                onChanged: _busy ? null : (value) => setState(() => _backupToDrive = value!),
              ),
            if (_busy) ...[
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: _progress,
                builder: (context, _) => Column(
                  children: [
                    LinearProgressIndicator(value: _progress.fraction),
                    const SizedBox(height: 8),
                    UiText(switch (_progress.remainingSeconds) {
                      final seconds? =>
                        'Tiempo restante estimado en ARCA: $seconds s',
                      null =>
                        _progress.fraction == null
                            ? 'Conectando con ARCA…'
                            : 'Completando la configuración…',
                    }, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              UiText(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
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
          child: const UiText('Continuar'),
        ),
      ],
    ),
  );
}
