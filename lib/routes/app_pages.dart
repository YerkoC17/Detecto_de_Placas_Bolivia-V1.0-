import 'package:get/get.dart';
import '../bindings/home_binding.dart';
import '../views/camera_scan_view.dart';
import '../views/gallery_scan_view.dart';
import '../views/home.dart';
import 'app_routes.dart';

class AppPages {
  static final routes = [
    GetPage(
      name: AppRoutes.home,
      page: () => const HomeView(),
      binding: HomeBinding(),
    ),
    GetPage(
      name: AppRoutes.cameraScan,
      page: () => const CameraScanView(),
      binding: HomeBinding(),
    ),
    GetPage(
      name: AppRoutes.galleryScan,
      page: () => const GalleryScanView(),
      binding: HomeBinding(),
    ),
  ];
}
