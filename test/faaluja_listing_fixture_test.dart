import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:alumni_connect/online.dart';
import 'package:alumni_connect/main.dart' show AlumniConnectApp;
import 'package:alumni_connect/fam_theme.dart';
import 'package:alumni_connect/post_photo.dart';
import 'package:alumni_connect/alumni_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:visibility_detector/visibility_detector.dart';

const userId = '20000000-0000-4000-8000-000000000001';
const authorId = '20000000-0000-4000-8000-000000000002';
const schoolId = '7612b62c-9db4-46a8-8fb2-77be080e25d1';
const postId = '30000000-0000-4000-8000-000000000001';
const commentId = '40000000-0000-4000-8000-000000000001';

Future<void> pickComposerEmoji(WidgetTester tester, String emoji) async {
  final button = find.byTooltip('Tambah emoji');
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
  expect(find.text('Pilih emoji'), findsOneWidget);
  final choice = find.text(emoji);
  await tester.ensureVisible(choice);
  await tester.tap(choice);
  await tester.pumpAndSettle();
  expect(find.text('Pilih emoji'), findsNothing);
}

void main() {
  late Future<Uint8List?> Function(Uint8List, int, int, int) originalEncoder;
  setUp(() {
    PostPhotoClient.diskCacheEnabled = false;
    originalEncoder = PostPhotoDraft.encoder;
    PostPhotoDraft.encoder = (bytes, width, height, target) async => null;
  });
  tearDown(() { PostPhotoDraft.encoder = originalEncoder; PostPhotoClient.diskCacheEnabled = true; });
  final requests = <Uri>[];
  final comments = <Map<String, dynamic>>[];
  var liked = false;
  var rejectComment = false;
  var denyProfileDiscussion = false;
  var paginateProfileDiscussion = false;
  var termsAccepted = true;
  final profileReportWrites = <Map<String,dynamic>>[];
  final dmMessages = <Map<String,dynamic>>[];
  final dmReports = <Map<String,dynamic>>[];
  final dmSends = <Map<String,dynamic>>[];
  var dmUnread = 0;
  var loseCommentResponse = false;
  var modern = false;
  var pendingMember = false;
  var pinFixture = false;
  var visitorPinFixture = false;
  String? fixturePinId;
  final pinWrites = <String?>[];
  String? managementRoleOverride;
  var managementRoleFailures = 0;
  var showRegistrationFixture = false;
  String? registrationReadAt;
  var communityQuota = 0;
  var mediaQuota = 0;
  Map<String, dynamic>? mediaOverride;
  final bannerUploads = <http.Request>[];
  final bannerImage = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAB4AAAAUCAIAAAAVyRqTAAAAIklEQVR4nGMU8zVgoA1gopG5o0aPGj1q9KjRo0aPGk1TowGpXAC7GckZogAAAABJRU5ErkJggg==',
  );
  final newPhotoPosts = <Map<String, dynamic>>[];
  String? readAt;
  Completer<void>? readReceipt;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now().toUtc();
    final member = {
      'user_id': userId, 'school_id': schoolId,
      'display_name': 'Alumni Demo', 'status': 'approved',
    };
    final author = {...member, 'user_id': authorId, 'display_name': 'Sahabat Alumni Demo', 'city': 'Jepara'};
    final post = {
      'id': postId, 'school_id': schoolId, 'author_id': authorId,
      'body': 'Postingan dari skema lama', 'created_at': now.toIso8601String(),
    };
    comments.add({
      'id': commentId, 'author_id': authorId, 'post_id': postId,
      'body': 'Komentar pada notifikasi', 'created_at': now.toIso8601String(),
      'parent_id': null,
    });
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      httpClient: MockClient((request) async {
        requests.add(request.url);
        http.Response json(Object value, {int status = 200}) => http.Response(
          jsonEncode(value), status, request: request, headers: {'content-type': 'application/json'},
        );
        final select = request.url.queryParameters['select'] ?? '';
        switch (request.url.path) {
          case '/auth/v1/token':
            String encode(Object value) => base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
            final expiry = now.add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
            return json({
              'access_token': '${encode({'alg': 'HS256'})}.${encode({'sub': userId, 'exp': expiry})}.signature',
              'refresh_token': 'test-refresh-token',
              'expires_in': 3600,
              'token_type': 'bearer',
              'user': {'id': userId, 'aud': 'authenticated', 'email': 'alumni@example.invalid', 'created_at': now.toIso8601String()},
            });
          case '/auth/v1/logout':
            return http.Response('', 204, request: request);
          case '/rest/v1/schools':
            return json([{'id': schoolId, 'name': 'FAM'}]);
          case '/rest/v1/memberships':
            if (!modern && select.contains('mention_handle')) {
              return json({'code': '42703', 'message': 'column memberships.mention_handle does not exist'}, status: 400);
            }
            final filter = request.url.queryParameters['user_id'];
            if (pendingMember && filter == 'eq.$userId') return json([{...member, 'status':'pending'}]);
            if (filter == 'eq.$authorId') return json(visitorPinFixture ? {...author, 'pinned_post_id': postId} : author);
            if (filter?.startsWith('in.') == true) return json([author]);
            if (modern && filter == null) return json([member, author]);
            return json([if (pinFixture) {...member, 'pinned_post_id': fixturePinId} else member]);
          case '/rest/v1/rpc/fam_terms_receipt':
            final values = jsonDecode(request.body) as Map<String,dynamic>;
            expect(values['sid'], schoolId);
            expect(values['version_id'], '2026-12-26');
            if (values['accept_now'] == true) termsAccepted = true;
            return json(termsAccepted);
          case '/rest/v1/rpc/fam_profile_activity_counts':
            return json([{'posts': 1, 'replies': 1, 'reposts': 0}]);
          case '/rest/v1/rpc/fam_report_profile':
            profileReportWrites.add(jsonDecode(request.body) as Map<String,dynamic>);
            return http.Response('', 204, request: request);
          case '/rest/v1/rpc/fam_pending_profile_reports':
            return json([]);
          case '/rest/v1/rpc/fam_dm_unread':
            expect(jsonDecode(request.body)['sid'], schoolId);
            return json(dmUnread);
          case '/rest/v1/rpc/fam_dm_threads':
            expect(jsonDecode(request.body)['sid'], schoolId);
            return json(dmMessages.isEmpty ? [] : [{
              'peer': authorId, 'display_name': 'Sahabat Alumni Demo',
              'latest_at': now.toIso8601String(), 'unread': dmUnread,
            }]);
          case '/rest/v1/rpc/fam_dm_read':
            expect(jsonDecode(request.body)['sid'], schoolId);
            expect(jsonDecode(request.body)['peer'], authorId);
            return json(dmMessages);
          case '/rest/v1/rpc/fam_dm_send':
            final data = jsonDecode(request.body) as Map<String,dynamic>;
            expect(termsAccepted, isTrue);
            expect(data.keys.toSet(), {'sid','peer','message_text'});
            dmSends.add(data);
            final id = 100 + dmSends.length;
            dmMessages.insert(0, {'id': id, 'sender_id': userId, 'body': data['message_text'], 'created_at': now.toIso8601String()});
            return json(id);
          case '/rest/v1/rpc/fam_dm_mark_read':
            expect(jsonDecode(request.body)['peer'], authorId);
            expect(jsonDecode(request.body)['through_id'], 99);
            dmUnread = 0;
            return http.Response('', 204, request: request);
          case '/rest/v1/rpc/fam_dm_report':
            dmReports.add(jsonDecode(request.body) as Map<String,dynamic>);
            return http.Response('', 204, request: request);
          case '/rest/v1/rpc/fam_dm_reports_pending':
            return json([]);
          case '/rest/v1/rpc/fam_set_pinned_post':
            fixturePinId = jsonDecode(request.body)['pid'] as String?;
            pinWrites.add(fixturePinId);
            return fixturePinId == null ? http.Response('null', 200, request: request, headers: {'content-type': 'application/json'}) : json(fixturePinId!);
          case '/rest/v1/posts':
            if (request.method == 'POST') {
              final row = {
                'id': '30000000-0000-4000-8000-00000000000${newPhotoPosts.length + 2}',
                ...jsonDecode(request.body) as Map<String, dynamic>,
                'author_id': userId,
                'created_at': now.toIso8601String(),
                'photo_attached': false,
              };
              newPhotoPosts.add(row);
              return json({'id': row['id']}, status: 201);
            }
            if (!modern && select.contains('original:original_post')) {
              return json({'code': 'PGRST200', 'message': 'Missing computed relationship'}, status: 400);
            }
            if (select.contains('post_comments(count)')) {
              return json([{
                'id': postId,
                'post_comments': [{'count': comments.length}],
                'post_likes': [{'count': liked ? 1 : 0}],
                'viewer_likes': [if (liked) {'user_id': userId}],
                'post_bookmarks': [],
              }]);
            }
            final row = visitorPinFixture
              ? {...post, 'body': '[UMKM FAM]\nKopi uji\nHarga: 15000\nWhatsApp: https://wa.me/628111111111', 'is_repost': false, 'photo_attached': false}
              : modern ? {...post, 'body': 'Mari berbagi kabar dan peluang usaha antaralumni.'} : post;
            final idFilter = request.url.queryParameters['id'];
            if (denyProfileDiscussion && idFilter == 'eq.$postId' &&
                request.url.queryParameters['school_id'] == 'eq.$schoolId') return json([]);
            final matching = [...newPhotoPosts, row].where((p) => 'eq.${p['id']}' == idFilter).firstOrNull;
            if (pinFixture && request.url.queryParameters['author_id'] == 'eq.$userId') {
              if (idFilter?.startsWith('eq.') == true) return json(matching ?? {});
              return json(newPhotoPosts.where((p) => idFilter != "neq.${p['id']}").toList());
            }
            if (visitorPinFixture && request.url.queryParameters['author_id'] == 'eq.$authorId') {
              if (idFilter == 'eq.$postId') return json(row);
              if (idFilter == 'neq.$postId') return json([]);
            }
            if (modern && request.url.queryParameters['author_id'] != null) {
              return json(request.url.queryParameters['author_id'] == 'eq.$authorId' ? [row] : []);
            }
            if (idFilter != null) {
              if (matching == null) return json({'code': 'PGRST116', 'message': 'No matching post'}, status: 406);
              return json(matching);
            }
            return json([...newPhotoPosts, row]);
          case '/rest/v1/reply_notifications':
            if (request.method == 'PATCH') {
              await readReceipt?.future;
              readAt = (jsonDecode(request.body) as Map)['read_at'] as String;
              return http.Response('', 204, request: request);
            }
            return json([{'comment_id': commentId, 'read_at': readAt, 'post_comments': comments.first}]);
          case '/rest/v1/post_likes':
            liked = request.method == 'POST';
            return http.Response('', 204, request: request);
          case '/rest/v1/post_comments':
            if (request.method == 'POST') {
              if (rejectComment) return json({'code': '23514', 'message': 'Synthetic validation error'}, status: 400);
              final payload = jsonDecode(request.body) as Map<String, dynamic>;
              if (comments.any((row) => row['id'] == payload['id'])) {
                return json({'code': '23505', 'message': 'Duplicate reply ID'}, status: 409);
              }
              comments.insert(1, {
                ...payload,
                'id': payload['id'] ?? '40000000-0000-4000-8000-${(comments.length + 1).toString().padLeft(12, '0')}',
                'author_id': userId, 'created_at': now.toIso8601String(),
              });
              if (loseCommentResponse) {
                loseCommentResponse = false;
                return json({'code': '57014', 'message': 'Synthetic lost reply response'}, status: 400);
              }
              if (select.isNotEmpty) return json(comments[1], status: 201);
              return http.Response('', 204, request: request);
            }
            final id = request.url.queryParameters['id'];
            if (id != null) return json(comments.where((row) => 'eq.${row['id']}' == id).firstOrNull ?? {});
            if (paginateProfileDiscussion && request.url.queryParameters['post_id'] == 'eq.$postId') {
              final cursor = request.url.queryParameters['created_at'];
              final page = comments.where((row) => row['post_id'] == postId &&
                (cursor == null || row['created_at'].toString().compareTo(cursor.substring(4)) < 0)).toList()
                ..sort((a,b) => b['created_at'].toString().compareTo(a['created_at'].toString()));
              return json(page.take(int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 30).toList());
            }
            return json(comments);
          case '/rest/v1/rpc/fam_quota_mode':
            return json(communityQuota);
          case '/rest/v1/rpc/fam_media_quota_mode':
            return json(mediaQuota);
          case '/rest/v1/rpc/fam_management_role':
            if (managementRoleFailures > 0) {
              managementRoleFailures--;
              return json({'code': '57014', 'message': 'temporary role failure'}, status: 400);
            }
            if (managementRoleOverride != null) return json(managementRoleOverride!);
            return modern ? json('admin') : http.Response('null', 200, headers: {'content-type': 'application/json'}, request: request);
          case '/rest/v1/rpc/fam_management_summary':
            return json({'approved': 2, 'pending': 0, 'posts_7d': 1, 'open_reports': 0, 'my_resolved_7d': 0});
          case '/rest/v1/rpc/fam_is_admin':
            return json(modern);
          case '/rest/v1/rpc/fam_quota_dashboard':
            return json({
              'mode': 1,
              'media_read_mode': mediaOverride?['requested_mode'] ?? 1,
              'media_write_mode': mediaOverride?['requested_mode'] ?? 1,
              'media_override': {'mode': mediaOverride?['requested_mode'] ?? 0},
              'metrics': [],
            });
          case '/rest/v1/rpc/fam_set_media_quota_override':
            mediaOverride = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response('', 204, request: request);
          case '/rest/v1/rpc/fam_dashboard':
            return json({'approved': 2, 'pending': 0, 'posts_7d': 1, 'comments_7d': 1,
              'open_reports': 0, 'announcements': 0, 'upcoming_events': 1});
          case '/rest/v1/rpc/fam_my_resolved_reports':
            return json([{'id': 10, 'post_id': postId, 'reason': 'Laporan selesai uji', 'resolved_at': now.toIso8601String()}]);
          case '/rest/v1/alumni_events':
            if (request.url.queryParameters['or']?.startsWith('(ends_at.lt.') ?? false) {
              return json([]);
            }
            final startsAt = DateTime.now().toLocal().add(const Duration(days: 7));
            final start = DateTime(startsAt.year, startsAt.month, startsAt.day, 16);
            return json([{
              'id': 'agenda-uji',
              'title': 'Silaturahmi uji',
              'location': 'Jepara',
              'body': 'Kegiatan alumni',
              'starts_at': start.toUtc().toIso8601String(),
              'ends_at': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
            }]);
          case '/rest/v1/fam_announcements':
          case '/rest/v1/fam_registration_notifications':
            if (request.method == 'PATCH') {
              registrationReadAt = (jsonDecode(request.body) as Map)['read_at'] as String;
              return http.Response('', 204, request: request);
            }
            return json(showRegistrationFixture ? [{
              'id': '40000000-0000-4000-8000-000000000012',
              'school_id': schoolId, 'registration_status': 'pending',
              'created_at': now.toIso8601String(), 'read_at': registrationReadAt,
            }] : []);
          case '/rest/v1/alumni_mentions':
          case '/rest/v1/rpc/fam_trending':
            return json([]);
          case '/rest/v1/rpc/fam_post_metrics':
            if (paginateProfileDiscussion) return json([{
              'post_id': postId, 'comments': comments.length, 'likes': 0, 'liked': false, 'bookmarked': false,
            }]);
            return json([]);
          case '/rest/v1/rpc/fam_record_post_views':
          case '/rest/v1/rpc/fam_pending':
          case '/rest/v1/rpc/fam_reports_pending':
            return json([]);
          case '/storage/v1/object/fam-avatars/$userId/banner':
            if (request.method == 'POST') {
              bannerUploads.add(request);
              return json({'Key': 'fam-avatars/$userId/banner'}, status: 201);
            }
            if (bannerUploads.isNotEmpty) {
              return http.Response.bytes(bannerImage, 200, request: request);
            }
            return json({'message': 'Object not found'}, status: 404);
          case '/storage/v1/object/fam-avatars/$authorId/banner':
            return http.Response.bytes(bannerImage, 200, request: request);
          case '/storage/v1/object/sign/fam-avatars':
            return json([]);
          default:
            return json({'code': 'PGRST205', 'message': 'Unexpected endpoint'}, status: 404);
        }
      }),
    );
  });

  testWidgets('app theme toggle persists on login and follows the FAM palette', (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('fam.darkMode');
    addTearDown(() => preferences.remove('fam.darkMode'));
    await tester.pumpWidget(AlumniConnectApp(prefs: preferences));
    await tester.pumpAndSettle();

    ColorScheme loginColors() => Theme.of(tester.element(find.byType(TextField).first)).colorScheme;
    expect(loginColors().brightness, Brightness.light);
    await tester.tap(find.byTooltip('Aktifkan mode gelap'));
    await tester.pumpAndSettle();
    expect(loginColors().surface, famTheme(brightness: Brightness.dark).colorScheme.surface);
    expect(preferences.getBool('fam.darkMode'), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(AlumniConnectApp(prefs: preferences));
    await tester.pumpAndSettle();
    expect(loginColors().brightness, Brightness.dark);
    await tester.tap(find.byTooltip('Aktifkan mode terang'));
    await tester.pumpAndSettle();
    expect(loginColors().brightness, Brightness.light);
    expect(preferences.getBool('fam.darkMode'), isFalse);
  });

  testWidgets('password visibility starts hidden and toggles without changing the text', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();
    final field = find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Kata sandi');
    final decoration = tester.widget<InputDecorator>(
      find.descendant(of: field, matching: find.byType(InputDecorator)),
    ).decoration;
    final enabledBorder = decoration.enabledBorder as OutlineInputBorder;
    final focusedBorder = decoration.focusedBorder as OutlineInputBorder;
    expect(enabledBorder.borderRadius.topLeft.x, 8);
    expect(enabledBorder.borderSide.width, lessThan(1));
    expect(focusedBorder.borderSide.width, 1);
    expect(focusedBorder.borderSide.color, FamUi.focus);
    await tester.enterText(field, 'password fixture');
    expect(tester.widget<TextField>(field).obscureText, true);
    await tester.tap(find.byTooltip('Lihat kata sandi'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, false);
    expect(tester.widget<TextField>(field).controller?.text, 'password fixture');
    await tester.tap(find.byTooltip('Sembunyikan kata sandi'));
    await tester.pump();
    expect(tester.widget<TextField>(field).obscureText, true);
  });

  testWidgets('approved user can load feed and reply inbox on the current production schema', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);

    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'alumni@example.invalid');
    await tester.enterText(find.byType(TextField).at(1), 'password fixture');
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();

    expect(find.text('Postingan dari skema lama', findRichText: true), findsOneWidget);
    expect(find.text('Operasi gagal. Periksa koneksi dan izin akses.'), findsNothing);
    expect(find.byTooltip('Buat polling'), findsNothing);
    final legacyNav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect((legacyNav.destinations.last as NavigationDestination).label, 'Simpan');
    expect(find.byKey(const ValueKey('mobile-inbox-destination')), findsNothing);
    expect(requests.any((uri) => uri.path == '/rest/v1/reply_notifications'), isTrue);
    expect(requests.any((uri) => uri.path == '/rest/v1/alumni_mentions'), isFalse);
    expect(requests.any((uri) => uri.path == '/rest/v1/rpc/fam_post_metrics'), isFalse);
    await tester.tap(find.text('Sahabat Alumni Demo'));
    await tester.pumpAndSettle();
    expect(find.text('Profil alumni'), findsOneWidget);
    expect(find.text('Jepara'), findsOneWidget);
    expect(find.text('alumni@example.invalid'), findsNothing);
    expect(find.text('Postingan dari skema lama'), findsOneWidget);
    expect(requests.any((uri) => uri.path == '/rest/v1/posts' &&
        uri.queryParameters['author_id'] == 'eq.$authorId' &&
        uri.queryParameters['school_id'] == 'eq.$schoolId'), isTrue);
    final discussion = find.text('Lihat & tulis komentar');
    await tester.ensureVisible(discussion);
    await tester.pumpAndSettle();
    await tester.tap(discussion);
    await tester.pumpAndSettle();
    expect(find.text('Profil alumni'), findsOneWidget);
    expect(find.byKey(const ValueKey('post-detail-heading')), findsNothing);
    expect(find.text('Komentar pada notifikasi', findRichText: true), findsOneWidget);
    final inlineInput = find.byKey(const ValueKey('reply-inline-input'));
    final sendInline = find.byKey(const ValueKey('reply-inline-submit'));
    final initialCount = comments.length;
    final panel = find.byKey(const ValueKey('profile-comment-panel-$postId'));
    final composerCard = find.byKey(const ValueKey('comment-composer-card'));
    final parentBubble = find.byKey(const ValueKey('comment-bubble-$commentId'));
    expect(panel, findsOneWidget);
    expect(find.text('POSTINGAN'), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('POSTINGAN')), findsNothing);
    expect(find.descendant(of: panel, matching: find.text('Komentar ($initialCount)')), findsOneWidget);
    expect(find.descendant(of: composerCard, matching: find.text('Komentar baru pada postingan')), findsOneWidget);
    expect(tester.widget<TextField>(inlineInput).decoration?.hintText, 'Tulis komentar…');
    expect(find.descendant(of: sendInline, matching: find.text('Kirim komentar')), findsOneWidget);
    expect(parentBubble, findsOneWidget);
    addTearDown(() {
      comments.removeWhere((c) => {'Komentar langsung dari profil😊', 'Balasan dari profil❤️'}.contains(c['body']));
      rejectComment = false;
      denyProfileDiscussion = false;
    });
    await tester.ensureVisible(inlineInput);
    await tester.enterText(inlineInput, 'Komentar langsung dari profil');
    await tester.pump();
    await pickComposerEmoji(tester, '😊');
    expect(tester.widget<TextField>(inlineInput).controller?.text, 'Komentar langsung dari profil😊');
    rejectComment = true;
    await tester.ensureVisible(sendInline);
    await tester.tap(sendInline);
    await tester.pumpAndSettle();
    expect(find.text('Komentar gagal dikirim. Coba lagi.'), findsOneWidget);
    expect(comments.length, initialCount);
    rejectComment = false;
    await tester.tap(sendInline);
    await tester.pumpAndSettle();
    expect(comments.any((c) => c['parent_id'] == null && c['body'] == 'Komentar langsung dari profil😊'), isTrue);
    expect(find.text('Komentar langsung dari profil😊', findRichText: true), findsOneWidget);
    expect(find.text('Komentar (${initialCount + 1})'), findsOneWidget);

    final reply = find.descendant(of: find.byKey(const ValueKey('comment-$commentId')),
      matching: find.byTooltip('Balas komentar'));
    expect(find.descendant(of: reply, matching: find.text('Balas')), findsOneWidget);
    await tester.ensureVisible(reply);
    await tester.pumpAndSettle();
    await tester.tap(reply);
    await tester.pumpAndSettle();
    expect(find.descendant(of: composerCard, matching: find.text('Membalas Sahabat Alumni Demo')), findsOneWidget);
    expect(find.byKey(const ValueKey('comment-composer-target')), findsOneWidget);
    expect(find.descendant(of: parentBubble, matching: find.text('Sedang dibalas')), findsOneWidget);
    expect(tester.widget<TextField>(inlineInput).decoration?.hintText, 'Tulis balasan…');
    expect(find.descendant(of: sendInline, matching: find.text('Kirim balasan')), findsOneWidget);
    expect(find.byKey(const ValueKey('reply-composer-input')), findsNothing);
    final cancelTarget = find.byTooltip('Batal membalas komentar');
    await tester.ensureVisible(cancelTarget);
    await tester.pumpAndSettle();
    await tester.tap(cancelTarget);
    await tester.pumpAndSettle();
    expect(find.descendant(of: composerCard, matching: find.text('Komentar baru pada postingan')), findsOneWidget);
    expect(tester.widget<TextField>(inlineInput).decoration?.hintText, 'Tulis komentar…');
    expect(find.descendant(of: sendInline, matching: find.text('Kirim komentar')), findsOneWidget);
    expect(find.byKey(const ValueKey('comment-composer-target')), findsNothing);
    await tester.ensureVisible(reply);
    await tester.pumpAndSettle();
    await tester.tap(reply);
    await tester.pumpAndSettle();
    await tester.enterText(inlineInput, 'Balasan dari profil');
    await tester.pump();
    await pickComposerEmoji(tester, '❤️');
    expect(tester.widget<TextField>(inlineInput).controller?.text, 'Balasan dari profil❤️');
    expect(tester.widget<FilledButton>(sendInline).onPressed, isNotNull);
    await tester.ensureVisible(sendInline);
    await tester.tap(sendInline);
    await tester.pumpAndSettle();
    expect(comments.any((c) => c['parent_id'] == commentId && c['body'] == 'Balasan dari profil❤️'), isTrue);
    expect(find.text('Balasan dari profil❤️', findRichText: true), findsOneWidget);
    expect(find.text('Komentar (${initialCount + 2})'), findsOneWidget);
    final nested = comments.singleWhere((c) => c['body'] == 'Balasan dari profil❤️');
    final nestedBubble = find.byKey(ValueKey('comment-bubble-${nested['id']}'));
    expect(nestedBubble, findsOneWidget);
    expect(find.descendant(of: nestedBubble, matching: find.text('Membalas Sahabat Alumni Demo')), findsOneWidget);
    expect(tester.getTopLeft(nestedBubble).dx, greaterThan(tester.getTopLeft(parentBubble).dx));
    expect(find.descendant(of: composerCard, matching: find.text('Komentar baru pada postingan')), findsOneWidget);
    expect(find.byKey(const ValueKey('comment-composer-target')), findsNothing);
    expect(find.byKey(const ValueKey('post-detail-heading')), findsNothing);
    expect(find.text('Profil alumni'), findsOneWidget);

    final collapse = find.text('Sembunyikan komentar');
    await tester.ensureVisible(collapse);
    await tester.pumpAndSettle();
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(inlineInput, findsNothing);
    // Simulate permission revoked after the original profile post was listed.
    denyProfileDiscussion = true;
    await tester.ensureVisible(discussion);
    await tester.tap(discussion);
    await tester.pumpAndSettle();
    expect(find.text('Percakapan tidak tersedia.'), findsOneWidget);
    expect(find.text('Komentar pada notifikasi', findRichText: true), findsNothing);
    expect(inlineInput, findsNothing);
    denyProfileDiscussion = false;
    final retry = find.text('Coba lagi');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(inlineInput, findsOneWidget);
    expect(find.text('Komentar pada notifikasi', findRichText: true), findsOneWidget);
    await tester.ensureVisible(collapse);
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    final repliesTab = find.widgetWithText(Tab, 'Balasan');
    await tester.ensureVisible(repliesTab);
    await tester.pumpAndSettle();
    await tester.tap(repliesTab);
    await tester.pumpAndSettle();
    expect(requests.any((uri) => uri.path == '/rest/v1/post_comments' &&
        uri.queryParameters['author_id'] == 'eq.$authorId' &&
        uri.queryParameters['posts.school_id'] == 'eq.$schoolId'), isTrue);
    final conversation = find.text('Lihat percakapan').first;
    await tester.ensureVisible(conversation);
    await tester.pumpAndSettle();
    await tester.tap(conversation);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-detail-heading')), findsNothing);
    expect(find.text('Profil alumni'), findsOneWidget);
    expect(find.byKey(const ValueKey('reply-inline-input')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AlumniProfileHeader), matching: find.text('Alumni Demo')), findsOneWidget);
    expect(find.text('alumni@example.invalid'), findsOneWidget);
    expect(find.byTooltip('Ganti foto profil'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Edit profil'), findsOneWidget);


    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets('notification detail remains interactive and refreshes in place', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();

    final nav = find.byKey(const ValueKey('community-desktop-nav'));
    await tester.tap(find.descendant(of: nav, matching: find.text('Notifikasi')));
    await tester.pumpAndSettle();
    final pendingRead = Completer<void>();
    readReceipt = pendingRead;
    addTearDown(() {
      if (!pendingRead.isCompleted) pendingRead.complete();
      readReceipt = null;
    });
    await tester.tap(find.text('Sahabat Alumni Demo membalas percakapan Anda'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('post-detail-heading')), findsOneWidget);
    expect(readAt, isNull);
    final detail = find.ancestor(of: find.byKey(const ValueKey('post-detail-heading')), matching: find.byType(Scaffold)).first;
    final like = find.descendant(of: detail, matching: find.byTooltip('Suka'));
    expect(find.descendant(of: like, matching: find.byIcon(Icons.favorite_border)), findsOneWidget);
    await tester.tap(like);
    await tester.pumpAndSettle();
    expect(liked, isTrue);
    expect(find.descendant(of: like, matching: find.byIcon(Icons.favorite)), findsOneWidget);
    pendingRead.complete();
    await tester.pumpAndSettle();
    expect(readAt, isNotNull);

    final comment = find.descendant(
      of: detail, matching: find.text('Komentar pada notifikasi', findRichText: true),
    );
    expect(comment, findsOneWidget);
    expect(find.text('Sembunyikan komentar'), findsNothing);
    expect(find.descendant(of: detail, matching: find.text('POSTINGAN')), findsOneWidget);
    expect(find.descendant(of: detail, matching: find.text('Komentar (${comments.length})')), findsOneWidget);
    expect(find.byKey(const ValueKey('comment-bubble-$commentId')), findsOneWidget);

    final replyAction = find.descendant(of: detail, matching: find.byTooltip('Balas komentar'));
    expect(replyAction, findsOneWidget);
    await tester.ensureVisible(replyAction);
    await tester.tap(replyAction);
    await tester.pumpAndSettle();
    final editor = find.byKey(const ValueKey('reply-composer-input'));
    expect(find.text('KOMENTAR YANG DIBALAS'), findsOneWidget);
    expect(tester.widget<TextField>(editor).decoration?.hintText, 'Tulis balasan…');
    await tester.enterText(editor, 'Balasan uji');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reply-composer-submit')));
    await tester.pumpAndSettle();
    expect(comments.last['parent_id'], commentId);
    expect(find.text('Balasan uji', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('post-detail-heading')), findsOneWidget);

    tester.view.physicalSize = const Size(390, 760);
    await tester.pumpAndSettle();
    expect(nav, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Tutup detail postingan'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-detail-heading')), findsNothing);
    expect(find.text('Sahabat Alumni Demo membalas percakapan Anda'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('timeline reply closes composer and shows thread only in detail', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final before = List<Map<String, dynamic>>.from(comments);
    addTearDown(() { comments..clear()..addAll(before); });
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    final initialCount = comments.length;
    addTearDown(() { rejectComment = false; loseCommentResponse = false; });
    final reply = find.byTooltip('Balas postingan');
    await tester.ensureVisible(reply);
    await tester.tap(reply);
    await tester.pumpAndSettle();
    final composer = find.byKey(const ValueKey('reply-composer-input'));
    final send = find.byKey(const ValueKey('reply-composer-submit'));
    await tester.enterText(composer, 'Balasan dari timeline');
    await tester.pump();
    await pickComposerEmoji(tester, '😊');
    expect(tester.widget<TextField>(composer).controller?.text, 'Balasan dari timeline😊');
    rejectComment = true;
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(comments.length, initialCount);
    expect(find.text('Komentar gagal dikirim. Coba lagi.'), findsOneWidget);
    expect(tester.widget<TextField>(composer).controller?.text, 'Balasan dari timeline😊');
    rejectComment = false;
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(comments.length, initialCount + 1);
    expect(comments[1]['parent_id'], isNull);
    expect(comments.map((c) => c['id']).toSet().length, comments.length);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Balasan dari timeline😊', findRichText: true), findsNothing);
    expect(find.text('Lihat ${initialCount + 1} komentar'), findsNothing);
    final thread = find.text('Postingan dari skema lama', findRichText: true);
    await tester.ensureVisible(thread);
    await tester.tap(thread);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-detail-heading')), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byKey(const ValueKey('community-desktop-nav')), findsOneWidget);
    expect(find.byKey(const ValueKey('community-desktop-discovery')), findsOneWidget);
    expect(find.text('Balasan dari timeline😊', findRichText: true), findsOneWidget);
    final inline = find.byKey(const ValueKey('reply-inline-input'));
    await tester.enterText(inline, 'Balasan langsung di detail');
    await tester.pump();
    await pickComposerEmoji(tester, '👍');
    expect(tester.widget<TextField>(inline).controller?.text, 'Balasan langsung di detail👍');
    final inlineSend = find.byKey(const ValueKey('reply-inline-submit'));
    loseCommentResponse = true;
    await tester.tap(inlineSend);
    await tester.pumpAndSettle();
    expect(comments.length, initialCount + 2);
    expect(tester.widget<TextField>(inline).controller?.text, 'Balasan langsung di detail👍');
    await tester.tap(inlineSend);
    await tester.pumpAndSettle();
    expect(comments.length, initialCount + 2);
    expect(find.text('Balasan langsung di detail👍', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('post-detail-heading')), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);

    final center = find.byKey(const ValueKey('community-desktop-content'));
    Finder inCenter(String label) => find.descendant(of: center, matching: find.text(label, findRichText: true));
    final authorLink = inCenter('Sahabat Alumni Demo').first;
    // Emoji selection focuses the editor and may scroll the thread. Allow
    // scroll-to-visible layout to finish before pressing the author's name.
    await tester.ensureVisible(authorLink);
    await tester.pumpAndSettle();
    expect(authorLink.hitTestable(), findsOneWidget);
    await tester.tap(authorLink);
    await tester.pumpAndSettle();
    expect(inCenter('Profil alumni'), findsOneWidget);
    await tester.ensureVisible(inCenter('Postingan dari skema lama'));
    await tester.tap(inCenter('Postingan dari skema lama'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-detail-heading')), findsOneWidget);
    await tester.tap(find.byTooltip('Tutup detail postingan'));
    await tester.pumpAndSettle();
    expect(inCenter('Profil alumni'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(inCenter('Postingan dari skema lama'), findsOneWidget);
    expect(find.byKey(const ValueKey('post-detail-heading')), findsOneWidget);

    tester.view.physicalSize = const Size(390, 760);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('community-desktop-nav')), findsNothing);
    expect(find.byKey(const ValueKey('post-detail-heading')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Tutup detail postingan'));
    await tester.pumpAndSettle();
    expect(find.text('Balasan dari timeline😊', findRichText: true), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('super admin media override requires a reason and refreshes the media controls', (tester) async {
    mediaOverride = null;
    addTearDown(() => mediaOverride = null);
    await tester.pumpWidget(const MaterialApp(home: FamAdminPage.quotaOnly(sid: schoolId)));
    await tester.pumpAndSettle();
    expect(find.text('Atur pembatasan media'), findsNothing);
    expect(find.text('Hanya Super Admin yang dapat mengubah pembatasan media.'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: FamAdminPage.quotaOnly(sid: schoolId, canEditQuota: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Atur pembatasan media'));
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Terapkan');
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Batasi unggah foto').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Alasan perubahan'), 'Uji pembatasan media');
    await tester.pump();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(mediaOverride, {
      'sid': schoolId,
      'requested_mode': 3,
      'reason': 'Uji pembatasan media',
    });
    expect(find.textContaining('Unggah foto: Dibatasi'), findsOneWidget);
    expect(find.textContaining('Pembatasan komunitas: Hemat'), findsOneWidget);
  });

  testWidgets('failed role lookup can be retried to restore Super Admin Center', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    managementRoleOverride = 'super_admin';
    managementRoleFailures = 3;
    addTearDown(() {
      managementRoleOverride = null;
      managementRoleFailures = 0;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 850);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
    expect(managementRoleFailures, 0);
    await tester.tap(find.byTooltip('Menu FAM'));
    await tester.pumpAndSettle();
    expect(find.text('Super Admin Center'), findsNothing);
    final retry = find.text('Periksa ulang jabatan');
    expect(retry, findsOneWidget);
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu FAM'));
    await tester.pumpAndSettle();
    final center = find.text('Super Admin Center');
    expect(center, findsOneWidget);
    await tester.ensureVisible(center);
    await tester.tap(center);
    await tester.pumpAndSettle();
    expect(find.text('Super Admin Center'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('registration inbox opens authorized member review and marks read', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true;
    showRegistrationFixture = true;
    registrationReadAt = null;
    managementRoleOverride = 'admin';
    addTearDown(() {
      visibility.updateInterval = interval;
      modern = false;
      showRegistrationFixture = false;
      registrationReadAt = null;
      managementRoleOverride = null;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 850);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notifikasi').first);
    await tester.pumpAndSettle();
    final alert = find.text('Pendaftaran anggota baru');
    expect(alert, findsOneWidget);
    await tester.tap(alert);
    await tester.pumpAndSettle();
    expect(registrationReadAt, isNotNull);
    expect(find.text('Pendaftaran anggota'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('admin statistic cards navigate directly with scoped data and fresh authorization', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true;
    managementRoleOverride = 'super_admin';
    addTearDown(() {
      visibility.updateInterval = interval;
      modern = false;
      managementRoleOverride = null;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 850);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu FAM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Super Admin Center'));
    await tester.pumpAndSettle();
    final centerResolved = find.byKey(const ValueKey('center-my_resolved_7d'));
    await tester.scrollUntilVisible(centerResolved, 150, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(centerResolved);
    await tester.pumpAndSettle();
    expect(centerResolved.hitTestable(), findsOneWidget);
    await tester.tap(centerResolved);
    await tester.pumpAndSettle();
    expect(find.text('Laporan saya selesai'), findsOneWidget);
    expect(find.text('Laporan selesai uji'), findsOneWidget);
    expect(requests.any((uri) => uri.path == '/rest/v1/rpc/fam_my_resolved_reports'), isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final administration = find.text('Administrasi komunitas');
    await tester.scrollUntilVisible(administration, 180, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(administration);
    await tester.pumpAndSettle();
    expect(administration.hitTestable(), findsOneWidget);
    await tester.tap(administration);
    await tester.pumpAndSettle();
    expect(find.text('Admin FAM'), findsOneWidget);

    Future<void> tapStat(String field) async {
      final scroll = find.byType(Scrollable).first;
      tester.state<ScrollableState>(scroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      final card = find.byKey(ValueKey('admin-$field'));
      await tester.scrollUntilVisible(card, 180, scrollable: scroll);
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      expect(card.hitTestable(), findsOneWidget);
      await tester.tap(card);
      await tester.pumpAndSettle();
    }
    Future<void> closeDetail() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Admin FAM'), findsOneWidget);
    }

    await tapStat('approved');
    expect(find.text('Direktori alumni'), findsOneWidget);
    expect(find.text('Sahabat Alumni Demo'), findsOneWidget);
    expect(requests.any((uri) => uri.path == '/rest/v1/memberships' &&
      uri.queryParameters['school_id'] == 'eq.$schoolId' && uri.queryParameters['status'] == 'eq.approved'), isTrue);
    await closeDetail();
    await tapStat('posts_7d');
    expect(find.text('Postingan 7 hari terakhir'), findsOneWidget);
    expect(find.text('Mari berbagi kabar dan peluang usaha antaralumni.'), findsOneWidget);
    expect(requests.any((uri) => uri.path == '/rest/v1/posts' &&
      uri.queryParameters['school_id'] == 'eq.$schoolId' &&
      (uri.queryParametersAll['created_at'] ?? []).any((value) => value.startsWith('gte.')) &&
      (uri.queryParametersAll['created_at'] ?? []).any((value) => value.startsWith('lte.'))), isTrue);
    await closeDetail();
    await tapStat('comments_7d');
    expect(find.text('Komentar 7 hari terakhir'), findsOneWidget);
    expect(find.text('Komentar pada notifikasi'), findsOneWidget);
    expect(requests.any((uri) => uri.path == '/rest/v1/post_comments' &&
      uri.queryParameters['posts.school_id'] == 'eq.$schoolId' &&
      (uri.queryParametersAll['created_at'] ?? []).any((value) => value.startsWith('gte.'))), isTrue);
    await closeDetail();
    await tapStat('open_reports');
    expect(find.text('Tidak ada laporan terbuka.'), findsOneWidget);
    await closeDetail();
    await tapStat('announcements');
    expect(find.text('Pengumuman'), findsOneWidget);
    await closeDetail();
    await tapStat('upcoming_events');
    expect(find.text('Agenda alumni'), findsOneWidget);
    expect(find.text('Silaturahmi uji'), findsOneWidget);
    await closeDetail();
    await tapStat('pending');
    expect(find.text('Pendaftaran anggota').hitTestable(), findsOneWidget);

    managementRoleOverride = 'member';
    await tapStat('approved');
    expect(find.text('Direktori alumni'), findsNothing);
    expect(find.text('Hak akses pengelolaan belum dapat diverifikasi.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('desktop community pages keep both sidebars and show another alumni’s posts', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    modern = true;
    addTearDown(() => modern = false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();

    final navigation = find.byKey(const ValueKey('community-desktop-nav'));
    final content = find.byKey(const ValueKey('community-desktop-content'));
    final discovery = find.byKey(const ValueKey('community-desktop-discovery'));
    Finder inContent(String text) => find.descendant(of: content, matching: find.text(text));
    Future<void> navigate(String label) async {
      var link = find.descendant(of: navigation, matching: find.text(label));
      if (link.evaluate().isEmpty) {
        await tester.tap(find.descendant(of: navigation, matching: find.text('Lainnya')));
        await tester.pumpAndSettle();
        link = find.text(label);
      }
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
    }
    void expectThreeColumns() {
      expect(navigation, findsOneWidget);
      expect(content, findsOneWidget);
      expect(discovery, findsOneWidget);
      expect(tester.getRect(navigation).right, lessThan(tester.getRect(content).left));
      expect(tester.getRect(content).right, lessThan(tester.getRect(discovery).left));
    }

    expectThreeColumns();
    await navigate('Konsul');
    expectThreeColumns();
    await tester.tap(inContent('Konsul Jepara'));
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Sahabat Alumni Demo'), findsOneWidget);
    await tester.tap(inContent('Sahabat Alumni Demo'));
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Profil alumni'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Konsul Jepara'), findsOneWidget);
    expect(inContent('Sahabat Alumni Demo'), findsOneWidget);
    await tester.tap(find.byTooltip('Daftar Konsul'));
    await tester.pumpAndSettle();
    expect(inContent('Konsul Jepara'), findsOneWidget);

    await navigate('Alumni');
    await tester.tap(inContent('Sahabat Alumni Demo'));
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Profil alumni'), findsOneWidget);
    expect(inContent('Mari berbagi kabar dan peluang usaha antaralumni.'), findsOneWidget);
    expect(find.text('alumni@example.invalid'), findsNothing);
    expect(requests.any((uri) => uri.path == '/rest/v1/posts' &&
        uri.queryParameters['author_id'] == 'eq.$authorId' &&
        uri.queryParameters['school_id'] == 'eq.$schoolId' &&
        uri.queryParameters['is_repost'] == 'eq.false'), isTrue);

    tester.view.physicalSize = const Size(390, 760);
    await tester.pumpAndSettle();
    expect(navigation, findsNothing);
    expect(find.text('Mari berbagi kabar dan peluang usaha antaralumni.'), findsOneWidget);
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    expectThreeColumns();

    await navigate('Pengumuman');
    expectThreeColumns();
    expect(inContent('Belum ada pengumuman resmi.'), findsOneWidget);
    await navigate('Agenda alumni');
    expectThreeColumns();
    expect(inContent('Silaturahmi uji'), findsOneWidget);
    expect(inContent('Pukul 16.00–18.00'), findsOneWidget);
    expect(inContent('Jepara'), findsOneWidget);
    expect(inContent('Edit'), findsOneWidget);
    await tester.tap(inContent('Riwayat'));
    await tester.pumpAndSettle();
    expect(inContent('Belum ada kegiatan yang selesai.'), findsOneWidget);
    expect(inContent('Silaturahmi uji'), findsNothing);
    await tester.tap(inContent('Mendatang'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 760);
    await tester.pumpAndSettle();
    expect(find.text('Silaturahmi uji'), findsOneWidget);
    expect(find.text('Pukul 16.00–18.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    await navigate('Admin Center');
    expectThreeColumns();
    expect(inContent('Alumni terverifikasi'), findsOneWidget);
    final moderationMenu = inContent('Moderasi dan laporan');
    final managementScroll = find.descendant(of: content, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(moderationMenu, 200, scrollable: managementScroll);
    await tester.pumpAndSettle();
    await tester.ensureVisible(moderationMenu);
    await tester.pumpAndSettle();
    expect(moderationMenu.hitTestable(), findsOneWidget);
    await tester.tap(moderationMenu);
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Tidak ada laporan terbuka.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expectThreeColumns();
    expect(inContent('Pusat Pengelolaan FAM'), findsOneWidget);
    final returnedScroll = find.descendant(of: content, matching: find.byType(Scrollable)).first;
    // The dashboard retains its scroll position when returning from reports.
    tester.state<ScrollableState>(returnedScroll).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(inContent('Ringkasan komunitas'), findsOneWidget);
    expect(inContent('Alumni terverifikasi'), findsOneWidget);
    await navigate('Beranda');
    expectThreeColumns();
    expect(find.text('Ringkasan komunitas'), findsNothing);
    await navigate('Konsul');
    await tester.tap(inContent('Konsul Jepara'));
    await tester.pumpAndSettle();
    expect(inContent('Sahabat Alumni Demo'), findsOneWidget);
    await tester.runAsync(() => db.auth.signOut(scope: SignOutScope.local).timeout(const Duration(seconds: 10)));
    await tester.pumpAndSettle();
    expect(find.text('Konsul Jepara'), findsNothing);
    expect(find.text('Sahabat Alumni Demo'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('own profile pins replaces and unpins using scoped RPC', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    modern = true;
    pinFixture = true;
    const ownId = '30000000-0000-4000-8000-000000000009';
    const secondId = '30000000-0000-4000-8000-000000000010';
    newPhotoPosts.add({'id': ownId, 'author_id': userId, 'school_id': schoolId,
      'body': 'Postingan pin uji', 'created_at': DateTime.now().toUtc().toIso8601String(),
      'is_repost': false, 'photo_attached': false});
    newPhotoPosts.add({'id': secondId, 'author_id': userId, 'school_id': schoolId,
      'body': '[UMKM FAM] Dagangan pin uji', 'created_at': DateTime.now().toUtc().toIso8601String(),
      'is_repost': false, 'photo_attached': false});
    addTearDown(() {
      modern = false; pinFixture = false; fixturePinId = null;
      pinWrites.clear(); newPhotoPosts.clear();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    Future<void> selectPin(String id, String action) async {
      final text = id == ownId ? 'Postingan pin uji' : '[UMKM FAM] Dagangan pin uji';
      final row = find.ancestor(of: find.text(text), matching: find.byKey(ValueKey(id))).first;
      if (row.evaluate().isEmpty) await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
      final menu = find.descendant(of: row, matching: find.byTooltip('Opsi sematkan postingan'));
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }
    await selectPin(ownId, 'Sematkan ke profil');
    expect(pinWrites, [ownId]);
    await selectPin(secondId, 'Sematkan ke profil');
    expect(pinWrites, [ownId, secondId]);
    if (find.text('Disematkan').evaluate().isEmpty) await tester.scrollUntilVisible(find.text('Disematkan'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Disematkan'), findsOneWidget);
    expect(requests.any((uri) => uri.path == '/rest/v1/posts' &&
      uri.queryParameters['id'] == 'eq.$secondId'), isTrue);
    expect(requests.any((uri) => uri.path == '/rest/v1/posts' &&
      uri.queryParameters['id'] == 'neq.$secondId'), isTrue);
    final profileMenu = find.byTooltip('Opsi sematkan postingan').first;
    await tester.ensureVisible(profileMenu);
    await tester.pumpAndSettle();
    await tester.tap(profileMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lepas sematan'));
    await tester.pumpAndSettle();
    expect(pinWrites, [ownId, secondId, null]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('visitor opens pinned UMKM detail and sees WhatsApp contact without management', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true; pinFixture = true; visitorPinFixture = true;
    addTearDown(() { visibility.updateInterval = interval; modern = false; pinFixture = false; visitorPinFixture = false; });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alumni').first);
    await tester.pumpAndSettle();
    final profile = find.text('Sahabat Alumni Demo').first;
    await tester.ensureVisible(profile);
    await tester.tap(profile);
    await tester.pumpAndSettle();
    final action = find.text('Lihat dagangan');
    if (action.evaluate().isEmpty) await tester.scrollUntilVisible(action, 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Disematkan'), findsOneWidget);
    expect(find.byTooltip('Opsi sematkan postingan'), findsNothing);
    expect(action, findsOneWidget);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-detail-heading')), findsOneWidget);
    expect(find.byKey(const ValueKey('fam-promotion-card')), findsOneWidget);
    expect(find.text('Kopi uji'), findsOneWidget);
    expect(find.byKey(const ValueKey('fam-promotion-price')), findsOneWidget);
    expect(find.textContaining('https://wa.me/628111111111'), findsNothing);
    expect(find.text('Hubungi via WhatsApp'), findsOneWidget);
    expect(requests.any((u) => u.path == '/rest/v1/posts' && u.queryParameters['id'] == 'eq.$postId' && u.queryParameters['school_id'] == 'eq.$schoolId'), isTrue);
    expect(pinWrites, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('profile owner can preview and replace their private banner', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    final oldPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _FlyerPicker(bannerImage);
    addTearDown(() {
      ImagePickerPlatform.instance = oldPicker;
      bannerUploads.clear();
    });
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    final bannerButton = find.byTooltip('Ganti banner');
    await tester.tap(bannerButton);
    await tester.pumpAndSettle();
    expect(find.text('Pratinjau banner'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan banner'));
    await tester.pumpAndSettle();
    expect(bannerUploads, hasLength(1));
    expect(bannerUploads.single.headers['x-upsert'], 'true');
    expect(find.bySemanticsLabel('Banner profil'), findsOneWidget);
    await tester.tap(bannerButton);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Batal'));
    await tester.pumpAndSettle();
    expect(bannerUploads, hasLength(1));
    expect(find.bySemanticsLabel('Banner profil'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final (community, media, manual) in [(0, 0, false), (1, 0, false), (1, 2, false), (2, 0, false), (2, 2, false), (3, 0, false), (0, 3, false), (0, 4, true)]) {
    testWidgets('quota $community and media $media: photos ${manual ? 'wait for a tap when reads are blocked' : 'stay automatic while reads are permitted'} without a banner', (tester) async {
      final visibility = VisibilityDetectorController.instance;
      final interval = visibility.updateInterval;
      visibility.updateInterval = Duration.zero;
      addTearDown(() => visibility.updateInterval = interval);
      modern = true;
      communityQuota = community;
      mediaQuota = media;
      newPhotoPosts.add({
        'id': '30000000-0000-4000-8000-000000000009', 'school_id': schoolId, 'author_id': authorId,
        'body': 'Foto kuota', 'created_at': DateTime.now().toUtc().toIso8601String(), 'photo_attached': true,
      });
      addTearDown(() { modern = false; communityQuota = 0; mediaQuota = 0; newPhotoPosts.clear(); PostPhotoClient.clearCache(); });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await http.runWithClient(() async {
        await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
        await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
        await tester.pumpAndSettle();
        expect(tester.widget<PostPhoto>(find.byType(PostPhoto)).manual, manual);
        expect(find.textContaining('Proteksi kuota'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }, () => MockClient((request) async => http.Response.bytes(bannerImage, 200, request: request)));
    }, skip: !PostPhotoClient.enabled);
  }

  testWidgets('desktop and mobile publish flyers and retry R2 without duplicating posts', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = interval);
    modern = true;
    addTearDown(() { modern = false; newPhotoPosts.clear(); });
    final oldPicker = ImagePickerPlatform.instance;
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAB4AAAAUCAIAAAAVyRqTAAAAIklEQVR4nGMU8zVgoA1gopG5o0aPGj1q9KjRo0aPGk1TowGpXAC7GckZogAAAABJRU5ErkJggg==',
    );
    ImagePickerPlatform.instance = _FlyerPicker(bytes);
    addTearDown(() => ImagePickerPlatform.instance = oldPicker);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final uploads = <Uri>[];

    await http.runWithClient(() async {
      await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
      await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
      await tester.pumpAndSettle();
      final navigation = find.byKey(const ValueKey('community-desktop-nav'));
      final compose = find.descendant(of: navigation, matching: find.text('Posting'));
      await tester.ensureVisible(compose);
      await tester.tap(compose);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tambahkan foto'));
      await tester.pumpAndSettle();

      final dialog = find.byType(Dialog);
      final publish = find.descendant(of: dialog, matching: find.widgetWithText(FilledButton, 'Posting'));
      expect(find.text('flyer.png'), findsOneWidget);
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(newPhotoPosts.single['body'], 'Foto');
      expect(newPhotoPosts.single['photo_attached'], false);
      expect(find.textContaining('Postingan tersimpan.'), findsOneWidget);
      final retry = find.widgetWithText(FilledButton, 'Coba unggah lagi');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(newPhotoPosts.single['photo_attached'], true);
      expect(uploads, hasLength(2));
      expect(uploads.first, uploads.last);
      expect(find.byType(PostPhoto), findsOneWidget);

      tester.view.physicalSize = const Size(390, 760);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mobile-post-fab')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mobile-post-composer')), findsOneWidget);
      final inlineCaption = find.byKey(const ValueKey('post-composer-input'));
      await tester.enterText(inlineCaption, 'Flyer reuni');
      await tester.tap(find.byTooltip('Tambahkan foto'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: dialog, matching: find.text('Flyer reuni')), findsOneWidget);
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(newPhotoPosts, hasLength(2));
      expect(newPhotoPosts.last['body'], 'Flyer reuni');
      expect(newPhotoPosts.last['photo_attached'], true);
      expect(uploads, hasLength(3));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }, () => MockClient((request) async {
      if (request.method == 'GET') return http.Response.bytes(bytes, 200, request: request);
      expect(request.method, 'PUT');
      expect(request.headers['content-type'], 'image/png');
      expect(request.headers['authorization'], startsWith('Bearer '));
      expect(request.bodyBytes, bytes);
      uploads.add(request.url);
      if (uploads.length == 1) return http.Response('', 503, request: request);
      final id = request.url.pathSegments.last;
      newPhotoPosts.singleWhere((row) => row['id'] == id)['photo_attached'] = true;
      return http.Response('', 201, request: request);
    }));
  }, skip: !PostPhotoClient.enabled);

  testWidgets('X-style reply composer attaches an image and emoji, retries without duplication', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    final before = List<Map<String,dynamic>>.from(comments);
    final oldPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _FlyerPicker(bannerImage);
    modern = true;
    addTearDown(() {
      visibility.updateInterval = interval;
      comments..clear()..addAll(before);
      ImagePickerPlatform.instance = oldPicker;
      modern = false;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final uploads = <Uri>[];
    await http.runWithClient(() async {
      await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
      await tester.pumpWidget(const MaterialApp(home: OnlineHome()));
      await tester.pumpAndSettle();
      final reply = find.byTooltip('Balas postingan');
      await tester.ensureVisible(reply);
      await tester.tap(reply);
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      final composer = find.byKey(const ValueKey('reply-composer-input'));
      final send = find.byKey(const ValueKey('reply-composer-submit'));
      expect(dialog, findsOneWidget);
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      expect(tester.getTopLeft(send).dy, lessThan(tester.getTopLeft(composer).dy));
      await tester.enterText(composer, 'Foto reuni');
      await pickComposerEmoji(tester, '😊');
      await tester.tap(find.byTooltip('Tambahkan gambar'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hapus gambar'), findsOneWidget);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(comments.length, before.length + 1);
      expect(find.textContaining('Gambar belum terkirim'), findsOneWidget);
      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();
      expect(find.text('Tutup tanpa gambar'), findsOneWidget);
      await tester.tap(find.text('Kembali'));
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(comments.length, before.length + 1);
      expect(comments[1]['body'], 'Foto reuni😊');
      expect(comments[1]['photo_attached'], true);
      expect(uploads, hasLength(2));
      expect(uploads.first, uploads.last);
      expect(dialog, findsNothing);
      await tester.tap(reply);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tambahkan gambar'));
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(comments.length, before.length + 2);
      expect(comments[1]['body'], '📷 Foto belum tersedia');
      expect(comments[1]['photo_attached'], isNot(true));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Tutup tanpa gambar'), findsOneWidget);
      await tester.tap(find.text('Tutup tanpa gambar'));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }, () => MockClient((request) async {
      expect(request.url.path, startsWith('/media/comment-photos/'));
      if (request.method == 'GET') return http.Response.bytes(bannerImage, 200, request: request);
      expect(request.method, 'PUT');
      expect(request.bodyBytes, bannerImage);
      expect(request.headers['authorization'], startsWith('Bearer '));
      uploads.add(request.url);
      if (uploads.length == 1 || uploads.length == 3) return http.Response('', 503, request: request);
      comments.singleWhere((row) => row['id'] == request.url.pathSegments.last)['photo_attached'] = true;
      return http.Response('', 201, request: request);
    }));
  }, skip: !PostPhotoClient.enabled);

  testWidgets('mobile floating composer preserves draft and posts only on explicit submit', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true;
    addTearDown(() { visibility.updateInterval = interval; modern = false; });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();
    final fab = find.byKey(const ValueKey('mobile-post-fab'));
    await tester.tap(fab);
    await tester.pumpAndSettle();
    final editor = find.byKey(const ValueKey('post-composer-input'));
    final submit = find.byKey(const ValueKey('post-composer-submit'));
    expect(find.byKey(const ValueKey('mobile-post-composer')), findsOneWidget);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    final audience = find.byKey(const ValueKey('post-composer-audience'));
    expect(find.descendant(of: audience, matching: find.text('Khusus FAM')), findsOneWidget);
    final audienceSheet = find.byKey(const ValueKey('post-audience-sheet'));
    final privateOption = find.byKey(const ValueKey('post-visibility-false'));
    final publicOption = find.byKey(const ValueKey('post-visibility-true'));
    await tester.tap(audience);
    await tester.pumpAndSettle();
    expect(audienceSheet, findsOneWidget);
    expect(find.text('Pilih audiens'), findsWidgets);
    expect(find.descendant(of: privateOption, matching: find.byIcon(Icons.check_circle)), findsOneWidget);
    expect(find.descendant(of: publicOption, matching: find.byIcon(Icons.radio_button_unchecked)), findsOneWidget);
    expect(find.text('Hanya anggota FAM yang dapat melihat.'), findsOneWidget);
    expect(find.text('Siapa saja, termasuk bukan anggota FAM.'), findsOneWidget);
    await tester.tap(find.byTooltip('Tutup pilihan audiens'));
    await tester.pumpAndSettle();
    expect(audienceSheet, findsNothing);
    expect(find.descendant(of: audience, matching: find.text('Khusus FAM')), findsOneWidget);

    await tester.tap(audience);
    await tester.pumpAndSettle();
    await tester.tap(publicOption);
    await tester.pumpAndSettle();
    expect(find.text('Jadikan postingan publik?'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: audience, matching: find.text('Khusus FAM')), findsOneWidget);

    await tester.tap(audience);
    await tester.pumpAndSettle();
    await tester.tap(publicOption);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jadikan publik'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: audience, matching: find.text('Publik')), findsOneWidget);
    expect(find.text('Postingan publik'), findsOneWidget);
    await tester.tap(audience);
    await tester.pumpAndSettle();
    expect(find.descendant(of: publicOption, matching: find.byIcon(Icons.check_circle)), findsOneWidget);
    await tester.tap(privateOption);
    await tester.pumpAndSettle();
    expect(find.descendant(of: audience, matching: find.text('Khusus FAM')), findsOneWidget);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    expect(tester.takeException(), isNull);
    await tester.enterText(editor, 'Draf layar penuh');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    expect(tester.getTopLeft(submit).dy, lessThan(tester.getTopLeft(editor).dy));
    final toolbar = find.byKey(const ValueKey('post-composer-toolbar'));
    expect(tester.getTopLeft(toolbar).dy, greaterThan(tester.getTopLeft(editor).dy));
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(toolbar).dy, lessThanOrEqualTo(430.5));
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await pickComposerEmoji(tester, '😊');
    expect(tester.widget<TextField>(editor).controller?.text, 'Draf layar penuh😊');
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    await tester.tap(find.byTooltip('Jualan / Promosi usaha'));
    await tester.pumpAndSettle();
    expect(find.text('Nama produk / jasa'), findsOneWidget);
    await tester.tap(find.byTooltip('Jualan / Promosi usaha'));
    await tester.pumpAndSettle();
    expect(find.text('Nama produk / jasa'), findsNothing);
    expect(find.descendant(of: audience, matching: find.text('Khusus FAM')), findsOneWidget);
    await tester.tap(find.text('Draf'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-resume-post-draft')), findsOneWidget);
    await tester.tap(fab);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(editor).controller?.text, 'Draf layar penuh😊');
    await tester.enterText(editor, '');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tutup'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-post-composer')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('first contribution requires current explicit terms receipt and visitor can report a profile', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true;
    termsAccepted = false;
    newPhotoPosts.clear();
    profileReportWrites.clear();
    addTearDown(() { visibility.updateInterval = interval; modern = false; termsAccepted = true; profileReportWrites.clear(); newPhotoPosts.clear(); });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-post-fab')));
    await tester.pumpAndSettle();
    final editor = find.byKey(const ValueKey('post-composer-input'));
    await tester.enterText(editor, 'Kontribusi persetujuan uji');
    await tester.pumpAndSettle();
    final send = find.widgetWithText(FilledButton, 'Posting').first;
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Ketentuan & pedoman komunitas'), findsOneWidget);
    expect(newPhotoPosts, isEmpty);
    await tester.tap(find.text('Nanti'));
    await tester.pumpAndSettle();
    expect(termsAccepted, isFalse);
    expect(newPhotoPosts, isEmpty);
    await tester.tap(send);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saya setuju'));
    await tester.pumpAndSettle();
    expect(termsAccepted, isTrue);
    expect(newPhotoPosts.single['body'], 'Kontribusi persetujuan uji');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();
    final visitor = find.text('Sahabat Alumni Demo').first;
    await tester.ensureVisible(visitor);
    await tester.tap(visitor);
    await tester.pumpAndSettle();
    final report = find.text('Laporkan profil');
    await tester.ensureVisible(report);
    await tester.tap(report);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Alasan laporan'), 'Alasan laporan sintetis');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Kirim'));
    await tester.pumpAndSettle();
    expect(profileReportWrites.single, {'sid': schoolId, 'target': authorId, 'why': 'Alasan laporan sintetis'});
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('private text inbox sends after terms, reads, reports and clears on logout', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true;
    termsAccepted = false;
    dmMessages
      ..clear()
      ..add({'id': 99, 'sender_id': authorId, 'body': 'Pesan pribadi sintetis', 'created_at':'2026-12-26T12:00:00Z'});
    dmUnread = 1;
    dmSends.clear();
    dmReports.clear();
    addTearDown(() {
      visibility.updateInterval = interval; modern = false; termsAccepted = true;
      dmMessages.clear(); dmSends.clear(); dmReports.clear(); dmUnread = 0;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();
    final visitor = find.text('Sahabat Alumni Demo').first;
    await tester.ensureVisible(visitor);
    await tester.tap(visitor);
    await tester.pumpAndSettle();
    final messageButton = find.text('Pesan');
    await tester.ensureVisible(messageButton);
    await tester.tap(messageButton);
    await tester.pumpAndSettle();
    expect(find.text('Pesan pribadi sintetis'), findsOneWidget);
    expect(dmUnread, 0);
    expect(find.byIcon(Icons.attach_file), findsNothing);
    expect(find.byIcon(Icons.photo_camera), findsNothing);
    final editor = find.byKey(const ValueKey('inbox-message-editor'));
    await tester.enterText(editor, 'Assalamualaikum alumni');
    final controller = tester.widget<TextField>(editor).controller!;
    controller.selection = TextSelection(baseOffset: 'Assalamualaikum '.length, extentOffset: controller.text.length);
    await tester.pumpAndSettle();
    await pickComposerEmoji(tester, '😊');
    expect(controller.text, 'Assalamualaikum 😊');
    expect(controller.selection.baseOffset, controller.text.length);
    expect(dmSends, isEmpty);
    expect(find.byIcon(Icons.attach_file), findsNothing);
    expect(find.byIcon(Icons.photo_camera), findsNothing);
    await tester.tap(find.byTooltip('Kirim pesan'));
    await tester.pumpAndSettle();
    expect(find.text('Ketentuan & pedoman komunitas'), findsOneWidget);
    expect(dmSends, isEmpty);
    await tester.tap(find.text('Saya setuju'));
    await tester.pumpAndSettle();
    expect(dmSends.single, {'sid': schoolId, 'peer': authorId, 'message_text': 'Assalamualaikum 😊'});
    expect(find.text('Assalamualaikum 😊'), findsOneWidget);
    final mixedText = tester.widget<Text>(find.text('Assalamualaikum 😊'));
    expect(mixedText.style!.fontSize, 14);
    await tester.enterText(editor, '');
    await pickComposerEmoji(tester, '👍');
    await tester.tap(find.byTooltip('Kirim pesan'));
    await tester.pumpAndSettle();
    expect(dmSends.last, {'sid': schoolId, 'peer': authorId, 'message_text': '👍'});
    final emojiMark = find.text('👍');
    expect(emojiMark, findsOneWidget);
    expect(tester.widget<Text>(emojiMark).style!.fontSize, 44);
    final emojiBubble = find.ancestor(of: emojiMark, matching: find.byWidgetPredicate(
      (w) => w is Container && w.key is ValueKey && (w.key as ValueKey).value.toString().startsWith('inbox-bubble-')));
    expect(tester.widget<Container>(emojiBubble).decoration, isNull);

    expect(find.byIcon(Icons.outlined_flag), findsNothing);
    await tester.longPress(find.text('Pesan pribadi sintetis'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Alasan laporan'), 'Alasan sintetis');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kirim laporan'));
    await tester.pumpAndSettle();
    expect(dmReports.single, {'sid': schoolId, 'mid':99, 'why':'Alasan sintetis'});

    tester.view.physicalSize = const Size(1280,900);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('community-desktop-nav')), findsOneWidget);
    expect(find.text('Pesan pribadi sintetis'), findsOneWidget);
    await tester.tap(find.byTooltip('Daftar percakapan'));
    await tester.pumpAndSettle();
    expect(find.text('Pesan pribadi sintetis'), findsNothing);
    final central = find.byKey(const ValueKey('community-desktop-content'));
    await tester.tap(find.descendant(of: central, matching: find.text('Sahabat Alumni Demo')));
    await tester.pumpAndSettle();
    expect(find.text('Pesan pribadi sintetis'), findsOneWidget);
    await tester.runAsync(() => db.auth.signOut(scope: SignOutScope.local).timeout(const Duration(seconds: 10)));
    await tester.pumpAndSettle();
    expect(find.text('Pesan pribadi sintetis'), findsNothing);
    expect(find.text('Assalamualaikum 😊'), findsNothing);
    expect(find.byKey(const ValueKey('inbox-message-editor')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('mobile bottom navigation opens Inbox with scoped unread and keeps saved in menu', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true;
    dmUnread = 1;
    dmMessages
      ..clear()
      ..add({'id': 99, 'sender_id': authorId, 'body': 'Privat di dalam obrolan saja', 'created_at':'2026-12-26T12:00:00Z'});
    addTearDown(() {
      visibility.updateInterval = interval;
      modern = false; dmMessages.clear(); dmUnread = 0;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390,820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();

    NavigationBar nav() => tester.widget<NavigationBar>(find.byType(NavigationBar));
    NavigationDestination inbox() => nav().destinations.last as NavigationDestination;
    expect(nav().destinations.map((d) => (d as NavigationDestination).label).toList(),
      ['Beranda', 'Alumni', 'Profil', 'Notifikasi', 'Inbox']);
    expect(inbox().label, 'Inbox');
    final unread = inbox().icon as Badge;
    expect(unread.isLabelVisible, isTrue);
    expect((unread.label! as Text).data, '1');
    expect((unread.child! as Icon).icon, Icons.chat_bubble_outline_rounded);
    expect((inbox().selectedIcon as Badge).isLabelVisible, isTrue);
    expect(((inbox().selectedIcon as Badge).child! as Icon).icon, Icons.chat_bubble_rounded);
    final destinations = nav().destinations.cast<NavigationDestination>();
    expect((destinations[0].icon as Icon).icon, Icons.home_outlined);
    expect((destinations[0].selectedIcon as Icon).icon, Icons.home_rounded);
    expect((destinations[1].icon as Icon).icon, Icons.groups_outlined);
    expect((destinations[1].selectedIcon as Icon).icon, Icons.groups_rounded);
    expect((destinations[2].icon as Icon).icon, Icons.account_circle_outlined);
    expect((destinations[2].selectedIcon as Icon).icon, Icons.account_circle_rounded);
    expect(((destinations[3].icon as Badge).child! as Icon).icon, Icons.notifications_none_rounded);
    expect(((destinations[3].selectedIcon as Badge).child! as Icon).icon, Icons.notifications_rounded);
    final navTheme = Theme.of(tester.element(find.byType(NavigationBar))).navigationBarTheme;
    expect(navTheme.indicatorShape, isA<StadiumBorder>());
    expect(navTheme.iconTheme!.resolve({WidgetState.selected})!.color, FamUi.primary);
    expect(navTheme.iconTheme!.resolve({})!.color, FamUi.muted);
    expect(find.text('Privat di dalam obrolan saja'), findsNothing);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Alumni')));
    await tester.pumpAndSettle();
    expect(nav().selectedIndex, 1);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Inbox')));
    await tester.pumpAndSettle();
    expect(find.text('Inbox'), findsOneWidget);
    expect(find.text('Sahabat Alumni Demo'), findsOneWidget);
    expect(find.text('Privat di dalam obrolan saja'), findsNothing);

    await tester.tap(find.text('Sahabat Alumni Demo'));
    await tester.pumpAndSettle();
    expect(find.text('Privat di dalam obrolan saja'), findsOneWidget);
    expect(dmUnread, 0);
    await tester.tap(find.byTooltip('Daftar percakapan'));
    await tester.pumpAndSettle();
    expect(find.text('Privat di dalam obrolan saja'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(nav().selectedIndex, 1);
    expect((inbox().icon as Badge).isLabelVisible, isFalse);

    await tester.tap(find.byTooltip('Menu FAM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tersimpan'));
    await tester.pumpAndSettle();
    expect(find.text('Postingan tersimpan'), findsOneWidget);
    expect(nav().selectedIndex, 1); // Do not highlight Inbox while viewing saved.
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Beranda')));
    await tester.pumpAndSettle();
    expect(nav().selectedIndex, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('pending member has no bottom navigation or Inbox access', (tester) async {
    modern = true;
    pendingMember = true;
    addTearDown(() { modern = false; pendingMember = false; });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390,820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final before = requests.length;
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(), home: const OnlineHome()));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byKey(const ValueKey('mobile-inbox-destination')), findsNothing);
    await tester.tap(find.byTooltip('Menu FAM'));
    await tester.pumpAndSettle();
    expect(find.text('Inbox'), findsNothing);
    expect(requests.skip(before).any((uri) => uri.path.contains('/rpc/fam_dm_')), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('mobile profile discussion paginates inline and requires terms before sending', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true;
    termsAccepted = false;
    paginateProfileDiscussion = true;
    for (var i = 0; i < 32; i++) {
      comments.add({
        'id': '40000000-0000-4000-9000-${(1000 + i).toString().padLeft(12,'0')}',
        'author_id': authorId, 'post_id': postId,
        'body': 'Komentar paginasi ${i.toString().padLeft(2,'0')}',
        'created_at': DateTime.utc(2024, 1, 1).add(Duration(minutes: i)).toIso8601String(),
        'parent_id': null,
      });
    }
    const detachedId = '40000000-0000-4000-9000-000000002000';
    const oldestId = '40000000-0000-4000-9000-000000001000';
    comments.add({
      'id': detachedId, 'author_id': authorId, 'post_id': postId,
      'body': 'Komentar paginasi balasan terpisah',
      'created_at': DateTime.utc(2025, 1, 1).toIso8601String(),
      'parent_id': oldestId,
    });
    addTearDown(() {
      visibility.updateInterval = interval;
      modern = false; termsAccepted = true; paginateProfileDiscussion = false;
      comments.removeWhere((row) => row['body'].toString().startsWith('Komentar paginasi ') ||
          row['body'] == 'Komentar mobile setelah persetujuan🙏');
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360,800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');
    await tester.pumpWidget(MaterialApp(theme: famTheme(brightness: Brightness.dark), home: const OnlineHome()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alumni').first);
    await tester.pumpAndSettle();
    final visitor = find.text('Sahabat Alumni Demo').first;
    await tester.ensureVisible(visitor);
    await tester.tap(visitor);
    await tester.pumpAndSettle();
    final discussion = find.text('Lihat & tulis komentar');
    if (discussion.evaluate().isEmpty) {
      await tester.scrollUntilVisible(discussion, 200, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(discussion);
    await tester.pumpAndSettle();
    expect(discussion.hitTestable(), findsOneWidget);
    await tester.tap(discussion);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-detail-heading')), findsNothing);
    expect(find.byKey(const ValueKey('profile-comment-panel-$postId')), findsOneWidget);
    final visibleBubble = find.byKey(const ValueKey('comment-bubble-$commentId'));
    final bubbleColor = (tester.widget<Container>(visibleBubble).decoration as BoxDecoration).color!;
    final foreground = Theme.of(tester.element(visibleBubble)).colorScheme.onSurface;
    final luminances = [bubbleColor.computeLuminance(), foreground.computeLuminance()]..sort();
    final contrast = (luminances.last + .05) / (luminances.first + .05);
    expect(contrast, greaterThanOrEqualTo(4.5));
    expect(find.text('Komentar paginasi 00', findRichText: true), findsNothing);
    final detachedBubble = find.byKey(const ValueKey('comment-bubble-$detachedId'));
    expect(detachedBubble, findsOneWidget);
    expect(find.descendant(of: detachedBubble, matching: find.text('Balasan · komentar induk belum dimuat')), findsOneWidget);
    expect((tester.widget<Padding>(find.byKey(const ValueKey('comment-indent-$detachedId'))).padding as EdgeInsets).left,
      greaterThan(0));
    final more = find.text('Muat komentar berikutnya');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Komentar paginasi 00', findRichText: true), findsOneWidget);
    expect(more, findsNothing);
    final parent = find.byKey(const ValueKey('comment-$oldestId'));
    final revealReply = find.descendant(of: parent, matching: find.text('Lihat 1 balasan'));
    await tester.ensureVisible(revealReply);
    await tester.pumpAndSettle();
    await tester.tap(revealReply);
    await tester.pumpAndSettle();
    expect(find.descendant(of: detachedBubble, matching: find.text('Membalas Sahabat Alumni Demo')), findsOneWidget);
    expect(find.descendant(of: detachedBubble, matching: find.text('Balasan · komentar induk belum dimuat')), findsNothing);
    expect(tester.getTopLeft(detachedBubble).dx,
      greaterThan(tester.getTopLeft(find.byKey(const ValueKey('comment-bubble-$oldestId'))).dx));
    expect(requests.any((uri) => uri.path == '/rest/v1/post_comments' &&
        uri.queryParameters['post_id'] == 'eq.$postId' &&
        uri.queryParameters.containsKey('created_at')), isTrue);

    final editor = find.byKey(const ValueKey('reply-inline-input'));
    final send = find.byKey(const ValueKey('reply-inline-submit'));
    await tester.ensureVisible(editor);
    await tester.pumpAndSettle();
    await tester.enterText(editor, 'Komentar mobile setelah persetujuan');
    await tester.pump();
    await pickComposerEmoji(tester, '🙏');
    expect(tester.widget<TextField>(editor).controller?.text, 'Komentar mobile setelah persetujuan🙏');
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Ketentuan & pedoman komunitas'), findsOneWidget);
    expect(comments.any((row) => row['body'] == 'Komentar mobile setelah persetujuan🙏'), isFalse);
    await tester.tap(find.text('Saya setuju'));
    await tester.pumpAndSettle();
    expect(termsAccepted, isTrue);
    expect(comments.any((row) => row['body'] == 'Komentar mobile setelah persetujuan🙏' &&
      row['post_id'] == postId && row['parent_id'] == null), isTrue);
    expect(find.text('Profil alumni'), findsOneWidget);
    expect(find.byKey(const ValueKey('post-detail-heading')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });


  testWidgets('enlarged FAMEDIA home mark preserves header actions at 320px in light and dark', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    final interval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    modern = true;
    addTearDown(() { modern = false; visibility.updateInterval = interval; });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320,900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await db.auth.signInWithPassword(email: 'alumni@example.invalid', password: 'password fixture');

    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(MaterialApp(theme: famTheme(brightness: brightness),
        home: OnlineHome(onToggleTheme: () {})));
      await tester.pumpAndSettle();
      final logo = find.byKey(const ValueKey('mobile-fam-logo'));
      expect(tester.getSize(logo), const Size(52,52));
      final image = find.descendant(of: logo, matching: find.byType(Image));
      expect(tester.widget<Image>(image).fit, BoxFit.contain);
      expect(tester.widget<Image>(image).semanticLabel, 'Logo FAMEDIA');
      final search = find.byTooltip('Cari alumni atau postingan');
      final menu = find.byTooltip('Menu FAM');
      expect(search.hitTestable(), findsOneWidget);
      expect(menu.hitTestable(), findsOneWidget);
      expect(tester.getRect(logo).overlaps(tester.getRect(search)), isFalse);
      expect(tester.getRect(logo).overlaps(tester.getRect(menu)), isFalse);
      expect(tester.takeException(), isNull);
    }
    tester.view.physicalSize = const Size(1280,900);
    await tester.pumpAndSettle();
    final desktopLogo = find.byKey(const ValueKey('desktop-fam-logo'));
    expect(tester.getSize(desktopLogo), const Size(48,48));
    expect(tester.widget<Image>(find.descendant(of: desktopLogo, matching: find.byType(Image))).fit, BoxFit.contain);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  // Listing screenshots render the actual current application against the
  // existing synthetic HTTP fixtures. This branch never uses live alumni data.
  testWidgets('FAALUJA listing screenshot fixtures', (tester) async {
    final visibility = VisibilityDetectorController.instance;
    visibility.updateInterval = Duration.zero;
    modern = true;
    dmUnread = 1;
    dmMessages..clear()..add({
      'id': 99, 'sender_id': authorId,
      'body': 'Assalamualaikum, semoga silaturahmi tetap terjaga.',
      'created_at': '2026-12-30T10:00:00Z',
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      // Load the same bundled Material icons and theme fonts used by the real
      // application. Plain widget tests otherwise display box-shaped test glyphs.
      final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
      for (final item in manifest) {
        final loader = FontLoader(item['family'] as String);
        for (final asset in item['fonts'] as List) {
          loader.addFont(rootBundle.load(asset['asset'] as String));
        }
        await loader.load();
      }
      final fontDir = Directory(Platform.environment['FAM_MATERIAL_FONTS']!);
      final robotoFiles = fontDir.listSync().whereType<File>().where(
        (f) => f.path.split('/').last.startsWith('Roboto') && f.path.endsWith('.ttf'),
      ).toList();
      final fallback = File(Platform.environment['FAM_LISTING_FONT']!);
      final fontFiles = robotoFiles.isEmpty ? [fallback] : robotoFiles;
      for (final family in ['Roboto', 'Ahem']) {
        final loader = FontLoader(family);
        for (final f in fontFiles) {
          loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        }
        await loader.load();
      }
    });
    final rootKey = GlobalKey();
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(RepaintBoundary(
      key: rootKey,
      child: AlumniConnectApp(prefs: prefs),
    ));
    await tester.pumpAndSettle();
    Future<void> capture(String name) async {
      expect(tester.takeException(), isNull);
      final boundary = rootKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 3);
        expect(image.width, 1080);
        expect(image.height, 1920);
        final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        File('listing-screens/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        image.dispose();
      });
    }
    expect(find.text('Masuk ke FAM FAALUJA'), findsOneWidget);
    await capture('01-login');
    await tester.enterText(find.byType(TextField).at(0), 'alumni@example.invalid');
    await tester.enterText(find.byType(TextField).at(1), 'password fixture');
    final login = find.widgetWithText(FilledButton, 'Masuk');
    await tester.ensureVisible(login);
    await tester.tap(login);
    await tester.pumpAndSettle();
    expect(find.text('FAM FAALUJA'), findsOneWidget);
    expect(find.text('Mari berbagi kabar dan peluang usaha antaralumni.', findRichText: true), findsOneWidget);
    await capture('02-linimasa');
    Future<void> navigate(String label) async {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
      await tester.pumpAndSettle();
    }
    await navigate('Alumni');
    await capture('03-alumni');
    final visitor = find.text('Sahabat Alumni Demo').first;
    await tester.ensureVisible(visitor);
    await tester.pumpAndSettle();
    await tester.tap(visitor);
    await tester.pumpAndSettle();
    expect(find.text('Profil alumni'), findsOneWidget);
    await capture('04-profil-alumni');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await navigate('Inbox');
    await capture('05-inbox');
    await tester.tap(find.text('Sahabat Alumni Demo').first);
    await tester.pumpAndSettle();
    expect(find.text('Assalamualaikum, semoga silaturahmi tetap terjaga.'), findsOneWidget);
    await capture('06-obrolan');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

}


class _FlyerPicker extends ImagePickerPlatform {
  _FlyerPicker(this.bytes);

  final Uint8List bytes;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => _FlyerFile(bytes);
}

class _FlyerFile extends XFile {
  _FlyerFile(this.bytes) : super('flyer.png');

  final Uint8List bytes;

  @override
  String get name => 'flyer.png';

  @override
  Future<int> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

}
