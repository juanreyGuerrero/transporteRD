import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth/password_recovery_link.dart';
import 'config/supabase_config.dart';
import 'l10n/app_localizations.dart';
import 'screens/admin_panel_screen.dart';
import 'screens/password_recovery_screen.dart';
import 'screens/sign_in_screen.dart';
import 'screens/trip_history_screen.dart';
import 'screens/employee_home_screen.dart';
import 'services/profile_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initialUri = Uri.base;
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.publishableKey,
  );
  final client = Supabase.instance.client;
  final preferences = await SharedPreferences.getInstance();
  final keepSession = preferences.getBool('keep_signed_in') ?? true;
  final passwordLink = isPasswordSetupLink(
    initialUri,
    hasPendingPasswordSetup: true,
  );
  if (!keepSession && client.auth.currentSession != null && !passwordLink) {
    await client.auth.signOut();
  }
  final user = client.auth.currentUser;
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
      title: 'GOED VALET',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      localeResolutionCallback: AppLocalizations.resolveLocale,
      home: _AuthGate(
        client: client ?? Supabase.instance.client,
        initialPasswordSetup: initialPasswordSetup,
      ),
    );
  }
}

class _AuthGate extends StatefulWidget {
  const _AuthGate({required this.client, required this.initialPasswordSetup});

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

class _AuthenticatedHomeState extends State<_AuthenticatedHome>
    with WidgetsBindingObserver {
  String? _role;
  var _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshRole());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshRole(keepCurrentOnError: true));
    }
  }

  Future<void> _refreshRole({bool keepCurrentOnError = false}) async {
    try {
      final role = await _loadRole();
      if (!mounted) return;
      setState(() {
        _role = role;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted || keepCurrentOnError) return;
      setState(() => _isLoading = false);
    }
  }

  Future<String?> _loadRole() async {
    final user = widget.client.auth.currentUser;
    if (user == null) return null;
    return ProfileService(widget.client).fetchActiveRole(user.id);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_role == 'global_admin') {
      return AdminPanelScreen(client: widget.client);
    }
    if (_role == 'admin') {
      return AdminPanelScreen(client: widget.client, isGlobalAdmin: false);
    }
    if (_role == 'operator') {
      return TripHistoryScreen(client: widget.client);
    }
    if (_role == 'employee') {
      return EmployeeHomeScreen(client: widget.client);
    }
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.noAccessTitle),
        actions: [
          IconButton(
            tooltip: l10n.signOut,
            onPressed: () => widget.client.auth.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.noActiveProfileMessage,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
