import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:whatsapp_client/whatsapp_client.dart';

import 'ui_words.dart';
import 'workspace.dart';

final class WhatsAppPairingDialog extends StatefulWidget {
  const WhatsAppPairingDialog({super.key, required this.workspace, this.trace});

  final WhatsAppPairingWorkspace workspace;
  final void Function(String message)? trace;

  @override
  State<WhatsAppPairingDialog> createState() => _WhatsAppPairingDialogState();
}

class _WhatsAppPairingDialogState extends State<WhatsAppPairingDialog> {
  final _phone = TextEditingController();
  bool get _mobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  late bool _byPhone = _mobile;
  WhatsAppPairing? _attempt;
  String? _challenge;
  String? _error;
  bool _saving = false;

  Future<void> _start() async {
    if (_attempt != null) return;
    final phone = _phone.text.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (_byPhone && !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phone)) {
      setState(
        () =>
            _error = 'Ingresá tu número de WhatsApp en formato internacional.',
      );
      return;
    }
    final attempt = WhatsAppPairing();
    setState(() {
      _attempt = attempt;
      _error = null;
    });
    try {
      final result = await attempt.run(
        phone: _byPhone ? phone : null,
        trace: widget.trace,
        onChallenge: (value) {
          if (mounted && identical(_attempt, attempt)) {
            setState(() => _challenge = value);
          }
        },
      );
      if (!mounted || !identical(_attempt, attempt)) return;
      setState(() => _saving = true);
      widget.trace?.call('Vinculación: guardando autorización local.');
      await widget.workspace.saveWhatsAppPairing(
        result.address,
        result.credentials,
      );
      widget.trace?.call('Vinculación: autorización local guardada.');
      if (mounted) Navigator.pop(context, true);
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
        widget.trace?.call(
          'Vinculación: no se pudo guardar la autorización local.',
        );
      }
      if (mounted && identical(_attempt, attempt)) {
        setState(() {
          _saving = false;
          _attempt = null;
          _challenge = null;
        });
      }
    }
  }

  void _cancelAttempt() {
    final attempt = _attempt;
    setState(() {
      _attempt = null;
      _challenge = null;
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
    _phone.dispose();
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
              onSelectionChanged: _attempt != null
                  ? null
                  : (value) => setState(() {
                      _byPhone = value.single;
                      _error = null;
                    }),
            ),
            if (_byPhone) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                enabled: _attempt == null,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  label: UiText('Tu número de WhatsApp'),
                  hintText: '+549…',
                ),
              ),
              const SizedBox(height: 12),
              const UiText(
                'En WhatsApp, abrí Dispositivos vinculados y tocá Vincular un dispositivo. '
                'Elegí Vincular con el número de teléfono abajo de todo e ingresá el código.',
              ),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                const _AndroidPairingGuide(),
            ] else ...[
              const SizedBox(height: 12),
              const UiText(
                'En WhatsApp, abrí Dispositivos vinculados y escaneá el QR.',
              ),
            ],
            if (_challenge case final challenge?) ...[
              const SizedBox(height: 16),
              if (_byPhone)
                Center(
                  child: SelectableText(
                    challenge,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                )
              else
                Center(
                  child: SizedBox.square(
                    dimension: 240,
                    child: CustomPaint(painter: _QrPainter(challenge)),
                  ),
                ),
              const SizedBox(height: 12),
              const UiText('Esperando la confirmación de WhatsApp…'),
            ],
            if (_attempt != null && _challenge == null || _saving) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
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
        if (_attempt != null)
          TextButton(
            onPressed: _saving ? null : _cancelAttempt,
            child: const UiText('Cancelar vinculación'),
          )
        else
          FilledButton(
            onPressed: _start,
            child: UiText(_byPhone ? 'Generar código' : 'Generar QR'),
          ),
      ],
    ),
  );
}

class _AndroidPairingGuide extends StatelessWidget {
  const _AndroidPairingGuide();

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: const UiText('Ver capturas de la vinculación'),
    children: [
      for (final (asset, label) in const [
        ('link-by-phone.png', 'Tocá Vincular con el número de teléfono.'),
        ('enter-link-code.jpeg', 'Ingresá el código que muestra ARCAde.'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            children: [
              UiText(label),
              const SizedBox(height: 6),
              Image.asset(
                'assets/whatsapp/$asset',
                width: 255,
                fit: BoxFit.contain,
                semanticLabel: uiWords(context, label),
              ),
            ],
          ),
        ),
    ],
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.payload)
    : image = QrImage(
        QrCode.fromData(
          data: payload,
          errorCorrectLevel: QrErrorCorrectLevel.M,
        ),
      );

  final String payload;
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final pixels = (size.shortestSide / (image.moduleCount + 8))
        .floorToDouble();
    final origin = (size.shortestSide - pixels * image.moduleCount) / 2;
    final ink = Paint()..color = Colors.black;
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
      oldDelegate.payload != payload;
}
