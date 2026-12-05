import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui_words.dart';

enum GuideStep {
  drive('Vinculá Google Drive para guardar y sincronizar tus datos.'),
  profile('Abrí el selector de perfiles y tocá + para crear un perfil.'),
  arca('Configurá ARCA con tu CUIT y la clave fiscal que usás en la web.'),
  settings('Configurá Gmail y WhatsApp para enviar comprobantes desde ARCAde.'),
  statistics(
    'Activá las estadísticas para sugerir clientes y productos a partir del historial de este perfil.',
  ),
  sync(
    'Elegí la frecuencia de sincronización con Google Drive. También podés sincronizar manualmente.',
  ),
  backup(
    'Exportá un respaldo ZIP para guardar una copia del perfil o recuperarla después.',
  ),
  invoice(
    'Abrí un comprobante. Buscá por CUIT o nombre, o elegí Consumidor final sin identificar. Seleccioná un producto y revisá los datos de emisión.',
  ),
  bulk(
    'Seleccioná dos clientes. Probá tocar dos veces una celda para copiarla dentro de su grupo y tres veces para copiarla a todos los grupos.',
  ),
  template('Abrí WhatsApps y guardá una plantilla nueva.'),
  send(
    'Tocá el ícono de WhatsApp, seleccioná un comprobante y probá el envío simulado.',
  ),
  export('Abrí Exportar, elegí un formato y seleccioná un comprobante.');

  const GuideStep(this.message);
  final String message;
}

class GuideOverlay extends StatefulWidget {
  const GuideOverlay({
    super.key,
    required this.target,
    required this.step,
    required this.onPause,
    required this.onContinue,
    required this.continueLabel,
    this.onPractice,
    this.onSkip,
    this.message,
    this.detail,
  });

  final GlobalKey? target;
  final GuideStep step;
  final VoidCallback onPause;
  final VoidCallback? onContinue;
  final String continueLabel;
  final VoidCallback? onPractice;
  final VoidCallback? onSkip;
  final String? message;
  final Widget? detail;

  @override
  State<GuideOverlay> createState() => GuideOverlayState();
}

class GuideOverlayState extends State<GuideOverlay> {
  final _cardKey = GlobalKey();
  ModalRoute<dynamic>? _route;
  Rect? _targetBounds;
  Rect? _highlight;
  bool _measurePending = false;
  Timer? _waitForTarget;

  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_restrictKeyboard);
    FocusManager.instance.addListener(_restrictFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  bool _containsFocus(FocusNode node) {
    final element = node.context;
    final target = widget.target?.currentContext;
    final card = _cardKey.currentContext;
    bool inside(BuildContext context) => context == target || context == card;
    if (element == null || !element.mounted) return false;
    if (inside(element)) return true;
    var found = false;
    element.visitAncestorElements((ancestor) {
      found = inside(ancestor);
      return !found;
    });
    return found;
  }

  void _restrictFocus() {
    if (!mounted || _route?.isCurrent == false) return;
    final focused = FocusManager.instance.primaryFocus;
    if (focused != null &&
        focused is! FocusScopeNode &&
        !_containsFocus(focused)) {
      focused.unfocus();
    }
  }

  KeyEventResult _restrictKeyboard(KeyEvent event) {
    if (!mounted || _route?.isCurrent == false) return KeyEventResult.ignored;
    final manager = FocusManager.instance;
    final focused = manager.primaryFocus;
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      if (event is KeyDownEvent) {
        final eligible = manager.rootScope.traversalDescendants
            .where(_containsFocus)
            .toList();
        if (eligible.isNotEmpty) {
          final index = focused == null ? -1 : eligible.indexOf(focused);
          final next = HardwareKeyboard.instance.isShiftPressed
              ? (index < 0
                    ? eligible.length - 1
                    : (index - 1) % eligible.length)
              : (index + 1) % eligible.length;
          eligible[next].requestFocus();
        }
      }
      return KeyEventResult.handled;
    }
    return focused != null && _containsFocus(focused)
        ? KeyEventResult.ignored
        : KeyEventResult.handled;
  }

  @override
  void didUpdateWidget(GuideOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target || oldWidget.step != widget.step) {
      _highlight = null;
      _targetBounds = null;
      _revealed = false;
    }
  }

  void measure() {
    if (!mounted || _measurePending) return;
    _measurePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurePending = false;
      if (!mounted) return;
      final area = context.findRenderObject();
      final targetContext = widget.target?.currentContext;
      final target = targetContext?.findRenderObject();
      Rect? bounds;
      Rect? highlight;
      if (area is RenderBox &&
          area.hasSize &&
          target is RenderBox &&
          target.hasSize) {
        if (!_revealed) {
          _revealed = true;
          final alignment =
              widget.step == GuideStep.send || widget.step == GuideStep.export
              ? 0.37
              : 0.15;
          unawaited(
            Scrollable.ensureVisible(targetContext!, alignment: alignment),
          );
        }
        final origin = area.globalToLocal(target.localToGlobal(Offset.zero));
        var clip =
            Offset.zero &
            Size(
              area.size.width,
              (area.size.height - MediaQuery.viewInsetsOf(context).bottom)
                  .clamp(0.0, area.size.height),
            );
        final viewport = Scrollable.maybeOf(targetContext!)?.context
            .findRenderObject();
        if (viewport is RenderBox && viewport.hasSize) {
          clip = clip.intersect(
            area.globalToLocal(viewport.localToGlobal(Offset.zero)) &
                viewport.size,
          );
        }
        final rect = (origin & target.size).intersect(clip);
        if (!rect.isEmpty) {
          bounds = rect;
          highlight = rect.inflate(4).intersect(clip);
        }
      }
      if (widget.target != null && target == null && _waitForTarget == null) {
        _waitForTarget = Timer(const Duration(milliseconds: 160), () {
          _waitForTarget = null;
          measure();
          WidgetsBinding.instance.scheduleFrame();
        });
      }
      if (_highlight != highlight || _targetBounds != bounds) {
        setState(() {
          _highlight = highlight;
          _targetBounds = bounds;
        });
      }
      _restrictFocus();
    });
  }

  @override
  void dispose() {
    _waitForTarget?.cancel();
    FocusManager.instance.removeEarlyKeyEventHandler(_restrictKeyboard);
    FocusManager.instance.removeListener(_restrictFocus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    measure();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final highlight = _highlight;
          final spaceBelow = constraints.maxHeight - (highlight?.bottom ?? 60);
          final spaceAbove = highlight?.top ?? 0;
          final preferAbove =
              widget.step == GuideStep.send || widget.step == GuideStep.export;
          final below =
              spaceBelow >= spaceAbove && !(preferAbove && spaceAbove >= 152);
          final available = below ? spaceBelow : spaceAbove;
          final overlayCard = available < 100;
          return Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: _Spotlight(highlight, _targetBounds)),
              Positioned(
                left: 12,
                right: 12,
                top: !overlayCard && below
                    ? (highlight == null ? 60 : highlight.bottom + 8)
                    : null,
                bottom: overlayCard
                    ? 12
                    : below
                    ? null
                    : constraints.maxHeight - spaceAbove + 8,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 490,
                      maxHeight: (available - 20).clamp(
                        overlayCard ? (constraints.maxHeight / 3) : 0.0,
                        constraints.maxHeight,
                      ),
                    ),
                    child: Material(
                      key: _cardKey,
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      elevation: 8,
                      child: SingleChildScrollView(
                        primary: false,
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            UiText(widget.message ?? widget.step.message),
                            ?widget.detail,
                            CheckboxListTile(
                              dense: true,
                              value: false,
                              title: const UiText('Pausar la guía'),
                              onChanged: (_) => widget.onPause(),
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (widget.onSkip case final skip?)
                                  TextButton(
                                    onPressed: skip,
                                    child: const UiText('Omitir recorrido'),
                                  ),
                                if (widget.onPractice case final practice?)
                                  OutlinedButton(
                                    onPressed: practice,
                                    child: const UiText('Practicar sin emitir'),
                                  ),
                                if (widget.onContinue case final next?)
                                  FilledButton(
                                    onPressed: next,
                                    child: UiText(widget.continueLabel),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Spotlight extends CustomPainter {
  const _Spotlight(this.highlight, this.targetBounds);

  final Rect? highlight;
  final Rect? targetBounds;

  @override
  bool hitTest(Offset position) => targetBounds?.contains(position) != true;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (highlight case final rect?) {
      path.addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)));
    }
    canvas.drawPath(path, Paint()..color = const Color(0xab101827));
  }

  @override
  bool shouldRepaint(_Spotlight oldDelegate) =>
      oldDelegate.highlight != highlight;
}
