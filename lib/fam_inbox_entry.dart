// Native tests and Android preserve the existing eager widget.
// Only the browser loads the private Inbox implementation on user navigation.
export 'fam_inbox.dart' if (dart.library.js_interop) 'fam_inbox_lazy_web.dart';
