import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'screens/sign_in_screen.dart';
import 'screens/transport_request_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: 'https://zchwbpewtjjdqnexghlh.supabase.co',
    publishableKey: 'sb_publishable_prSvOlLXfWLkR-etUEwz5g_VjyrRqzd',
  );
  runApp(const TransporteApp());
}

class TransporteApp extends StatelessWidget {
  const TransporteApp({super.key, this.client});

  final SupabaseClient? client;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TransporteRD',
      debugShowCheckedModeBanner: false,
      home: _AuthGate(client: client ?? Supabase.instance.client),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate({required this.client});

  final SupabaseClient client;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        if (client.auth.currentSession == null) {
          return SignInScreen(client: client);
        }
        return TransportRequestScreen(client: client);
      },
    );
  }
}
