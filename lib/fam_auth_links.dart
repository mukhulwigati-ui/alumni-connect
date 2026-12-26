// Only a fixed app destination and strict official authentication callback
// are accepted. Web sessions and credentials are never included in handoff.
const famAuthCallback = 'https://famedia.web.id/aktivasi/';
const famAppFallback = 'https://famedia.web.id/?app=web';
const famAndroidPackage = 'id.alumniconnect.alumni_connect';

String famAndroidOpenIntent() =>
    'intent://famedia.web.id/buka-aplikasi/#Intent;scheme=https;'
    'package=$famAndroidPackage;S.browser_fallback_url='
    '${Uri.encodeComponent(famAppFallback)};end';

bool isFamAuthCallback(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host == 'famedia.web.id' &&
    uri.port == 443 &&
    uri.userInfo.isEmpty &&
    (uri.path == '/aktivasi/' || uri.path == '/aktivasi');

enum FamActivationKind { pkce, signup, invite, recovery }

class FamActivationLink {
  const FamActivationLink(this.kind, this.value);
  final FamActivationKind kind;
  final String value;

  static FamActivationLink? parse(Uri uri) {
    if (!isFamAuthCallback(uri)) return null;
    final query = uri.queryParametersAll;
    // PKCE codes are exchanged only against the verifier saved by Supabase
    // when signup/recovery began on this installation.
    if (!uri.hasFragment && query.length == 1 &&
        query['code']?.length == 1) {
      final code = query['code']!.single;
      if (RegExp(r'^[A-Za-z0-9_-]{16,256}$').hasMatch(code)) {
        return FamActivationLink(FamActivationKind.pkce, code);
      }
      return null;
    }
    // Invite/recovery emails already use a one-time token hash in a fragment.
    // No access/refresh tokens, duplicate keys, or unknown callback types.
    if (uri.hasQuery || !uri.hasFragment) return null;
    final fragment = Uri.tryParse('https://famedia.web.id/?${uri.fragment}');
    if (fragment == null) return null;
    final fields = fragment.queryParametersAll;
    if (fields.length != 2 ||
        fields['token_hash']?.length != 1 || fields['type']?.length != 1) return null;
    final token = fields['token_hash']!.single;
    if (!RegExp(r'^[A-Za-z0-9_-]{32,256}$').hasMatch(token)) return null;
    final kind = switch (fields['type']!.single) {
      'signup' => FamActivationKind.signup,
      'invite' => FamActivationKind.invite,
      'recovery' => FamActivationKind.recovery,
      _ => null,
    };
    return kind == null ? null : FamActivationLink(kind, token);
  }
}
