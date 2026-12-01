import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/placa_controller.dart';
import '../widgets/plate_overlay_painter.dart';
import '../widgets/bolivia_plate_card.dart';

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

                  return Center(
                    child: Stack(
                      children: [
                        Image.file(
                          File(imagePath),
                          fit: BoxFit.contain,
                        ),
                        Positioned.fill(
                          child: Obx(() => CustomPaint(
                                painter: PlateOverlayPainter(
                                  plateBoundingBox: controller.galleryPlateBoundingBox.value,
                                  detectedText: controller.galleryDetectedText.value,
                                  confidenceScore: controller.galleryConfidenceScore.value,
                                ),
                              )),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ),
          ),

          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.all(16.0),
              color: Colors.white,
              child: Column(
                children: [
                  Obx(() {
                    final text = controller.galleryDetectedText.value;
                    final score = controller.galleryConfidenceScore.value;

                    if (text.isEmpty) return const SizedBox.shrink();

                    return BoliviaPlateCard(
                      plateText: text,
                      confidence: score,
                    );
                  }),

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
          ),
        ],
      ),
    );
  }
}