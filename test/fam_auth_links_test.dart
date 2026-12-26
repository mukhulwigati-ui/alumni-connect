import 'package:alumni_connect/fam_auth_links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const code = '01234567-89ab-cdef-0123-456789abcdef';
  const token = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLM1234567890';

  test('credential-free Android landing and fixed web fallback', () {
    final intent = famAndroidOpenIntent();
    expect(intent, startsWith('intent://famedia.web.id/buka-aplikasi/#Intent;scheme=https;'));
    expect(intent, contains('package=id.alumniconnect.alumni_connect;'));
    expect(intent, contains('S.browser_fallback_url=${Uri.encodeComponent(famAppFallback)};'));
    expect(intent, isNot(contains('token')));
    expect(intent, isNot(contains('password')));
  });

  test('only approved PKCE and one-time activation callbacks are parsed', () {
    final pkce = FamActivationLink.parse(Uri.parse('$famAuthCallback?code=$code'));
    expect(pkce?.kind, FamActivationKind.pkce);
    expect(pkce?.value, code);
    for (final type in ['invite', 'recovery', 'signup']) {
      final link = FamActivationLink.parse(Uri.parse('$famAuthCallback#token_hash=$token&type=$type'));
      expect(link?.kind.name, type);
      expect(link?.value, token);
    }
  });

  test('malformed or credential-bearing callback variants are rejected', () {
    final cases = [
      'http://famedia.web.id/aktivasi/?code=$code',
      'https://famedia.web.id.evil.test/aktivasi/?code=$code',
      'https://famedia.web.id:444/aktivasi/?code=$code',
      'https://evil.test@famedia.web.id/aktivasi/?code=$code',
      'https://fam-media-api.mukhulwigati.workers.dev/aktivasi/?code=$code',
      'https://famedia.web.id/?code=$code',
      'https://famedia.web.id/aktivasi/extra?code=$code',
      '$famAuthCallback?code=$code&code=$code',
      '$famAuthCallback?code=$code#token_hash=$token&type=recovery',
      '$famAuthCallback?redirect=https://evil.test&code=$code',
      '$famAuthCallback?token_hash=$token&type=recovery',
      '$famAuthCallback#access_token=$token&refresh_token=$token&type=recovery',
      '$famAuthCallback#token_hash=$token&type=magiclink',
      '$famAuthCallback#token_hash=$token&type=recovery&type=invite',
      '$famAuthCallback#token_hash=short&type=recovery',
      '$famAuthCallback?code=short',
    ];
    for (final value in cases) {
      expect(FamActivationLink.parse(Uri.parse(value)), isNull, reason: value);
    }
  });
}
