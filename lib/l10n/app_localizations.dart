import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static const List<Locale> supportedLocales = [
    Locale('es'),
    Locale('en'),
  ];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        const AppLocalizations(Locale('es'));
  }

  static Locale resolveLocale(
    Locale? deviceLocale,
    Iterable<Locale> supported,
  ) {
    if (deviceLocale != null && deviceLocale.languageCode == 'en') {
      return const Locale('en');
    }
    return const Locale('es');
  }

  bool get isEnglish => locale.languageCode == 'en';

  String get registerTrip =>
      isEnglish ? 'Register trip' : 'Registrar traslado';
  String get myHistory => isEnglish ? 'My history' : 'Mi historial';
  String get support => isEnglish ? 'Support' : 'Soporte';
  String get reportProblem =>
      isEnglish ? 'Report a problem' : 'Reportar un problema';
  String get signOut => isEnglish ? 'Sign out' : 'Cerrar sesión';
  String get tripHistory =>
      isEnglish ? 'Trip history' : 'Historial de traslados';
  String get passengerCheckIn =>
      isEnglish ? 'Passenger check-in' : 'Check-in de pasajeros';
  String get noAccessTitle =>
      isEnglish ? 'Access unavailable' : 'Acceso no disponible';
  String get noActiveProfileMessage => isEnglish
      ? 'Your account does not have an active profile. Contact the administrator.'
      : 'Tu cuenta no tiene un perfil activo. Contacta al administrador.';

  String get newSupportReportTitle =>
      isEnglish ? 'New support report' : 'Nuevo reporte de soporte';
  String get newChatMessageTitle =>
      isEnglish ? 'New support message' : 'Nuevo mensaje en soporte';
  String get driverRepliedTitle =>
      isEnglish ? 'Driver replied to your report' : 'El conductor respondió tu reporte';
  String get viewAction => isEnglish ? 'View' : 'Ver';

  String get supportLoadErrorTitle => isEnglish
      ? 'Could not load support'
      : 'No se pudo cargar soporte';
  String get retry => isEnglish ? 'Retry' : 'Reintentar';
  String get noReportsYet => isEnglish
      ? 'No reports yet'
      : 'Sin reportes todavía';
  String get noReportsOperatorBody => isEnglish
      ? 'When a passenger reports an issue on a trip, it will appear here.'
      : 'Cuando un pasajero reporte un problema en un traslado, aparecerá aquí.';
  String get noReportsPassengerBody => isEnglish
      ? 'Use "Report a problem" if you left something behind or had an issue on a trip.'
      : 'Usa "Reportar un problema" si olvidaste algo o tuviste un inconveniente en un traslado.';
  String get awaitingDriverResponse => isEnglish
      ? 'The driver has not replied yet.'
      : 'El conductor aún no ha respondido.';
  String get statusAwaitingResponse =>
      isEnglish ? 'Awaiting response' : 'Esperando respuesta';
  String get statusChatOpen =>
      isEnglish ? 'Chat open' : 'Chat abierto';
  String get statusResolved =>
      isEnglish ? 'Resolved' : 'Resuelto';
  String get writeMessageHint =>
      isEnglish ? 'Write a message...' : 'Escribe un mensaje...';
  String get send => isEnglish ? 'Send' : 'Enviar';

  String get liveTracking =>
      isEnglish ? 'Live tracking' : 'Rastreo en vivo';
  String get shareLocation =>
      isEnglish ? 'Share location' : 'Compartir ubicación';
  String get sharingLocation =>
      isEnglish ? 'Sharing location' : 'Compartiendo ubicación';
  String get noActiveDrivers => isEnglish
      ? 'No active operators sharing location'
      : 'No hay operadores compartiendo ubicación';
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'es' || locale.languageCode == 'en';

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture(AppLocalizations(locale));

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
