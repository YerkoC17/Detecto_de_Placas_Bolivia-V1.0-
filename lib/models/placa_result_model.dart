import 'package:flutter/material.dart';

class PlacaResultModel {
  final String text;
  final double confidence;
  final Rect? boundingBox;
  final String? croppedPlatePath;

  PlacaResultModel({
    required this.text,
    required this.confidence,
    this.boundingBox,
    this.croppedPlatePath,
  });
}
