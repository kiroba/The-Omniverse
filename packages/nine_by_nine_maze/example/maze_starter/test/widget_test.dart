/// Smoke test: the starter app pumps and shows the layer view and
/// the movement controls.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maze_starter/main.dart';

void main() {
  testWidgets('starter pumps with layer view and move pad',
      (tester) async {
    await tester.pumpWidget(const MazeStarterApp());
    await tester.pump();
    expect(find.text('9x9 Strict-Stack Starter'), findsOneWidget);
    expect(find.text('Layer z0 of 12'), findsOneWidget);
    expect(find.text('Fresh maze. Find the exit.'), findsOneWidget);
    for (final label in ['N', 'S', 'E', 'W', 'Up', 'Down']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byType(GridView), findsOneWidget);
  });
}
