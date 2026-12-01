import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import '../services/placa_detector_service.dart';

class PlacaController extends GetxController {
  final PlacaDetectorService _detectorService = Get.find<PlacaDetectorService>();
  final ImagePicker _imagePicker = ImagePicker();

  // --- ESTADO MODO CÁMARA ---
  CameraController? cameraController;
  List<CameraDescription> cameras = [];
  final RxBool isCameraInitialized = false.obs;
  final RxBool isScanning = false.obs;

  final Rxn<Rect> cameraPlateBoundingBox = Rxn<Rect>();
  final RxString cameraDetectedText = ''.obs;
  final RxDouble cameraConfidenceScore = 0.0.obs;
  final RxString cameraStatusMessage = 'Cámara lista. Presione "Escanear placa"'.obs;

  bool _isStreamBusy = false;
  int _lastFrameTime = 0;

  // --- ESTADO MODO GALERÍA ---
  final RxnString galleryImagePath = RxnString();
  final RxBool isGalleryProcessing = false.obs;
  final Rxn<Rect> galleryPlateBoundingBox = Rxn<Rect>();
  final RxString galleryDetectedText = ''.obs;
  final RxDouble galleryConfidenceScore = 0.0.obs;
  final RxString galleryStatusMessage = 'Seleccione una imagen de la galería'.obs;

  // ==========================================
  // LÓGICA DE MODO CÁMARA EN TIEMPO REAL
  // ==========================================

  Future<void> initCamera() async {
    if (isCameraInitialized.value && cameraController != null) return;

    try {
      cameras = await availableCameras();
      if (cameras.isNotEmpty) {
        cameraController = CameraController(
          cameras[0],
          ResolutionPreset.low,
          enableAudio: false,
          imageFormatGroup: ImageFormatGroup.yuv420,
        );

        await cameraController!.initialize();
        isCameraInitialized.value = true;
        isScanning.value = false;
        cameraStatusMessage.value = 'Cámara lista. Presione "Escanear placa"';
        update();
      } else {
        cameraStatusMessage.value = 'No se encontraron cámaras disponibles.';
      }
    } catch (e) {
      cameraStatusMessage.value = 'Error al inicializar la cámara: $e';
    }
  }

  void startCameraScan() {
    if (!isCameraInitialized.value || cameraController == null) return;
    if (isScanning.value) return;

    isScanning.value = true;
    cameraDetectedText.value = '';
    cameraConfidenceScore.value = 0.0;
    cameraPlateBoundingBox.value = null;
    cameraStatusMessage.value = 'Escaneando placa en tiempo real...';

    cameraController!.startImageStream((CameraImage image) {
      if (!isScanning.value) return;
      if (_isStreamBusy) return;

      final now = DateTime.now().millisecondsSinceEpoch;
      // Procesar ~1 cuadro cada 900 ms para mantener la cámara fluida a 30-60 FPS
      if (now - _lastFrameTime < 600) return;

      _isStreamBusy = true;
      _lastFrameTime = now;

      _processCameraFrame(image, cameras[0].sensorOrientation);
    });
  }

  Future<void> _processCameraFrame(CameraImage image, int sensorOrientation) async {
    try {
      final result = await _detectorService.processCameraImage(image, sensorOrientation);
      if (result != null && isScanning.value) {
        if (result.text.isNotEmpty &&
            result.text != 'NO DETECTADO' &&
            result.text != 'ERROR' &&
            result.confidence >= 0.28) {
          cameraDetectedText.value = result.text;
          cameraConfidenceScore.value = result.confidence;
          cameraPlateBoundingBox.value = result.boundingBox;
          cameraStatusMessage.value = '¡Placa detectada y congelada!';

          await stopCameraScan();
        }
      }
    } catch (e) {
      debugPrint('Error en stream de cámara: $e');
    } finally {
      _isStreamBusy = false;
    }
  }

  Future<void> stopCameraScan() async {
    isScanning.value = false;
    if (cameraController != null && cameraController!.value.isStreamingImages) {
      try {
        await cameraController!.stopImageStream();
      } catch (e) {
        debugPrint('Error al detener stream de cámara: $e');
      }
    }
  }

  void resetCameraScan() {
    stopCameraScan().then((_) {
      cameraDetectedText.value = '';
      cameraConfidenceScore.value = 0.0;
      cameraPlateBoundingBox.value = null;
      startCameraScan();
    });
  }

  Future<void> disposeCamera() async {
    await stopCameraScan();
    if (cameraController != null) {
      await cameraController!.dispose();
      cameraController = null;
    }
    isCameraInitialized.value = false;
    isScanning.value = false;
    cameraDetectedText.value = '';
    cameraConfidenceScore.value = 0.0;
    cameraPlateBoundingBox.value = null;
  }

  // ==========================================
  // LÓGICA DE MODO GALERÍA
  // ==========================================

  Future<void> pickGalleryImage() async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );
      if (image != null) {
        galleryImagePath.value = image.path;
        galleryDetectedText.value = '';
        galleryConfidenceScore.value = 0.0;
        galleryPlateBoundingBox.value = null;
        galleryStatusMessage.value = 'Imagen cargada. Presione "Escanear imagen"';
      }
    } catch (e) {
      galleryStatusMessage.value = 'Error al abrir la galería: $e';
    }
  }

  Future<void> scanGalleryImage() async {
    if (galleryImagePath.value == null || galleryImagePath.value!.isEmpty) return;

    isGalleryProcessing.value = true;
    galleryStatusMessage.value = 'Analizando imagen de la galería...';

    try {
      final result = await _detectorService.processImageFile(galleryImagePath.value!);
      if (result != null) {
        galleryDetectedText.value = result.text;
        galleryConfidenceScore.value = result.confidence;
        galleryPlateBoundingBox.value = result.boundingBox;
        galleryStatusMessage.value = '¡Análisis completado!';
      } else {
        galleryDetectedText.value = 'NO DETECTADO';
        galleryConfidenceScore.value = 0.0;
        galleryPlateBoundingBox.value = null;
        galleryStatusMessage.value = 'No se encontró una placa válida.';
      }
    } catch (e) {
      galleryDetectedText.value = 'ERROR';
      galleryConfidenceScore.value = 0.0;
      galleryStatusMessage.value = 'Error en análisis: $e';
    } finally {
      isGalleryProcessing.value = false;
    }
  }

  void resetGalleryScan() {
    galleryImagePath.value = null;
    galleryDetectedText.value = '';
    galleryConfidenceScore.value = 0.0;
    galleryPlateBoundingBox.value = null;
    galleryStatusMessage.value = 'Seleccione una imagen de la galería';
  }

  @override
  void onClose() {
    disposeCamera();
    super.onClose();
  }
}