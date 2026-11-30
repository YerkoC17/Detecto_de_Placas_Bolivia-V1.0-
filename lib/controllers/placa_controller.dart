import 'dart:io';

import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../models/placa_model.dart';
import '../services/placa_service.dart';

class PlacaController extends GetxController {
  PlacaController({PlacaService? placaService})
    : _placaService = placaService ?? Get.find<PlacaService>();

  final PlacaService _placaService;
  final ImagePicker _imagePicker = ImagePicker();

  final Rx<File?> imagenSeleccionada = Rx<File?>(null);
  final Rx<PlacaModel?> placaDetectada = Rx<PlacaModel?>(null);
  final RxBool cargando = false.obs;
  final RxString mensajeError = ''.obs;
  final RxList<PlacaModel> historialPlacas = <PlacaModel>[].obs;

  @override
  void onInit() {
    super.onInit();
    // Datos de ejemplo para que el historial tenga contenido al iniciar la app.
    final ahora = DateTime.now();
    historialPlacas.assignAll([
      PlacaModel(
        id: 'demo-1852PHD',
        textoPlaca: '1852PHD',
        confianza: 0.98,
        fechaHora: ahora.subtract(const Duration(hours: 1)),
      ),
      PlacaModel(
        id: 'demo-3490KLM',
        textoPlaca: '3490KLM',
        confianza: 0.95,
        fechaHora: ahora.subtract(const Duration(days: 1)),
      ),
      PlacaModel(
        id: 'demo-5102XYZ',
        textoPlaca: '5102XYZ',
        confianza: 0.92,
        fechaHora: ahora.subtract(const Duration(days: 2)),
      ),
    ]);
  }

  Future<void> seleccionarImagenCamara() =>
      _seleccionarImagen(ImageSource.camera);

  Future<void> seleccionarImagenGaleria() =>
      _seleccionarImagen(ImageSource.gallery);

  Future<void> _seleccionarImagen(ImageSource origen) async {
    mensajeError.value = '';
    try {
      final imagen = await _imagePicker.pickImage(source: origen);
      if (imagen != null) {
        imagenSeleccionada.value = File(imagen.path);
        placaDetectada.value = null;
      }
    } catch (error) {
      mensajeError.value = 'No se pudo seleccionar la imagen: $error';
    }
  }

  Future<void> procesarImagen() async {
    final imagen = imagenSeleccionada.value;
    if (imagen == null) {
      mensajeError.value = 'Selecciona una imagen antes de procesarla.';
      return;
    }

    cargando.value = true;
    mensajeError.value = '';
    try {
      final resultado = await _placaService.enviarImagen(imagen);
      placaDetectada.value = resultado;
      historialPlacas.insert(0, resultado);
    } catch (error) {
      mensajeError.value = 'No se pudo procesar la imagen: $error';
    } finally {
      cargando.value = false;
    }
  }

  void limpiarSeleccion() {
    imagenSeleccionada.value = null;
    placaDetectada.value = null;
    mensajeError.value = '';
  }
}
