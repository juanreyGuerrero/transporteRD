import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transporte/l10n/app_localizations.dart';

void main() {
  group('AppLocalizations', () {
    test('resolves English device locale to en and others to es', () {
      expect(
        AppLocalizations.resolveLocale(
          const Locale('en', 'US'),
          AppLocalizations.supportedLocales,
        ),
        const Locale('en'),
      );
      expect(
        AppLocalizations.resolveLocale(
          const Locale('es', 'DO'),
          AppLocalizations.supportedLocales,
        ),
        const Locale('es'),
      );
      expect(
        AppLocalizations.resolveLocale(
          const Locale('fr'),
          AppLocalizations.supportedLocales,
        ),
        const Locale('es'),
      );
    });

    test('returns translated strings for es and en', () {
      const es = AppLocalizations(Locale('es'));
      const en = AppLocalizations(Locale('en'));
      expect(es.support, 'Soporte');
      expect(en.support, 'Support');
    });
  });
}
