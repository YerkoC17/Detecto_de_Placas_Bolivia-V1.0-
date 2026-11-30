import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/placa_model.dart';

class PlacaService {
  PlacaService({
    this.endpoint = 'http://192.168.1.X:8000/detectar-placa',
    this.modoSimulado = true,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String endpoint;
  final http.Client _client;

  bool modoSimulado;

  Future<PlacaModel> enviarImagen(File imagen) async {
    if (modoSimulado) {
      // Permite desarrollar la app mientras el servicio HTTP todavía no está disponible.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      return PlacaModel(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        textoPlaca: '4028TBC',
        confianza: 0.94,
        fechaHora: DateTime.now(),
        rutaImagen: imagen.path,
      );
    }

    final request = http.MultipartRequest('POST', Uri.parse(endpoint))
      // El backend recibirá el archivo bajo el campo multipart "imagen".
      ..files.add(await http.MultipartFile.fromPath('imagen', imagen.path));
    final response = await http.Response.fromStream(
      await _client.send(request),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'El servidor respondió con estado ${response.statusCode}.',
        uri: Uri.parse(endpoint),
      );
    }

    final responseJson = jsonDecode(response.body) as Map<String, dynamic>;
    responseJson.putIfAbsent('rutaImagen', () => imagen.path);
    return PlacaModel.fromJson(responseJson);
  }
}
