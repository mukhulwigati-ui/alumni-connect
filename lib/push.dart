import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class Push {
  static bool _ready = false;
  static String? _enabledUser;
  static String? _registeredToken;
  static String? _registeredUser;
  static Future<void> _registration = Future.value();
  static bool openInboxOnLaunch = false;
  static final _openInbox = StreamController<void>.broadcast();
  static final _foreground = StreamController<void>.broadcast();

  static Stream<void> get openInbox => _openInbox.stream;
  static Stream<void> get foreground => _foreground.stream;

  static Future<void> initialize() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp(options: const FirebaseOptions(
        apiKey: String.fromEnvironment('FIREBASE_API_KEY', defaultValue: 'AIzaSyCWQb7umyCHk624d_uaDlIuAyudAR-IZ7s'),
        appId: String.fromEnvironment('FIREBASE_APP_ID', defaultValue: '1:762258501062:android:04b21e8786a9bfe220d6c7'),
        messagingSenderId: String.fromEnvironment('FIREBASE_SENDER_ID', defaultValue: '762258501062'),
        projectId: String.fromEnvironment('FIREBASE_PROJECT_ID', defaultValue: 'alumni-connect-df5bf'),
      ));
      _ready = true;
      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        final uid = _enabledUser;
        if (uid != null) unawaited(_queueRegistration(uid, token: token));
      });
      FirebaseMessaging.onMessageOpenedApp.listen((_) => _openInbox.add(null));
      FirebaseMessaging.onMessage.listen((_) => _foreground.add(null));
      openInboxOnLaunch = await FirebaseMessaging.instance.getInitialMessage() != null;
    } catch (_) {
      debugPrint('Push initialization failed');
    }
  }

  static Future<void> register() async {
    if (!_ready) return;
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return;
    _enabledUser = uid;
    await _queueRegistration(uid);
  }

  static Future<void> _queueRegistration(String uid, {String? token}) {
    _registration = _registration.then((_) async {
      final db = Supabase.instance.client;
      bool stillSignedIn() => _enabledUser == uid && db.auth.currentUser?.id == uid;
      if (!stillSignedIn()) return;
      try {
        final messaging = FirebaseMessaging.instance;
        final permission = await messaging.requestPermission();
        if (permission.authorizationStatus != AuthorizationStatus.authorized &&
            permission.authorizationStatus != AuthorizationStatus.provisional) return;
        final current = token ?? await messaging.getToken();
        if (current == null || !stillSignedIn()) return;
        if (_registeredToken == current && _registeredUser == uid) return;

        // Invalidate this device's old association before replacing it.
        if (_registeredToken != null && _registeredUser == uid) {
          await db.from('push_devices').delete().eq('user_id', uid).eq('token', _registeredToken!);
        }
        if (!stillSignedIn()) return;
        try {
          await db.from('push_devices').insert({'token': current});
        } on PostgrestException catch (error) {
          if (error.code != '23505') rethrow;
          final existing = await db.from('push_devices').select('user_id').eq('token', current).maybeSingle();
          if (existing?['user_id'] != uid) {
            await messaging.deleteToken();
            final replacement = await messaging.getToken();
            if (replacement == null || replacement == current || !stillSignedIn()) return;
            await db.from('push_devices').insert({'token': replacement});
            _registeredToken = replacement;
            _registeredUser = uid;
            return;
          }
        }
        _registeredToken = current;
        _registeredUser = uid;
      } catch (_) {
        debugPrint('Push registration failed');
      }
    });
    return _registration;
  }

  static Future<void> unregister() async {
    _enabledUser = null;
    if (!_ready) return;
    await _registration;
    final firebase = FirebaseMessaging.instance;
    final db = Supabase.instance.client;
    final uid = db.auth.currentUser?.id;
    try {
      final token = _registeredUser == uid ? _registeredToken : await firebase.getToken();
      if (token != null && uid != null) {
        await db.from('push_devices').delete().eq('user_id', uid).eq('token', token);
      }
    } catch (_) {
      debugPrint('Push registration removal failed');
    }
    try {
      await firebase.deleteToken();
    } catch (_) {
      debugPrint('Device push token invalidation failed');
    } finally {
      _registeredToken = null;
      _registeredUser = null;
    }
  }
}
