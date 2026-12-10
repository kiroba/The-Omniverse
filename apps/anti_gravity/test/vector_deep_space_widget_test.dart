import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anti_gravity/vector_deep_space_flutter_engine.dart';

void main() {
  testWidgets('VectorDeepSpaceWidget renders CustomPaint and honest mode', (tester) async {
    final client = OmniNodeClient(
      appContext: 'anti_gravity',
      mode: OmniNodeMode.standalone,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VectorDeepSpaceWidget(nodeClient: client),
        ),
      ),
    );

    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('THRUST'), findsOneWidget);
    expect(find.text('FIRE'), findsOneWidget);
  });
}
