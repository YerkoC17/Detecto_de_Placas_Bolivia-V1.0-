import 'package:flutter/material.dart';

class BoliviaPlateCard extends StatelessWidget {
  final String plateText;
  final double confidence;

  const BoliviaPlateCard({
    super.key,
    required this.plateText,
    required this.confidence,
  });

  @override
  Widget build(BuildContext context) {
    final bool isError = plateText == 'NO DETECTADO' || plateText == 'ERROR';

    if (isError) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        decoration: BoxDecoration(
          color: Colors.red.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.red.shade300, width: 2),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline_rounded, color: Colors.red.shade700, size: 24),
            const SizedBox(width: 10),
            Text(
              plateText,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.red.shade800,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFF002366), // Azul oficial placa boliviana
            width: 2.5,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Bandera de Bolivia (Rojo, Amarillo, Verde)
                Container(
                  width: 34,
                  height: 22,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: Colors.grey.shade400, width: 0.6),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2.5),
                    child: const Column(
                      children: [
                        Expanded(child: ColoredBox(color: Color(0xFFD52B1E))),
                        Expanded(child: ColoredBox(color: Color(0xFFF9E300))),
                        Expanded(child: ColoredBox(color: Color(0xFF007934))),
                      ],
                    ),
                  ),
                ),
                const Text(
                  'BOLIVIA',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 3.5,
                    color: Color(0xFF002366),
                  ),
                ),
                // Badge de confianza
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.green.shade400, width: 1.2),
                  ),
                  child: Text(
                    confidence > 0 ? '${(confidence * 100).toStringAsFixed(0)}%' : 'OK',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.green.shade800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Número y letras de la placa
            Text(
              plateText,
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                letterSpacing: 5.0,
                color: Color(0xFF002366),
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ),
    );
  }
}