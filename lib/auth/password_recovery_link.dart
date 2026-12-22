bool isPasswordSetupLink(Uri uri) {
  if (_isPasswordSetupType(uri.queryParameters['type'])) return true;
  if (uri.fragment.isEmpty) return false;
  return _isPasswordSetupType(
    Uri.splitQueryString(uri.fragment)['type'],
  );
}

bool _isPasswordSetupType(String? type) =>
    type == 'recovery' || type == 'invite';
