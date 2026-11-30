import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'bindings/placa_binding.dart';
import 'routes/app_pages.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: 'Detector de placas',
      initialRoute: AppPages.initial,
      getPages: AppPages.routes,
      initialBinding: PlacaBinding(),
    );
  }
}
