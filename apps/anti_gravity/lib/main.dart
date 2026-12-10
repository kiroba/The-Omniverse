import 'package:flutter/material.dart';

import 'vector_deep_space_flutter_engine.dart';

void main() {
  runApp(const AntiGravityApp());
}

class AntiGravityApp extends StatelessWidget {
  const AntiGravityApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Anti-Gravity (AGY)',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const Scaffold(
        backgroundColor: VectorSpaceColors.background,
        body: SafeArea(
          child: VectorDeepSpaceWidget(),
        ),
      ),
    );
  }
}
