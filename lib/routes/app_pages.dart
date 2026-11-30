import 'package:flutter/material.dart';
import 'package:get/get.dart';

abstract class AppRoutes {
  static const home = '/home';
  static const historial = '/historial';
}

abstract class AppPages {
  static const initial = AppRoutes.home;

  // Pantallas temporales hasta que se integren las vistas definitivas.
  static final routes = <GetPage<void>>[
    GetPage<void>(
      name: AppRoutes.home,
      page: () => const _PlaceholderPage(titulo: 'Inicio'),
    ),
    GetPage<void>(
      name: AppRoutes.historial,
      page: () => const _PlaceholderPage(titulo: 'Historial'),
    ),
  ];
}

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.titulo});

  final String titulo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: Center(child: Text(titulo)),
    );
  }
}
