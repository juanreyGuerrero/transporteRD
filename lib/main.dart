import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth/password_recovery_link.dart';
import 'screens/admin_panel_screen.dart';
import 'screens/password_recovery_screen.dart';
import 'screens/sign_in_screen.dart';
import 'screens/trip_history_screen.dart';
import 'screens/transport_request_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initialUri = Uri.base;
  await Supabase.initialize(
    url: 'https://zchwbpewtjjdqnexghlh.supabase.co',
    publishableKey: 'sb_publishable_prSvOlLXfWLkR-etUEwz5g_VjyrRqzd',
  );
  final user = Supabase.instance.client.auth.currentUser;
  final hasPendingPasswordSetup =
      user != null &&
      user.userMetadata?['password_setup_completed'] != true &&
      (user.invitedAt != null || user.recoverySentAt != null);
  final initialPasswordSetup = isPasswordSetupLink(
    initialUri,
    hasPendingPasswordSetup: hasPendingPasswordSetup,
  );
  runApp(TransporteApp(initialPasswordSetup: initialPasswordSetup));
}

class TransporteApp extends StatelessWidget {
  const TransporteApp({
    super.key,
    this.client,
    this.initialPasswordSetup = false,
  });

  final SupabaseClient? client;
  final bool initialPasswordSetup;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TransporteRD',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF17445B),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F7FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF4F7FA),
          foregroundColor: Color(0xFF163447),
          elevation: 0,
          centerTitle: false,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFDCE5EB)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFDCE5EB)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFF17445B), width: 1.5),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF17445B),
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      home: _AuthGate(
        client: client ?? Supabase.instance.client,
        initialPasswordSetup: initialPasswordSetup,
      ),
    );
  }
}

class _AuthGate extends StatefulWidget {
  const _AuthGate({
    required this.client,
    required this.initialPasswordSetup,
  });

  final SupabaseClient client;
  final bool initialPasswordSetup;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  late bool _isPasswordSetup;
  late final StreamSubscription<AuthState> _authSubscription;

  @override
  void initState() {
    super.initState();
    _isPasswordSetup = widget.initialPasswordSetup;
    _authSubscription = widget.client.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.passwordRecovery && mounted) {
        setState(() => _isPasswordSetup = true);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_authSubscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: widget.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        if (_isPasswordSetup) {
          return PasswordRecoveryScreen(
            client: widget.client,
            onPasswordUpdated: () {
              if (mounted) setState(() => _isPasswordSetup = false);
            },
          );
        }
        if (widget.client.auth.currentSession == null) {
          return SignInScreen(client: widget.client);
        }
        return _AuthenticatedHome(
          key: ValueKey(widget.client.auth.currentUser?.id),
          client: widget.client,
        );
      },
    );
  }
}

class _AuthenticatedHome extends StatefulWidget {
  const _AuthenticatedHome({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<_AuthenticatedHome> createState() => _AuthenticatedHomeState();
}

class _AuthenticatedHomeState extends State<_AuthenticatedHome> {
  late final Future<String?> _roleFuture;

  @override
  void initState() {
    super.initState();
    _roleFuture = _loadRole();
  }

  Future<String?> _loadRole() async {
    final user = widget.client.auth.currentUser;
    if (user == null) return null;
    final profile = await widget.client
        .from('profiles')
        .select('role, is_active')
        .eq('id', user.id)
        .maybeSingle();
    if (profile?['is_active'] != true) return null;
    return profile?['role'] as String?;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _roleFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.data == 'global_admin') {
          return AdminPanelScreen(client: widget.client);
        }
        if (snapshot.data == 'admin') {
          return AdminPanelScreen(
            client: widget.client,
            isGlobalAdmin: false,
          );
        }
        if (snapshot.data == 'operator') {
          return TripHistoryScreen(client: widget.client);
        }
        if (snapshot.data == 'employee') {
          return TransportRequestScreen(client: widget.client);
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text('Acceso no disponible'),
            actions: [
              IconButton(
                tooltip: 'Cerrar sesión',
                onPressed: () => widget.client.auth.signOut(),
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
          body: const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Tu cuenta no tiene un perfil activo. Contacta al administrador.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        );
      },
    );
  }
}
