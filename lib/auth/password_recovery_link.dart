bool isPasswordRecoveryLink(Uri uri) {
  if (uri.queryParameters['type'] == 'recovery') return true;
  if (uri.fragment.isEmpty) return false;
  return Uri.splitQueryString(uri.fragment)['type'] == 'recovery';
}
