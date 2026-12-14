import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('navigator')
external JSObject get _navigator;

@JS()
extension type _ShareData._(JSObject _) implements JSObject {
  external factory _ShareData({required String url});
}

Future<bool> shareFamLink(Uri link) async {
  if (!_navigator.has('share')) return false;
  try {
    await _navigator.callMethod<JSPromise<JSAny?>>('share'.toJS, _ShareData(url: link.toString())).toDart;
    return true;
  } catch (error) {
    // Closing the device share sheet is a handled action.
    return error.toString().contains('AbortError');
  }
}
