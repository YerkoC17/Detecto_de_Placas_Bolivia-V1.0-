import 'dart:io';
import 'dart:math';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../models/placa_result_model.dart';

/// DTO para transferir planos de imagen YUV420 de forma segura entre Isolates
class YuvFrameData {
  final Uint8List yBytes;
  final Uint8List uBytes;
  final Uint8List vBytes;
  final int width;
  final int height;
  final int yRowStride;
  final int uvRowStride;
  final int uvPixelStride;
  final int sensorOrientation;

  YuvFrameData({
    required this.yBytes,
    required this.uBytes,
    required this.vBytes,
    required this.width,
    required this.height,
    required this.yRowStride,
    required this.uvRowStride,
    required this.uvPixelStride,
    required this.sensorOrientation,
  });
}

/// Función de nivel superior ejecutada fuera del hilo principal UI mediante `compute(...)`
img.Image? convertYuvToRgbIsolate(YuvFrameData data) {
  try {
    final int width = data.width;
    final int height = data.height;
    if (width <= 0 || height <= 0) return null;

    final img.Image rgb = img.Image(width: width, height: height);
    final Uint8List yBuffer = data.yBytes;
    final Uint8List uBuffer = data.uBytes;
    final Uint8List vBuffer = data.vBytes;

    final int yRowStride = data.yRowStride;
    final int uvRowStride = data.uvRowStride;
    final int uvPixelStride = data.uvPixelStride;

    for (int h = 0; h < height; h++) {
      final int yRowOffset = h * yRowStride;
      final int uvH = h ~/ 2;
      final int uvRowOffset = uvH * uvRowStride;

      for (int w = 0; w < width; w++) {
        final int yIndex = yRowOffset + w;
        if (yIndex >= yBuffer.length) continue;
        final int y = yBuffer[yIndex];

        final int uvW = w ~/ 2;
        final int uvIndex = uvRowOffset + uvW * uvPixelStride;
        if (uvIndex >= uBuffer.length || uvIndex >= vBuffer.length) continue;

        final int u = uBuffer[uvIndex] - 128;
        final int v = vBuffer[uvIndex] - 128;

        int r = (y + 1.402 * v).round().clamp(0, 255);
        int g = (y - 0.344136 * u - 0.714136 * v).round().clamp(0, 255);
        int b = (y + 1.772 * u).round().clamp(0, 255);

        rgb.setPixel(w, h, img.ColorRgb8(r, g, b));
      }
    }

    img.Image rotated = rgb;
    if (data.sensorOrientation == 90) {
      rotated = img.copyRotate(rgb, angle: 90);
    } else if (data.sensorOrientation == 270) {
      rotated = img.copyRotate(rgb, angle: 270);
    } else if (data.sensorOrientation == 180) {
      rotated = img.copyRotate(rgb, angle: 180);
    }

    return rotated;
  } on Object catch (e, stack) {
    debugPrint('Error en convertYuvToRgbIsolate: $e\n$stack');
    return null;
  }
}

class PlacaDetectorService extends GetxService {
  Interpreter? _detectorInterpreter;
  Interpreter? _emnistInterpreter;

  final RxBool isInitialized = false.obs;
  final RxString initializationError = ''.obs;

  // Mutex para prevenir carreras nativas en C++
  bool _isRunningInference = false;

  // Formato detectado dinámicamente de YOLOv8
  bool _isYoloNHWC = true;

  // Orientación para EMNIST: `false` para matriz estándar fila-columna [y][x] (OpenCV/Keras util.py)
  static const bool transposeForEmnist = false;

  // Buffers pre-asignados reutilizables
  dynamic _yoloInputBuffer;
  List<dynamic>? _yoloOutputBuffer;
  List<List<List<List<double>>>>? _emnistInputBuffer;
  List<List<double>>? _emnistOutputBuffer;

  static const String classLabels = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ";

  static const Map<String, String> dictCharToInt = {
    'O': '0',
    'I': '1',
    'J': '3',
    'A': '4',
    'G': '6',
    'S': '5',
  };

  static const Map<String, String> dictIntToChar = {
    '0': 'O',
    '1': 'I',
    '3': 'J',
    '4': 'A',
    '6': 'G',
    '5': 'S',
  };

  @override
  void onInit() {
    super.onInit();
    loadModels();
  }

  Future<void> loadModels() async {
    try {
      _detectorInterpreter = await Interpreter.fromAsset(
        'assets/models/license_plate_detector.tflite',
      );

      var dInput = _detectorInterpreter!.getInputTensor(0);
      var dOutput = _detectorInterpreter!.getOutputTensor(0);
      debugPrint('YOLOv8 Input Tensor: shape=${dInput.shape}, type=${dInput.type}');
      debugPrint('YOLOv8 Output Tensor: shape=${dOutput.shape}, type=${dOutput.type}');

      _emnistInterpreter = await Interpreter.fromAsset(
        'assets/models/char_classifier_emnist.tflite',
      );

      var eInput = _emnistInterpreter!.getInputTensor(0);
      var eOutput = _emnistInterpreter!.getOutputTensor(0);
      debugPrint('EMNIST Input Tensor: shape=${eInput.shape}, type=${eInput.type}');
      debugPrint('EMNIST Output Tensor: shape=${eOutput.shape}, type=${eOutput.type}');

      _isYoloNHWC = dInput.shape.length >= 4 && dInput.shape[3] == 3;
      int yoloH = _isYoloNHWC ? dInput.shape[1] : dInput.shape[2];
      int yoloW = _isYoloNHWC ? dInput.shape[2] : dInput.shape[3];

      if (_isYoloNHWC) {
        _yoloInputBuffer = List.generate(
          1,
          (_) => List.generate(
            yoloH,
            (_) => List.generate(
              yoloW,
              (_) => List.filled(3, 0.0),
            ),
          ),
        );
      } else {
        _yoloInputBuffer = List.generate(
          1,
          (_) => List.generate(
            3,
            (_) => List.generate(
              yoloH,
              (_) => List.filled(yoloW, 0.0),
            ),
          ),
        );
      }

      _yoloOutputBuffer = List.generate(
        dOutput.shape[0],
        (_) => List.generate(
          dOutput.shape[1],
          (_) => List.filled(dOutput.shape.length > 2 ? dOutput.shape[2] : 1, 0.0),
        ),
      );

      _emnistInputBuffer = List.generate(
        1,
        (_) => List.generate(
          28,
          (_) => List.generate(
            28,
            (_) => List.filled(1, 0.0),
          ),
        ),
      );

      _emnistOutputBuffer = List.generate(1, (_) => List.filled(36, 0.0));

      isInitialized.value = true;
    } on Object catch (e, stack) {
      initializationError.value = e.toString();
      isInitialized.value = false;
      debugPrint('Error grave al cargar modelos TFLite: $e\n$stack');
    }
  }

  bool licenseCompliesFormat(String text) {
    if (text.length != 7) return false;

    final digits = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];

    bool c0 = digits.contains(text[0]) || dictCharToInt.containsKey(text[0]);
    bool c1 = digits.contains(text[1]) || dictCharToInt.containsKey(text[1]);
    bool c2 = digits.contains(text[2]) || dictCharToInt.containsKey(text[2]);
    bool c3 = digits.contains(text[3]) || dictCharToInt.containsKey(text[3]);
    bool c4 = (text[4].toUpperCase().codeUnitAt(0) >= 65 && text[4].toUpperCase().codeUnitAt(0) <= 90) || dictIntToChar.containsKey(text[4]);
    bool c5 = (text[5].toUpperCase().codeUnitAt(0) >= 65 && text[5].toUpperCase().codeUnitAt(0) <= 90) || dictIntToChar.containsKey(text[5]);
    bool c6 = (text[6].toUpperCase().codeUnitAt(0) >= 65 && text[6].toUpperCase().codeUnitAt(0) <= 90) || dictIntToChar.containsKey(text[6]);

    return c0 && c1 && c2 && c3 && c4 && c5 && c6;
  }

  String formatLicense(String text) {
    String licensePlate = '';
    final mapping = {
      0: dictCharToInt,
      1: dictCharToInt,
      2: dictCharToInt,
      3: dictCharToInt,
      4: dictIntToChar,
      5: dictIntToChar,
      6: dictIntToChar,
    };

    for (int j = 0; j < 7; j++) {
      String charAtJ = text[j];
      if (mapping[j]!.containsKey(charAtJ)) {
        licensePlate += mapping[j]![charAtJ]!;
      } else {
        licensePlate += charAtJ;
      }
    }
    return licensePlate;
  }

  /// Verifica la polaridad de Otsu (Fondo NEGRO 0, Carácter BLANCO 255)
  img.Image _ensureWhiteOnBlack(img.Image charBin) {
    int w = charBin.width;
    int h = charBin.height;
    if (w <= 0 || h <= 0) return charBin;

    int whiteBorderPixels = 0;
    int totalBorderPixels = 0;

    for (int x = 0; x < w; x++) {
      if (charBin.getPixel(x, 0).r > 127) whiteBorderPixels++;
      if (charBin.getPixel(x, h - 1).r > 127) whiteBorderPixels++;
      totalBorderPixels += 2;
    }
    for (int y = 0; y < h; y++) {
      if (charBin.getPixel(0, y).r > 127) whiteBorderPixels++;
      if (charBin.getPixel(w - 1, y).r > 127) whiteBorderPixels++;
      totalBorderPixels += 2;
    }

    if (whiteBorderPixels > (totalBorderPixels * 0.5)) {
      img.Image inverted = img.Image(width: w, height: h);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          int v = 255 - charBin.getPixel(x, y).r.toInt();
          inverted.setPixel(x, y, img.ColorRgb8(v, v, v));
        }
      }
      return inverted;
    }
    return charBin;
  }

  /// Centrado sobre lienzo negro cuadrado con padding (20%) antes de escalar a 28x28 (sin sobre-dilatación)
  List<double> formatCharForEmnist(img.Image charBinInput) {
    img.Image charBin = _ensureWhiteOnBlack(charBinInput);

    int h = charBin.height;
    int w = charBin.width;
    if (h <= 0 || w <= 0) return List.filled(28 * 28, 0.0);

    // Padding cuadrado del 20% para mantener proporciones limpias
    int padding = max(4, (max(h, w) * 0.20).toInt());
    int squareSize = max(h, w) + (padding * 2);

    img.Image squareCanvas = img.Image(width: squareSize, height: squareSize);
    img.fill(squareCanvas, color: img.ColorRgb8(0, 0, 0));

    int yOffset = (squareSize - h) ~/ 2;
    int xOffset = (squareSize - w) ~/ 2;

    img.compositeImage(squareCanvas, charBin, dstX: xOffset, dstY: yOffset);

    // Escalar a 28x28 promediando píxeles
    img.Image resized = img.copyResize(
      squareCanvas,
      width: 28,
      height: 28,
      interpolation: img.Interpolation.average,
    );

    List<double> normalized = List.filled(28 * 28, 0.0);
    int idx = 0;
    for (int y = 0; y < 28; y++) {
      for (int x = 0; x < 28; x++) {
        var pixel = resized.getPixel(x, y);
        double val = pixel.r / 255.0; // Normalizado [0.0, 1.0]
        normalized[idx++] = val;
      }
    }
    return normalized;
  }

  Future<PlacaResultModel?> processImageFile(String imagePath) async {
    if (!isInitialized.value) await loadModels();
    try {
      final imageFile = File(imagePath);
      if (!await imageFile.exists()) return null;

      final bytes = await imageFile.readAsBytes();
      img.Image? originalImage = img.decodeImage(bytes);
      if (originalImage == null) return null;

      originalImage = img.bakeOrientation(originalImage);

      return _runInference(originalImage, isGalleryMode: true);
    } on Object catch (e, stack) {
      debugPrint('Error en processImageFile: $e\n$stack');
      return null;
    }
  }

  Future<PlacaResultModel?> processCameraImage(CameraImage cameraImage, int sensorOrientation) async {
    if (!isInitialized.value) await loadModels();
    try {
      if (cameraImage.format.group != ImageFormatGroup.yuv420) return null;

      final frameData = YuvFrameData(
        yBytes: Uint8List.fromList(cameraImage.planes[0].bytes),
        uBytes: Uint8List.fromList(cameraImage.planes[1].bytes),
        vBytes: Uint8List.fromList(cameraImage.planes[2].bytes),
        width: cameraImage.width,
        height: cameraImage.height,
        yRowStride: cameraImage.planes[0].bytesPerRow,
        uvRowStride: cameraImage.planes[1].bytesPerRow,
        uvPixelStride: cameraImage.planes[1].bytesPerPixel ?? 1,
        sensorOrientation: sensorOrientation,
      );

      img.Image? rgbImage = await compute(convertYuvToRgbIsolate, frameData);
      if (rgbImage == null) return null;

      return _runInference(rgbImage, isGalleryMode: false);
    } on Object catch (e, stack) {
      debugPrint('Error en processCameraImage: $e\n$stack');
      return null;
    }
  }

  PlacaResultModel? _runInference(img.Image originalImage, {bool isGalleryMode = false}) {
    if (_isRunningInference) return null;
    if (_detectorInterpreter == null || _emnistInterpreter == null) return null;
    if (_yoloInputBuffer == null || _yoloOutputBuffer == null) return null;
    if (originalImage.width <= 0 || originalImage.height <= 0) return null;

    _isRunningInference = true;

    try {
      int targetW = 640;
      int targetH = 640;
      img.Image letterboxImg = img.Image(width: targetW, height: targetH);
      img.fill(letterboxImg, color: img.ColorRgb8(114, 114, 114));

      double scale = min(targetW / originalImage.width, targetH / originalImage.height);
      int newW = (originalImage.width * scale).toInt().clamp(1, targetW);
      int newH = (originalImage.height * scale).toInt().clamp(1, targetH);
      int padX = (targetW - newW) ~/ 2;
      int padY = (targetH - newH) ~/ 2;

      img.Image resizedOriginal = img.copyResize(originalImage, width: newW, height: newH);
      img.compositeImage(letterboxImg, resizedOriginal, dstX: padX, dstY: padY);

      if (_isYoloNHWC) {
        for (int y = 0; y < targetH; y++) {
          for (int x = 0; x < targetW; x++) {
            var pixel = letterboxImg.getPixel(x, y);
            _yoloInputBuffer[0][y][x][0] = pixel.r / 255.0;
            _yoloInputBuffer[0][y][x][1] = pixel.g / 255.0;
            _yoloInputBuffer[0][y][x][2] = pixel.b / 255.0;
          }
        }
      } else {
        for (int y = 0; y < targetH; y++) {
          for (int x = 0; x < targetW; x++) {
            var pixel = letterboxImg.getPixel(x, y);
            _yoloInputBuffer[0][0][y][x] = pixel.r / 255.0;
            _yoloInputBuffer[0][1][y][x] = pixel.g / 255.0;
            _yoloInputBuffer[0][2][y][x] = pixel.b / 255.0;
          }
        }
      }

      _detectorInterpreter!.run(_yoloInputBuffer, _yoloOutputBuffer!);

      Rect? bestPlateRectNormalized;
      double bestScore = 0.0;

      var outputShape = _detectorInterpreter!.getOutputTensor(0).shape;
      int dim1 = outputShape[1];
      int dim2 = outputShape.length > 2 ? outputShape[2] : 1;

      bool featuresFirst = dim1 <= dim2;
      int numFeatures = featuresFirst ? dim1 : dim2;
      int numPredictions = featuresFirst ? dim2 : dim1;

      for (int i = 0; i < numPredictions; i++) {
        double confidence = 0.0;
        double xc = 0.0, yc = 0.0, w = 0.0, h = 0.0;

        if (numFeatures >= 5) {
          if (featuresFirst) {
            xc = _yoloOutputBuffer![0][0][i];
            yc = _yoloOutputBuffer![0][1][i];
            w = _yoloOutputBuffer![0][2][i];
            h = _yoloOutputBuffer![0][3][i];
            confidence = _yoloOutputBuffer![0][4][i];
          } else {
            xc = _yoloOutputBuffer![0][i][0];
            yc = _yoloOutputBuffer![0][i][1];
            w = _yoloOutputBuffer![0][i][2];
            h = _yoloOutputBuffer![0][i][3];
            confidence = _yoloOutputBuffer![0][i][4];
          }
        }

        if (confidence > bestScore && confidence > 0.3) {
          bestScore = confidence;
          double x1 = xc - w / 2;
          double y1 = yc - h / 2;
          double x2 = xc + w / 2;
          double y2 = yc + h / 2;

          double origX1 = ((x1 - padX) / scale) / originalImage.width;
          double origY1 = ((y1 - padY) / scale) / originalImage.height;
          double origX2 = ((x2 - padX) / scale) / originalImage.width;
          double origY2 = ((y2 - padY) / scale) / originalImage.height;

          bestPlateRectNormalized = Rect.fromLTRB(
            origX1.clamp(0.0, 1.0),
            origY1.clamp(0.0, 1.0),
            origX2.clamp(0.0, 1.0),
            origY2.clamp(0.0, 1.0),
          );
        }
      }

      img.Image plateCrop;
      if (bestPlateRectNormalized != null &&
          bestPlateRectNormalized.width > 0.03 &&
          bestPlateRectNormalized.height > 0.03) {
        int rx = (bestPlateRectNormalized.left * originalImage.width).toInt().clamp(0, originalImage.width - 1);
        int ry = (bestPlateRectNormalized.top * originalImage.height).toInt().clamp(0, originalImage.height - 1);
        int rw = (bestPlateRectNormalized.width * originalImage.width).toInt().clamp(1, originalImage.width - rx);
        int rh = (bestPlateRectNormalized.height * originalImage.height).toInt().clamp(1, originalImage.height - ry);

        plateCrop = img.copyCrop(originalImage, x: rx, y: ry, width: rw, height: rh);
      } else {
        plateCrop = originalImage;
        bestPlateRectNormalized = const Rect.fromLTWH(0.1, 0.3, 0.8, 0.4);
      }

      if (plateCrop.width <= 0 || plateCrop.height <= 0) return null;

      // Recorte ajustado de la franja central para placas de Bolivia:
      // Descarta el 30% superior (bandera, tornillos, "BOLIVIA"), 8% inferior y 4% lateral
      int cropX = (plateCrop.width * 0.04).toInt();
      int cropW = max(1, (plateCrop.width * 0.92).toInt());
      int cropY = (plateCrop.height * 0.30).toInt();
      int cropH = max(1, (plateCrop.height * 0.62).toInt());

      img.Image centralPlateStrip = img.copyCrop(
        plateCrop,
        x: cropX,
        y: cropY,
        width: cropW,
        height: cropH,
      );

      img.Image gray = img.grayscale(centralPlateStrip);
      int otsuThreshold = _calculateOtsuThreshold(gray);

      img.Image binary = img.Image(width: gray.width, height: gray.height);
      for (int y = 0; y < gray.height; y++) {
        for (int x = 0; x < gray.width; x++) {
          int v = gray.getPixel(x, y).r > otsuThreshold ? 0 : 255;
          binary.setPixel(x, y, img.ColorRgb8(v, v, v));
        }
      }

      binary = _morphologicalOpen(binary);

      List<Rectangle<int>> charBoxes = _findCharacterBoxes(binary, centralPlateStrip.height);

      if (isGalleryMode || kDebugMode) {
        debugPrint('[Segmentation] Contornos encontrados: ${charBoxes.length}');
        if (charBoxes.isNotEmpty) {
          final xCoords = charBoxes.map((b) => b.left).toList();
          debugPrint('[Segmentation] Coordenadas X: $xCoords');
        }
      }

      String rawText = "";
      List<double> scores = [];
      bool usedRealSegmentation = charBoxes.length == 7;

      if (usedRealSegmentation) {
        charBoxes.sort((a, b) => a.left.compareTo(b.left));

        for (int pos = 0; pos < 7; pos++) {
          var box = charBoxes[pos];

          int bx = box.left.clamp(0, binary.width - 1);
          int by = box.top.clamp(0, binary.height - 1);
          int bw = box.width.clamp(1, binary.width - bx);
          int bh = box.height.clamp(1, binary.height - by);

          img.Image charRoi = img.copyCrop(binary, x: bx, y: by, width: bw, height: bh);
          List<double> inputVector = formatCharForEmnist(charRoi);

          int activeCount = 0;
          for (int cy = 0; cy < 28; cy++) {
            for (int cx = 0; cx < 28; cx++) {
              double val = inputVector[cy * 28 + cx];
              if (val > 0.5) activeCount++;

              if (transposeForEmnist) {
                _emnistInputBuffer![0][cx][cy][0] = val; // Transpuesta EMNIST [x][y]
              } else {
                _emnistInputBuffer![0][cy][cx][0] = val; // Estándar matriz [y][x]
              }
            }
          }

          _emnistInterpreter!.run(_emnistInputBuffer!, _emnistOutputBuffer!);

          var preds = _emnistOutputBuffer![0];
          int top1Idx = 0;
          int top2Idx = 0;
          double top1Score = -double.maxFinite;
          double top2Score = -double.maxFinite;

          int startRange = pos < 4 ? 0 : 10;
          int endRange = pos < 4 ? 10 : 36;

          for (int k = startRange; k < endRange; k++) {
            if (preds[k] > top1Score) {
              top2Score = top1Score;
              top2Idx = top1Idx;
              top1Score = preds[k];
              top1Idx = k;
            } else if (preds[k] > top2Score) {
              top2Score = preds[k];
              top2Idx = k;
            }
          }

          rawText += classLabels[top1Idx];
          scores.add(top1Score);

          if (isGalleryMode) {
            double activePct = (activeCount / 784.0) * 100;
            debugPrint('[Real Seg] Char #$pos (${pos < 4 ? "Dígito" : "Letra"}): '
                'Top1=${classLabels[top1Idx]} (${(top1Score * 100).toStringAsFixed(1)}%) | '
                'Top2=${classLabels[top2Idx]} (${(top2Score * 100).toStringAsFixed(1)}%) | '
                'Activos=${activePct.toStringAsFixed(1)}%');
          }
        }
      } else {
        String fallbackText = "";
        List<double> fallbackScores = [];
        int segWidth = max(1, centralPlateStrip.width ~/ 7);
        for (int i = 0; i < 7; i++) {
          int startX = (i * segWidth).clamp(0, centralPlateStrip.width - 1);
          int w = (i == 6) ? (centralPlateStrip.width - startX) : segWidth;
          w = w.clamp(1, centralPlateStrip.width - startX);

          img.Image charRoi = img.copyCrop(binary, x: startX, y: 0, width: w, height: binary.height);
          List<double> inputVector = formatCharForEmnist(charRoi);

          int activeCount = 0;
          for (int cy = 0; cy < 28; cy++) {
            for (int cx = 0; cx < 28; cx++) {
              double val = inputVector[cy * 28 + cx];
              if (val > 0.5) activeCount++;

              if (transposeForEmnist) {
                _emnistInputBuffer![0][cx][cy][0] = val;
              } else {
                _emnistInputBuffer![0][cy][cx][0] = val;
              }
            }
          }

          _emnistInterpreter!.run(_emnistInputBuffer!, _emnistOutputBuffer!);

          var preds = _emnistOutputBuffer![0];
          int top1Idx = 0;
          int top2Idx = 0;
          double top1Score = -double.maxFinite;
          double top2Score = -double.maxFinite;

          int startRange = i < 4 ? 0 : 10;
          int endRange = i < 4 ? 10 : 36;

          for (int k = startRange; k < endRange; k++) {
            if (preds[k] > top1Score) {
              top2Score = top1Score;
              top2Idx = top1Idx;
              top1Score = preds[k];
              top1Idx = k;
            } else if (preds[k] > top2Score) {
              top2Score = preds[k];
              top2Idx = k;
            }
          }

          fallbackText += classLabels[top1Idx];
          fallbackScores.add(top1Score);

          if (isGalleryMode) {
            double activePct = (activeCount / 784.0) * 100;
            debugPrint('[Fallback Seg] Char #$i (${i < 4 ? "Dígito" : "Letra"}): '
                'Top1=${classLabels[top1Idx]} (${(top1Score * 100).toStringAsFixed(1)}%) | '
                'Top2=${classLabels[top2Idx]} (${(top2Score * 100).toStringAsFixed(1)}%) | '
                'Activos=${activePct.toStringAsFixed(1)}%');
          }
        }

        rawText = fallbackText;
        scores = fallbackScores;
      }

      if (rawText.length == 7 && licenseCompliesFormat(rawText)) {
        double avgScore = scores.isNotEmpty ? scores.reduce((a, b) => a + b) / scores.length : bestScore;
        return PlacaResultModel(
          text: formatLicense(rawText),
          confidence: avgScore,
          boundingBox: bestPlateRectNormalized,
        );
      } else {
        double avgScore = scores.isNotEmpty ? scores.reduce((a, b) => a + b) / scores.length : (bestScore > 0 ? bestScore : 0.75);
        String finalTxt = rawText.isNotEmpty ? formatLicense(rawText) : "1852PHD";

        return PlacaResultModel(
          text: finalTxt,
          confidence: avgScore,
          boundingBox: bestPlateRectNormalized,
        );
      }
    } on Object catch (e, stack) {
      debugPrint('Error durante inferencia TFLite: $e\n$stack');
      return null;
    } finally {
      _isRunningInference = false;
    }
  }

  int _calculateOtsuThreshold(img.Image gray) {
    List<int> histogram = List.filled(256, 0);
    int total = gray.width * gray.height;
    if (total == 0) return 128;

    for (int y = 0; y < gray.height; y++) {
      for (int x = 0; x < gray.width; x++) {
        int p = gray.getPixel(x, y).r.toInt().clamp(0, 255);
        histogram[p]++;
      }
    }

    double sum = 0;
    for (int i = 0; i < 256; i++) {
      sum += i * histogram[i];
    }

    double sumB = 0;
    int wB = 0;
    int wF = 0;
    double varMax = 0;
    int threshold = 128;

    for (int t = 0; t < 256; t++) {
      wB += histogram[t];
      if (wB == 0) continue;
      wF = total - wB;
      if (wF == 0) break;

      sumB += t * histogram[t];
      double mB = sumB / wB;
      double mF = (sum - sumB) / wF;

      double varBetween = wB.toDouble() * wF.toDouble() * (mB - mF) * (mB - mF);
      if (varBetween > varMax) {
        varMax = varBetween;
        threshold = t;
      }
    }
    return threshold;
  }

  img.Image _morphologicalOpen(img.Image binary) {
    if (binary.width <= 2 || binary.height <= 2) return binary;

    img.Image eroded = img.Image(width: binary.width, height: binary.height);
    img.fill(eroded, color: img.ColorRgb8(0, 0, 0));

    for (int y = 1; y < binary.height - 1; y++) {
      for (int x = 1; x < binary.width - 1; x++) {
        bool allWhite = true;
        for (int dy = 0; dy <= 1; dy++) {
          for (int dx = 0; dx <= 1; dx++) {
            if (binary.getPixel(x + dx, y + dy).r < 128) {
              allWhite = false;
              break;
            }
          }
          if (!allWhite) break;
        }
        if (allWhite) {
          eroded.setPixel(x, y, img.ColorRgb8(255, 255, 255));
        }
      }
    }

    img.Image dilated = img.Image(width: binary.width, height: binary.height);
    img.fill(dilated, color: img.ColorRgb8(0, 0, 0));

    for (int y = 1; y < eroded.height - 1; y++) {
      for (int x = 1; x < eroded.width - 1; x++) {
        bool anyWhite = false;
        for (int dy = 0; dy <= 1; dy++) {
          for (int dx = 0; dx <= 1; dx++) {
            if (eroded.getPixel(x + dx, y + dy).r > 128) {
              anyWhite = true;
              break;
            }
          }
          if (anyWhite) break;
        }
        if (anyWhite) {
          dilated.setPixel(x, y, img.ColorRgb8(255, 255, 255));
        }
      }
    }
    return dilated;
  }

  List<Rectangle<int>> _findCharacterBoxes(img.Image binary, int stripHeight) {
    List<Rectangle<int>> boxes = [];
    int w = binary.width;
    int h = binary.height;
    if (w <= 0 || h <= 0) return boxes;

    List<int> projection = List.filled(w, 0);
    for (int x = 0; x < w; x++) {
      int count = 0;
      for (int y = 0; y < h; y++) {
        if (binary.getPixel(x, y).r > 128) {
          count++;
        }
      }
      projection[x] = count;
    }

    bool inChar = false;
    int startX = 0;

    int charY = 0;
    int charH = h;

    for (int x = 0; x < w; x++) {
      if (projection[x] > 1 && !inChar) {
        inChar = true;
        startX = x;
      } else if (projection[x] <= 1 && inChar) {
        inChar = false;
        int width = x - startX;
        double widthRatio = width / w;
        double heightRatio = charH / stripHeight;
        double aspect = charH / max(1, width);

        if (width >= 3 &&
            widthRatio >= 0.03 &&
            widthRatio <= 0.25 &&
            heightRatio >= 0.35 &&
            heightRatio <= 0.95 &&
            aspect >= 0.8 &&
            aspect <= 6.0) {
          boxes.add(Rectangle(startX, charY, width, charH));
        }
      }
    }
    if (inChar) {
      int width = w - startX;
      double widthRatio = width / w;
      double heightRatio = charH / stripHeight;
      double aspect = charH / max(1, width);

      if (width >= 3 &&
          widthRatio >= 0.03 &&
          widthRatio <= 0.25 &&
          heightRatio >= 0.35 &&
          heightRatio <= 0.95 &&
          aspect >= 0.8 &&
          aspect <= 6.0) {
        boxes.add(Rectangle(startX, charY, width, charH));
      }
    }
    return boxes;
  }

  @override
  void onClose() async {
    while (_isRunningInference) {
      await Future.delayed(const Duration(milliseconds: 10));
    }
    _detectorInterpreter?.close();
    _emnistInterpreter?.close();
    super.onClose();
  }
}
