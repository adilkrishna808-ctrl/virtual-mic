import 'dart:math';
import 'package:flutter/material.dart';

class WaveformVisualizer extends StatefulWidget {
  final double amplitude;
  const WaveformVisualizer({super.key, required this.amplitude});

  @override
  State<WaveformVisualizer> createState() => _WaveformVisualizerState();
}

class _WaveformVisualizerState extends State<WaveformVisualizer>
    with SingleTickerProviderStateMixin {
  static const int _barCount = 20;
  final List<double> _heights = List.filled(_barCount, 0.0);
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 1))
      ..repeat();
    _ctrl.addListener(_update);
  }

  void _update() {
    final t = _ctrl.value * 2 * pi;
    for (int i = 0; i < _barCount; i++) {
      final phase = i * (pi / _barCount);
      final wobble = sin(t * 4 + phase) * 0.15 + 1.0;
      final spread = 1.0 - (i - _barCount / 2).abs() / (_barCount / 2) * 0.4;
      final target = (widget.amplitude * wobble * spread).clamp(0.0, 1.0);
      _heights[i] = _heights[i] + (target - _heights[i]) * 0.25;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ctrl.removeListener(_update);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0D0D1A),
          border: Border.all(color: const Color(0xFF2A2A3A)),
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.all(4),
        child: CustomPaint(
          painter: _WaveformPainter(_heights),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> heights;
  _WaveformPainter(this.heights);

  @override
  void paint(Canvas canvas, Size size) {
    final barW = size.width / heights.length;
    final gap = barW * 0.25;
    final netW = barW - gap;
    final radius = Radius.circular(netW / 2);

    for (int i = 0; i < heights.length; i++) {
      final h = heights[i];
      final barH = (h * size.height * 0.9).clamp(3.0, size.height);
      final x = i * barW + gap / 2;
      final y = (size.height - barH) / 2;

      // Color based on amplitude
      final Color color;
      if (h > 0.75) {
        color = const Color(0xFFFF4444);
      } else if (h > 0.4) {
        color = const Color(0xFFFFCC00);
      } else {
        color = const Color(0xFF00FF88);
      }

      // Bar
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, netW, barH), radius);
      canvas.drawRRect(
        barRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withOpacity(0.9), color, color.withOpacity(0.9)],
          ).createShader(Rect.fromLTWH(x, y, netW, barH)),
      );

      // Reflection
      final reflH = barH * 0.3;
      final reflY = (size.height + barH) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, reflY, netW, reflH), radius),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withOpacity(0.25), Colors.transparent],
          ).createShader(Rect.fromLTWH(x, reflY, netW, reflH)),
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) => true;
}
