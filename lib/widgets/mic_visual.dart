import 'dart:math';
import 'package:flutter/material.dart';

class MicVisual extends StatefulWidget {
  final bool isActive;
  const MicVisual({super.key, required this.isActive});

  @override
  State<MicVisual> createState() => _MicVisualState();
}

class _MicVisualState extends State<MicVisual>
    with SingleTickerProviderStateMixin {
  late AnimationController _glowCtrl;
  late Animation<double> _glowAnim;

  @override
  void initState() {
    super.initState();
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
    _glowAnim = Tween(begin: 0.3, end: 0.7).animate(
      CurvedAnimation(parent: _glowCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _glowCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _glowAnim,
      builder: (_, __) => CustomPaint(
        painter: _MicPainter(
          isActive: widget.isActive,
          glowAlpha: widget.isActive ? _glowAnim.value : 0,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MicPainter extends CustomPainter {
  final bool isActive;
  final double glowAlpha;

  _MicPainter({required this.isActive, required this.glowAlpha});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final capW = w * 0.36;
    final capH = h * 0.45;
    final capL = (w - capW) / 2;
    final capT = h * 0.05;
    final capR = Radius.circular(capW / 2);

    final bodyW = w * 0.22;
    final bodyH = h * 0.14;
    final bodyL = (w - bodyW) / 2;
    final bodyT = capT + capH;

    final stW = w * 0.06;
    final stH = h * 0.22;
    final stL = (w - stW) / 2;
    final stT = bodyT + bodyH;

    final baseW = w * 0.45;
    final baseH = h * 0.045;
    final baseL = (w - baseW) / 2;
    final baseT = stT + stH;

    // Glow ring
    if (isActive) {
      final glowPaint = Paint()
        ..shader = RadialGradient(colors: [
          Color(0xFF00FF88).withOpacity(glowAlpha * 0.5),
          Colors.transparent,
        ]).createShader(Rect.fromCircle(
            center: Offset(w / 2, capT + capH / 2), radius: capW * 0.9));
      canvas.drawCircle(Offset(w / 2, capT + capH / 2), capW * 0.9, glowPaint);
    }

    // Capsule metallic body
    final capGrad = LinearGradient(
      colors: const [
        Color(0xFF5A6475), Color(0xFFBDC3C7), Color(0xFFECF0F1),
        Color(0xFFBDC3C7), Color(0xFF5A6475),
      ],
    ).createShader(Rect.fromLTWH(capL, capT, capW, capH));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(capL, capT, capW, capH), capR),
      Paint()..shader = capGrad,
    );

    // Mesh grill
    final meshPaint = Paint()
      ..color = const Color(0xFF2C3E50).withOpacity(0.55)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    for (int i = 1; i <= 13; i++) {
      final y = capT + i * (capH / 14);
      final inset = (i < 4 || i > 10) ? capW * 0.18 : 0.0;
      canvas.drawLine(Offset(capL + inset + 4, y), Offset(capL + capW - inset - 4, y), meshPaint);
    }
    for (int i = 1; i < 5; i++) {
      final x = capL + (capW / 5) * i;
      canvas.drawLine(Offset(x, capT + capH * 0.08), Offset(x, capT + capH * 0.92), meshPaint);
    }

    // Capsule outline
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(capL, capT, capW, capH), capR),
      Paint()
        ..color = const Color(0xFF4A4A5A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    // Ring bands (top + bottom)
    final ringGrad = LinearGradient(
      colors: const [Color(0xFF95A5A6), Color(0xFFECF0F1), Color(0xFF95A5A6)],
    ).createShader(Rect.fromLTWH(capL, capT, capW, capH));
    final ringPaint = Paint()..shader = ringGrad;
    final bandR = Radius.circular(capW * 0.44);
    canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(capL + capW * 0.06, capT, capW * 0.88, capH * 0.06), bandR), ringPaint);
    canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(capL + capW * 0.06, capT + capH * 0.94, capW * 0.88, capH * 0.06), bandR), ringPaint);

    // Body connector
    final bodyGrad = LinearGradient(
      colors: const [Color(0xFF5D6D7E), Color(0xFFADB6C4), Color(0xFF5D6D7E)],
    ).createShader(Rect.fromLTWH(bodyL, bodyT, bodyW, bodyH));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(bodyL, bodyT, bodyW, bodyH), const Radius.circular(8)),
      Paint()..shader = bodyGrad,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(bodyL, bodyT, bodyW, bodyH), const Radius.circular(8)),
      Paint()..color = const Color(0xFF2C3E50)..style = PaintingStyle.stroke..strokeWidth = 1.5,
    );

    // Stand pole
    final standGrad = LinearGradient(
      colors: const [Color(0xFF4A5568), Color(0xFF718096), Color(0xFF4A5568)],
    ).createShader(Rect.fromLTWH(stL, stT, stW, stH));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(stL, stT, stW, stH), Radius.circular(stW / 2)),
      Paint()..shader = standGrad,
    );

    // Base
    final baseGrad = LinearGradient(
      colors: const [Color(0xFF2D3748), Color(0xFF718096), Color(0xFF2D3748)],
    ).createShader(Rect.fromLTWH(baseL, baseT, baseW, baseH));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(baseL, baseT, baseW, baseH), Radius.circular(baseH / 2)),
      Paint()..shader = baseGrad,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(baseL, baseT, baseW, baseH), Radius.circular(baseH / 2)),
      Paint()..color = const Color(0xFF1A202C)..style = PaintingStyle.stroke..strokeWidth = 1.5,
    );

    // Active indicator dot
    if (isActive) {
      canvas.drawCircle(
        Offset(w / 2, bodyT + bodyH / 2),
        6,
        Paint()..color = const Color(0xFF00FF88).withOpacity(glowAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(_MicPainter old) =>
      old.isActive != isActive || old.glowAlpha != glowAlpha;
}
