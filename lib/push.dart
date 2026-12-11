import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class Push {
  static bool ready = false;
  static bool enabled = false;
  static String? registered;
  static Future<void> initialize() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp(options: const FirebaseOptions(
        apiKey: 'AIzaSyCWQb7umyCHk624d_uaDlIuAyudAR-IZ7s',
        appId: '1:762258501062:android:04b21e8786a9bfe220d6c7',
        messagingSenderId: '762258501062',
        projectId: 'alumni-connect-df5bf',
      ));
      ready = true;
      FirebaseMessaging.instance.onTokenRefresh.listen((token) async {
        if (enabled) await register();
      });
    } catch (_) {
      debugPrint('Push initialization failed');
    }
  }

  static Future<void> register() async {
    if (!ready) return;
    final db = Supabase.instance.client;
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    enabled = true;
    try {
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission();
      if (permission.authorizationStatus != AuthorizationStatus.authorized &&
          permission.authorizationStatus != AuthorizationStatus.provisional) return;
      final token = await messaging.getToken();
      if (!enabled || token == null || db.auth.currentUser?.id != uid) return;
      if (registered == token) return;
      if (registered != null) {
        await db.from('push_devices').delete().eq('token', registered!);
      }
      await db.from('push_devices').delete().eq('token', token);
      await db.from('push_devices').insert({'token': token});
      registered = token;
    } catch (_) {
      debugPrint('Push registration failed');
    }
  }

  static Future<void> unregister() async {
    enabled = false;
    if (!ready) return;
    try {
      final token = registered ?? await FirebaseMessaging.instance.getToken();
      if (token != null) {
        await Supabase.instance.client.from('push_devices').delete().eq('token', token);
      }
    } finally {
      await FirebaseMessaging.instance.deleteToken();
      registered = null;
    }
  }
}
