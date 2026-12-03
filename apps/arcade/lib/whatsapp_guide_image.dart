import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart'
    show
        DeviceGestureSettings,
        GestureBinding,
        GestureDisposition,
        PointerDeviceKind,
        PointerDownEvent,
        PointerEvent,
        PointerScrollEvent,
        ScaleGestureRecognizer;
import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';

import 'ui_words.dart';

class WhatsAppGuideImage extends StatefulWidget {
  const WhatsAppGuideImage({super.key, required this.asset});

  final String asset;

  @override
  State<WhatsAppGuideImage> createState() => _WhatsAppGuideImageState();
}

class _WhatsAppGuideImageState extends State<WhatsAppGuideImage> {
  late Future<_GuideArtwork> _artwork;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadArtwork();
  }

  @override
  void didUpdateWidget(WhatsAppGuideImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.asset != oldWidget.asset) _loadArtwork();
  }

  void _loadArtwork() {
    _artwork = DefaultAssetBundle.of(context)
        .loadString(widget.asset)
        .then(_GuideArtwork.new);
  }

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    return SizedBox(
      width: 255,
      height: 300,
      child: FutureBuilder<_GuideArtwork>(
        key: ValueKey(widget.asset),
        future: _artwork,
        builder: (context, snapshot) {
          if (snapshot.hasError) return ErrorWidget(snapshot.error!);
          final artwork = snapshot.data;
          if (artwork == null) return const SizedBox.shrink();
          final picture = FittedBox(
            fit: BoxFit.contain,
            child: CustomPaint(size: artwork.size, painter: artwork),
          );
          return switch (platform) {
            TargetPlatform.android => _AndroidGuideZoom(child: picture),
            TargetPlatform.iOS => InteractiveViewer(
              maxScale: 4,
              child: picture,
            ),
            _ => _DesktopGuideZoom(child: picture),
          };
        },
      ),
    );
  }
}

class _AndroidGuideZoom extends StatefulWidget {
  const _AndroidGuideZoom({required this.child});

  final Widget child;

  @override
  State<_AndroidGuideZoom> createState() => _AndroidGuideZoomState();
}

class _AndroidGuideZoomState extends State<_AndroidGuideZoom> {
  double _scale = 1;
  Offset _offset = Offset.zero;
  double _startScale = 1;
  Offset _anchor = Offset.zero;

  void _start(ScaleStartDetails details) {
    _startScale = _scale;
    _anchor = (details.localFocalPoint - _offset) / _scale;
  }

  void _update(ScaleUpdateDetails details, Size viewport) {
    final scale = (_startScale * details.scale).clamp(1.0, 4.0);
    final offset = details.localFocalPoint - _anchor * scale;
    final boundedOffset = Offset(
      offset.dx.clamp(viewport.width * (1 - scale), 0.0),
      offset.dy.clamp(viewport.height * (1 - scale), 0.0),
    );
    if (scale == _scale && boundedOffset == _offset) return;
    setState(() {
      _scale = scale;
      _offset = boundedOffset;
    });
  }

  void _reset() => setState(() {
    _scale = 1;
    _offset = Offset.zero;
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GestureDetector(
      onTap: _scale > 1 ? _reset : null,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          _GuidePinchRecognizer:
              GestureRecognizerFactoryWithHandlers<_GuidePinchRecognizer>(
                _GuidePinchRecognizer.new,
                (recognizer) => recognizer
                  ..gestureSettings = _scale > 1
                      ? const DeviceGestureSettings(touchSlop: 4)
                      : MediaQuery.gestureSettingsOf(context)
                  ..onStart = _start
                  ..onUpdate = (details) =>
                      _update(details, constraints.biggest),
              ),
        },
        child: ClipRect(
          child: Transform(
            transform: Matrix4.diagonal3Values(_scale, _scale, 1)
              ..setTranslationRaw(_offset.dx, _offset.dy, 0),
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}

class _GuidePinchRecognizer extends ScaleGestureRecognizer {
  @override
  void handleEvent(PointerEvent event) {
    super.handleEvent(event);
    // Claim a pinch as soon as both fingers land, before the enclosing guide
    // can mistake their first movement for a one-finger scroll.
    if (event is PointerDownEvent && pointerCount == 2) {
      resolve(GestureDisposition.accepted);
    }
  }
}

class _DesktopGuideZoom extends StatefulWidget {
  const _DesktopGuideZoom({required this.child});

  final Widget child;

  @override
  State<_DesktopGuideZoom> createState() => _DesktopGuideZoomState();
}

class _DesktopGuideZoomState extends State<_DesktopGuideZoom> {
  final _transform = TransformationController();
  final _pointer = ValueNotifier<Offset?>(null);

  @override
  void dispose() {
    _pointer.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _toggleZoom(Size viewport, bool zoomed) {
    final transform = Matrix4.identity();
    if (!zoomed) {
      transform
        ..setEntry(0, 0, 2)
        ..setEntry(1, 1, 2)
        ..setTranslationRaw(-viewport.width / 2, -viewport.height / 2, 0);
    }
    _transform.value = transform;
  }

  void _scrollImage(PointerScrollEvent event, Size viewport) {
    if (event.kind == PointerDeviceKind.trackpad) return;
    final transform = _transform.value;
    final scale = transform.getMaxScaleOnAxis();
    if (scale <= 1) return;

    final x = transform.entry(0, 3);
    final y = transform.entry(1, 3);
    final nextX = (x - event.scrollDelta.dx).clamp(
      viewport.width * (1 - scale),
      0.0,
    );
    final nextY = (y - event.scrollDelta.dy).clamp(
      viewport.height * (1 - scale),
      0.0,
    );
    if (nextX == x && nextY == y) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _transform.value = transform.clone()..setTranslationRaw(nextX, nextY, 0);
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ValueListenableBuilder<Matrix4>(
      valueListenable: _transform,
      child: Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) {
            _scrollImage(event, constraints.biggest);
          }
        },
        child: InteractiveViewer(
          transformationController: _transform,
          scaleEnabled: false,
          child: widget.child,
        ),
      ),
      builder: (context, transform, viewer) {
        final zoomed = transform.getMaxScaleOnAxis() > 1.01;
        final drawCursor =
            !kIsWeb && Theme.of(context).platform == TargetPlatform.macOS;

        final image = Semantics(
          button: true,
          label: uiWords(
            context,
            zoomed ? 'Restablecer zoom' : 'Ampliar imagen',
          ),
          child: InkWell(
            mouseCursor: drawCursor
                ? SystemMouseCursors.none
                : zoomed
                ? SystemMouseCursors.zoomOut
                : SystemMouseCursors.zoomIn,
            splashFactory: NoSplash.splashFactory,
            hoverColor: Colors.transparent,
            highlightColor: Colors.transparent,
            onTap: () => _toggleZoom(constraints.biggest, zoomed),
            child: viewer,
          ),
        );
        if (!drawCursor) return image;

        // Flutter's macOS embedder maps the system zoom cursors to the arrow.
        // Draw the magnifier at the pointer while the native cursor is hidden.
        return MouseRegion(
          onEnter: (event) => _pointer.value = event.localPosition,
          onHover: (event) => _pointer.value = event.localPosition,
          onExit: (_) => _pointer.value = null,
          child: Listener(
            onPointerMove: (event) {
              final position = event.localPosition;
              _pointer.value =
                  (Offset.zero & constraints.biggest).contains(position)
                  ? position
                  : null;
            },
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                image,
                ValueListenableBuilder<Offset?>(
                  valueListenable: _pointer,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Icon(
                        zoomed ? Icons.zoom_out : Icons.zoom_in,
                        color: Colors.black,
                        shadows: const [
                          Shadow(color: Colors.white, blurRadius: 4),
                        ],
                      ),
                    ),
                  ),
                  builder: (context, pointer, icon) {
                    if (pointer == null) return const SizedBox.shrink();
                    return Positioned(
                      left: pointer.dx - 10,
                      top: pointer.dy - 10,
                      width: 24,
                      height: 24,
                      child: icon!,
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

// These illustrations use a small, flat set of SVG elements. Paint the text
// with Flutter so the same editable SVGs work on desktop, mobile and web.
class _GuideArtwork extends CustomPainter {
  _GuideArtwork(String source) : _svg = XmlDocument.parse(source).rootElement;

  final XmlElement _svg;

  late final Size size = Size(
    double.parse(_svg.getAttribute('viewBox')!.split(' ')[2]),
    double.parse(_svg.getAttribute('viewBox')!.split(' ')[3]),
  );

  @override
  void paint(Canvas canvas, Size size) {
    for (final element in _svg.childElements) {
      final tag = element.name.local;
      if (tag == 'title') continue;
      if (tag == 'text') {
        _paintText(canvas, element);
        continue;
      }

      final path = switch (tag) {
        'rect' =>
          Path()..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                _number(element, 'x'),
                _number(element, 'y'),
                _number(element, 'width'),
                _number(element, 'height'),
              ),
              Radius.circular(_number(element, 'rx')),
            ),
          ),
        'circle' =>
          Path()..addOval(
            Rect.fromCircle(
              center: Offset(_number(element, 'cx'), _number(element, 'cy')),
              radius: _number(element, 'r'),
            ),
          ),
        'polyline' || 'polygon' =>
          Path()..addPolygon(
            element.getAttribute('points')!.split(' ').map((point) {
              final coordinates = point.split(',');
              return Offset(
                double.parse(coordinates[0]),
                double.parse(coordinates[1]),
              );
            }).toList(),
            tag == 'polygon',
          ),
        _ => throw FormatException('Unsupported guide SVG element: $tag'),
      };

      final fill = _fill(element);
      if (fill != 'none') canvas.drawPath(path, Paint()..color = _color(fill));
      final stroke = element.getAttribute('stroke');
      if (stroke != null) {
        canvas.drawPath(
          path,
          Paint()
            ..color = _color(stroke)
            ..style = PaintingStyle.stroke
            ..strokeWidth = _number(element, 'stroke-width')
            ..strokeCap = element.getAttribute('stroke-linecap') == 'round'
                ? StrokeCap.round
                : StrokeCap.butt
            ..strokeJoin = element.getAttribute('stroke-linejoin') == 'round'
                ? StrokeJoin.round
                : StrokeJoin.miter,
        );
      }
    }
  }

  void _paintText(Canvas canvas, XmlElement element) {
    final fontFamilies = _svg
        .getAttribute('font-family')!
        .split(',')
        .map((family) => family.trim())
        .toList();
    final text = TextPainter(
      text: TextSpan(
        text: element.innerText,
        style: TextStyle(
          color: _color(_fill(element)),
          fontSize: _number(element, 'font-size'),
          fontFamily: fontFamilies.first,
          fontFamilyFallback: fontFamilies.sublist(1),
          fontWeight: element.getAttribute('font-weight') == '700'
              ? FontWeight.w700
              : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final centered = element.getAttribute('text-anchor') == 'middle';
    text.paint(
      canvas,
      Offset(
        _number(element, 'x') - (centered ? text.width / 2 : 0),
        _number(element, 'y') -
            text.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
    text.dispose();
  }

  String _fill(XmlElement element) =>
      element.getAttribute('fill') ?? _svg.getAttribute('fill')!;

  static double _number(XmlElement element, String attribute) =>
      double.parse(element.getAttribute(attribute) ?? '0');

  static Color _color(String hex) {
    var digits = hex.substring(1);
    if (digits.length == 3) {
      digits = digits.split('').map((digit) => digit * 2).join();
    }
    // SVG puts alpha last and Flutter puts it first.
    return Color(
      int.parse(
        digits.length == 8
            ? digits.substring(6) + digits.substring(0, 6)
            : 'ff$digits',
        radix: 16,
      ),
    );
  }

  @override
  bool shouldRepaint(_GuideArtwork oldDelegate) => oldDelegate._svg != _svg;
}
