import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:transporte/screens/employee_home_screen.dart';
import 'package:transporte/theme/app_theme.dart';

void main() {
  testWidgets('employee navigation opens registration and personal history', (
    tester,
  ) async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: EmployeeHomeScreen(client: client),
      ),
    );

    expect(find.text('Registrar traslado'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Mi historial'), findsOneWidget);

    await tester.tap(find.text('Mi historial'));
    await tester.pumpAndSettle();

    expect(find.text('No se pudo cargar el historial'), findsOneWidget);
  });
}
