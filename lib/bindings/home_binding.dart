import 'package:get/get.dart';
import '../controllers/placa_controller.dart';

class HomeBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<PlacaController>(() => PlacaController());
  }
}
