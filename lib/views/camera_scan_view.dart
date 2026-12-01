import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/placa_controller.dart';
import '../widgets/plate_overlay_painter.dart';

class CameraScanView extends StatefulWidget {
  const CameraScanView({super.key});

  @override
  State<CameraScanView> createState() => _CameraScanViewState();
}

class _CameraScanViewState extends State<CameraScanView> {
  final PlacaController controller = Get.find<PlacaController>();

  @override
  void initState() {
    super.initState();
    controller.initCamera();
  }

  @override
  void dispose() {
    controller.disposeCamera();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) {
          await controller.disposeCamera();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Modo Cámara en Tiempo Real'),
          backgroundColor: Colors.indigo,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () async {
              await controller.disposeCamera();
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
                      Icon(
                        controller.isScanning.value ? Icons.search : Icons.info_outline,
                        color: Colors.indigo,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          controller.cameraStatusMessage.value,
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

            // Camera Viewport & Overlay
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Obx(() {
                    if (controller.isCameraInitialized.value &&
                        controller.cameraController != null &&
                        controller.cameraController!.value.isInitialized) {
                      return CameraPreview(controller.cameraController!);
                    } else {
                      return const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text('Inicializando visor de cámara...'),
                          ],
                        ),
                      );
                    }
                  }),

                  // Red bounding box & green text banner overlay
                  Obx(() => CustomPaint(
                        painter: PlateOverlayPainter(
                          plateBoundingBox: controller.cameraPlateBoundingBox.value,
                          detectedText: controller.cameraDetectedText.value,
                          confidenceScore: controller.cameraConfidenceScore.value,
                        ),
                      )),
                ],
              ),
            ),

            // Bottom Action Controls Panel
            Container(
              padding: const EdgeInsets.all(16.0),
              color: Colors.white,
              child: Column(
                children: [
                  // Results Banner (when plate detected)
                  Obx(() {
                    final text = controller.cameraDetectedText.value;
                    final score = controller.cameraConfidenceScore.value;

                    if (text.isEmpty) return const SizedBox.shrink();

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.green.shade400, width: 2),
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
                              color: Colors.green.shade800,
                            ),
                          ),
                          Text(
                            '${(score * 100).toStringAsFixed(0)}%',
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

                  // Dynamic Action Button
                  Obx(() {
                    final text = controller.cameraDetectedText.value;
                    final isScanning = controller.isScanning.value;

                    if (isScanning) {
                      return OutlinedButton.icon(
                        onPressed: () => controller.stopCameraScan(),
                        icon: const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                        label: const Text(
                          'Escaneando... (Tocar para pausar)',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.indigo,
                          minimumSize: const Size.fromHeight(52),
                          side: const BorderSide(color: Colors.indigo, width: 2),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      );
                    } else if (text.isNotEmpty) {
                      return ElevatedButton.icon(
                        onPressed: () => controller.resetCameraScan(),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text(
                          'Detectar de nuevo',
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
                    } else {
                      return ElevatedButton.icon(
                        onPressed: () => controller.startCameraScan(),
                        icon: const Icon(Icons.search_rounded),
                        label: const Text(
                          'Escanear placa',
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
                    }
                  }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
