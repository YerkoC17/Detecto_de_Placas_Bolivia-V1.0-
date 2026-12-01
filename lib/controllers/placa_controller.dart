import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import '../services/placa_detector_service.dart';

/// PlacaController gestiona el estado y flujo de trabajo para la detección de placas
/// en dos modos independientes: Modo Cámara en Tiempo Real y Modo Galería.
///
/// --- CONTRATO GETX / PROPIEDADES .OBS PARA DESARROLLADORES DE UI ---
///
/// **Modo Cámara (CameraScanView):**
/// - `RxBool isCameraInitialized`: `true` cuando el CameraController está listo.
/// - `RxBool isScanning`: `true` cuando el escaneo continuo por flujo de imágenes está activo.
/// - `Rxn<Rect> cameraPlateBoundingBox`: Coordenadas del recuadro de la placa detectada (0.0 a 1.0).
/// - `RxString cameraDetectedText`: Texto de la placa detectada en vivo (ej. "1852PHD").
/// - `RxDouble cameraConfidenceScore`: Confianza de la placa detectada (0.0 a 1.0).
/// - `RxString cameraStatusMessage`: Mensaje de estado ("Reposo", "Escaneando...", "Placa detectada").
///
/// **Métodos Modo Cámara:**
/// - `initCamera()`: Inicializa el visor de cámara en reposo (sin escaneo).
/// - `startCameraScan()`: Activa el escaneo en tiempo real (procesa ~1 cuadro cada 450 ms).
/// - `stopCameraScan()`: Detiene el flujo de imágenes del escaneo.
/// - `resetCameraScan()`: Limpia los resultados actuales y reactiva el escaneo en vivo.
/// - `disposeCamera()`: Detiene y libera los recursos de la cámara.
///
/// **Modo Galería (GalleryScanView):**
/// - `RxnString galleryImagePath`: Ruta de la imagen seleccionada de la galería.
/// - `RxBool isGalleryProcessing`: `true` mientras se ejecuta la inferencia de la imagen.
/// - `Rxn<Rect> galleryPlateBoundingBox`: Coordenadas del recuadro de la placa sobre la foto.
/// - `RxString galleryDetectedText`: Texto de la placa detectada en la foto.
/// - `RxDouble galleryConfidenceScore`: Confianza de la detección en la foto.
/// - `RxString galleryStatusMessage`: Mensaje de estado del escaneo de galería.
///
/// **Métodos Modo Galería:**
/// - `pickGalleryImage()`: Abre el selector de imágenes de la galería.
/// - `scanGalleryImage()`: Ejecuta la inferencia sobre la imagen seleccionada.
/// - `resetGalleryScan()`: Limpia la imagen y resultados para permitir seleccionar otra foto.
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
  bool _isDisposed = false;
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
    _isDisposed = false;
    if (isCameraInitialized.value && cameraController != null) return;

    try {
      cameras = await availableCameras();
      if (cameras.isNotEmpty) {
        cameraController = CameraController(
          cameras[0],
          ResolutionPreset.medium,
          enableAudio: false,
          imageFormatGroup: ImageFormatGroup.yuv420,
        );

        await cameraController!.initialize();
        if (_isDisposed) {
          await cameraController?.dispose();
          cameraController = null;
          return;
        }

        isCameraInitialized.value = true;
        isScanning.value = false;
        cameraStatusMessage.value = 'Cámara lista. Presione "Escanear placa"';
        update();
      } else {
        cameraStatusMessage.value = 'No se encontraron cámaras disponibles.';
      }
    } on Object catch (e, stack) {
      cameraStatusMessage.value = 'Error al inicializar la cámara: $e';
      debugPrint('Error en initCamera: $e\n$stack');
    }
  }

  void startCameraScan() {
    if (_isDisposed || !isCameraInitialized.value || cameraController == null) return;
    if (isScanning.value) return;

    isScanning.value = true;
    cameraDetectedText.value = '';
    cameraConfidenceScore.value = 0.0;
    cameraPlateBoundingBox.value = null;
    cameraStatusMessage.value = 'Escaneando placa en tiempo real...';

    try {
      cameraController!.startImageStream((CameraImage image) {
        if (_isDisposed || !isScanning.value || cameraController == null) return;
        if (_isStreamBusy) return;

        final now = DateTime.now().millisecondsSinceEpoch;
        // Intervalo de ~450 ms para fluidez y ahorro de CPU
        if (now - _lastFrameTime < 450) return;

        _isStreamBusy = true;
        _lastFrameTime = now;

        _processCameraFrame(image, cameras[0].sensorOrientation);
      });
    } on Object catch (e, stack) {
      debugPrint('Error al iniciar stream de cámara: $e\n$stack');
      isScanning.value = false;
    }
  }

  Future<void> _processCameraFrame(CameraImage image, int sensorOrientation) async {
    try {
      if (_isDisposed || cameraController == null) return;
      final result = await _detectorService.processCameraImage(image, sensorOrientation);
      
      if (_isDisposed || cameraController == null) return;

      if (result != null && isScanning.value) {
        if (result.text.isNotEmpty &&
            result.text != 'NO DETECTADO' &&
            result.text != 'ERROR' &&
            result.confidence >= 0.40) {
          
          cameraDetectedText.value = result.text;
          cameraConfidenceScore.value = result.confidence;
          cameraPlateBoundingBox.value = result.boundingBox;
          cameraStatusMessage.value = '¡Placa detectada y congelada!';
          
          await stopCameraScan();
        }
      }
    } on Object catch (e, stack) {
      debugPrint('Error en _processCameraFrame: $e\n$stack');
    } finally {
      _isStreamBusy = false;
    }
  }

  Future<void> stopCameraScan() async {
    isScanning.value = false;
    if (cameraController != null) {
      try {
        if (cameraController!.value.isStreamingImages) {
          await cameraController!.stopImageStream();
        }
      } on Object catch (e, stack) {
        debugPrint('Error al detener stream de cámara: $e\n$stack');
      }
    }
  }

  void resetCameraScan() {
    stopCameraScan().then((_) {
      if (_isDisposed) return;
      cameraDetectedText.value = '';
      cameraConfidenceScore.value = 0.0;
      cameraPlateBoundingBox.value = null;
      startCameraScan();
    });
  }

  Future<void> disposeCamera() async {
    _isDisposed = true;
    isScanning.value = false;

    int timeouts = 0;
    while (_isStreamBusy && timeouts < 25) {
      await Future.delayed(const Duration(milliseconds: 20));
      timeouts++;
    }

    if (cameraController != null) {
      try {
        if (cameraController!.value.isStreamingImages) {
          await cameraController!.stopImageStream();
        }
      } on Object catch (e, stack) {
        debugPrint('Error al detener image stream en disposeCamera: $e\n$stack');
      }

      try {
        await cameraController!.dispose();
      } on Object catch (e, stack) {
        debugPrint('Error al liberar CameraController en disposeCamera: $e\n$stack');
      }
      cameraController = null;
    }

    isCameraInitialized.value = false;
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
    } on Object catch (e, stack) {
      galleryStatusMessage.value = 'Error al abrir la galería: $e';
      debugPrint('Error en pickGalleryImage: $e\n$stack');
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
    } on Object catch (e, stack) {
      galleryDetectedText.value = 'ERROR';
      galleryConfidenceScore.value = 0.0;
      galleryStatusMessage.value = 'Error en análisis: $e';
      debugPrint('Error en scanGalleryImage: $e\n$stack');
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
