import 'package:flutter/material.dart';

import 'presentation/app_shell.dart';
import 'data/inventory_repository.dart';

class HomeInventoryApp extends StatelessWidget {
  const HomeInventoryApp({super.key, this.repository});
  final InventoryRepository? repository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '家庭库存',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: AppShell(repository: repository),
    );
  }
}
