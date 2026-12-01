import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/placa_controller.dart';
import '../widgets/plate_overlay_painter.dart';

class GalleryScanView extends GetView<PlacaController> {
  const GalleryScanView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Subir de la Galería'),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            controller.resetGalleryScan();
            Get.back();
          },
        ),
      ),
      body: Column(
        children: [
          // Status bar
          Obx(() => Container(
                width: double.infinity,
                color: Colors.indigo.shade50,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: Colors.indigo, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        controller.galleryStatusMessage.value,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.indigo,
                        ),
                      ),
                    ),
                  ],
                ),
              )),

          // Image Preview Container & Custom Paint Overlay
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.grey.shade400, width: 1.5),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14.5),
                child: Obx(() {
                  final imagePath = controller.galleryImagePath.value;
                  if (imagePath == null || imagePath.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_photo_alternate_rounded, size: 80, color: Colors.indigo.shade300),
                          const SizedBox(height: 16),
                          const Text(
                            'Ninguna imagen seleccionada',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 20),
                          ElevatedButton.icon(
                            onPressed: () => controller.pickGalleryImage(),
                            icon: const Icon(Icons.photo_library),
                            label: const Text('Seleccionar Foto'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.indigo,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(
                        File(imagePath),
                        fit: BoxFit.contain,
                      ),
                      // Custom painter overlay for red bounding box and green text
                      Obx(() => CustomPaint(
                            painter: PlateOverlayPainter(
                              plateBoundingBox: controller.galleryPlateBoundingBox.value,
                              detectedText: controller.galleryDetectedText.value,
                              confidenceScore: controller.galleryConfidenceScore.value,
                            ),
                          )),
                    ],
                  );
                }),
              ),
            ),
          ),

          // Bottom Action Panel & Results
          Container(
            padding: const EdgeInsets.all(16.0),
            color: Colors.white,
            child: Column(
              children: [
                // Detected Result Banner
                Obx(() {
                  final text = controller.galleryDetectedText.value;
                  final score = controller.galleryConfidenceScore.value;

                  if (text.isEmpty) return const SizedBox.shrink();

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                    decoration: BoxDecoration(
                      color: text == 'NO DETECTADO' || text == 'ERROR' ? Colors.red.shade50 : Colors.green.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: text == 'NO DETECTADO' || text == 'ERROR' ? Colors.red.shade300 : Colors.green.shade400,
                        width: 2,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'PLACA DETECTADA:',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.indigo,
                          ),
                        ),
                        Text(
                          text,
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2.0,
                            color: text == 'NO DETECTADO' || text == 'ERROR' ? Colors.red.shade700 : Colors.green.shade800,
                          ),
                        ),
                        Text(
                          score > 0 ? '${(score * 100).toStringAsFixed(0)}%' : '',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  );
                }),

                // Dynamic Action Buttons
                Obx(() {
                  final imagePath = controller.galleryImagePath.value;
                  final isProcessing = controller.isGalleryProcessing.value;
                  final detectedText = controller.galleryDetectedText.value;

                  if (imagePath == null || imagePath.isEmpty) {
                    return const SizedBox.shrink();
                  }

                  if (isProcessing) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: CircularProgressIndicator(),
                    );
                  }

                  if (detectedText.isNotEmpty) {
                    return Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => controller.pickGalleryImage(),
                            icon: const Icon(Icons.photo_library),
                            label: const Text('Cambiar Foto'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.indigo,
                              minimumSize: const Size.fromHeight(50),
                              side: const BorderSide(color: Colors.indigo, width: 1.5),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => controller.scanGalleryImage(),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Volver a escanear'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.indigo,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(50),
                            ),
                          ),
                        ),
                      ],
                    );
                  }

                  return ElevatedButton.icon(
                    onPressed: () => controller.scanGalleryImage(),
                    icon: const Icon(Icons.search_rounded),
                    label: const Text(
                      'Escanear imagen',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
