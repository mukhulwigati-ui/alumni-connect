import 'dart:js_interop';
import 'fam_auth_links.dart';

@JS('navigator.userAgent')
external JSString get _userAgent;
@JS('location.assign')
external void _assign(JSString destination);

bool get famAndroidBrowser =>
    Uri.base.scheme == 'https' &&
    Uri.base.host == 'famedia.web.id' &&
    _userAgent.toDart.contains('Android');

void openInstalledFamApp() {
  if (!famAndroidBrowser) return;
  try {
    // Android Chrome may require a direct gesture; the UI provides a button
    // if the post-login attempt is blocked. The fallback retains web login.
    _assign(famAndroidOpenIntent().toJS);
  } catch (_) {
    // Keep the current browser session usable when handoff is not supported.
  }
}
