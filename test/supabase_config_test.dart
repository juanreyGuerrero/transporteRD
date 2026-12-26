import 'package:flutter_test/flutter_test.dart';
import 'package:transporte/config/supabase_config.dart';

void main() {
  group('SupabaseConfig', () {
    test('exposes non-empty default URL and publishable key', () {
      expect(SupabaseConfig.url, startsWith('https://'));
      expect(SupabaseConfig.publishableKey, isNotEmpty);
    });
  });
}
