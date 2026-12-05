import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:whatsapp_client/whatsapp_client.dart';

import 'authorization_backup_checkbox.dart';
import 'client_phone_field.dart';
import 'ui_words.dart';
import 'whatsapp_guide_image.dart';
import 'workspace.dart';

final class WhatsAppPairingDialog extends StatefulWidget {
  const WhatsAppPairingDialog({super.key, required this.workspace, this.trace});

  final WhatsAppPairingWorkspace workspace;
  final void Function(String message)? trace;

  @override
  State<WhatsAppPairingDialog> createState() => _WhatsAppPairingDialogState();
}

class _WhatsAppPairingDialogState extends State<WhatsAppPairingDialog> {
  final _phoneForm = GlobalKey<FormState>();
  String? _phone;
  bool get _mobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  late bool _byPhone = _mobile;
  WhatsAppPairing? _attempt;
  String? _challenge;
  String? _error;
  bool _saving = false;
  bool _backupToDrive = false;
  bool _showQrRefresh = false;

  @override
  void initState() {
    super.initState();
    if (!_byPhone) unawaited(_start());
  }

  void _selectMethod(Set<bool> selection) {
    final byPhone = selection.single;
    if (byPhone == _byPhone) return;
    _cancelAttempt();
    setState(() => _byPhone = byPhone);
    if (!byPhone) unawaited(_start());
  }

  Future<void> _start() async {
    if (_attempt != null) return;
    if (_byPhone) {
      final form = _phoneForm.currentState!;
      if (!form.validate()) return;
      form.save();
    }
    if (_showQrRefresh) {
      widget.trace?.call('Vinculación: apertura manual de una sesión QR.');
    }
    final attempt = WhatsAppPairing();
    setState(() {
      _attempt = attempt;
      _error = null;
    });
    var qrExpired = false;
    try {
      final result = await attempt.run(
        phone: _byPhone ? _phone : null,
        trace: widget.trace,
        onQrExpired: () {
          if (mounted && identical(_attempt, attempt)) {
            setState(() => _showQrRefresh = true);
          }
        },
        onChallenge: (value) {
          if (mounted && identical(_attempt, attempt)) {
            setState(() {
              _challenge = value;
              _showQrRefresh = false;
            });
          }
        },
      );
      if (!mounted || !identical(_attempt, attempt)) return;
      setState(() => _saving = true);
      widget.trace?.call('Vinculación: guardando autorización.');
      await widget.workspace.saveWhatsAppPairing(
        result.address,
        result.credentials,
        backupToDrive: _backupToDrive,
      );
      widget.trace?.call('Vinculación: autorización guardada.');
      if (mounted) Navigator.pop(context, true);
    } on WhatsAppQrExpired {
      qrExpired = true;
    } on FormatException catch (error) {
      if (mounted && identical(_attempt, attempt)) {
        setState(() => _error = error.message);
      }
    } on WorkspaceFailure catch (error) {
      if (mounted && identical(_attempt, attempt)) {
        setState(() => _error = error.message);
      }
    } on Exception {
      if (mounted && identical(_attempt, attempt)) {
        setState(
          () => _error = 'No se pudo completar la vinculación con WhatsApp.',
        );
      }
    } on StateError {
      if (mounted && identical(_attempt, attempt)) {
        setState(() => _error = 'Se interrumpió la vinculación con WhatsApp.');
      }
    } finally {
      if (_saving && _error != null) {
        widget.trace?.call('Vinculación: no se pudo guardar la autorización.');
      }
      if (mounted && identical(_attempt, attempt)) {
        setState(() {
          _saving = false;
          _showQrRefresh = qrExpired;
          _attempt = null;
          if (!qrExpired) _challenge = null;
        });
      }
    }
  }

  void _cancelAttempt() {
    final attempt = _attempt;
    setState(() {
      _attempt = null;
      _challenge = null;
      _showQrRefresh = false;
      _error = null;
    });
    if (attempt != null) {
      widget.trace?.call('Vinculación: intento cancelado.');
      unawaited(attempt.close());
    }
  }

  @override
  void dispose() {
    final attempt = _attempt;
    if (attempt != null) unawaited(attempt.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const UiText('Configurar WhatsApp'),
      scrollable: true,
      content: SizedBox(
        width: 390,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: UiText('Código')),
                ButtonSegment(value: false, label: UiText('QR')),
              ],
              selected: {_byPhone},
              onSelectionChanged:
                  _saving || ((_byPhone || _showQrRefresh) && _attempt != null)
                  ? null
                  : _selectMethod,
            ),
            Visibility(
              visible: _byPhone,
              maintainState: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Form(
                  key: _phoneForm,
                  child: ClientPhoneField(
                    initial: null,
                    label: 'Tu número de WhatsApp',
                    isRequired: true,
                    enabled: _attempt == null,
                    onSaved: (phone) => _phone = phone,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _PairingGuide(key: ValueKey(_byPhone), byPhone: _byPhone),
            if (_challenge != null || _showQrRefresh) ...[
              const SizedBox(height: 16),
              if (_byPhone)
                Center(
                  child: SelectableText(
                    _challenge!,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                )
              else
                Center(
                  child: SizedBox.square(
                    dimension: 240,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (_challenge case final challenge?)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _QrPainter(
                                challenge,
                                pixelRatio: MediaQuery.devicePixelRatioOf(
                                  context,
                                ),
                              ),
                            ),
                          ),
                        if (_showQrRefresh)
                          _RefreshQrButton(
                            onPressed: _attempt == null ? _start : null,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
            AuthorizationBackupCheckbox(
              value: _backupToDrive,
              onChanged: _saving || (_byPhone && _attempt != null)
                  ? null
                  : (value) => setState(() => _backupToDrive = value!),
            ),
            if ((_attempt != null && (_challenge == null || _showQrRefresh)) ||
                _saving) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                semanticsLabel: _showQrRefresh
                    ? uiWords(context, 'Renovando QR…')
                    : null,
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
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const UiText('Cerrar'),
        ),
        if (_byPhone && _attempt != null)
          TextButton(
            onPressed: _saving ? null : _cancelAttempt,
            child: const UiText('Cancelar vinculación'),
          )
        else if (_byPhone || _error != null)
          FilledButton(
            onPressed: _start,
            child: UiText(_byPhone ? 'Generar código' : 'Reintentar'),
          ),
      ],
    ),
  );
}

class _RefreshQrButton extends StatelessWidget {
  const _RefreshQrButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final highlight =
        NavigationBarTheme.of(context).indicatorColor ??
        colors.secondaryContainer;
    return IconButton.outlined(
      tooltip: uiWords(context, 'Renovar QR'),
      onPressed: onPressed,
      icon: const Icon(Icons.sync, size: 22),
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.square(52)),
        shape: const WidgetStatePropertyAll(CircleBorder()),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.focused)
              ? highlight
              : colors.surface,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: colors.outline)),
      ),
    );
  }
}

class _PairingGuide extends StatefulWidget {
  const _PairingGuide({super.key, required this.byPhone});

  final bool byPhone;

  @override
  State<_PairingGuide> createState() => _PairingGuideState();
}

class _PairingGuideState extends State<_PairingGuide> {
  int _index = 0;
  bool? _iphone;

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final iphone = _iphone ?? (platform == TargetPlatform.iOS);
    final choosePhone =
        platform != TargetPlatform.iOS && platform != TargetPlatform.android;
    final openLinkedDevices = iphone
        ? 'En WhatsApp, tocá tu perfil abajo a la derecha y elegí Dispositivos vinculados.'
        : 'En WhatsApp, abrí el menú y tocá Dispositivos vinculados.';
    final steps = [
      (
        iphone ? 'open-linked-devices-iphone.svg' : 'open-linked-devices.svg',
        widget.byPhone
            ? openLinkedDevices
            : '$openLinkedDevices Tocá Vincular un dispositivo y escaneá el QR.',
      ),
      if (widget.byPhone) ...const [
        (
          'link-by-phone.svg',
          'Tocá Vincular un dispositivo y elegí Vincular con el número de teléfono.',
        ),
        ('enter-link-code.svg', 'Ingresá el código que muestra ARCAde.'),
      ],
    ];
    final (asset, label) = steps[_index];
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const UiText('Instrucciones'),
      children: [
        if (steps.length > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: uiWords(context, 'Paso anterior'),
                onPressed: _index == 0 ? null : () => setState(() => _index--),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${_index + 1} / ${steps.length}'),
              IconButton(
                tooltip: uiWords(context, 'Paso siguiente'),
                onPressed: _index == steps.length - 1
                    ? null
                    : () => setState(() => _index++),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        if (choosePhone && _index == 0) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Android')),
              ButtonSegment(value: true, label: Text('iPhone')),
            ],
            selected: {iphone},
            onSelectionChanged: (value) =>
                setState(() => _iphone = value.single),
          ),
          const SizedBox(height: 8),
        ],
        UiText(label),
        const SizedBox(height: 6),
        WhatsAppGuideImage(asset: 'assets/whatsapp/$asset'),
        const SizedBox(height: 12),
      ],
    );
  }
}

Future<bool> showDemoWhatsAppPairing(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const UiText('Vincular WhatsApp de demostración'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const UiText(
              'En WhatsApp, abrí Dispositivos vinculados y elegí Vincular un dispositivo.',
            ),
            const SizedBox(height: 12),
            SizedBox.square(
              dimension: 200,
              child: CustomPaint(
                painter: _QrPainter(
                  'ARCAde Demo | WhatsApp',
                  pixelRatio: MediaQuery.devicePixelRatioOf(context),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const UiText(
              'Este QR es de ejemplo. Simulá el escaneo para completar la vinculación.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const UiText('Cancelar'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const UiText('Simular escaneo'),
          ),
        ],
      ),
    ) ??
    false;

class _QrPainter extends CustomPainter {
  _QrPainter(this.payload, {required this.pixelRatio})
    : image = QrImage(
        QrCode.fromData(
          data: payload,
          errorCorrectLevel: QrErrorCorrectLevel.M,
        ),
      );

  final String payload;
  final double pixelRatio;
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final physicalSize = size.shortestSide * pixelRatio;
    final modulePixels = (physicalSize / (image.moduleCount + 8)).floor();
    final pixels = modulePixels / pixelRatio;
    final originPixels = ((physicalSize - modulePixels * image.moduleCount) / 2)
        .floor();
    final origin = originPixels / pixelRatio;
    final ink = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var row = 0; row < image.moduleCount; row++) {
      for (var col = 0; col < image.moduleCount; col++) {
        if (image.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH(
              origin + col * pixels,
              origin + row * pixels,
              pixels,
              pixels,
            ),
            ink,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.payload != payload || oldDelegate.pixelRatio != pixelRatio;
}
