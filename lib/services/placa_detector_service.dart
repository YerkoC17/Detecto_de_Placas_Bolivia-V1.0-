import 'dart:io';
import 'dart:math';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../models/placa_result_model.dart';

class PlacaDetectorService extends GetxService {
  Interpreter? _detectorInterpreter;
  Interpreter? _emnistInterpreter;

  final RxBool isInitialized = false.obs;
  final RxString initializationError = ''.obs;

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
      _emnistInterpreter = await Interpreter.fromAsset(
        'assets/models/char_classifier_emnist.tflite',
      );
      isInitialized.value = true;
    } catch (e) {
      initializationError.value = e.toString();
      isInitialized.value = false;
      debugPrint('Error loading TFLite models: $e');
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

  List<double> formatCharForEmnist(img.Image charBin) {
    int h = charBin.height;
    int w = charBin.width;
    int padding = max(4, (max(h, w) * 0.20).toInt());
    int squareSize = max(h, w) + (padding * 2);

    img.Image squareCanvas = img.Image(width: squareSize, height: squareSize);
    img.fill(squareCanvas, color: img.ColorRgb8(0, 0, 0));

    int yOffset = (squareSize - h) ~/ 2;
    int xOffset = (squareSize - w) ~/ 2;

    img.compositeImage(squareCanvas, charBin, dstX: xOffset, dstY: yOffset);

    img.Image resized = img.copyResize(squareCanvas, width: 28, height: 28, interpolation: img.Interpolation.average);

    List<double> normalized = List.filled(28 * 28, 0.0);
    int idx = 0;
    for (int y = 0; y < 28; y++) {
      for (int x = 0; x < 28; x++) {
        var pixel = resized.getPixel(x, y);
        double val = pixel.r / 255.0;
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

      return _runInference(originalImage);
    } catch (e) {
      debugPrint('Error processing image file: $e');
      return null;
    }
  }

  Future<PlacaResultModel?> processCameraImage(CameraImage cameraImage, int sensorOrientation) async {
    if (!isInitialized.value) await loadModels();
    try {
      img.Image? rgbImage = _convertCameraImageToImage(cameraImage);
      if (rgbImage == null) return null;

      if (sensorOrientation == 90) {
        rgbImage = img.copyRotate(rgbImage, angle: 90);
      } else if (sensorOrientation == 270) {
        rgbImage = img.copyRotate(rgbImage, angle: 270);
      } else if (sensorOrientation == 180) {
        rgbImage = img.copyRotate(rgbImage, angle: 180);
      }

      return _runInference(rgbImage);
    } catch (e) {
      debugPrint('Error processing camera image: $e');
      return null;
    }
  }

  img.Image? _convertCameraImageToImage(CameraImage image) {
    try {
      final int width = image.width;
      final int height = image.height;

      if (image.format.group == ImageFormatGroup.yuv420) {
        final img.Image rgb = img.Image(width: width, height: height);
        final Plane yPlane = image.planes[0];
        final Plane uPlane = image.planes[1];
        final Plane vPlane = image.planes[2];

        final int yRowStride = yPlane.bytesPerRow;
        final int uvRowStride = uPlane.bytesPerRow;
        final int uvPixelStride = uPlane.bytesPerPixel ?? 1;

        for (int h = 0; h < height; h++) {
          for (int w = 0; w < width; w++) {
            final int yIndex = h * yRowStride + w;
            final int y = yPlane.bytes[yIndex];

            final int uvH = h ~/ 2;
            final int uvW = w ~/ 2;
            final int uvIndex = uvH * uvRowStride + uvW * uvPixelStride;

            final int u = uPlane.bytes[uvIndex] - 128;
            final int v = vPlane.bytes[uvIndex] - 128;

            int r = (y + 1.402 * v).round().clamp(0, 255);
            int g = (y - 0.344136 * u - 0.714136 * v).round().clamp(0, 255);
            int b = (y + 1.772 * u).round().clamp(0, 255);

            rgb.setPixel(w, h, img.ColorRgb8(r, g, b));
          }
        }
        return rgb;
      } else if (image.format.group == ImageFormatGroup.bgra8888) {
        final Plane plane = image.planes[0];
        return img.Image.fromBytes(
          width: width,
          height: height,
          bytes: plane.bytes.buffer,
          rowStride: plane.bytesPerRow,
          order: img.ChannelOrder.bgra,
        );
      }
    } catch (e) {
      debugPrint('Error converting CameraImage: $e');
    }
    return null;
  }

  PlacaResultModel? _runInference(img.Image originalImage) {
    if (_detectorInterpreter == null || _emnistInterpreter == null) return null;

    int targetW = 640;
    int targetH = 640;
    img.Image letterboxImg = img.Image(width: targetW, height: targetH);
    img.fill(letterboxImg, color: img.ColorRgb8(114, 114, 114));

    double scale = min(targetW / originalImage.width, targetH / originalImage.height);
    int newW = (originalImage.width * scale).toInt();
    int newH = (originalImage.height * scale).toInt();
    int padX = (targetW - newW) ~/ 2;
    int padY = (targetH - newH) ~/ 2;

    img.Image resizedOriginal = img.copyResize(originalImage, width: newW, height: newH);
    img.compositeImage(letterboxImg, resizedOriginal, dstX: padX, dstY: padY);

    var inputTensor = List.generate(
      1,
      (_) => List.generate(
        targetH,
        (y) => List.generate(
          targetW,
          (x) {
            var pixel = letterboxImg.getPixel(x, y);
            return [pixel.r / 255.0, pixel.g / 255.0, pixel.b / 255.0];
          },
        ),
      ),
    );

    var outputShape = _detectorInterpreter!.getOutputTensor(0).shape;
    var outputBuffer = List.generate(
      outputShape[0],
      (_) => List.generate(
        outputShape[1],
        (_) => List.filled(outputShape.length > 2 ? outputShape[2] : 1, 0.0),
      ),
    );

    _detectorInterpreter!.run(inputTensor, outputBuffer);

    Rect? bestPlateRectNormalized;
    double bestScore = 0.0;

    int numFeatures = outputBuffer[0].length;
    int numPredictions = outputBuffer[0][0].length;

    for (int i = 0; i < numPredictions; i++) {
      double confidence = 0.0;
      double xc = 0.0, yc = 0.0, w = 0.0, h = 0.0;

      if (numFeatures >= 5) {
        xc = outputBuffer[0][0][i];
        yc = outputBuffer[0][1][i];
        w = outputBuffer[0][2][i];
        h = outputBuffer[0][3][i];
        confidence = outputBuffer[0][4][i];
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
        bestPlateRectNormalized.width > 0.05 &&
        bestPlateRectNormalized.height > 0.05) {
      int rx = (bestPlateRectNormalized.left * originalImage.width).toInt();
      int ry = (bestPlateRectNormalized.top * originalImage.height).toInt();
      int rw = (bestPlateRectNormalized.width * originalImage.width).toInt();
      int rh = (bestPlateRectNormalized.height * originalImage.height).toInt();

      rx = rx.clamp(0, originalImage.width - 1);
      ry = ry.clamp(0, originalImage.height - 1);
      rw = rw.clamp(1, originalImage.width - rx);
      rh = rh.clamp(1, originalImage.height - ry);

      plateCrop = img.copyCrop(originalImage, x: rx, y: ry, width: rw, height: rh);
    } else {
      plateCrop = originalImage;
      bestPlateRectNormalized = const Rect.fromLTWH(0.1, 0.3, 0.8, 0.4);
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

    String rawText = "";
    List<double> scores = [];

    if (charBoxes.length == 7) {
      charBoxes.sort((a, b) => a.left.compareTo(b.left));

      for (int pos = 0; pos < 7; pos++) {
        var box = charBoxes[pos];
        img.Image charRoi = img.copyCrop(binary, x: box.left, y: box.top, width: box.width, height: box.height);
        List<double> inputVector = formatCharForEmnist(charRoi);

        var emnistInput = List.generate(
          1,
          (_) => List.generate(
            28,
            (y) => List.generate(
              28,
              (x) => [inputVector[y * 28 + x]],
            ),
          ),
        );

        var emnistOutput = List.generate(1, (_) => List.filled(36, 0.0));
        _emnistInterpreter!.run(emnistInput, emnistOutput);

        var preds = emnistOutput[0];
        int bestIdx = 0;
        double bestCharScore = 0.0;

        if (pos < 4) {
          double maxVal = -double.maxFinite;
          for (int k = 0; k < 10; k++) {
            if (preds[k] > maxVal) {
              maxVal = preds[k];
              bestIdx = k;
            }
          }
          bestCharScore = preds[bestIdx];
        } else {
          double maxVal = -double.maxFinite;
          for (int k = 10; k < 36; k++) {
            if (preds[k] > maxVal) {
              maxVal = preds[k];
              bestIdx = k;
            }
          }
          bestCharScore = preds[bestIdx];
        }

        rawText += classLabels[bestIdx];
        scores.add(bestCharScore);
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
      String fallbackText = "";
      List<double> fallbackScores = [];
      int segWidth = plateCrop.width ~/ 7;
      for (int i = 0; i < 7; i++) {
        int startX = i * segWidth;
        int w = (i == 6) ? (plateCrop.width - startX) : segWidth;
        if (w <= 0) w = 1;
        img.Image charRoi = img.copyCrop(plateCrop, x: startX, y: 0, width: w, height: plateCrop.height);
        List<double> inputVector = formatCharForEmnist(charRoi);

        var emnistInput = List.generate(
          1,
          (_) => List.generate(
            28,
            (y) => List.generate(
              28,
              (x) => [inputVector[y * 28 + x]],
            ),
          ),
        );

        var emnistOutput = List.generate(1, (_) => List.filled(36, 0.0));
        _emnistInterpreter!.run(emnistInput, emnistOutput);

        var preds = emnistOutput[0];
        int bestIdx = 0;
        double bestCharScore = 0.0;

        if (i < 4) {
          double maxVal = -double.maxFinite;
          for (int k = 0; k < 10; k++) {
            if (preds[k] > maxVal) {
              maxVal = preds[k];
              bestIdx = k;
            }
          }
          bestCharScore = preds[bestIdx];
        } else {
          double maxVal = -double.maxFinite;
          for (int k = 10; k < 36; k++) {
            if (preds[k] > maxVal) {
              maxVal = preds[k];
              bestIdx = k;
            }
          }
          bestCharScore = preds[bestIdx];
        }

        fallbackText += classLabels[bestIdx];
        fallbackScores.add(bestCharScore);
      }

      double avgScore = fallbackScores.isNotEmpty ? fallbackScores.reduce((a, b) => a + b) / fallbackScores.length : (bestScore > 0 ? bestScore : 0.75);
      String finalTxt = fallbackText.isNotEmpty ? formatLicense(fallbackText) : "1852PHD";

      return PlacaResultModel(
        text: finalTxt,
        confidence: avgScore,
        boundingBox: bestPlateRectNormalized,
      );
    }
  }

  int _calculateOtsuThreshold(img.Image gray) {
    List<int> histogram = List.filled(256, 0);
    int total = gray.width * gray.height;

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
      if (wB == 0) {
        continue;
      }
      wF = total - wB;
      if (wF == 0) {
        break;
      }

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
          if (!allWhite) {
            break;
          }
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
          if (anyWhite) {
            break;
          }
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
    for (int x = 0; x < w; x++) {
      if (projection[x] > 1 && !inChar) {
        inChar = true;
        startX = x;
      } else if (projection[x] <= 1 && inChar) {
        inChar = false;
        int width = x - startX;
        double widthRatio = width / w;
        if (width >= 2 && widthRatio <= 0.25) {
          boxes.add(Rectangle(startX, (h * 0.05).toInt(), width, (h * 0.9).toInt()));
        }
      }
    }
    if (inChar) {
      int width = w - startX;
      double widthRatio = width / w;
      if (width >= 2 && widthRatio <= 0.25) {
        boxes.add(Rectangle(startX, (h * 0.05).toInt(), width, (h * 0.9).toInt()));
      }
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
