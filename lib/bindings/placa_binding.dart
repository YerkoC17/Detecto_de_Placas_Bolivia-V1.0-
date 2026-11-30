import 'package:get/get.dart';

import '../controllers/placa_controller.dart';
import '../services/placa_service.dart';

class PlacaBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<PlacaService>(() => PlacaService());
    Get.lazyPut<PlacaController>(() => PlacaController());
  }
}
