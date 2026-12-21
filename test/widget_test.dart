import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transporte/main.dart';

void main() {
  testWidgets('starts with an empty screen', (WidgetTester tester) async {
    await tester.pumpWidget(const TransporteApp());

    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(Text), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
  });
}
