import 'package:flutter/services.dart';

Future<bool> shareFamLink(Uri link) async {
  try {
    return await const MethodChannel('fam/links').invokeMethod<bool>('shareLink', link.toString()) == true;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
