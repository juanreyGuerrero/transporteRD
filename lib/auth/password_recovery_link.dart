bool isPasswordSetupLink(
  Uri uri, {
  bool hasPendingPasswordSetup = false,
}) {
  if (_isPasswordSetupType(uri.queryParameters['type'])) return true;
  if (uri.fragment.isNotEmpty &&
      _isPasswordSetupType(Uri.splitQueryString(uri.fragment)['type'])) {
    return true;
  }
  return hasPendingPasswordSetup && uri.queryParameters.containsKey('code');
}

bool _isPasswordSetupType(String? type) =>
    type == 'recovery' || type == 'invite';
