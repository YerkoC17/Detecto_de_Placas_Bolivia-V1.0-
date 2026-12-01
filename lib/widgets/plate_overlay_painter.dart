import 'package:flutter/material.dart';

class PlateOverlayPainter extends CustomPainter {
  final Rect? plateBoundingBox;
  final String detectedText;
  final double confidenceScore;

  PlateOverlayPainter({
    required this.plateBoundingBox,
    required this.detectedText,
    required this.confidenceScore,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (plateBoundingBox == null) return;

    final rect = plateBoundingBox!;
    // Scale normalized coordinates [0..1] to actual canvas size
    final scaledRect = Rect.fromLTRB(
      rect.left * size.width,
      rect.top * size.height,
      rect.right * size.width,
      rect.bottom * size.height,
    );

    // Draw red bounding box
    final paintBox = Paint()
      ..color = Colors.red
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;

    canvas.drawRect(scaledRect, paintBox);

    // Draw background for text overlay
    if (detectedText.isNotEmpty && detectedText != 'NO DETECTADO' && detectedText != 'ERROR') {
      String label = '$detectedText (${(confidenceScore * 100).toStringAsFixed(0)}%)';
      
      final textSpan = TextSpan(
        text: label,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 14,
          fontWeight: FontWeight.bold,
          backgroundColor: Colors.greenAccent,
        ),
      );

      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      );

      textPainter.layout();

      // Position text just above the bounding box
      double textX = scaledRect.left;
      double textY = scaledRect.top - textPainter.height - 4;
      if (textY < 0) textY = scaledRect.bottom + 4; // fallback if near top edge

      // Draw green background pill
      final bgRect = Rect.fromLTWH(
        textX - 2,
        textY - 2,
        textPainter.width + 4,
        textPainter.height + 4,
      );
      final paintBg = Paint()..color = Colors.greenAccent;
      canvas.drawRRect(
        RRect.fromRectAndRadius(bgRect, const Radius.circular(4)),
        paintBg,
      );

      textPainter.paint(canvas, Offset(textX, textY));
    }
  }

  @override
  bool shouldRepaint(covariant PlateOverlayPainter oldDelegate) {
    return oldDelegate.plateBoundingBox != plateBoundingBox ||
        oldDelegate.detectedText != detectedText ||
        oldDelegate.confidenceScore != confidenceScore;
  }
}
