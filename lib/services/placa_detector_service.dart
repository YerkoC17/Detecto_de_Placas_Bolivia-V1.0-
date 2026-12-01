import 'dart:io';
import 'dart:math';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../models/placa_result_model.dart';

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
  final bool isYoloNHWC;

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
    required this.isYoloNHWC,
  });
}

class PreprocessedFrame {
  final img.Image rgbImage;
  final Float32List yoloInput;

  PreprocessedFrame(this.rgbImage, this.yoloInput);
}

/// Convierte YUV->RGB, rota y arma el Float32List 640x640 completamente fuera del hilo UI
PreprocessedFrame? preprocessCameraFrameIsolate(YuvFrameData data) {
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

    final Float32List tensor = _buildYoloFloat32(rotated, data.isYoloNHWC);
    return PreprocessedFrame(rotated, tensor);
  } on Object catch (e) {
    debugPrint('Error en preprocessCameraFrameIsolate: $e');
    return null;
  }
}

Float32List _buildYoloFloat32(img.Image originalImage, bool isYoloNHWC) {
  const int targetW = 640;
  const int targetH = 640;
  final Float32List buffer = Float32List(1 * targetH * targetW * 3);
  const double padVal = 114.0 / 255.0;
  buffer.fillRange(0, buffer.length, padVal);

  double scale = min(targetW / originalImage.width, targetH / originalImage.height);
  int newW = (originalImage.width * scale).toInt().clamp(1, targetW);
  int newH = (originalImage.height * scale).toInt().clamp(1, targetH);
  int padX = (targetW - newW) ~/ 2;
  int padY = (targetH - newH) ~/ 2;

  img.Image resized = img.copyResize(originalImage, width: newW, height: newH);

  if (isYoloNHWC) {
    for (int y = 0; y < newH; y++) {
      int dstY = y + padY;
      int rowOffset = dstY * targetW * 3;
      for (int x = 0; x < newW; x++) {
        var pixel = resized.getPixel(x, y);
        int idx = rowOffset + (x + padX) * 3;
        buffer[idx] = pixel.r / 255.0;
        buffer[idx + 1] = pixel.g / 255.0;
        buffer[idx + 2] = pixel.b / 255.0;
      }
    }
  } else {
    const int channelSize = targetH * targetW;
    for (int y = 0; y < newH; y++) {
      int dstY = y + padY;
      int rowOffset = dstY * targetW;
      for (int x = 0; x < newW; x++) {
        var pixel = resized.getPixel(x, y);
        int idx = rowOffset + (x + padX);
        buffer[idx] = pixel.r / 255.0;
        buffer[channelSize + idx] = pixel.g / 255.0;
        buffer[2 * channelSize + idx] = pixel.b / 255.0;
      }
    }
  }

  return buffer;
}

class PlacaDetectorService extends GetxService {
  Interpreter? _detectorInterpreter;
  Interpreter? _emnistInterpreter;

  final RxBool isInitialized = false.obs;
  final RxString initializationError = ''.obs;

  bool _isRunningInference = false;
  bool _isYoloNHWC = true;

  List<dynamic>? _yoloOutputBuffer;
  final Float32List _emnistInputFlat = Float32List(1 * 28 * 28 * 1);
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
      final options = InterpreterOptions()..threads = 4;

      _detectorInterpreter = await Interpreter.fromAsset(
        'assets/models/license_plate_detector.tflite',
        options: options,
      );
      _emnistInterpreter = await Interpreter.fromAsset(
        'assets/models/char_classifier_emnist.tflite',
        options: options,
      );

      var dInput = _detectorInterpreter!.getInputTensor(0);
      var dOutput = _detectorInterpreter!.getOutputTensor(0);

      _isYoloNHWC = dInput.shape.length >= 4 && dInput.shape[3] == 3;

      _yoloOutputBuffer = List.generate(
        dOutput.shape[0],
        (_) => List.generate(
          dOutput.shape[1],
          (_) => List.filled(dOutput.shape.length > 2 ? dOutput.shape[2] : 1, 0.0),
        ),
      );

      _emnistOutputBuffer = List.generate(1, (_) => List.filled(36, 0.0));

      isInitialized.value = true;
    } on Object catch (e) {
      initializationError.value = e.toString();
      isInitialized.value = false;
      debugPrint('Error loading TFLite models: $e');
    }
  }

  bool licenseCompliesFormat(String text) {
    if (text.length != 7) return false;
    return RegExp(r'^[A-Z0-9]{7}$').hasMatch(text.toUpperCase());
  }

  String formatLicense(String text) {
    if (text.length != 7) return text;

    final tail = text.substring(4);
    final obviousLetters = tail
        .split('')
        .where((c) => RegExp(r'[A-Z]').hasMatch(c) && !dictCharToInt.containsKey(c))
        .length;

    if (obviousLetters == 0) {
      String numericPlate = '';
      for (int j = 0; j < 7; j++) {
        String c = text[j];
        numericPlate += dictCharToInt[c] ?? c;
      }
      return numericPlate;
    }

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
      licensePlate += mapping[j]![charAtJ] ?? charAtJ;
    }
    return licensePlate;
  }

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

  void _fillEmnistFlatBuffer(img.Image charBinInput) {
    img.Image charBin = _ensureWhiteOnBlack(charBinInput);

    int h = charBin.height;
    int w = charBin.width;
    if (h <= 0 || w <= 0) {
      _emnistInputFlat.fillRange(0, _emnistInputFlat.length, 0.0);
      return;
    }

    int padding = max(4, (max(h, w) * 0.22).toInt());
    int squareSize = max(h, w) + (padding * 2);

    img.Image squareCanvas = img.Image(width: squareSize, height: squareSize);
    img.fill(squareCanvas, color: img.ColorRgb8(0, 0, 0));

    int yOffset = (squareSize - h) ~/ 2;
    int xOffset = (squareSize - w) ~/ 2;

    img.compositeImage(squareCanvas, charBin, dstX: xOffset, dstY: yOffset);

    img.Image resized = img.copyResize(
      squareCanvas,
      width: 28,
      height: 28,
      interpolation: img.Interpolation.average,
    );

    int idx = 0;
    for (int y = 0; y < 28; y++) {
      for (int x = 0; x < 28; x++) {
        _emnistInputFlat[idx++] = resized.getPixel(x, y).r / 255.0;
      }
    }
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
      final Float32List tensor = _buildYoloFloat32(originalImage, _isYoloNHWC);

      return _runInference(originalImage, tensor, isGalleryMode: true);
    } on Object catch (e) {
      debugPrint('Error processing image file: $e');
      return null;
    }
  }

  Future<PlacaResultModel?> processCameraImage(CameraImage cameraImage, int sensorOrientation) async {
    if (!isInitialized.value) await loadModels();
    if (_isRunningInference) return null;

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
        isYoloNHWC: _isYoloNHWC,
      );

      final PreprocessedFrame? preprocessed = await compute(preprocessCameraFrameIsolate, frameData);
      if (preprocessed == null) return null;

      return _runInference(preprocessed.rgbImage, preprocessed.yoloInput, isGalleryMode: false);
    } on Object catch (e) {
      debugPrint('Error processing camera image: $e');
      return null;
    }
  }

  PlacaResultModel? _runInference(
    img.Image originalImage,
    Float32List yoloInputFlat, {
    bool isGalleryMode = false,
  }) {
    if (_isRunningInference) return null;
    if (_detectorInterpreter == null || _emnistInterpreter == null) return null;
    if (_yoloOutputBuffer == null) return null;

    _isRunningInference = true;

    try {
      const int targetW = 640;
      const int targetH = 640;

      double scale = min(targetW / originalImage.width, targetH / originalImage.height);
      int newW = (originalImage.width * scale).toInt().clamp(1, targetW);
      int newH = (originalImage.height * scale).toInt().clamp(1, targetH);
      int padX = (targetW - newW) ~/ 2;
      int padY = (targetH - newH) ~/ 2;

      final inputTensor = _isYoloNHWC
          ? yoloInputFlat.reshape([1, targetH, targetW, 3])
          : yoloInputFlat.reshape([1, 3, targetH, targetW]);

      _detectorInterpreter!.run(inputTensor, _yoloOutputBuffer!);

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

        if (confidence > bestScore && confidence > 0.25) {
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
          bestPlateRectNormalized.width > 0.04 &&
          bestPlateRectNormalized.height > 0.04) {
        final fullPlateVisualBox = Rect.fromLTRB(
          (bestPlateRectNormalized.left - bestPlateRectNormalized.width * 0.08).clamp(0.0, 1.0),
          (bestPlateRectNormalized.top - bestPlateRectNormalized.height * 0.45).clamp(0.0, 1.0),
          (bestPlateRectNormalized.right + bestPlateRectNormalized.width * 0.08).clamp(0.0, 1.0),
          (bestPlateRectNormalized.bottom + bestPlateRectNormalized.height * 0.14).clamp(0.0, 1.0),
        );

        final ocrCropBox = Rect.fromLTRB(
          (bestPlateRectNormalized.left - bestPlateRectNormalized.width * 0.04).clamp(0.0, 1.0),
          (bestPlateRectNormalized.top - bestPlateRectNormalized.height * 0.08).clamp(0.0, 1.0),
          (bestPlateRectNormalized.right + bestPlateRectNormalized.width * 0.04).clamp(0.0, 1.0),
          (bestPlateRectNormalized.bottom + bestPlateRectNormalized.height * 0.08).clamp(0.0, 1.0),
        );

        bestPlateRectNormalized = fullPlateVisualBox;

        int rx = (ocrCropBox.left * originalImage.width).toInt().clamp(0, originalImage.width - 1);
        int ry = (ocrCropBox.top * originalImage.height).toInt().clamp(0, originalImage.height - 1);
        int rw = (ocrCropBox.width * originalImage.width).toInt().clamp(1, originalImage.width - rx);
        int rh = (ocrCropBox.height * originalImage.height).toInt().clamp(1, originalImage.height - ry);

        plateCrop = img.copyCrop(originalImage, x: rx, y: ry, width: rw, height: rh);
      } else {
        if (!isGalleryMode) return null;
        int rx = (originalImage.width * 0.06).toInt();
        int ry = (originalImage.height * 0.28).toInt();
        int rw = max(1, (originalImage.width * 0.88).toInt());
        int rh = max(1, (originalImage.height * 0.60).toInt());
        plateCrop = img.copyCrop(originalImage, x: rx, y: ry, width: rw, height: rh);
        bestPlateRectNormalized = const Rect.fromLTWH(0.05, 0.05, 0.90, 0.90);
      }

      img.Image gray = img.grayscale(plateCrop);
      int otsuThreshold = _calculateOtsuThreshold(gray);

      img.Image binary = img.Image(width: gray.width, height: gray.height);
      for (int y = 0; y < gray.height; y++) {
        for (int x = 0; x < gray.width; x++) {
          int v = gray.getPixel(x, y).r > otsuThreshold ? 0 : 255;
          binary.setPixel(x, y, img.ColorRgb8(v, v, v));
        }
      }


      binary = _morphologicalOpen(binary);

      List<Rectangle<int>> charBoxes = _findCharacterBoxes(binary, plateCrop.height);

      if (charBoxes.length > 7) {
        charBoxes.sort((a, b) => b.height.compareTo(a.height));
        charBoxes = charBoxes.sublist(0, 7);
      }

      String rawText = "";
      List<double> scores = [];
      final emnistInput = _emnistInputFlat.reshape([1, 28, 28, 1]);

      if (charBoxes.length == 7) {
        charBoxes.sort((a, b) => a.left.compareTo(b.left));

        for (int pos = 0; pos < 7; pos++) {
          var box = charBoxes[pos];
          img.Image charRoi = img.copyCrop(
            binary,
            x: box.left.clamp(0, binary.width - 1),
            y: box.top.clamp(0, binary.height - 1),
            width: box.width.clamp(1, binary.width - box.left),
            height: box.height.clamp(1, binary.height - box.top),
          );
          _fillEmnistFlatBuffer(charRoi);

          _emnistInterpreter!.run(emnistInput, _emnistOutputBuffer!);

          var preds = _emnistOutputBuffer![0];
          int bestIdx = 0;
          double maxVal = -double.maxFinite;

          int endK = pos < 4 ? 10 : 36;
          for (int k = 0; k < endK; k++) {
            if (preds[k] > maxVal) {
              maxVal = preds[k];
              bestIdx = k;
            }
          }

          rawText += classLabels[bestIdx];
          scores.add(preds[bestIdx]);
        }
      } else {
        int segWidth = max(1, binary.width ~/ 7);
        for (int i = 0; i < 7; i++) {
          int startX = i * segWidth;
          int w = (i == 6) ? (binary.width - startX) : segWidth;
          if (w <= 0) w = 1;
          img.Image charRoi = img.copyCrop(binary, x: startX, y: 0, width: w, height: binary.height);
          _fillEmnistFlatBuffer(charRoi);

          _emnistInterpreter!.run(emnistInput, _emnistOutputBuffer!);

          var preds = _emnistOutputBuffer![0];
          int bestIdx = 0;
          double maxVal = -double.maxFinite;

          int endK = i < 4 ? 10 : 36;
          for (int k = 0; k < endK; k++) {
            if (preds[k] > maxVal) {
              maxVal = preds[k];
              bestIdx = k;
            }
          }

          rawText += classLabels[bestIdx];
          scores.add(preds[bestIdx]);
        }
      }

      if (rawText.length == 7 && licenseCompliesFormat(rawText)) {
        double avgScore = scores.isNotEmpty ? scores.reduce((a, b) => a + b) / scores.length : bestScore;
        return PlacaResultModel(
          text: formatLicense(rawText),
          confidence: avgScore,
          boundingBox: bestPlateRectNormalized,
        );
      } else {
        if (!isGalleryMode) return null;
        double avgScore = scores.isNotEmpty ? scores.reduce((a, b) => a + b) / scores.length : bestScore;
        return PlacaResultModel(
          text: rawText.isNotEmpty ? formatLicense(rawText) : "NO DETECTADO",
          confidence: avgScore,
          boundingBox: bestPlateRectNormalized,
        );
      }
    } on Object catch (e) {
      debugPrint('Error en inferencia: $e');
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
        int p = gray.getPixel(x, y).r.toInt();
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
    int threshold = 0;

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

  List<Rectangle<int>> _findCharacterBoxes(img.Image binary, int plateHeight) {
    List<Rectangle<int>> boxes = [];
    int w = binary.width;
    int h = binary.height;
    if (w <= 0 || h <= 0) return boxes;

    int scanTop = (h * 0.08).toInt();
    int scanBottom = (h * 0.92).toInt();

    List<int> projection = List.filled(w, 0);
    for (int x = 0; x < w; x++) {
      int count = 0;
      for (int y = scanTop; y < scanBottom; y++) {
        if (binary.getPixel(x, y).r > 128) count++;
      }
      projection[x] = count;
    }

    bool inChar = false;
    int startX = 0;

    void evaluateSegment(int sX, int eX) {
      int width = eX - sX;
      double widthRatio = width / w;
      if (width < 3 || widthRatio > 0.22) return;

      int minY = h;
      int maxY = 0;
      for (int y = scanTop; y < scanBottom; y++) {
        for (int x = sX; x < eX; x++) {
          if (binary.getPixel(x, y).r > 128) {
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      if (maxY <= minY) return;
      int charH = (maxY - minY) + 1;

      if (charH >= (plateHeight * 0.45)) {
        boxes.add(Rectangle(sX, minY, width, charH));
      }
    }

    for (int x = 0; x < w; x++) {
      if (projection[x] > 3 && !inChar) {
        inChar = true;
        startX = x;
      } else if (projection[x] <= 3 && inChar) {
        inChar = false;
        evaluateSegment(startX, x);
      }
    }
    if (inChar) {
      evaluateSegment(startX, w);
    }
    return boxes;
  }

  @override
  void onClose() {
    _detectorInterpreter?.close();
    _emnistInterpreter?.close();
    super.onClose();
  }
}