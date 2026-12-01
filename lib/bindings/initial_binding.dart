import 'package:get/get.dart';
import '../services/placa_detector_service.dart';

class InitialBinding extends Bindings {
  @override
  void dependencies() {
    Get.put<PlacaDetectorService>(PlacaDetectorService(), permanent: true);
  }
}
