class PlacaModel {
  // El formato boliviano aceptado contiene cuatro dígitos y tres letras mayúsculas.
  static final RegExp _formatoPlaca = RegExp(r'^[0-9]{4}[A-Z]{3}$');

  final String id;
  final String textoPlaca;
  final double confianza;
  final DateTime fechaHora;
  final String? rutaImagen;
  final bool esFormatoValido;

  PlacaModel({
    required this.id,
    required this.textoPlaca,
    required this.confianza,
    required this.fechaHora,
    this.rutaImagen,
  }) : esFormatoValido = _formatoPlaca.hasMatch(textoPlaca);

  factory PlacaModel.fromJson(Map<String, dynamic> json) {
    return PlacaModel(
      id: json['id'] as String,
      textoPlaca: json['textoPlaca'] as String,
      confianza: (json['confianza'] as num).toDouble(),
      fechaHora: DateTime.parse(json['fechaHora'] as String),
      rutaImagen: json['rutaImagen'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'textoPlaca': textoPlaca,
      'confianza': confianza,
      'fechaHora': fechaHora.toIso8601String(),
      'rutaImagen': rutaImagen,
      'esFormatoValido': esFormatoValido,
    };
  }
}
