import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Acumula los trazos de la firma. Cada trazo es una lista de puntos en
/// coordenadas del lienzo.
class SignatureController extends ChangeNotifier {
  final List<List<Offset>> _strokes = [];

  List<List<Offset>> get strokes => List.unmodifiable(_strokes);

  /// Una firma es válida si tiene al menos un trazo con desplazamiento real:
  /// un toque suelto (un solo punto) no cuenta.
  bool get isEmpty => !hasSignature(_strokes);

  void startStroke(Offset p) {
    _strokes.add([p]);
    notifyListeners();
  }

  void extendStroke(Offset p) {
    if (_strokes.isEmpty) return;
    _strokes.last.add(p);
    notifyListeners();
  }

  void clear() {
    _strokes.clear();
    notifyListeners();
  }

  /// PNG con fondo blanco opaco y trazo oscuro, de ancho [targetWidth] px, para que
  /// se vea bien en cualquier visor. Null si la firma está vacía.
  Future<Uint8List?> toPng(Size canvasSize, {double targetWidth = 800}) {
    return exportSignaturePng(_strokes, canvasSize, targetWidth: targetWidth);
  }
}

/// Regla pura: hay firma si algún trazo tiene al menos dos puntos distintos.
bool hasSignature(List<List<Offset>> strokes) {
  for (final stroke in strokes) {
    if (stroke.length < 2) continue;
    final first = stroke.first;
    if (stroke.any((p) => (p - first).distance > 1)) return true;
  }
  return false;
}

const _inkColor = Color(0xFF111827);
const _strokeWidth = 3.0;

void _paintStrokes(Canvas canvas, List<List<Offset>> strokes, double scale) {
  final paint = Paint()
    ..color = _inkColor
    ..strokeWidth = _strokeWidth * scale
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  for (final stroke in strokes) {
    if (stroke.isEmpty) continue;
    if (stroke.length == 1) {
      canvas.drawCircle(
        stroke.first * scale,
        paint.strokeWidth / 2,
        paint..style = PaintingStyle.fill,
      );
      paint.style = PaintingStyle.stroke;
      continue;
    }
    final path = Path()
      ..moveTo(stroke.first.dx * scale, stroke.first.dy * scale);
    for (final p in stroke.skip(1)) {
      path.lineTo(p.dx * scale, p.dy * scale);
    }
    canvas.drawPath(path, paint);
  }
}

Future<Uint8List?> exportSignaturePng(
  List<List<Offset>> strokes,
  Size canvasSize, {
  double targetWidth = 800,
}) async {
  if (!hasSignature(strokes) || canvasSize.isEmpty) return null;
  final scale = targetWidth / canvasSize.width;
  final width = targetWidth.round();
  final height = (canvasSize.height * scale).round();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = Colors.white,
  );
  _paintStrokes(canvas, strokes, scale);
  final image = await recorder.endRecording().toImage(width, height);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// Lienzo táctil que dibuja los trazos del [controller].
class SignaturePad extends StatelessWidget {
  const SignaturePad({super.key, required this.controller, this.onSize});

  final SignatureController controller;

  /// Avisa el tamaño del lienzo, necesario para exportar con la proporción correcta.
  final ValueChanged<Size>? onSize;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        onSize?.call(size);
        return ClipRect(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => controller.startStroke(e.localPosition),
            onPointerMove: (e) => controller.extendStroke(e.localPosition),
            child: CustomPaint(
              size: size,
              painter: _SignaturePainter(controller),
            ),
          ),
        );
      },
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.controller) : super(repaint: controller);

  final SignatureController controller;

  @override
  void paint(Canvas canvas, Size size) {
    _paintStrokes(canvas, controller._strokes, 1);
  }

  @override
  bool shouldRepaint(_SignaturePainter old) => old.controller != controller;
}
