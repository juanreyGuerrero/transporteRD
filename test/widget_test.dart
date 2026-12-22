import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:transporte/main.dart';
import 'package:transporte/screens/password_recovery_screen.dart';

void main() {
  testWidgets('shows the sign-in form without an authenticated session', (
    WidgetTester tester,
  ) async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await tester.pumpWidget(TransporteApp(client: client));

    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Entrar'), findsOneWidget);
  });

  testWidgets('offers passwordless sign-in and requires an email', (
    WidgetTester tester,
  ) async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await tester.pumpWidget(TransporteApp(client: client));

    final magicLinkButton = find.text('Enviar enlace de acceso');
    await tester.ensureVisible(magicLinkButton);
    await tester.tap(magicLinkButton);
    await tester.pump();

    expect(find.text('Escribe tu correo electrónico.'), findsOneWidget);
  });

  testWidgets('shows the password recovery form', (WidgetTester tester) async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await tester.pumpWidget(
      MaterialApp(home: PasswordRecoveryScreen(client: client)),
    );

    expect(find.text('Crea una contraseña nueva'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Guardar contraseña'), findsOneWidget);
  });
}
