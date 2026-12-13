import 'fam_theme.dart';
import 'alumni_profile.dart';
import 'post_photo.dart';
import 'push.dart';
import 'fam_bulletin.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:visibility_detector/visibility_detector.dart';

final db = Supabase.instance.client;

class OnlineHome extends StatefulWidget {
  const OnlineHome({super.key});
  @override
  State<OnlineHome> createState() => _OnlineHomeState();
}

class _OnlineHomeState extends State<OnlineHome> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool showPassword = false;
  bool legacyBackend = false;
  final name = TextEditingController();
  final post = TextEditingController();
  final year = TextEditingController();
  final cohort = TextEditingController();
  final city = TextEditingController();
  final profession = TextEditingController();
  String search = '';
  String activeSearch = '';
  bool moreDirectory = false;
  static const pageSize = 30;

  Future<List<Map<String, dynamic>>> directoryPage(String id, int offset, {bool? legacy}) async {
    const fields = 'user_id,display_name,graduation_year,city,profession';
    final columns = (legacy ?? legacyBackend) ? fields : '$fields,mention_handle';
    var q = db.from('memberships').select(columns).eq('school_id', id).eq('status', 'approved');
    final term = activeSearch.trim();
    if (term.isNotEmpty) {
      final safe = term.replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ').trim();
      if (safe.isNotEmpty) {
        final y = int.tryParse(safe);
        q = q.or('display_name.ilike.%$safe%,city.ilike.%$safe%,profession.ilike.%$safe%${y != null && y >= 1900 && y <= 2100 ? ',graduation_year.eq.$y' : ''}');
      }
    }
    return await q.order('display_name').order('user_id').range(offset, offset + pageSize - 1);
  }

  Future<void> refreshDirectory({bool append = false}) async {
    final id = school;
    final uid = db.auth.currentUser?.id;
    if (id == null || uid == null) return;
    if (!append) activeSearch = search;
    final rows = await directoryPage(id, append ? directory.length : 0);
    if (!mounted || school != id || db.auth.currentUser?.id != uid) return;
    setState(() { directory = append ? [...directory, ...rows] : rows; moreDirectory = rows.length == pageSize; });
    await loadAvatars(rows.map((v) => v['user_id'].toString()));
  }
  List<Map<String, dynamic>> directory = [];
  String? school;
  int tab = 0;
  static const famId = '7612b62c-9db4-46a8-8fb2-77be080e25d1';
  static const green = Color(0xFF164D30);
  bool busy = false;
  bool feedSubmitting = false;
  final Map<String, String> pendingCommentText = {};
  final Map<int, String> pendingPostText = {};
  int pendingPostSequence = 0;

  final Set<String> pendingLikes = {};
  final Set<String> pendingCommentLoads = {};
  final Set<String> pendingPages = {};

  Future<void> quietly(String key, Future<void> Function() action) async {
    if (!pendingPages.add(key)) return;
    final uid = db.auth.currentUser?.id;
    try { await action(); } catch (_) {
      if (mounted && db.auth.currentUser?.id == uid) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gagal memuat atau menyimpan. Coba lagi.')));
      }
    } finally { pendingPages.remove(key); }
  }
  String message = '';
  List<Map<String, dynamic>> schools = [];
  List<Map<String, dynamic>> members = [];
  List<Map<String, dynamic>> posts = [];
  String? loadedUser;
  bool isAdmin = false;
  Future<void> checkAdmin(String? sid, String uid) async {
    bool allowed = false;
    if (sid != null) {
      try { allowed = await db.rpc('fam_is_admin',params:{'sid':sid}) == true; } catch (_) {}
    }
    if (mounted && db.auth.currentUser?.id == uid && school == sid) setState(() => isAdmin = allowed);
  }

  static const desktopBreakpoint = 1050.0;

  Future<void> openCommunityPage(String destination, WidgetBuilder builder) async {
    final viewer = db.auth.currentUser?.id;
    final sid = school;
    if (viewer == null || sid == null) return;
    final pageKey = GlobalKey();
    await Navigator.of(context).push(PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, animation, secondaryAnimation) => StreamBuilder<AuthState>(
        stream: db.auth.onAuthStateChange,
        builder: (context, _) {
          final member = members.where((row) =>
              row['school_id'] == sid && row['user_id'] == viewer && row['status'] == 'approved').firstOrNull;
          if (db.auth.currentUser?.id != viewer || school != sid || member == null) {
            return Scaffold(
              appBar: AppBar(title: Text(destination)),
              body: const Center(child: Text('Halaman tidak tersedia.')),
            );
          }
          final page = KeyedSubtree(key: pageKey, child: builder(context));
          if (MediaQuery.sizeOf(context).width < desktopBreakpoint) return page;
          return Scaffold(
            backgroundColor: Colors.white,
            body: SafeArea(
              child: desktopLayout(
                page, viewer, member['display_name']?.toString() ?? 'Alumni',
                destination: destination,
              ),
            ),
          );
        },
      ),
    ));
  }

  void returnToCommunity() {
    final home = ModalRoute.of(context);
    if (home != null && !home.isCurrent) {
      Navigator.of(context).popUntil((route) => route == home);
    }
  }

  void returnToCommunityTab(int value) {
    returnToCommunity();
    selectTab(value);
  }

  Future<void> openAlumniProfile(String target) async {
    final viewer = db.auth.currentUser?.id;
    final sid = school;
    if (viewer == null || sid == null) return;
    if (target == viewer) {
      returnToCommunityTab(2);
      return;
    }
    final own = members.where((row) => row['school_id'] == sid && row['user_id'] == viewer).firstOrNull;
    if (own?['status'] != 'approved') return;
    final fields = [
      'user_id,display_name,graduation_year,city,profession',
      if (own!.containsKey('gender')) 'gender,whatsapp_number',
      if (!legacyBackend) 'mention_handle',
      if (own.containsKey('bio')) 'bio,cohort_number',
    ].join(',');
    await openCommunityPage('Alumni', (_) => AlumniProfilePage(
      readProfile: () async {
        final profile = await db.from('memberships').select(fields)
            .eq('school_id', sid).eq('user_id', target).eq('status', 'approved').maybeSingle();
        if (profile == null || !mounted || db.auth.currentUser?.id != viewer) return null;
        await loadAvatars([target]);
        return mounted && db.auth.currentUser?.id == viewer ? profile : null;
      },
      avatarBuilder: (label) => avatar(label, radius: 48, uid: target),
      banner: profileBanner(target, viewer),
      activity: (profile) => profileActivity(sid, target, viewer, profile['display_name'].toString()),
    ));
  }

  Widget profileActivity(String sid, String target, String viewer, String authorName) => AlumniProfileActivity(
    key: ValueKey((sid, target, viewer, legacyBackend)),
    tabs: [
      ProfileActivityTab.posts,
      ProfileActivityTab.replies,
      if (!legacyBackend) ProfileActivityTab.reposts,
      if (!legacyBackend && PostPhotoClient.enabled) ProfileActivityTab.media,
    ],
    readPage: (activity, offset) {
      if (!mounted || db.auth.currentUser?.id != viewer || school != sid) return Future.value([]);
      final end = offset + AlumniProfileActivity.pageSize - 1;
      if (activity == ProfileActivityTab.replies) {
        return db.from('post_comments').select('id,body,created_at,post_id,posts!inner(school_id)')
            .eq('author_id', target).eq('posts.school_id', sid)
            .order('created_at', ascending: false).order('id', ascending: false).range(offset, end);
      }
      final fields = [
        'id,body,created_at',
        if (!legacyBackend) 'photo_attached,original_post_id,original:original_post(body)',
      ].join(',');
      var query = db.from('posts').select(fields).eq('school_id', sid).eq('author_id', target);
      if (!legacyBackend) {
        if (activity == ProfileActivityTab.media) query = query.eq('photo_attached', true);
        if (activity != ProfileActivityTab.media) {
          query = query.eq('is_repost', activity == ProfileActivityTab.reposts);
        }
      }
      return query.order('created_at', ascending: false).order('id', ascending: false).range(offset, end);
    },
    buildItem: (activity, row) {
      if (db.auth.currentUser?.id != viewer || school != sid) return const SizedBox.shrink();
      final reply = activity == ProfileActivityTab.replies;
      final id = row['id'] as String;
      final original = row['original'] as Map<String, dynamic>?;
      final originalBody = original?['body']?.toString();
      final repost = activity == ProfileActivityTab.reposts;
      final media = activity == ProfileActivityTab.media;
      final hasPhoto = row['photo_attached'] == true;
      final body = repost ? (originalBody ?? 'Postingan asli tidak tersedia') : row['body'].toString();
      return Column(
        key: ValueKey(id),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => openPostDetail(reply ? row['post_id'] as String : id, commentId: reply ? id : null),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  avatar(authorName, radius: 20, uid: target),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(authorName, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(relativeTime(row['created_at']), style: const TextStyle(color: Color(0xFF53665D))),
                          ],
                        ),
                        if (reply || repost) Text(
                          reply ? 'Balasan' : 'Posting ulang',
                          style: const TextStyle(color: Color(0xFF53665D), fontSize: 12),
                        ),
                        const SizedBox(height: 4),
                        if (body.isNotEmpty) Text(body, maxLines: 6, overflow: TextOverflow.ellipsis),
                        if (!repost && row['original_post_id'] != null)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              border: Border.all(color: const Color(0xFFDCE7E1)),
                              borderRadius: FamUi.panelRadius,
                            ),
                            child: Text(originalBody ?? 'Postingan asli tidak tersedia',
                              maxLines: 3, overflow: TextOverflow.ellipsis),
                          ),
                        if (hasPhoto && !media) const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text('Ada foto', style: TextStyle(color: green)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.chevron_right, size: 18, color: Color(0xFF53665D)),
                ],
              ),
            ),
          ),
          if (media)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: PostPhoto(id: id, readToken: () => db.auth.currentUser?.id == viewer
                  ? db.auth.currentSession?.accessToken : null),
            ),
          const Divider(height: 1),
        ],
      );
    },
  );

  Widget profileLink(String uid, String label, Widget child) => Tooltip(
    message: 'Buka profil $label',
    child: InkWell(
      borderRadius: FamUi.controlRadius,
      onTap: () => openAlumniProfile(uid),
      child: child,
    ),
  );

  Future<void> openBulletin({bool agenda = false}) async {
    final sid = school;
    if (sid == null) return;
    await openCommunityPage(
      agenda ? 'Agenda alumni' : 'Pengumuman FAM',
      (_) => FamBulletinPage(sid: sid, isAdmin: isAdmin, agenda: agenda),
    );
  }

  Future<void> openAdmin() async {
    final sid = school;
    if (!isAdmin || sid == null) return;
    await openCommunityPage('Admin FAM', (_) => FamAdminPage(
      sid: sid,
      openReports: () => openCommunityPage('Admin FAM', (_) => FamReportsPage(sid: sid)),
      openAnnouncements: () => openBulletin(),
      openAgenda: () => openBulletin(agenda: true),
      openDirectory: () async { returnToCommunityTab(1); },
    ));
    if (mounted) await run(load);
  }

  final Set<String> savedIds = {};
  List<Map<String,dynamic>> savedPosts = [];
  List<Map<String,dynamic>> foundPosts = [];
  int exploreMode = 0;
  String postSearch = '';
  final postSearchEditor = TextEditingController();
  List<Map<String, dynamic>> trending = [];
  int savedOffset = 0;
  bool moreSaved = false;
  bool moreFound = false;
  String activePostSearch = '';

  Future<void> loadSaved({bool append = false}) async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || school == null) return;
    final offset = append ? savedOffset : 0;
    final rows = await db.from('post_bookmarks').select('post_id,posts!inner($activePostFields)').eq('user_id',uid).eq('posts.school_id',school!).order('created_at',ascending:false).order('post_id').range(offset,offset+19);
    final values = rows.map((r) => Map<String,dynamic>.from(r['posts'] as Map)).toList();
    await loadInteractions(values);
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() { savedPosts = append ? [...savedPosts,...values] : values; savedOffset = offset + rows.length; moreSaved = rows.length == 20; });
  }

  Future<void> toggleSaved(Map<String,dynamic> p) async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    final id = p['id'].toString();
    if (savedIds.contains(id)) {
      await db.from('post_bookmarks').delete().eq('user_id',uid).eq('post_id',id);
      if (mounted && db.auth.currentUser?.id == uid) setState(() { savedIds.remove(id); savedPosts.removeWhere((v)=>v['id']==id); });
    } else {
      await db.from('post_bookmarks').insert({'post_id':id});
      if (mounted && db.auth.currentUser?.id == uid) setState(() => savedIds.add(id));
    }
    if (tab == 4) await loadSaved();
  }

  Future<void> searchPosts({bool append = false}) async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || school == null) return;
    if (!append) {
      activePostSearch = postSearch.trim();
      if (mounted) setState(() => exploreMode = 2);
    }
    final hashtag = RegExp(r'^#([\p{L}\p{N}_]{1,64})$', unicode: true).firstMatch(activePostSearch);
    final term = activePostSearch.replaceAll(RegExp(r'[%_\\]'), ' ').trim();
    if (term.isEmpty) { setState(() { foundPosts = []; moreFound = false; }); return; }
    var q = db.from('posts').select(activePostFields).eq('school_id', school!);
    q = hashtag == null || legacyBackend ? q.ilike('body', '%$term%') : q.contains('hashtags', [hashtag[1]!.toLowerCase()]);
    if (append && foundPosts.isNotEmpty) {
      final last = foundPosts.last;
      q = q.or('created_at.lt.${last['created_at']},and(created_at.eq.${last['created_at']},id.lt.${last['id']})');
    }
    final rows = await q.order('created_at',ascending:false).order('id',ascending:false).limit(20);
    await loadInteractions(rows);
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() { foundPosts = append ? [...foundPosts,...rows] : rows; moreFound = rows.length == 20; });
  }

  Widget famLogo(double size) => Container(
    width: size, height: size,
    padding: EdgeInsets.all(size * .08),
    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
    child: Image.asset('assets/images/fam_logo.png', fit: BoxFit.contain, semanticLabel: 'Logo FAM'),
  );

  Widget searchModeSelector() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: SegmentedButton<int>(
      segments: const [
        ButtonSegment(value: 5, label: Text('Postingan'), icon: Icon(Icons.article_outlined)),
        ButtonSegment(value: 1, label: Text('Alumni'), icon: Icon(Icons.people_outline)),
      ],
      selected: {tab},
      onSelectionChanged: (values) => selectTab(values.first),
    ),
  );

  void selectTab(int value) {
    setState(() {
      tab = value;
      if (value == 5) { exploreMode = 0; activePostSearch = ''; }
    });
    if (value == 6) unawaited(quietly('umkm', () => loadPromotions()));
    if (value == 4) unawaited(quietly('saved', () => loadSaved()));
    if (value == 5 && !legacyBackend) unawaited(quietly('trending', loadTrending));
  }

  Future<void> loadTrending() async {
    final sid = school;
    final uid = db.auth.currentUser?.id;
    if (sid == null || uid == null) return;
    final result = await db.rpc('fam_trending', params: {'sid': sid}) as List;
    if (mounted && school == sid && db.auth.currentUser?.id == uid) {
      setState(() => trending = result.cast<Map<String, dynamic>>());
    }
  }

  Widget trendingPanel() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Tren FAM · 7 hari', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        if (trending.isEmpty) const Text('Belum ada hashtag yang sedang tren.'),
        for (final item in trending)
          ListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: Text('#${item['tag']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${item['total']} postingan'),
            onTap: busy ? null : () {
              postSearch = '#${item['tag']}';
              postSearchEditor.text = postSearch;
              returnToCommunity();
              setState(() => tab = 5);
              unawaited(quietly('search', () => searchPosts()));
            },
          ),
      ]),
    ),
  );

  static const legacyPostFields = 'id,body,created_at,author_id,school_id';
  static const postFields = 'id,body,created_at,author_id,school_id,is_repost,original_post_id,poll_options,poll_closes_at,view_count,photo_attached,'
      'original:original_post(id,body,author_id,photo_attached)';
  String get activePostFields => legacyBackend ? legacyPostFields : postFields;
  static const feedPageSize = 20;
  bool moreFeed = false;
  bool feedLoading = false;
  bool feedError = false;
  Future<List<Map<String,dynamic>>> feedPage(String id, {Map<String,dynamic>? cursor, bool? legacy}) async {
    final fields = (legacy ?? legacyBackend) ? legacyPostFields : postFields;
    var q = db.from('posts').select(fields).eq('school_id', id);
    if (cursor != null) {
      final time = cursor['created_at'];
      final key = cursor['id'];
      q = q.or('created_at.lt.$time,and(created_at.eq.$time,id.lt.$key)');
    }
    return await q.order('created_at', ascending: false).order('id', ascending: false).limit(feedPageSize);
  }

  Future<void> loadMoreFeed() async {
    final id = school;
    final uid = db.auth.currentUser?.id;
    if (id == null || uid == null || busy || feedLoading || !moreFeed || posts.isEmpty || tab != 0) return;
    final cursor = posts.last;
    setState(() { feedLoading = true; feedError = false; });
    try {
      final rows = await feedPage(id, cursor: cursor);
      if (!mounted || school != id || db.auth.currentUser?.id != uid || posts.isEmpty || !identical(posts.last, cursor)) return;
      await loadInteractions(rows);
      if (!mounted || school != id || db.auth.currentUser?.id != uid || posts.isEmpty || !identical(posts.last, cursor)) return;
      final existing = posts.map((p) => p['id']).toSet();
      setState(() { posts = [...posts, ...rows.where((p) => existing.add(p['id']))]; moreFeed = rows.length == feedPageSize; });
    } catch (_) {
      if (mounted && db.auth.currentUser?.id == uid) setState(() => feedError = true);
    } finally {
      if (mounted) setState(() => feedLoading = false);
    }
  }


  Timer? notificationTimer;
  List<Map<String,dynamic>> notifications = [];
  List<Map<String,dynamic>> mentionNotifications = [];
  String? notificationUser;
  bool notificationLoading = false;
  bool notificationError = false;
  int get unread => notificationUser == db.auth.currentUser?.id ? [...notifications, ...mentionNotifications].where((n) => n['read_at'] == null).length : 0;
  Widget notificationIcon() => Badge(isLabelVisible: unread > 0, backgroundColor: FamUi.primary, label: Text(unread > 99 ? '99+' : '$unread'), child: const Icon(Icons.notifications_outlined));
  Future<void> loadNotifications() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || notificationLoading || !members.any((m) => m['user_id'] == uid && m['school_id'] == school && m['status'] == 'approved')) return;
    notificationLoading = true;
    try {
      final rows = await db.from('reply_notifications').select('comment_id,read_at,post_comments!inner(id,body,author_id,created_at,post_id)').eq('recipient_id',uid).order('read_at',nullsFirst:true).limit(100);
      final mentions = legacyBackend ? <Map<String, dynamic>>[] : await db.from('alumni_mentions').select('id,actor_id,post_id,comment_id,read_at,created_at')
          .order('read_at', nullsFirst: true).order('created_at', ascending: false).limit(100);
      final ids = {
        for (final n in rows) n['post_comments']['author_id'].toString(),
        for (final n in mentions) n['actor_id'].toString(),
      }.toList();
      final names = ids.isEmpty ? <Map<String,dynamic>>[] : await db.from('memberships').select('user_id,display_name').eq('school_id',school!).inFilter('user_id',ids);
      if (!mounted || db.auth.currentUser?.id != uid) return;
      setState(() { notificationUser = uid; notificationError = false; notifications = rows; mentionNotifications = mentions; for (final n in names) { feedNames[n['user_id'].toString()] = n['display_name'].toString(); } });
    } catch (_) { if (mounted && db.auth.currentUser?.id == uid) setState(() => notificationError = true); } finally { notificationLoading = false; }
  }
  final postDetailChanges = ValueNotifier<int>(0);
  Map<String, dynamic>? notificationPost;

  void updatePostDetail(VoidCallback change) {
    setState(change);
    postDetailChanges.value++;
  }

  Future<void> openNotification(Map<String, dynamic> n, {bool mention = false}) {
    final postId = (mention ? n['post_id'] : n['post_comments']['post_id']) as String;
    final commentId = n['comment_id'] as String?;
    return openPostDetail(
      postId,
      commentId: commentId,
      onOpened: n['read_at'] != null ? null : (uid) async {
        final readAt = DateTime.now().toUtc().toIso8601String();
        if (mention) {
          await db.from('alumni_mentions').update({'read_at': readAt}).eq('id', n['id']);
        } else {
          await db.from('reply_notifications').update({'read_at': readAt})
              .eq('recipient_id', uid).eq('comment_id', commentId!);
        }
        if (!mounted || db.auth.currentUser?.id != uid) return;
        final rows = mention ? mentionNotifications : notifications;
        final key = mention ? 'id' : 'comment_id';
        setState(() {
          for (final row in rows.where((row) => row[key] == n[key])) {
            row['read_at'] = readAt;
          }
        });
      },
    );
  }

  Future<void> openPostDetail(
    String postId, {
    String? commentId,
    Future<void> Function(String uid)? onOpened,
  }) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (uid == null || sid == null || busy) return;

    Map<String, dynamic>? loadedPost;
    Map<String, dynamic>? target;
    await run(() async {
      final p = await db.from('posts').select(activePostFields)
          .eq('id', postId).eq('school_id', sid).maybeSingle();
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      if (p == null) {
        setState(() => message = 'Postingan ini sudah tidak tersedia.');
        return;
      }
      final comments = loadComments(postId, firstCommentId: commentId);
      await Future.wait([loadInteractions([p]), comments]);
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      target = await comments;
      setState(() {
        expanded.add(p['id'] as String);
        for (final comment in feedComments[p['id']] ?? []) {
          if (comment['parent_id'] != null) expandedReplies.add(comment['parent_id'] as String);
        }
      });
      loadedPost = p;
    });

    final p = loadedPost;
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
    if (p == null) {
      if (message.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
      return;
    }
    notificationPost = p;
    final olderComment = target;
    if (onOpened != null) {
      unawaited(onOpened(uid).catchError((Object _) {
        // The item stays unread and can be marked read on its next opening.
      }));
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: SizedBox(
          width: 600,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: IconButton(
                  tooltip: 'Tutup detail postingan',
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close),
                ),
                title: const Text('Detail postingan'),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  child: StreamBuilder<AuthState>(
                    stream: db.auth.onAuthStateChange,
                    builder: (context, snapshot) => ListenableBuilder(
                      listenable: postDetailChanges,
                      builder: (context, child) {
                        if (!identical(notificationPost, p) ||
                            db.auth.currentUser?.id != uid || school != sid) {
                          return const ListTile(title: Text('Postingan tidak tersedia.'));
                        }
                        return Column(
                          children: [
                            if (busy) const LinearProgressIndicator(),
                            if (message.isNotEmpty) ListTile(
                              title: Text(message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                            ),
                            if (olderComment != null &&
                                !(feedComments[p['id']] ?? []).any((c) => c['id'] == olderComment['id']))
                              ColoredBox(
                                color: const Color(0xFFE8F2ED),
                                child: ListTile(
                                  title: Text(feedNames[olderComment['author_id']] ?? 'Alumni'),
                                  subtitle: mentionText(olderComment['body'].toString()),
                                ),
                              ),
                            feedCard(p, highlightedComment: commentId),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (identical(notificationPost, p)) notificationPost = null;
  }
  StreamSubscription<void>? pushTap;
  StreamSubscription<void>? pushForeground;
  bool pendingInbox = Push.openInboxOnLaunch;

  @override
  void initState() {
    super.initState();
    Push.openInboxOnLaunch = false;
    pushTap = Push.openInbox.listen((_) {
      final uid = db.auth.currentUser?.id;
      if (!mounted || uid == null) return;
      if (loadedUser != uid) {
        pendingInbox = true;
      } else if (members.any((m) => m['user_id'] == uid && m['school_id'] == school && m['status'] == 'approved')) {
        setState(() => tab = 3);
        unawaited(loadNotifications());
      }
    });
    pushForeground = Push.foreground.listen((_) => unawaited(loadNotifications()));
  }

  @override
  void dispose() {
    pushTap?.cancel();
    pushForeground?.cancel();
    notificationTimer?.cancel();
    viewTimer?.cancel();
    commentViewTimer?.cancel();
    postDetailChanges.dispose();
    composerFocus.dispose();
    email.dispose();
    password.dispose();
    name.dispose();
    post.dispose();
    postSearchEditor.dispose();
    year.dispose();
    cohort.dispose();
    city.dispose();
    profession.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    updatePostDetail(() { busy = true; message = ''; });
    try {
      await action();
    } on PostgrestException catch (e) {
      if (mounted) setState(() => message = e.code == '23505' ? 'Data sudah digunakan. Pilih username lain jika sedang mengedit profil.' : 'Operasi gagal. Periksa data dan izin akses.');
    } on StorageException catch (e) {
      if (mounted) setState(() => message = 'Penyimpanan foto: ${e.message}');
    } on PlatformException catch (e) {
      if (mounted) setState(() => message = 'Pemilih foto: ${e.message ?? e.code}');
    } on AuthException catch (e) {
      if (mounted) setState(() => message = e.message);
    } catch (_) {
      if (mounted) setState(() => message = 'Operasi gagal. Periksa koneksi dan izin akses.');
    } finally {
      if (mounted) updatePostDetail(() => busy = false);
    }
  }

  Future<void> signOut() async {
    await Push.unregister();
    await db.auth.signOut();
    if (mounted) setState(clearAccount);
  }

  void clearAccount() {
    notificationPost = null;
    notificationTimer?.cancel();
    notificationTimer = null;
    pendingInbox = false;
    schools = [];
    members = [];
    posts = [];
    promotions = [];
    morePromotions = false;
    pendingCommentText.clear();
    pendingPostText.clear();
    directory = [];
    uploadedBanner = null;
    avatarUrls.clear();
    avatarBytes.clear();
    avatarExpires.clear();
    avatarsLoading.clear();
    feedComments.clear();
    feedMetrics.clear();
    moreComments.clear();
    feedNames.clear();
    savedIds.clear();
    savedPosts = [];
    foundPosts = [];
    savedOffset = 0;
    moreSaved = false;
    moreFound = false;
    postSearch = '';
    postSearchEditor.clear();
    trending.clear();
    activePostSearch = '';
    notifications.clear();
    mentionNotifications.clear();
    notificationUser = null;
    notificationError = false;
    expanded.clear();
    expandedReplies.clear();
    name.clear();
    year.clear();
    cohort.clear();
    city.clear();
    profession.clear();
    post.clear();
    resetViews();
    pollOptions = null;
    pollResults.clear();
    search = '';
    activeSearch = '';
    school = null;
    loadedUser = null;
    isAdmin = false;
    tab = 0;
    password.clear();
    showPassword = false;
    legacyBackend = false;
  }

  Future<void> load() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    if (loadedUser != null && loadedUser != uid) setState(clearAccount);
    final [s, m] = await Future.wait([
      db.from('schools').select('id,name').order('name'),
      db.from('memberships').select().eq('user_id', uid),
    ]);
    if (!mounted || db.auth.currentUser?.id != uid) return;
    final next = s.any((r) => r['id'] == famId) ? famId : null;
    final approved = m.any((r) => r['school_id'] == next && r['status'] == 'approved');
    var useLegacy = false;
    var d = <Map<String, dynamic>>[];
    var p = <Map<String, dynamic>>[];
    if (approved) {
      final schoolId = next!;
      Future<List<List<Map<String, dynamic>>>> pages(bool legacy) => Future.wait([
        directoryPage(schoolId, 0, legacy: legacy),
        feedPage(schoolId, legacy: legacy),
      ]);
      try {
        [d, p] = await pages(false);
      } on PostgrestException catch (error) {
        if (!{'42703', 'PGRST204', 'PGRST200'}.contains(error.code)) rethrow;
        useLegacy = true;
        [d, p] = await pages(true);
      }
    }
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() { schools = s; members = m; school = next; posts = p; moreFeed = p.length == feedPageSize; feedError = false; directory = d; moreDirectory = d.length == pageSize; loadedUser = uid; isAdmin = false; legacyBackend = useLegacy;
      showPassword = false; password.clear(); });
    if (!approved) {
      notificationTimer?.cancel();
      notificationTimer = null;
      return;
    }
    if (pendingInbox) {
      pendingInbox = false;
      setState(() => tab = 3);
    }
    unawaited(Push.register());
    notificationTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) unawaited(loadNotifications());
    });
    await Future.wait([
      checkAdmin(next, uid),
      loadNotifications(),
      loadInteractions(p),
      if (!useLegacy) loadTrending(),
      loadAvatars([uid, ...d.map((row) => row['user_id'] as String)]),
    ]);
  }

  List<String>? pollOptions;
  int pollHours = 24;
  final Map<String, List<Map<String, dynamic>>> pollResults = {};

  Future<void> editPoll() async {
    final draft = await showDialog<(List<String>, int, String)>(
      context: context,
      builder: (_) => PollEditor(options: pollOptions ?? [], hours: pollHours, question: post.text),
    );
    if (!mounted || draft == null) return;
    setState(() {
      pollOptions = draft.$1;
      pollHours = draft.$2;
      post.text = draft.$3;
    });
  }

  Future<void> loadPollResults(List<Map<String, dynamic>> posts) async {
    final ids = posts.where((p) => p['poll_options'] != null).map((p) => p['id'] as String).toList();
    if (ids.isEmpty) return;
    final uid = db.auth.currentUser?.id;
    final results = await db.rpc('fam_poll_results', params: {'ids': ids}) as List;
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() {
      for (final id in ids) {
        pollResults[id] = results.where((r) => r['post_id'] == id).cast<Map<String, dynamic>>().toList();
      }
    });
  }

  Widget pollCard(Map<String, dynamic> p) {
    final options = (p['poll_options'] as List).cast<String>();
    final id = p['id'] as String;
    final results = pollResults[id] ?? [];
    final total = results.fold<int>(0, (sum, row) => sum + (row['total'] as num).toInt());
    final selected = results.where((r) => r['selected'] == true).firstOrNull?['choice'];
    final end = DateTime.parse(p['poll_closes_at'] as String).toLocal();
    final closed = !DateTime.now().isBefore(end);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(end));
    final day = MaterialLocalizations.of(context).formatShortDate(end);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (index, option) in options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: closed || selected != null
              ? Builder(builder: (context) {
                  final votes = (results.where((r) => r['choice'] == index + 1).firstOrNull?['total'] as num?)?.toInt() ?? 0;
                  final fraction = total == 0 ? 0.0 : (votes / total).clamp(0.0, 1.0).toDouble();
                  return ClipRRect(borderRadius: FamUi.controlRadius, child: Stack(children: [
                    Positioned.fill(child: FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: fraction,
                      child: ColoredBox(color: selected == index + 1 ? const Color(0xFFE0EEE6) : const Color(0xFFF0F2F1)))),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Row(children: [
                      Expanded(child: Text(option, style: const TextStyle(color: Color(0xFF202522), fontWeight: FontWeight.w600))),
                      if (selected == index + 1) const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.check_circle_outline, size: 17, color: green)),
                      Text('${(fraction * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ])),
                  ]));
                })
              : OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42), shape: FamUi.controlShape, side: FamUi.controlSide),
                onPressed: busy || !pollResults.containsKey(id) ? null : () => run(() async {
                  try {
                    await db.from('post_poll_votes').insert({'post_id': id, 'choice': index + 1});
                  } on PostgrestException catch (error) {
                    if (error.code != '23505') rethrow;
                  }
                  await loadPollResults([p]);
                }),
                child: Text(option),
              ),
          ),
        Text('$total suara · ${closed ? 'Selesai' : 'Berakhir $day, $time'}',
          style: const TextStyle(color: Colors.grey, fontSize: 12)),
      ]),
    );
  }

  final Map<String, List<Map<String, dynamic>>> feedComments = {};
  final Map<String, Map<String, dynamic>> feedMetrics = {};
  final Map<String, String> feedNames = {};
  final Set<String> expanded = {};
  final Set<String> expandedReplies = {};
  final Set<String> moreComments = {};
  static const commentPageSize = 30;

  Future<void> loadNames(Iterable<String> ids) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    final authors = ids.toSet().toList();
    if (sid == null || uid == null || authors.isEmpty) return;
    final names = await db.from('memberships').select('user_id,display_name')
        .eq('school_id', sid).inFilter('user_id', authors);
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() {
      for (final name in names) {
        feedNames[name['user_id'] as String] = name['display_name'] as String;
      }
    });
    await loadAvatars(authors);
  }

  Future<void> loadMetrics(List<Map<String, dynamic>> rows) async {
    final uid = db.auth.currentUser?.id;
    final ids = rows.map((p) => p['id'] as String).toList();
    if (uid == null || ids.isEmpty) return;
    final result = legacyBackend ? await loadLegacyMetrics(ids, uid)
        : (await db.rpc('fam_post_metrics', params: {'ids': ids}) as List).cast<Map<String, dynamic>>();
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() {
      savedIds.removeAll(ids);
      for (final row in result) {
        final id = row['post_id'] as String;
        feedMetrics[id] = pendingLikes.contains(id) ? {...row, 'liked': feedMetrics[id]?['liked'], 'likes': feedMetrics[id]?['likes']} : row;
        if (row['bookmarked'] == true) savedIds.add(id);
      }
    });
  }

  Future<List<Map<String, dynamic>>> loadLegacyMetrics(List<String> ids, String uid) async {
    final rows = await db.from('posts').select(
      'id,post_comments(count),post_likes(count),viewer_likes:post_likes(user_id),post_bookmarks(user_id)',
    ).inFilter('id', ids).eq('viewer_likes.user_id', uid).eq('post_bookmarks.user_id', uid);
    return [
      for (final row in rows) {
        'post_id': row['id'],
        'comments': (row['post_comments'] as List).firstOrNull?['count'] ?? 0,
        'likes': (row['post_likes'] as List).firstOrNull?['count'] ?? 0,
        'liked': (row['viewer_likes'] as List).isNotEmpty,
        'bookmarked': (row['post_bookmarks'] as List).isNotEmpty,
      },
    ];
  }

  Future<void> loadInteractions(List<Map<String, dynamic>> rows) async {
    await Future.wait<void>([
    loadMetrics(rows),
    loadNames([
      for (final p in rows) p['author_id'] as String,
      for (final p in rows)
        if (p['original'] != null) p['original']['author_id'] as String,
    ]),
    if (!legacyBackend) loadPollResults(rows),
    ]);
  }

  Future<Map<String, dynamic>?> loadComments(String id, {bool append = false, String? firstCommentId}) async {
    final uid = db.auth.currentUser?.id;
    final previous = append ? feedComments[id] ?? [] : <Map<String, dynamic>>[];
    final fields = 'id,author_id,parent_id,body,created_at';
    final query = db.from('post_comments').select(fields).eq('post_id', id);
    final page = await query.order('created_at', ascending: false).order('id', ascending: false)
        .range(previous.length, previous.length + commentPageSize - 1);
    Map<String, dynamic>? opened;
    if (firstCommentId != null && !page.any((c) => c['id'] == firstCommentId)) {
      opened = await db.from('post_comments').select(fields).eq('post_id', id).eq('id', firstCommentId).maybeSingle();
    }
    final merged = <String, Map<String, dynamic>>{
      for (final row in [...previous, ...page]) row['id'] as String: row,
    };
    // Keep the exact notification target separate from the paginated list.
    final targetRows = [if (opened != null) opened];
    await loadNames([...page, ...targetRows].map((c) => c['author_id'] as String));
    if (!mounted || db.auth.currentUser?.id != uid) return null;
    setState(() {
      feedComments[id] = merged.values.toList();
      if (page.length == commentPageSize) {
        moreComments.add(id);
      } else {
        moreComments.remove(id);
      }
    });
    return opened;
  }

  Future<void> toggleComments(String id) async {
    if (expanded.contains(id)) {
      updatePostDetail(() => expanded.remove(id));
    } else {
      updatePostDetail(() => expanded.add(id));
      if (!pendingCommentLoads.add(id)) return;
      try {
        await quietly('comments:$id', () async {
          await loadComments(id);
          if (mounted) updatePostDetail(() {});
        });
      } finally { pendingCommentLoads.remove(id); }
    }
  }

  Future<void> toggleLike(Map<String, dynamic> p) async {
    final id = p['id'] as String;
    final uid = db.auth.currentUser?.id;
    final previous = feedMetrics[id];
    if (uid == null || previous == null || !pendingLikes.add(id)) return;
    final liked = previous['liked'] == true;
    final count = (previous['likes'] as num?)?.toInt() ?? 0;
    updatePostDetail(() => feedMetrics[id] = {
      ...previous, 'liked': !liked, 'likes': liked ? (count > 0 ? count - 1 : 0) : count + 1,
    });
    try {
      if (liked) {
        await db.from('post_likes').delete().eq('post_id', id).eq('user_id', uid);
      } else {
        try {
          await db.from('post_likes').insert({'post_id': id});
        } on PostgrestException catch (error) {
          if (error.code != '23505') rethrow;
        }
      }
    } catch (_) {
      if (mounted && db.auth.currentUser?.id == uid) {
        updatePostDetail(() => feedMetrics[id] = {
          ...?feedMetrics[id], 'liked': liked, 'likes': count,
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Suka gagal disimpan. Coba lagi.')));
      }
    } finally {
      pendingLikes.remove(id);
      if (mounted && db.auth.currentUser?.id == uid) updatePostDetail(() {});
    }
  }
  Future<void> writeComment(Map<String,dynamic> p, {String? parent}) async {
    String draft = '';
    final replyDraft = TextEditingController();
    final target = parent == null ? p : (feedComments[p['id'].toString()] ?? []).where((c) => c['id'] == parent).firstOrNull ?? p;
    final author = target['author_id'].toString();
    final authorName = feedNames[author] ?? 'Alumni';
    final uid = db.auth.currentUser?.id;
    final myName = members.where((m) => m['user_id'] == uid && m['school_id'] == school).firstOrNull?['display_name']?.toString() ?? 'Alumni';
    final value = await showDialog<String>(context: context, barrierColor: FamUi.scrim, builder: (ctx) => StatefulBuilder(builder: (ctx, update) => Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: FamUi.dialogRadius),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 600), child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 20), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconButton(tooltip: 'Tutup', onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
        IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [avatar(authorName, uid: author, radius: 21), const SizedBox(height: 5), Expanded(child: Container(width: 2, color: const Color(0xFFE4E9E7))), const SizedBox(height: 5)]),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Flexible(child: Text(authorName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15), overflow: TextOverflow.ellipsis)), const SizedBox(width: 6), Text('· ${relativeTime(target['created_at'])}', style: const TextStyle(color: Colors.grey, fontSize: 12))]),
            const SizedBox(height: 4),
            Text(target['body'].toString(), style: const TextStyle(fontSize: 15, height: 1.4)),
            const SizedBox(height: 16),
            Text.rich(TextSpan(text: 'Membalas ', style: const TextStyle(color: Colors.grey), children: [TextSpan(text: authorName, style: const TextStyle(color: green))])),
            const SizedBox(height: 16),
          ])),
        ])),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          avatar(myName, uid: uid, radius: 21),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: replyDraft, autofocus: true, minLines: 2, maxLines: 6, maxLength: 4000, onChanged: (v) => update(() => draft = v), decoration: const InputDecoration(hintText: 'Posting balasan Anda', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 8), counterText: ''))),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          if (!legacyBackend) IconButton(tooltip: 'Sebut alumni', icon: const Icon(Icons.alternate_email),
            onPressed: () async {
              await insertMention(replyDraft, 4000);
              if (ctx.mounted) update(() => draft = replyDraft.text);
            }),
          const Spacer(),
          Text('${draft.length}/4000', style: const TextStyle(color: Colors.grey, fontSize: 11)),
          const SizedBox(width: 12),
          FilledButton(onPressed: draft.trim().isEmpty ? null : () => Navigator.pop(ctx, draft.trim()), style: FilledButton.styleFrom(shape: FamUi.controlShape), child: const Text('Balas')),
        ]),
      ]))),
    )));
    WidgetsBinding.instance.addPostFrameCallback((_) => replyDraft.dispose());
    if (value==null || value.isEmpty || !mounted) return;
    final id = p['id'] as String;
    if (uid == null || db.auth.currentUser?.id != uid || (pendingCommentText.containsKey(id) || pendingPages.contains('write:$id'))) return;
    updatePostDetail(() {
      pendingCommentText[id] = value;
      expanded.add(id);
      if (parent != null) expandedReplies.add(parent);
    });
    try {
    await quietly('write:$id', () async {
      final row = await db.from('post_comments').insert({'post_id':id,'parent_id':parent,'body':value}).select('id,author_id,parent_id,body,created_at').single();
      if (!mounted || db.auth.currentUser?.id != uid) return;
      updatePostDetail(() {
        pendingCommentText.remove(id);
        feedComments[id] = [row, ...?feedComments[id]?.where((c) => c['id'] != row['id'])];
        feedNames[uid] = myName;
        expanded.add(id);
        if (parent != null) expandedReplies.add(parent);
        final metrics = feedMetrics[id];
        if (metrics != null) feedMetrics[id] = {...metrics, 'comments': ((metrics['comments'] as num?)?.toInt() ?? 0) + 1};
      });
      await Future.wait([loadMetrics([p]), loadComments(id)]);
      if (mounted && db.auth.currentUser?.id == uid) updatePostDetail(() {});
    });
    } finally {
      if (mounted && db.auth.currentUser?.id == uid) updatePostDetail(() => pendingCommentText.remove(id));
    }
  }
  final Set<String> pendingCommentViews = {};
  final Set<String> recordedCommentViews = {};
  final Map<String, int> commentViewCounts = {};
  Timer? commentViewTimer;
  String? commentViewDay;

  void queueCommentView(String id) {
    if (legacyBackend || !mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    if (commentViewDay != today) {
      recordedCommentViews.clear();
      commentViewDay = today;
    }
    if (recordedCommentViews.contains(id) || !pendingCommentViews.add(id)) return;
    if (commentViewTimer?.isActive != true) {
      commentViewTimer = Timer(const Duration(milliseconds: 600), flushCommentViews);
    }
  }

  Future<void> flushCommentViews() async {
    final uid = db.auth.currentUser?.id;
    if (!mounted || uid == null || uid != loadedUser || pendingCommentViews.isEmpty) return;
    final batch = pendingCommentViews.take(25).toList();
    pendingCommentViews.removeAll(batch);
    try {
      final rows = await db.rpc('fam_record_comment_views', params: {'ids': batch}) as List;
      if (!mounted || db.auth.currentUser?.id != uid) return;
      updatePostDetail(() {
        recordedCommentViews.addAll(batch);
        for (final row in rows) {
          commentViewCounts[row['comment_id'] as String] = (row['view_count'] as num).toInt();
        }
      });
    } catch (_) {
      // Older backends may not expose this RPC yet.
    }
    if (mounted && pendingCommentViews.isNotEmpty && commentViewTimer?.isActive != true) {
      commentViewTimer = Timer(const Duration(milliseconds: 600), flushCommentViews);
    }
  }

  Widget commentRow(Map<String,dynamic> p, Map<String,dynamic> c, Map<String?, List<Map<String,dynamic>>> children, {int depth=0, String? highlightedComment}) {
    final id=c['id'].toString();
    final uid=c['author_id'].toString();
    final label=feedNames[uid]??'Alumni';
    final replies = children[id] ?? [];
    return Padding(padding:EdgeInsets.only(left: depth > 0 && depth <= 3 ? 12 : 0,top:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      PostImpression(key: ValueKey('comment-$id'), onVisible: () => queueCommentView(id), child: ColoredBox(
        color: id == highlightedComment ? const Color(0xFFE8F2ED) : Colors.transparent, child: Row(crossAxisAlignment:CrossAxisAlignment.start,children:[profileLink(uid, label, avatar(label,radius:17,uid:uid)),const SizedBox(width:8),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        profileLink(uid, label, Text(label,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:13))),
        mentionText(c['body'].toString()),
        Row(children: [TextButton(onPressed:busy?null:()=>writeComment(p,parent:id),child:const Text('Balas')), if (commentViewCounts.containsKey(id)) actionIcon(Icons.bar_chart, '${commentViewCounts[id]}', 'Tayangan', null)]),
        if(replies.isNotEmpty) TextButton(onPressed:()=>updatePostDetail(()=>expandedReplies.contains(id)?expandedReplies.remove(id):expandedReplies.add(id)),child:Text(expandedReplies.contains(id)?'Sembunyikan balasan':'Lihat ${replies.length} balasan')),
      ]))]))),
      if(expandedReplies.contains(id)) for(final reply in replies)
        commentRow(p, reply, children, depth: depth + 1, highlightedComment: highlightedComment),
    ]));
  }
  Widget actionIcon(IconData icon, String? count, String hint, VoidCallback? action, {bool active=false}) {
    return Flexible(child: Tooltip(message:hint,child:InkWell(onTap:action,borderRadius:FamUi.controlRadius,child:Padding(padding:const EdgeInsets.symmetric(vertical:12,horizontal:3),child:Row(mainAxisSize:MainAxisSize.min,children:[
      Icon(icon,size:19,color:active?green:action==null?Colors.grey.shade400:Colors.grey.shade700),
      if(count!=null) ...[const SizedBox(width:3),Flexible(child:Text(count,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:12,color:active?green:Colors.grey.shade700)))],
    ])))));
  }

  String relativeTime(dynamic value) {
    final date=DateTime.tryParse(value.toString());
    if(date==null) return '';
    final age=DateTime.now().difference(date);
    if(age.inMinutes<1) return 'baru saja';
    if(age.inHours<1) return '${age.inMinutes}m';
    if(age.inDays<1) return '${age.inHours}j';
    if(age.inDays<7) return '${age.inDays}h';
    return '${date.toLocal().day}/${date.toLocal().month}/${date.toLocal().year}';
  }

  Future<void> managePost(Map<String,dynamic> p, String action) async {
    String body = p['body'].toString();
    final edit = action == 'edit';
    final confirmed = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(edit?'Edit postingan':'Hapus postingan?'),
      content:edit?TextFormField(initialValue:body,maxLines:5,maxLength:5000,onChanged:(v)=>body=v):const Text('Postingan akan dihapus secara permanen.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(edit?'Simpan':'Hapus'))]));
    if (confirmed != true || !mounted || (edit && body.trim().isEmpty)) return;
    await run(() async {
      await db.rpc('fam_manage_post',params:{'pid':p['id'],'action':action,'new_body':edit?body.trim():null});
      if (!mounted) return;
      setState(() {
        if (edit) {
          p['body'] = body.trim();
        } else if (notificationPost?['id'] == p['id']) {
          notificationPost = null;
        }
        for(final list in [posts,savedPosts,foundPosts]) {
          if(edit) {
            for(final row in list.where((v)=>v['id']==p['id'])) { row['body']=body.trim(); }
          } else { list.removeWhere((v)=>v['id']==p['id']); }
        }
      });
      await load();
    });
  }

  Future<void> setMemberPreference(String target, String label, String kind) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (sid == null || uid == null || uid == target) return;
    final block = kind == 'block';
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(block ? 'Blokir $label?' : 'Mute $label?'),
      content: Text(block
        ? 'Anda dan alumni ini tidak akan melihat postingan atau berinteraksi satu sama lain.'
        : 'Postingan dan notifikasi dari alumni ini disembunyikan untuk Anda.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(block ? 'Blokir' : 'Mute')),
      ],
    ));
    if (!mounted || confirmed != true || db.auth.currentUser?.id != uid) return;
    await run(() async {
      try {
        await db.from('member_preferences').insert({'school_id': sid, 'target_id': target, 'kind': kind});
      } on PostgrestException catch (error) {
        if (error.code != '23505') rethrow;
      }
      if (notificationPost?['author_id'] == target) notificationPost = null;
      await load();
      if (tab == 4) await loadSaved();
      if (tab == 5) await searchPosts();
    });
  }

  Future<void> openMemberPreferences() async {
    final sid = school;
    if (sid == null) return;
    await openCommunityPage('Profil', (_) => MemberPreferencesPage(sid: sid));
    if (mounted) await run(load);
  }

  Future<void> reportPost(Map<String,dynamic> p) async {
    String reason = '';
    final ok = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Laporkan postingan'),content:TextField(maxLength:500,maxLines:3,onChanged:(v)=>reason=v,decoration:const InputDecoration(labelText:'Alasan laporan')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Kirim'))]));
    if(ok!=true || !mounted || reason.trim().isEmpty) return;
    await run(() async {
      await db.rpc('fam_report_post',params:{'pid':p['id'],'why':reason.trim()});
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Laporan dikirim untuk ditinjau admin.')));
    });
  }

  Future<void> insertMention(TextEditingController editor, int maxLength) async {
    final sid = school;
    final uid = db.auth.currentUser?.id;
    if (sid == null || uid == null) return;
    final handle = await showDialog<String>(
      context: context,
      builder: (_) => AlumniMentionPicker(sid: sid, uid: uid),
    );
    if (!mounted || handle == null || db.auth.currentUser?.id != uid) return;
    final selection = editor.selection;
    final from = selection.isValid ? selection.start : editor.text.length;
    final to = selection.isValid ? selection.end : from;
    final mention = '${from > 0 && !RegExp(r'\s').hasMatch(editor.text[from - 1]) ? ' ' : ''}@$handle ';
    final next = editor.text.replaceRange(from, to, mention);
    if (next.length <= maxLength) {
      editor.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: from + mention.length));
    }
  }

  Widget mentionText(String value, {TextStyle? style}) => FamLinkedText(value: value, style: style);
  static const promotionPrefix = '[UMKM FAM]';
  List<Map<String, dynamic>> promotions = [];
  bool morePromotions = false;
  Future<void> loadPromotions({bool append = false}) async {
    final sid = school;
    final uid = db.auth.currentUser?.id;
    if (sid == null || uid == null) return;
    final offset = append ? promotions.length : 0;
    final rows = await db.from('posts').select(activePostFields).eq('school_id', sid)
      .like('body', '$promotionPrefix%').order('created_at', ascending: false)
      .order('id', ascending: false).range(offset, offset + 19);
    if (!mounted || school != sid || db.auth.currentUser?.id != uid) return;
    setState(() { promotions = append ? [...promotions, ...rows] : rows; morePromotions = rows.length == 20; });
    await loadInteractions(rows);
  }
  Widget promotionContact(String body) {
    final match = RegExp(r'^WhatsApp: (https://wa[.]me/[1-9][0-9]{7,14})$', multiLine: true).firstMatch(body);
    if (match == null) return const SizedBox.shrink();
    final uri = Uri.parse(match[1]!).replace(queryParameters: {'text': 'Assalamualaikum, saya alumni FAM. Saya tertarik dengan produk Anda di ALUMNI CONNECT.'});
    return Padding(padding: const EdgeInsets.only(top: 10), child: SizedBox(width: double.infinity,
      child: FilledButton.icon(onPressed: () => openFamLink(context, uri), icon: const Icon(Icons.chat_outlined), label: const Text('Hubungi via WhatsApp'))));
  }

  Future<void> sharePost(Map<String, dynamic> p) async {
    final sid = school;
    final original = p['original'] as Map<String, dynamic>?;
    final target = p['is_repost'] == true ? (original?['id']) : p['id'];
    final uid = db.auth.currentUser?.id;
    if (sid == null || uid == null || target == null) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.repeat), title: const Text('Repost'),
          onTap: () => Navigator.pop(ctx, 'repost')),
        ListTile(leading: const Icon(Icons.format_quote), title: const Text('Kutip postingan'),
          onTap: () => Navigator.pop(ctx, 'quote')),
      ])),
    );
    if (!mounted || action == null || db.auth.currentUser?.id != uid) return;
    var body = '';
    if (action == 'quote') {
      final quote = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Kutip postingan'),
          content: TextField(autofocus: true, maxLength: 2000, maxLines: 4,
            decoration: const InputDecoration(hintText: 'Tambahkan komentar Anda'),
            onChanged: (value) => body = value.trim()),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(onPressed: () { if (body.isNotEmpty) Navigator.pop(ctx, body); },
              child: const Text('Posting')),
          ],
        ),
      );
      if (!mounted || quote == null || db.auth.currentUser?.id != uid) return;
      body = quote;
    }
    await run(() async {
      try {
        await db.from('posts').insert({
          'school_id': sid, 'body': body, 'original_post_id': target, 'is_repost': action == 'repost',
        });
      } on PostgrestException catch (error) {
        if (error.code != '23505' || action != 'repost') rethrow;
        if (mounted) setState(() => message = 'Anda sudah memposting ulang postingan ini.');
        return;
      }
      await load();
    });
  }

  Widget originalPost(Map<String, dynamic>? original) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xFFE4E9E7)),
      borderRadius: FamUi.panelRadius,
    ),
    child: original == null ? const Text('Postingan asli tidak tersedia') : Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        profileLink(original['author_id'] as String, feedNames[original['author_id']] ?? 'Alumni',
          Text(feedNames[original['author_id']] ?? 'Alumni', style: const TextStyle(fontWeight: FontWeight.w700))),
        mentionText(original['body'].toString()),
        if (PostPhotoClient.enabled && original['photo_attached'] == true)
          PostPhoto(id: original['id'] as String, readToken: () => db.auth.currentSession?.accessToken),
      ],
    ),
  );

  final Set<String> pendingViews = {};
  final Set<String> recordedViews = {};
  final Map<String, int> viewCounts = {};
  Timer? viewTimer;
  String? viewDay;

  void resetViews() {
    viewTimer?.cancel();
    commentViewTimer?.cancel();
    pendingCommentViews.clear();
    recordedCommentViews.clear();
    commentViewCounts.clear();
    commentViewDay = null;
    pendingViews.clear();
    recordedViews.clear();
    viewCounts.clear();
    viewDay = null;
  }

  void queueView(String id) {
    if (legacyBackend || !mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    if (viewDay != today) {
      recordedViews.clear();
      viewDay = today;
    }
    if (recordedViews.contains(id) || !pendingViews.add(id)) return;
    if (viewTimer?.isActive != true) {
      viewTimer = Timer(const Duration(milliseconds: 600), flushViews);
    }
  }

  Future<void> flushViews() async {
    final uid = db.auth.currentUser?.id;
    if (!mounted || uid == null || uid != loadedUser || pendingViews.isEmpty) return;
    final batch = pendingViews.take(25).toList();
    pendingViews.removeAll(batch);
    try {
      final rows = await db.rpc('fam_record_post_views', params: {'ids': batch}) as List;
      if (!mounted || db.auth.currentUser?.id != uid) return;
      updatePostDetail(() {
        recordedViews.addAll(batch);
        for (final row in rows) {
          viewCounts[row['post_id'] as String] = (row['view_count'] as num).toInt();
        }
      });
    } catch (_) {
      // The next visible impression retries without interrupting the feed.
    }
    if (mounted && pendingViews.isNotEmpty && viewTimer?.isActive != true) {
      viewTimer = Timer(const Duration(milliseconds: 600), flushViews);
    }
  }

  Widget feedCard(Map<String,dynamic> p, {String? highlightedComment}) => PostImpression(
    key: ValueKey(p['id']), onVisible: () => queueView(p['id'] as String),
    child: buildFeedCard(p, highlightedComment: highlightedComment),
  );

  Widget buildFeedCard(Map<String,dynamic> p, {String? highlightedComment}) {
    final id=p['id'].toString();
    final uid=p['author_id'].toString();
    final label=feedNames[uid]??directory.where((d)=>d['user_id']==uid).firstOrNull?['display_name']?.toString()??'Alumni';
    final comments = feedComments[id] ?? [];
    final commentIds = comments.map((c) => c['id']).toSet();
    final children = <String?, List<Map<String, dynamic>>>{};
    for (final comment in comments) {
      final parent = comment['parent_id'] as String?;
      (children[commentIds.contains(parent) ? parent : null] ??= []).add(comment);
    }
    final metrics = feedMetrics[id];
    final totalComments = metrics?['comments'] ?? 0;
    final liked = metrics?['liked'] == true;
    return Container(color: Colors.white, child: Column(children:[Padding(padding: const EdgeInsets.fromLTRB(12,12,10,2), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children:[profileLink(uid, label, avatar(label,uid:uid,radius:21)), const SizedBox(width:10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children:[
      Row(children:[Flexible(child: profileLink(uid, label, Text(label, maxLines:1, overflow:TextOverflow.ellipsis, style:const TextStyle(fontWeight:FontWeight.w700,fontSize:15)))), const SizedBox(width:6), Text('· ${relativeTime(p['created_at'])}',style:const TextStyle(color:Colors.grey,fontSize:12)), const Spacer(), PopupMenuButton<String>(enabled:!busy,onSelected:(v) {
        switch (v) {
          case 'report': reportPost(p);
          case 'photo': run(() => attachPostPhoto(p));
          case 'block':
          case 'mute': setMemberPreference(uid, label, v);
          default: managePost(p, v);
        }
      },itemBuilder:(_)=>[if(uid!=db.auth.currentUser?.id) ...[
        const PopupMenuItem(value:'report',child:Text('Laporkan postingan')),
        if (!legacyBackend) const PopupMenuItem(value:'mute',child:Text('Mute alumni')),
        if (!legacyBackend) const PopupMenuItem(value:'block',child:Text('Blokir alumni')),
      ],
      if (canAttachPostPhoto && uid == db.auth.currentUser?.id &&
          p['is_repost'] != true && p['photo_attached'] != true)
        const PopupMenuItem(value: 'photo', child: Text('Tambahkan foto')),
      if(uid==db.auth.currentUser?.id && p['is_repost'] != true) const PopupMenuItem(value:'edit',child:Text('Edit postingan')),if(uid==db.auth.currentUser?.id || isAdmin) const PopupMenuItem(value:'delete',child:Text('Hapus postingan'))])]),
      const SizedBox(height:4),
      if (p['is_repost'] == true) const Text('Memposting ulang', style: TextStyle(color: Colors.grey)),
      if (p['is_repost'] != true) mentionText(p['body'].toString(), style: const TextStyle(fontSize: 15, height: 1.4)),
      if (PostPhotoClient.enabled && p['photo_attached'] == true)
        PostPhoto(key: ValueKey(id), id: id, readToken: () => db.auth.currentSession?.accessToken),
      if (p['body'].toString().startsWith(promotionPrefix)) promotionContact(p['body'].toString()),
      if (p['poll_options'] != null) pollCard(p),
      if (p['original_post_id'] != null || p['is_repost'] == true)
        originalPost(p['original'] as Map<String, dynamic>?),
      Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
        actionIcon(Icons.chat_bubble_outline, '$totalComments', 'Balas postingan', busy ? null : () => writeComment(p)),
        if (!legacyBackend) actionIcon(Icons.repeat, null, 'Repost atau kutip', busy ? null : () => sharePost(p)),
        actionIcon(liked?Icons.favorite:Icons.favorite_border, '${metrics?['likes'] ?? 0}', 'Suka', busy || metrics == null || pendingLikes.contains(id) ? null:()=>toggleLike(p), active:liked),
        if (!legacyBackend) actionIcon(Icons.bar_chart, '${viewCounts[id] ?? p['view_count'] ?? 0}', 'Tayangan', null),
        actionIcon(savedIds.contains(id) ? Icons.bookmark : Icons.bookmark_border, null, 'Simpan postingan', busy ? null : () => run(() => toggleSaved(p)), active: savedIds.contains(id)),
        actionIcon(Icons.ios_share, null, 'Bagikan', () async {
          final original = p['original'] as Map<String, dynamic>?;
          final text = p['is_repost'] == true ? (original?['body'] ?? '') : p['body'];
          await Clipboard.setData(ClipboardData(text: text.toString()));
          if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Teks postingan disalin')));
        }),
      ]),
      if(totalComments != 0 || pendingCommentText.containsKey(id)) Align(alignment: Alignment.centerLeft, child: TextButton(
        onPressed: busy ? null : () => toggleComments(id),
        child: Text(expanded.contains(id) ? 'Sembunyikan komentar' : 'Lihat $totalComments komentar'))),
      if(expanded.contains(id)) Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        for (final c in children[null] ?? []) commentRow(p, c, children, highlightedComment: highlightedComment),
        if (pendingCommentText[id] case final text?) ListTile(dense: true, title: Text(text), subtitle: const Text('Mengirim…')),
        if (moreComments.contains(id)) TextButton(
          onPressed: busy ? null : () => quietly('comments:$id', () async { await loadComments(id, append: true); if (mounted) updatePostDetail(() {}); }),
          child: const Text('Muat komentar berikutnya'),
        ),
        TextButton.icon(onPressed:busy?null:()=>writeComment(p),icon:const Icon(Icons.edit_outlined),label:const Text('Tulis komentar...')),
      ])),
    ])),])), const Divider(height:1, thickness:0.6, color: Color(0xFFEFF3F4))]));
  }

  final Map<String, String> avatarUrls = {};
  final Map<String, Uint8List> avatarBytes = {};
  final Map<String, DateTime> avatarExpires = {};
  final Set<String> avatarsLoading = {};
  static const avatarUrlSeconds = 600;

  Future<void> loadAvatars(Iterable<String> ids) async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    final now = DateTime.now();
    final batch = ids.toSet().where((id) =>
        id.isNotEmpty && !(avatarExpires[id]?.isAfter(now) ?? false) && avatarsLoading.add(id)).toList();
    if (batch.isEmpty) return;
    try {
      final rows = await db.storage.from('fam-avatars').createSignedUrls(
        [for (final id in batch) '$id/avatar'], avatarUrlSeconds,
      );
      if (!mounted || db.auth.currentUser?.id != uid) return;
      final found = {
        for (final row in rows)
          if (row.path.endsWith('/avatar') && Uri.tryParse(row.signedUrl)?.queryParameters['token'] != null)
            row.path.split('/').first: row.signedUrl,
      };
      setState(() {
        for (final id in batch) {
          final url = found[id];
          if (url == null) {
            avatarUrls.remove(id);
          } else {
            avatarUrls[id] = url;
          }
          avatarExpires[id] = now.add(Duration(seconds: url == null ? 120 : avatarUrlSeconds - 45));
        }
      });
    } on StorageException {
      // A missing or unavailable avatar does not block the feed.
    } finally {
      if (db.auth.currentUser?.id == uid) avatarsLoading.removeAll(batch);
    }
  }

  Uint8List? uploadedBanner;

  Widget profileBanner(String owner, String viewer) => AlumniBannerImage(
    key: ValueKey((owner, viewer)),
    uploadedBytes: owner == viewer ? uploadedBanner : null,
    load: () async {
      if (db.auth.currentUser?.id != viewer) return null;
      final bytes = await db.storage.from('fam-avatars').download('$owner/banner');
      return mounted && db.auth.currentUser?.id == viewer ? bytes : null;
    },
  );

  bool bannerEditorOpen = false;

  Future<void> editBanner() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || bannerEditorOpen) return;
    bannerEditorOpen = true;
    try {
      final image = await PostPhotoDraft.pick();
      if (image == null || !mounted || db.auth.currentUser?.id != uid) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Pratinjau banner'),
          scrollable: true,
          content: SizedBox(
            width: 540,
            child: AspectRatio(
              aspectRatio: 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(image.bytes, fit: BoxFit.cover),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan banner')),
          ],
        ),
      );
      if (confirmed != true || !mounted || db.auth.currentUser?.id != uid) return;
      await run(() async {
        await db.storage.from('fam-avatars').uploadBinary(
          '$uid/banner', image.bytes,
          fileOptions: FileOptions(upsert: true, contentType: image.contentType, cacheControl: '0'),
        );
        if (!mounted || db.auth.currentUser?.id != uid) return;
        setState(() => uploadedBanner = image.bytes);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Banner profil tersimpan.')));
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => message = error.message);
    } on PlatformException catch (_) {
      if (mounted) setState(() => message = 'Pemilih gambar tidak dapat dibuka.');
    } finally {
      bannerEditorOpen = false;
    }
  }

  Future<void> editProfile() async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    final membership = members.where((r) => r['school_id'] == sid && r['user_id'] == uid).firstOrNull;
    if (uid == null || sid == null || membership == null) return;
    String n = membership['display_name']?.toString() ?? '';
    String y = membership['graduation_year']?.toString() ?? '';
    String bio = membership['bio']?.toString() ?? '';
    String handle = membership['mention_handle']?.toString() ?? '';
    String batch = membership['cohort_number']?.toString() ?? '';
    final supportsBio = membership.containsKey('bio');
    String c = membership['city']?.toString() ?? '';
    String p = membership['profession']?.toString() ?? '';
    final supportsContact = membership.containsKey('gender') && membership.containsKey('whatsapp_number');
    String gender = membership['gender'] as String? ?? '';
    String whatsappNumber = membership['whatsapp_number'] as String? ?? '';
    final key = GlobalKey<FormState>();
    final result = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Edit profil'),
      content: SizedBox(width: 440, child: Form(key: key, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(initialValue: n, maxLength: 100, decoration: const InputDecoration(labelText: 'Nama lengkap'), onChanged: (v) => n = v, validator: (v) => (v ?? '').trim().length < 2 ? 'Masukkan nama lengkap' : null),
        const SizedBox(height: 12),
        if (supportsBio) ...[
          TextFormField(initialValue: handle, maxLength: 30, decoration: const InputDecoration(labelText: 'Username', prefixText: '@'), onChanged: (v) => handle = v, validator: (v) => RegExp(r'^[a-z0-9_]{3,30}$').hasMatch((v ?? '').trim().toLowerCase()) ? null : 'Gunakan 3–30 huruf, angka atau garis bawah.'),
          TextFormField(initialValue: bio, maxLength: 160, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Bio (opsional)'), onChanged: (v) => bio = v),
          TextFormField(initialValue: batch, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Angkatan ke- (opsional)'), onChanged: (v) => batch = v, validator: (v) { final t = (v ?? '').trim(); final n = int.tryParse(t); return t.isNotEmpty && (n == null || n < 1 || n > 999) ? 'Angkatan tidak valid' : null; }),
          const SizedBox(height: 12),
        ],
        TextFormField(initialValue: y, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Tahun kelulusan'), onChanged: (v) => y = v, validator: (v) { final t = (v ?? '').trim(); final a = int.tryParse(t); return t.isNotEmpty && (a == null || a < 1900 || a > DateTime.now().year) ? 'Tahun kelulusan tidak valid' : null; }),
        const SizedBox(height: 12),
        TextFormField(initialValue: c, maxLength: 100, decoration: const InputDecoration(labelText: 'Kota domisili'), onChanged: (v) => c = v),
        const SizedBox(height: 12),
        TextFormField(initialValue: p, maxLength: 100, decoration: const InputDecoration(labelText: 'Profesi'), onChanged: (v) => p = v),
        if (supportsContact) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: gender,
            decoration: const InputDecoration(labelText: 'Jenis kelamin'),
            items: [
              const DropdownMenuItem(value: '', child: Text('Tidak dicantumkan')),
              for (final option in alumniGenderLabels.entries)
                DropdownMenuItem(value: option.key, child: Text(option.value)),
            ],
            onChanged: (value) => gender = value ?? '',
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: whatsappNumber,
            maxLength: 32,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Nomor WhatsApp',
              helperText: 'Opsional. Nomor terlihat oleh alumni terverifikasi.',
              helperMaxLines: 2,
              hintText: '08… atau +62…',
            ),
            onChanged: (value) => whatsappNumber = value,
            validator: (value) => (value ?? '').trim().isNotEmpty && normalizeWhatsApp(value!) == null
                ? 'Masukkan nomor WhatsApp yang valid.'
                : null,
          ),
        ],
      ])))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')), FilledButton(onPressed: () { if (key.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('Simpan perubahan'))],
    ));
    if (result != true || !mounted || db.auth.currentUser?.id != uid) return;
    await run(() async {
      final updated = await db.from('memberships').update({
        'display_name': n.trim(), 'graduation_year': int.tryParse(y.trim()), 'city': c.trim(), 'profession': p.trim(),
        if (supportsBio) ...{'bio': bio.trim(), 'mention_handle': handle.trim().toLowerCase(), 'cohort_number': int.tryParse(batch.trim())},
        if (supportsContact) ...{
          'gender': gender.isEmpty ? null : gender,
          'whatsapp_number': normalizeWhatsApp(whatsappNumber),
        },
      }).eq('school_id', sid).eq('user_id', uid).select().single();
      if (!mounted || db.auth.currentUser?.id != uid) return;
      setState(() { members = members.map((r) => r['school_id'] == sid && r['user_id'] == uid ? updated : r).toList(); });
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profil berhasil diperbarui.')));
    });
  }

  bool get canAttachPostPhoto => !legacyBackend && PostPhotoClient.enabled;

  Future<void> uploadPostPhoto(String postId, String uid, PostPhotoDraft photo) async {
    final session = db.auth.currentSession;
    if (!mounted || session == null || session.user.id != uid) {
      throw const FormatException('Sesi berakhir. Silakan masuk kembali.');
    }
    final status = await PostPhotoClient.put(postId, session.accessToken, photo.bytes, photo.contentType);
    if (status == 200 || status == 201) return;
    throw FormatException(switch (status) {
      401 => 'Sesi berakhir. Silakan masuk kembali.',
      403 || 404 => 'Postingan ini tidak dapat menerima foto.',
      409 => 'Postingan sudah memiliki foto lain.',
      413 => 'Foto maksimal 2 MB.',
      415 => 'Foto tidak valid. Gunakan JPG, PNG, atau WebP.',
      _ => 'Foto belum terunggah. Silakan coba lagi.',
    });
  }

  Future<void> attachPostPhoto(Map<String, dynamic> postRow) async {
    final uid = db.auth.currentUser?.id;
    final id = postRow['id'] as String;
    if (uid == null || postRow['author_id'] != uid) return;
    try {
      final photo = await PostPhotoDraft.pick();
      if (photo == null || !mounted || db.auth.currentUser?.id != uid) return;
      await uploadPostPhoto(id, uid, photo);
      if (!mounted || db.auth.currentUser?.id != uid) return;
      setState(() {
        postRow['photo_attached'] = true;
        for (final list in [posts, savedPosts, foundPosts]) {
          for (final row in list.where((row) => row['id'] == id)) {
            row['photo_attached'] = true;
          }
        }
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => message = error.message);
    }
  }

  Future<void> uploadAvatar() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    final image = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (image == null || !mounted || db.auth.currentUser?.id != uid) return;
    final bytes = await image.readAsBytes();
    if (bytes.length > 2097152) {
      if (mounted) setState(() => message = 'Foto maksimal 2 MB.');
      return;
    }
    final mime = bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255 ? 'image/jpeg' :
      bytes.length >= 8 && bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71 ? 'image/png' :
      bytes.length >= 12 && String.fromCharCodes(bytes.sublist(0,4)) == 'RIFF' && String.fromCharCodes(bytes.sublist(8,12)) == 'WEBP' ? 'image/webp' : null;
    if (mime == null) { if (mounted) setState(() => message = 'Gunakan foto JPG, PNG atau WebP.'); return; }
    await db.storage.from('fam-avatars').uploadBinary('$uid/avatar', bytes, fileOptions: FileOptions(upsert: true, contentType: mime, cacheControl: '60'));
    if (mounted && db.auth.currentUser?.id == uid) {
      final old = avatarUrls.remove(uid);
      if (old != null) await NetworkImage(old).evict();
      final signed = await db.storage.from('fam-avatars').createSignedUrl('$uid/avatar', avatarUrlSeconds);
      if (!mounted || db.auth.currentUser?.id != uid) return;
      setState(() { avatarUrls[uid] = signed; avatarExpires[uid] = DateTime.now().add(const Duration(seconds: avatarUrlSeconds - 45)); avatarBytes[uid] = bytes; });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Foto profil berhasil disimpan.')));
    }
  }

  Widget avatar(String label, {double radius = 22, String? uid}) {
    final url = avatarUrls[uid];
    return CircleAvatar(radius: radius, backgroundColor: const Color(0xFFDCEFE6), foregroundColor: green, child: ClipOval(child: avatarBytes[uid] != null ? Image.memory(avatarBytes[uid]!, width: radius*2, height: radius*2, fit: BoxFit.cover) : url == null ? Text(label.trim().isEmpty ? 'A' : label.trim().substring(0,1).toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800)) : Image.network(url, width: radius*2, height: radius*2, fit: BoxFit.cover, errorBuilder: (_, error, stack) => const Icon(Icons.person))));
  }


  Widget banner(String title, String subtitle) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(22),
    decoration: const BoxDecoration(borderRadius: FamUi.panelRadius, color: FamUi.selected),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('FAM / JEPARA', style: TextStyle(color: FamUi.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
      const SizedBox(height: 14),
      Text(title, style: const TextStyle(color: FamUi.text, fontSize: 27, height: 1.15, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text(subtitle, style: const TextStyle(color: FamUi.muted, height: 1.5)),
    ]),
  );

  Widget heading(String title, String subtitle) => Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(subtitle, style: const TextStyle(color: Color(0xFF65796F), fontSize: 11, letterSpacing: 1.3, fontWeight: FontWeight.w700)), const SizedBox(height: 4), Text(title, style: const TextStyle(color: green, fontSize: 26, fontWeight: FontWeight.w800))]));

  Future<void> refreshPublishedPost(String id, String uid, String sid, {int? preview}) async {
    final row = await db.from('posts').select(activePostFields).eq('id', id).eq('school_id', sid).single();
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
    updatePostDetail(() {
      if (preview != null) pendingPostText.remove(preview);
      posts = [row, ...posts.where((p) => p['id'] != id)];
      if (row['body'].toString().startsWith(promotionPrefix)) promotions = [row, ...promotions.where((p) => p['id'] != id)];
      final member = members.where((m) => m['user_id'] == uid && m['school_id'] == sid).firstOrNull;
      if (member != null) feedNames[uid] = member['display_name'].toString();
    });
    await loadInteractions([row]);
    if (mounted && db.auth.currentUser?.id == uid) updatePostDetail(() {});
  }

  Future<void> submitFeed() async {
    final value = post.value;
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (busy || feedSubmitting || uid == null || sid == null || value.text.trim().isEmpty || value.text.length > 2000) return;
    feedSubmitting = true;
    final preview = ++pendingPostSequence;
    updatePostDetail(() => pendingPostText[preview] = value.text.trim());
    try {
      final row = await db.from('posts').insert({
        'school_id': sid, 'body': value.text.trim(),
        if (pollOptions != null) ...{
          'poll_options': pollOptions,
          'poll_closes_at': DateTime.now().toUtc().add(Duration(hours: pollHours)).toIso8601String(),
        },
      }).select('id').single();
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      if (post.value == value) {
        post.clear();
        setState(() => pollOptions = null);
      }
      await quietly('published:${row['id']}', () => refreshPublishedPost(row['id'] as String, uid, sid, preview: preview));
    } catch (_) {
      if (mounted && db.auth.currentUser?.id == uid) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Postingan gagal dikirim. Coba lagi.')));
      }
    } finally {
      feedSubmitting = false;
      if (mounted && db.auth.currentUser?.id == uid) updatePostDetail(() => pendingPostText.remove(preview));
    }
  }

  Future<void> publishPopupText(String uid, String sid, String body, List<String>? options, int hours) async {
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
    final preview = ++pendingPostSequence;
    updatePostDetail(() => pendingPostText[preview] = body);
    try {
      final row = await db.from('posts').insert({
        'school_id': sid, 'body': body,
        if (options != null) ...{
          'poll_options': options,
          'poll_closes_at': DateTime.now().toUtc().add(Duration(hours: hours)).toIso8601String(),
        },
      }).select('id').single();
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      await quietly('published:${row['id']}', () => refreshPublishedPost(row['id'] as String, uid, sid, preview: preview));
    } catch (_) {
      if (mounted && db.auth.currentUser?.id == uid && school == sid) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: const Text('Postingan gagal dikirim.'), action: SnackBarAction(label: 'Salin draf', onPressed: () { Clipboard.setData(ClipboardData(text: body)); })));
      }
    } finally {
      if (mounted && db.auth.currentUser?.id == uid) updatePostDetail(() => pendingPostText.remove(preview));
    }
  }

  bool composerOpen = false;

  Future<void> openPostComposer(String uid, String label, {bool fromFeed = false, bool promote = false}) async {
    final sid = school;
    if (sid == null || db.auth.currentUser?.id != uid || composerOpen) return;
    composerOpen = true;
    final draft = TextEditingController(text: fromFeed ? post.text : '');
    final product = TextEditingController();
    final price = TextEditingController();
    final whatsapp = TextEditingController();
    var promotion = promote;
    var consent = false;
    List<String>? options = fromFeed ? pollOptions : null;
    var hours = fromFeed ? pollHours : 24;
    PostPhotoDraft? photo;
    String? savedPostId;
    String? error;
    var sending = false;
    var picking = false;
    String? queuedText;
    List<String>? queuedOptions;
    var queuedHours = 24;

    try {
      if (fromFeed) {
        try {
          photo = await PostPhotoDraft.pick();
          if (photo == null) return;
        } on FormatException catch (problem) {
          error = problem.message;
        } catch (_) {
          error = 'Galeri tidak dapat dibuka. Coba lagi.';
        }
      }
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      final navigator = Navigator.of(context, rootNavigator: true);
      final route = DialogRoute<bool>(
        context: context,
        barrierDismissible: false,
        barrierColor: FamUi.scrim,
        builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
          final saved = savedPostId != null;
          final editing = !sending && !picking && !saved;
          Future<void> submitDraft() async {
            final value = draft.value;
            if (sending || picking || (!promotion && photo == null && value.text.trim().isEmpty) || value.text.length > 2000) return;
            var body = value.text.trim();
            if (promotion && savedPostId == null) {
              var number = whatsapp.text.trim().replaceAll(RegExp(r'[ +()-]'), '');
              if (number.startsWith('0')) number = '62${number.substring(1)}';
              if (!consent || product.text.trim().isEmpty || price.text.trim().isEmpty || !RegExp(r'^[1-9][0-9]{7,14}
            if (photo == null && savedPostId == null) {
              if (db.auth.currentUser?.id != uid || school != sid) return;
              sending = true;
              queuedText = body;
              queuedOptions = options == null ? null : List<String>.of(options!);
              queuedHours = hours;
              Navigator.pop(ctx, true);
              return;
            }
update(() { sending = true; error = null; });
                              try {
                                if (db.auth.currentUser?.id != uid || school != sid) {
                                  throw const FormatException('Sesi berakhir. Silakan masuk kembali.');
                                }
                                if (savedPostId == null) {
                                  final caption = body;
                                  final row = await db.from('posts').insert({
                                    'school_id': sid,
                                    'body': caption.isEmpty ? 'Foto' : caption,
                                    if (options != null) ...{
                                      'poll_options': options,
                                      'poll_closes_at': DateTime.now().toUtc().add(Duration(hours: hours)).toIso8601String(),
                                    },
                                  }).select('id').single();
                                  savedPostId = row['id'] as String;
                                }
                                final attachment = photo;
                                if (attachment != null) await uploadPostPhoto(savedPostId!, uid, attachment);
                                if (ctx.mounted) Navigator.pop(ctx, true);
                              } catch (problem) {
                                if (ctx.mounted) update(() {
                                  sending = false;
                                  final detail = problem is FormatException ? problem.message
                                      : savedPostId != null ? 'Foto belum terunggah. Silakan coba lagi.'
                                      : 'Postingan gagal dikirim. Silakan coba lagi.';
                                  error = savedPostId == null ? detail : 'Postingan tersimpan. $detail';
                                });
                              }
                            
          }
          return PopScope(
            canPop: !sending,
            child: Dialog(
              alignment: Alignment.topCenter,
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      IconButton(tooltip: 'Tutup', onPressed: sending ? null : () => Navigator.pop(ctx, false),
                        icon: const Icon(Icons.close)),
                      const SizedBox(width: 8),
                      const Text('Buat postingan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ]),
                    const SizedBox(height: 12),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      avatar(label, uid: uid),
                      const SizedBox(width: 12),
                      Expanded(child: CallbackShortcuts(bindings: {const SingleActivator(LogicalKeyboardKey.enter): () { unawaited(submitDraft()); }}, child: TextField(controller: draft, autofocus: !fromFeed, enabled: editing,
                        minLines: 3, maxLines: 8, maxLength: 2000,
                        textInputAction: TextInputAction.send, onSubmitted: (_) => unawaited(submitDraft()),
                        decoration: const InputDecoration(hintText: 'Apa yang sedang terjadi?',
                          border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 10, horizontal: 4), filled: false)))),
                    ]),
                    SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Jualan / Promosi usaha'), value: promotion, onChanged: editing ? (v) => update(() { promotion = v; if (v) options = null; }) : null),
                    if (promotion) ...[
                      TextField(controller: product, enabled: editing, maxLength: 100, decoration: const InputDecoration(labelText: 'Nama produk / jasa')),
                      TextField(controller: price, enabled: editing, maxLength: 40, decoration: const InputDecoration(labelText: 'Harga (contoh Rp75.000)')),
                      TextField(controller: whatsapp, enabled: editing, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor WhatsApp (08… atau +62…)')),
                      CheckboxListTile(contentPadding: EdgeInsets.zero, value: consent, onChanged: editing ? (v) => update(() => consent = v == true) : null, title: const Text('Saya setuju nomor WhatsApp ini dipublikasikan kepada alumni.')),
                    ],
                    if (photo != null) ...[
                      const SizedBox(height: 8),
                      Stack(alignment: Alignment.topRight, children: [
                        SizedBox(
                          width: double.infinity,
                          child: ClipRRect(
                            borderRadius: FamUi.panelRadius,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 300),
                              child: Image.memory(photo!.bytes, fit: BoxFit.contain, semanticLabel: 'Pratinjau foto'),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Hapus foto',
                          style: IconButton.styleFrom(backgroundColor: Colors.white),
                          onPressed: editing ? () => update(() { photo = null; error = null; }) : null,
                          icon: const Icon(Icons.close),
                        ),
                      ]),
                      Text(photo!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                    if (options != null) ListTile(
                      title: Text(options!.join(' · ')),
                      subtitle: Text('Polling · $hours jam'),
                      trailing: IconButton(tooltip: 'Hapus polling',
                        onPressed: editing ? () => update(() => options = null) : null,
                        icon: const Icon(Icons.close)),
                    ),
                    if (error != null) Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                    ),
                    if (sending) const LinearProgressIndicator(),
                    const SizedBox(height: 10),
                    const Divider(height: 1, thickness: 0.7, color: Color(0xFFEFF1F0)),
                    const SizedBox(height: 10),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: draft,
                      builder: (context, value, child) => Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: 8,
                        children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            if (canAttachPostPhoto)
                              IconButton(
                                tooltip: photo == null ? 'Tambahkan foto' : 'Ganti foto',
                                icon: const Icon(Icons.image_outlined),
                                onPressed: !editing ? null : () async {
                                  update(() { picking = true; error = null; });
                                  try {
                                    final selected = await PostPhotoDraft.pick();
                                    if (ctx.mounted && selected != null) update(() => photo = selected);
                                  } on FormatException catch (problem) {
                                    if (ctx.mounted) update(() => error = problem.message);
                                  } catch (_) {
                                    if (ctx.mounted) update(() => error = 'Galeri tidak dapat dibuka. Coba lagi.');
                                  } finally {
                                    if (ctx.mounted) update(() => picking = false);
                                  }
                                },
                              ),
                            if (!legacyBackend) IconButton(tooltip: 'Sebut alumni', icon: const Icon(Icons.alternate_email),
                              onPressed: editing ? () => insertMention(draft, 2000) : null),
                            if (!legacyBackend && !promotion) IconButton(tooltip: 'Buat polling', icon: const Icon(Icons.poll_outlined),
                              onPressed: !editing ? null : () async {
                                final result = await showDialog<(List<String>, int, String)>(
                                  context: ctx, builder: (_) => PollEditor(options: options ?? [], hours: hours, question: draft.text),
                                );
                                if (ctx.mounted && result != null) update(() { options = result.$1; hours = result.$2; draft.text = result.$3; });
                              }),
                          ]),
                          FilledButton(
                            onPressed: sending || picking || (!promotion && photo == null && value.text.trim().isEmpty) || value.text.length > 2000 ? null : submitDraft,
                             style: FilledButton.styleFrom(shape: FamUi.controlShape),
                            child: Text(sending ? 'Mengirim…' : saved ? 'Coba unggah lagi' : 'Posting'),
                          ),
                        ],
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          );
        }),
      );
      await navigator.push(route);
      await route.completed;
      if (queuedText != null && mounted && db.auth.currentUser?.id == uid && school == sid) {
        returnToCommunityTab(0);
        unawaited(publishPopupText(uid, sid, queuedText!, queuedOptions, queuedHours));
      }
      if (savedPostId != null && mounted && db.auth.currentUser?.id == uid && school == sid) {
        if (fromFeed) {
          post.clear();
          setState(() => pollOptions = null);
        }
        returnToCommunityTab(0);
        await quietly('published:$savedPostId', () => refreshPublishedPost(savedPostId!, uid, sid));
      }
    } finally {
      draft.dispose();
      product.dispose();
      price.dispose();
      whatsapp.dispose();
      composerOpen = false;
    }
  }

  final FocusNode composerFocus = FocusNode();
  Widget desktopLayout(Widget center, String uid, String label, {String? destination}) {
    final tabs = [
      (Icons.home_outlined, 'Beranda', 'Beranda'),
      (Icons.people_outline, 'Alumni', 'Direktori alumni'),
      (Icons.person_outline, 'Profil', 'Profil saya'),
      (Icons.notifications_outlined, 'Notifikasi', 'Notifikasi'),
      (Icons.bookmark_border, 'Tersimpan', 'Tersimpan'),
      (Icons.search, 'Jelajahi', 'Jelajahi'),
      (Icons.storefront_outlined, 'UMKM Alumni', 'UMKM Alumni'),
    ];
    final active = destination ?? tabs[tab].$2;

    void searchFromSidebar() {
      returnToCommunity();
      setState(() => tab = 5);
      run(() => searchPosts());
    }

    Widget navItem(String title, Widget icon, VoidCallback onTap) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      minLeadingWidth: 24,
      horizontalTitleGap: 12,
      minTileHeight: 54,
      selected: active == title,
      selectedTileColor: FamUi.selected,
      selectedColor: FamUi.primary,
      hoverColor: const Color(0xFFF3F7F5),
      shape: RoundedRectangleBorder(borderRadius: FamUi.panelRadius),
      leading: icon,
      title: Text(title, style: TextStyle(
        fontSize: 18,
         fontWeight: active == title ? FontWeight.w700 : FontWeight.w500,
      )),
      onTap: onTap,
    );

    return _DesktopScrollFrame(
      child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1262),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const ValueKey('community-desktop-nav'),
              width: (MediaQuery.sizeOf(context).width * 260 / 1262).clamp(216.0, 260.0).toDouble(),
              child: LayoutBuilder(builder: (context, constraints) {
                final compact = constraints.maxHeight < 660;
                final visible = constraints.maxHeight < 460 ? [0, 3] :
                    compact ? [0, 5, 3, 2] : [0, 5, 1, 3, 4, 2];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(6, 4, 6, compact ? 4 : 14),
                      child: Row(children: [
                        famLogo(36),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('FAM FALUJA',
                          style: TextStyle(color: green, fontSize: 17, fontWeight: FontWeight.w800))),
                      ]),
                    ),
                    for (final index in visible)
                      navItem(tabs[index].$2, index == 3 ? notificationIcon() : Icon(tabs[index].$1),
                        () => returnToCommunityTab(index)),
                    PopupMenuButton<String>(
                      tooltip: 'Lainnya',
                      position: PopupMenuPosition.under,
                      constraints: BoxConstraints.tightFor(width: constraints.maxWidth - 28),
                      onSelected: (value) {
                        if (value == 'bulletin') { openBulletin(); }
                        else if (value == 'agenda') { openBulletin(agenda: true); }
                        else if (value == 'admin') { openAdmin(); }
                        else { returnToCommunityTab(int.parse(value)); }
                      },
                      itemBuilder: (_) => [
                        for (final (index, item) in tabs.indexed)
                          if (!visible.contains(index))
                            PopupMenuItem(value: '$index', child: Text(item.$2)),
                        if (!legacyBackend) ...[
                          const PopupMenuItem(value: 'bulletin', child: Text('Pengumuman FAM')),
                          const PopupMenuItem(value: 'agenda', child: Text('Agenda alumni')),
                        ],
                        if (isAdmin) const PopupMenuItem(value: 'admin', child: Text('Admin FAM')),
                      ],
                      child: const ListTile(
                        contentPadding: EdgeInsets.symmetric(horizontal: 12),
                        leading: Icon(Icons.more_horiz),
                        title: Text('Lainnya', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: busy ? null : () => openPostComposer(uid, label),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: FamUi.controlShape),
                      child: const Text('Posting'),
                    ),
                    const Spacer(),
                    PopupMenuButton<String>(
                      tooltip: 'Menu akun',
                      offset: const Offset(0, -210),
                      constraints: const BoxConstraints(minWidth: 250, maxWidth: 320),
                      onSelected: (value) {
                        if (value == 'profile') { returnToCommunityTab(2); }
                        if (value == 'logout' && !busy) { returnToCommunityTab(0); run(signOut); }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(enabled: false, child: Row(children: [avatar(label, uid: uid), const SizedBox(width: 12), Expanded(child: Text(label, style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w700))), const Icon(Icons.check, color: green)])),
                        const PopupMenuDivider(),
                        const PopupMenuItem(value: 'profile', child: Text('Profil saya')),
                        PopupMenuItem(value: 'logout', enabled: !busy, child: Text('Keluar dari $label')),
                      ],
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                        leading: avatar(label, uid: uid),
                        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: const Text('Anggota FAM'),
                        trailing: const Icon(Icons.more_horiz),
                      ),
                    ),
                  ]),
                );
              }),
            ),
            const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFF0F2F1)),
            Expanded(
              child: SizedBox(
                key: const ValueKey('community-desktop-content'),
                child: destination != null || tab == 5 ? center : Column(children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                    child: Text(tabs[tab].$3,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                  const Divider(height: 1, color: Color(0xFFF0F2F1)),
                  Expanded(child: center),
                ]),
              ),
            ),
            const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFF0F2F1)),
            SizedBox(
              key: const ValueKey('community-desktop-discovery'),
              width: (MediaQuery.sizeOf(context).width * 400 / 1262).clamp(320.0, 400.0).toDouble(),
              child: NotificationListener<ScrollNotification>(
                onNotification: (_) => true,
                child: ListView(
                primary: false,
                padding: const EdgeInsets.all(16),
                children: [
                  if (destination != null || tab != 5) ...[
                  TextField(
                    key: const ValueKey('desktop-search'),
                    onChanged: (value) {
                      postSearch = value;
                      postSearchEditor.text = value;
                    },
                    onSubmitted: (_) => searchFromSidebar(),
                    decoration: InputDecoration(
                      hintText: 'Cari postingan atau alumni',
                      filled: true,
                      fillColor: FamUi.field,
                      border: const OutlineInputBorder(borderRadius: FamUi.controlRadius, borderSide: FamUi.controlSide),
                      enabledBorder: const OutlineInputBorder(borderRadius: FamUi.controlRadius, borderSide: FamUi.controlSide),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(tooltip: 'Cari', icon: const Icon(Icons.arrow_forward), onPressed: searchFromSidebar),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ],
                  if (!legacyBackend) trendingPanel(),
                  Card(
                    elevation: 0,
                    color: FamUi.wash,
                    shape: RoundedRectangleBorder(borderRadius: FamUi.panelRadius,
                      side: FamUi.panelSide),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Kenali alumni', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        for (final d in directory.where((d) => d['user_id'] != uid).take(5))
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: avatar(d['display_name'].toString(), uid: d['user_id'].toString(), radius: 18),
                            title: Text(d['display_name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(d['city']?.toString() ?? 'Anggota FAM'),
                            onTap: () => openAlumniProfile(d['user_id'] as String),
                          ),
                        TextButton(onPressed: () => returnToCommunityTab(1), child: const Text('Lihat direktori alumni')),
                      ]),
                    ),
                  ),
                ],
              )),
            ),
          ],
        ),
      ),
    ));
  }

  Widget loginPage(BuildContext context) {
    final wide = kIsWeb && MediaQuery.sizeOf(context).width >= 960 && MediaQuery.sizeOf(context).height >= 520;
    final branding = Container(
      padding: const EdgeInsets.all(48),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [FamUi.selected, FamUi.wash],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                famLogo(76),
                const SizedBox(height: 24),
                const Text('FORUM ALUMNI AL MUTTAQIN', style: TextStyle(
                  color: FamUi.muted, letterSpacing: 1.4, fontWeight: FontWeight.w600,
                )),
                const SizedBox(height: 12),
                const Text('Satu almamater.\nSejuta cerita.', style: TextStyle(
                  color: FamUi.primary, fontSize: 44, height: 1.1, fontWeight: FontWeight.w800,
                )),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> authenticate(bool register) async {
      if (!email.text.trim().contains('@') || password.text.isEmpty) {
        setState(() => message = 'Masukkan email dan kata sandi terlebih dahulu.');
        return;
      }
      await run(() async {
        if (register) {
          final result = await db.auth.signUp(email: email.text.trim(), password: password.text, emailRedirectTo: 'https://mukhulwigati-ui.github.io/alumni-connect/');
          if (result.session != null) { await load(); }
          else if (mounted) { setState(() => message = 'Periksa email untuk konfirmasi, lalu masuk kembali.'); }
        } else {
          await db.auth.signInWithPassword(email: email.text.trim(), password: password.text);
          await load();
        }
      });
    }
    final form = Center(child: SingleChildScrollView(padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 360 ? 16 : 28, vertical: 24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: famLogo(72)),
      const SizedBox(height: 16),
      const Text('Masuk ke FAM FALUJA', textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      const Text('Terhubung kembali dengan keluarga alumni FAM.', textAlign: TextAlign.center, style: TextStyle(color: FamUi.muted)),
      const SizedBox(height: 28),
      if (busy) const LinearProgressIndicator(),
      if (message.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(message, style: const TextStyle(color: FamUi.error))),
      TextField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: const InputDecoration(labelText: 'Email')),
      const SizedBox(height: 14),
      TextField(
        controller: password,
        obscureText: !showPassword,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [AutofillHints.password],
        onSubmitted: (_) { if (!busy) authenticate(false); },
        decoration: InputDecoration(
          labelText: 'Kata sandi',
          suffixIcon: IconButton(
            tooltip: showPassword ? 'Sembunyikan kata sandi' : 'Lihat kata sandi',
            onPressed: () => setState(() => showPassword = !showPassword),
            icon: Icon(showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          ),
        ),
      ),
      const SizedBox(height: 20),
      SizedBox(height: 52, child: FilledButton(onPressed: busy ? null : () => authenticate(false), child: const Text('Masuk'))),
      const SizedBox(height: 12),
      SizedBox(height: 52, child: OutlinedButton(onPressed: busy ? null : () => authenticate(true), child: const Text('Buat akun baru'))),
      const SizedBox(height: 30),
      const Text('Forum Alumni Al Muttaqin • Jepara', textAlign: TextAlign.center, style: TextStyle(color: FamUi.muted, fontSize: 12)),
    ]))));
    return Scaffold(backgroundColor: Colors.white, body: SafeArea(child: wide
      ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: 11, child: branding), Expanded(flex: 9, child: form)])
      : form));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) {
      final user = db.auth.currentUser;
      if (user == null) return loginPage(context);
      if (loadedUser != user.id && !busy && message.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !busy && loadedUser != user.id) run(load); });
      }
      // Keep the initial authenticated loading state independent of membership layout.
      if (loadedUser != user.id && (busy || message.isEmpty)) {
        return Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(child: Center(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              famLogo(76),
              const SizedBox(height: 20),
              const SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: green)),
            ],
          ))),
        );
      }
      final membership = members.where((r) => r['school_id'] == school && r['user_id'] == user.id).firstOrNull;
      final approved = membership?['status'] == 'approved';
      final desktop = approved && MediaQuery.sizeOf(context).width >= desktopBreakpoint;
      return Scaffold(
        backgroundColor: Colors.white,
        bottomNavigationBar: approved && !desktop ? NavigationBar(selectedIndex: tab >= 5 ? 1 : tab, onDestinationSelected: selectTab, destinations: [const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home, color: green), label: 'Beranda'), const NavigationDestination(icon: Icon(Icons.people_outline), label: 'Alumni'), const NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profil'), NavigationDestination(icon: notificationIcon(), label: 'Notifikasi'), const NavigationDestination(icon: Icon(Icons.bookmark_border), label: 'Simpan')]) : null,
        appBar: desktop ? null : AppBar(toolbarHeight: 68, backgroundColor: FamUi.wash, foregroundColor: FamUi.primary, title: Row(children: [famLogo(40), SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('FAM FALUJA', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: FamUi.primary), overflow: TextOverflow.ellipsis), Text('FORUM ALUMNI AL MUTTAQIN', style: TextStyle(color: FamUi.primary, fontWeight: FontWeight.w600, fontSize: 9, letterSpacing: .7), overflow: TextOverflow.ellipsis)]))]), actions: [
          if (approved) IconButton(tooltip: 'Cari alumni atau postingan', onPressed: () => selectTab(5), icon: const Icon(Icons.search)),
          PopupMenuButton<String>(
            tooltip: 'Menu FAM',
            icon: const Icon(Icons.menu_rounded, size: 28),
            onSelected: (value) {
              switch (value) {
                case 'admin': openAdmin(); break;
                case 'announcement': openBulletin(); break;
                case 'agenda': openBulletin(agenda: true); break;
                case 'profile': selectTab(2); break;
                case 'saved': selectTab(4); break;
                 case 'umkm': selectTab(6); break;
                case 'logout': run(signOut); break;
              }
            },
            itemBuilder: (_) => [
              if (approved) const PopupMenuItem(value: 'profile', child: ListTile(leading: Icon(Icons.person_outline), title: Text('Profil saya'))),
              if (approved) const PopupMenuItem(value: 'umkm', child: ListTile(leading: Icon(Icons.storefront_outlined), title: Text('UMKM Alumni'))),
              if (approved) const PopupMenuItem(value: 'saved', child: ListTile(leading: Icon(Icons.bookmark_border), title: Text('Tersimpan'))),
              if (approved && !legacyBackend) const PopupMenuItem(value: 'announcement', child: ListTile(leading: Icon(Icons.campaign_outlined), title: Text('Pengumuman FAM'))),
              if (approved && !legacyBackend) const PopupMenuItem(value: 'agenda', child: ListTile(leading: Icon(Icons.event_outlined), title: Text('Agenda alumni'))),
              if (approved && isAdmin) const PopupMenuItem(value: 'admin', child: ListTile(leading: Icon(Icons.admin_panel_settings_outlined), title: Text('Admin FAM'))),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'logout', enabled: !busy, child: const ListTile(leading: Icon(Icons.logout), title: Text('Keluar'))),
            ],
          )
        ]),
        body: Builder(builder: (context) {
          final items = <Widget>[

          if (loadedUser != user.id && (busy || message.isEmpty)) const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: Text('Memuat beranda...'))),
          if (busy) const LinearProgressIndicator(),
          if (message.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(message, style: const TextStyle(color: Colors.red))),
            if (loadedUser != user.id && !busy) OutlinedButton(onPressed: () => run(load), child: const Text('Coba lagi')),
            if (loadedUser == user.id) ...[
              if (school == null) const Text('Belum ada sekolah terdaftar. Hubungi pengelola.'),
              if (school != null && membership == null) ...[
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama alumni')),
                TextField(controller: year, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Tahun kelulusan (opsional)')),
                TextField(controller: cohort, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Angkatan ke- (opsional)')),
                TextField(controller: city, decoration: const InputDecoration(labelText: 'Kota domisili')),
                TextField(controller: profession, decoration: const InputDecoration(labelText: 'Profesi')),
                FilledButton(onPressed: busy ? null : () => run(() async {
                  final y = int.tryParse(year.text.trim());
                  final b = int.tryParse(cohort.text.trim());
                  if (cohort.text.trim().isNotEmpty && (b == null || b < 1 || b > 999)) { setState(() => message = 'Angkatan tidak valid.'); return; }
                  if (name.text.trim().length < 2 || (year.text.trim().isNotEmpty && (y == null || y < 1900 || y > 2100))) { setState(() => message = 'Periksa nama dan tahun kelulusan.'); return; }
                  await db.from('memberships').insert({'school_id': school, 'user_id': user.id, 'display_name': name.text.trim(), 'graduation_year': y, if (b != null) 'cohort_number': b, 'city': city.text.trim(), 'profession': profession.text.trim()});
                  await load();
                }), child: const Text('Ajukan keanggotaan')),
              ],
              if (membership != null && membership['status'] != 'approved') Text('Status keanggotaan: ${membership['status']}'),
              if (approved && tab == 0) ...[
                if (!desktop && !legacyBackend) ListTile(leading: const Icon(Icons.campaign_outlined),
                  title: const Text('Pengumuman FAM'), onTap: () => openBulletin()),
                if (!desktop && !legacyBackend) ListTile(leading: const Icon(Icons.event_outlined),
                  title: const Text('Agenda alumni'), onTap: () => openBulletin(agenda: true)),
                Container(color: Colors.white, child: Padding(padding: const EdgeInsets.all(14), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  avatar(membership?['display_name']?.toString() ?? 'Alumni', uid: user.id),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    CallbackShortcuts(bindings: {const SingleActivator(LogicalKeyboardKey.enter): () { unawaited(submitFeed()); }}, child: TextField(controller: post, focusNode: composerFocus, minLines: 1, maxLines: 8, maxLength: 2000, textInputAction: TextInputAction.send, onSubmitted: (_) => unawaited(submitFeed()), decoration: const InputDecoration(hintText: 'Apa yang sedang terjadi?', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 10), counterText: ''))),
                    if (pollOptions != null)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(pollOptions!.join(' · ')),
                        subtitle: Text('Polling · $pollHours jam'),
                        trailing: IconButton(tooltip: 'Hapus polling', icon: const Icon(Icons.close),
                          onPressed: busy ? null : () => setState(() => pollOptions = null)),
                        onTap: busy ? null : editPoll,
                      ),
                    const Divider(height: 16, thickness: 0.6, color: Color(0xFFEFF3F4)),
                    ValueListenableBuilder<TextEditingValue>(valueListenable: post, builder: (context, value, _) => Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      IconButton(tooltip: 'Promosi usaha', icon: const Icon(Icons.storefront_outlined), onPressed: busy ? null : () => openPostComposer(user.id, membership?['display_name']?.toString() ?? 'Alumni', promote: true)),
                      if (canAttachPostPhoto) IconButton(
                        tooltip: 'Posting foto', icon: const Icon(Icons.image_outlined),
                        onPressed: busy ? null : () => openPostComposer(
                          user.id, membership?['display_name']?.toString() ?? 'Alumni', fromFeed: true,
                        ),
                      ),
                      if (!legacyBackend) IconButton(tooltip: 'Sebut alumni', icon: const Icon(Icons.alternate_email),
                        onPressed: busy ? null : () => insertMention(post, 2000)),
                      if (!legacyBackend) IconButton(tooltip: 'Buat polling', icon: const Icon(Icons.poll_outlined),
                        onPressed: busy ? null : editPoll),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text('${value.text.length}/2000', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ),
                      FilledButton(onPressed: busy || feedSubmitting || value.text.trim().isEmpty ? null : submitFeed, style: FilledButton.styleFrom(shape: FamUi.controlShape), child: const Text('Posting')),
                    ])),
                  ])),
                ]))),
                if (posts.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada cerita. Mulai berbagi!'))),
                const Divider(height: 1, thickness: 0.6, color: Color(0xFFEFF3F4)),

              ],
              if (approved && tab == 6) ...[
                heading('UMKM Alumni', 'BELANJA SESAMA ALUMNI'),
                FilledButton.icon(onPressed: () => openPostComposer(user.id, membership?['display_name']?.toString() ?? 'Alumni', promote: true), icon: const Icon(Icons.storefront_outlined), label: const Text('Promosikan usaha')),
                if (promotions.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada promosi usaha.')),
                for (final p in promotions) feedCard(p),
                if (morePromotions) TextButton(onPressed: () => quietly('umkm', () => loadPromotions(append: true)), child: const Text('Muat berikutnya')),
              ],
              if (approved && tab == 4) ...[
                heading('Postingan tersimpan', 'PRIBADI'),
                if (savedPosts.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada postingan tersimpan.')),
                for (final p in savedPosts) feedCard(p),
                if (moreSaved) TextButton(onPressed: busy ? null : () => run(() => loadSaved(append:true)), child: const Text('Muat berikutnya')),
              ],
              if (approved && tab == 5) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(controller: postSearchEditor,
                    onChanged: (v) => postSearch = v,
                    onSubmitted: (_) => run(() => searchPosts()),
                    decoration: InputDecoration(
                      hintText: 'Cari di FAM FALUJA',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(tooltip: 'Cari', onPressed: busy ? null : () => run(() => searchPosts()), icon: const Icon(Icons.arrow_forward)),
                      border: const OutlineInputBorder(borderRadius: FamUi.controlRadius, borderSide: FamUi.controlSide),
                    )),
                ),
                Row(children: [
                  for (final entry in [(0, 'Jelajahi'), (1, 'Sedang tren'), (2, 'Postingan'), (3, 'Alumni')])
                    Expanded(child: InkWell(
                      onTap: () {
                        if (entry.$1 == 3) {
                          search = postSearchEditor.text;
                          selectTab(1);
                          run(() => refreshDirectory());
                        } else {
                          setState(() => exploreMode = entry.$1);
                          if (entry.$1 == 2) run(() => searchPosts());
                        }
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(
                          color: exploreMode == entry.$1 ? green : const Color(0xFFF0F2F1),
                          width: exploreMode == entry.$1 ? 2 : 1))),
                        child: Text(entry.$2, style: TextStyle(fontSize: 13, fontWeight: exploreMode == entry.$1 ? FontWeight.w700 : FontWeight.w500)),
                      ),
                    )),
                ]),
                if (exploreMode == 0 && activePostSearch.isEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(24),
                    color: const Color(0xFFF1F7F4),
                    child: Row(children: [
                      famLogo(64),
                      const SizedBox(width: 16),
                      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Jelajahi FAM FALUJA', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: green)),
                        SizedBox(height: 6),
                        Text('Satu almamater, sejuta cerita. Temukan kabar dan kegiatan keluarga alumni.'),
                      ])),
                    ]),
                  ),
                  if (!legacyBackend) ...[
                    ListTile(leading: const Icon(Icons.campaign_outlined), title: const Text('Pengumuman FAM'), trailing: const Icon(Icons.chevron_right), onTap: () => openBulletin()),
                    ListTile(leading: const Icon(Icons.event_outlined), title: const Text('Agenda alumni'), trailing: const Icon(Icons.chevron_right), onTap: () => openBulletin(agenda: true)),
                    trendingPanel(),
                  ],
                  const Padding(padding: EdgeInsets.all(16), child: Text('Kabar terbaru alumni', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
                  for (final p in posts.take(5)) feedCard(p),
                ] else if (exploreMode == 1) ...[
                  if (!legacyBackend) trendingPanel(),
                ] else ...[
                  if (!busy && foundPosts.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada postingan yang cocok. Coba kata kunci lain.')),
                  for (final p in foundPosts) feedCard(p),
                  if (moreFound) TextButton(onPressed: busy ? null : () => run(() => searchPosts(append:true)), child: const Text('Muat berikutnya')),
                ],
              ],
              if (approved && tab == 1) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (!desktop) heading('Temukan alumni', 'JARINGAN FAM'),
                    searchModeSelector(),
                    TextField(
                      key: ValueKey('search-$school'),
                      enabled: !busy,
                      onChanged: (value) => search = value,
                      onSubmitted: (_) => run(() => refreshDirectory()),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Cari nama, angkatan, kota atau profesi',
                        suffixIcon: IconButton(
                          tooltip: 'Cari alumni',
                          onPressed: busy ? null : () => run(() => refreshDirectory()),
                          icon: const Icon(Icons.arrow_forward),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ]),
                ),
                for (final d in directory) ...[
                  const Divider(indent: 16, endIndent: 16),
                  ListTile(
                    onTap: () => openAlumniProfile(d['user_id'] as String),
                    leading: avatar(d['display_name'].toString(), uid: d['user_id'].toString()),
                    title: Text(d['display_name'].toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: legacyBackend || d['user_id'] == user.id ? null : PopupMenuButton<String>(
                      enabled: !busy,
                      onSelected: (kind) => setMemberPreference(d['user_id'], d['display_name'], kind),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'mute', child: Text('Mute alumni')),
                        PopupMenuItem(value: 'block', child: Text('Blokir alumni')),
                      ],
                    ),
                    subtitle: Text([
                      if (!legacyBackend) '@${d['mention_handle']}',
                      d['graduation_year'], d['city'], d['profession'],
                    ].where((value) => value != null && value.toString().isNotEmpty).join(' • ')),
                  ),
                ],
                if (moreDirectory) OutlinedButton(onPressed: busy ? null : () => run(() => refreshDirectory(append: true)), child: const Text('Muat 30 alumni berikutnya')),
              ],
              if (approved && tab == 3) ...[
                if (!desktop) heading('Notifikasi', 'AKTIVITAS ALUMNI'),
                if (notificationError) const Padding(padding: EdgeInsets.all(16), child: Text('Notifikasi belum dapat dimuat. Tarik untuk mencoba lagi.')),
                if (!notificationError && notifications.isEmpty && mentionNotifications.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada notifikasi baru.')),
                for (final n in mentionNotifications)
                  ListTile(
                    tileColor: n['read_at'] == null ? FamUi.wash : Colors.white,
                    leading: const Icon(Icons.alternate_email, color: FamUi.primary),
                    title: Text('${feedNames[n['actor_id']] ?? 'Alumni'} menyebut Anda'),
                    subtitle: Text(relativeTime(n['created_at'])),
                    onTap: busy ? null : () => openNotification(n, mention: true),
                  ),
                for (final n in notifications)
                  ListTile(tileColor: n['read_at'] == null ? FamUi.wash : Colors.white,
                    leading: const Icon(Icons.chat_bubble_outline, color: FamUi.primary),
                    title: Text('${feedNames[n['post_comments']['author_id'].toString()] ?? 'Alumni'} membalas percakapan Anda'),
                    subtitle: Text('${n['post_comments']['body']} · ${relativeTime(n['post_comments']['created_at'])}', maxLines: 3, overflow: TextOverflow.ellipsis),
                    onTap: busy ? null : () => openNotification(n)),
              ],
              if (approved && tab == 2) ...[
                AlumniProfileHeader(
                  profile: membership!,
                  avatar: avatar(membership['display_name']?.toString() ?? 'Alumni', radius: 48, uid: user.id),
                  email: user.email,
                  editable: true,
                  showPreferences: !legacyBackend,
                  onEdit: busy ? null : editProfile,
                  banner: profileBanner(user.id, user.id),
                  onBannerEdit: busy ? null : editBanner,
                  onAvatarEdit: busy ? null : () => run(uploadAvatar),
                  onPreferences: busy ? null : openMemberPreferences,
                ),
                profileActivity(school!, user.id, user.id, membership['display_name']?.toString() ?? 'Alumni'),
              ],
            ],
        ];
          final showFeed = approved && tab == 0 && loadedUser == user.id;
          if (showFeed) for (final entry in pendingPostText.entries.toList().reversed) {
            items.add(ListTile(key: ValueKey('pending-post-${entry.key}'), title: Text(entry.value), subtitle: const Text('Mengirim…')));
          }
          final center = RefreshIndicator(onRefresh: () => run(load), child: NotificationListener<ScrollNotification>(onNotification: (n) {
            if (showFeed && n.depth == 0 && n.metrics.extentAfter < 500 && !feedError && !busy && !feedLoading && moreFeed) {
              WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) loadMoreFeed(); });
            }
            return false;
          }, child: ListView.builder(primary: desktop, key: PageStorageKey('page-$tab'), physics: const AlwaysScrollableScrollPhysics(), padding: desktop || tab == 2 ? EdgeInsets.zero : const EdgeInsets.all(12), itemCount: items.length + (showFeed ? posts.length + 1 : 0), itemBuilder: (context, index) {
            if (index < items.length) return items[index];
            final i = index - items.length;
            if (i < posts.length) return feedCard(posts[i]);
            if (feedLoading) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
            if (moreFeed) return TextButton(onPressed: busy ? null : loadMoreFeed, child: Text(feedError ? 'Coba lagi' : 'Muat postingan berikutnya'));
            return const SizedBox(height: 24);
          })));
          return desktop ? desktopLayout(center, user.id, membership?['display_name']?.toString() ?? 'Alumni') : center;
        }),
      );
    },
  );
}

class MemberPreferencesPage extends StatefulWidget {
  const MemberPreferencesPage({super.key, required this.sid});
  final String sid;

  @override
  State<MemberPreferencesPage> createState() => _MemberPreferencesPageState();
}

class _MemberPreferencesPageState extends State<MemberPreferencesPage> {
  List<Map<String, dynamic>> rows = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({Map<String, dynamic>? remove}) async {
    setState(() { loading = true; error = null; });
    try {
      if (remove != null) {
        await db.from('member_preferences').delete().eq('school_id', widget.sid)
            .eq('target_id', remove['target_id']).eq('kind', remove['kind']);
      }
      final data = await db.rpc('fam_member_preferences', params: {'sid': widget.sid}) as List;
      if (mounted) setState(() => rows = data.cast<Map<String, dynamic>>());
    } catch (_) {
      if (mounted) setState(() => error = 'Pengaturan gagal dimuat. Coba lagi.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Blokir dan mute'), actions: [
      IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => load(), icon: const Icon(Icons.refresh)),
    ]),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680),
      child: ListView(primary: true, padding: const EdgeInsets.all(16), children: [
        if (loading) const LinearProgressIndicator(),
        if (error != null) Text(error!),
        if (!loading && error == null && rows.isEmpty) const Text('Belum ada alumni yang diblokir atau dimute.'),
        for (final row in rows) ListTile(
          title: Text(row['display_name'].toString()),
          subtitle: Text(row['kind'] == 'block' ? 'Diblokir' : 'Dimute'),
          trailing: TextButton(onPressed: loading ? null : () => load(remove: row),
            child: Text(row['kind'] == 'block' ? 'Buka blokir' : 'Aktifkan kembali')),
        ),
      ]),
    )),
  );
}

class PostImpression extends StatefulWidget {
  const PostImpression({super.key, required this.onVisible, required this.child});
  final VoidCallback onVisible;
  final Widget child;

  @override
  State<PostImpression> createState() => _PostImpressionState();
}

class _PostImpressionState extends State<PostImpression> {
  final visibilityKey = UniqueKey();

  @override
  Widget build(BuildContext context) => VisibilityDetector(
    key: visibilityKey,
    onVisibilityChanged: (info) {
      if (mounted && info.visibleFraction >= 0.35 && ModalRoute.of(context)?.isCurrent == true) {
        widget.onVisible();
      }
    },
    child: widget.child,
  );
}

class PollEditor extends StatefulWidget {
  const PollEditor({super.key, required this.options, required this.hours, this.question = ''});
  final String question;
  final List<String> options;
  final int hours;

  @override
  State<PollEditor> createState() => _PollEditorState();
}

class _PollEditorState extends State<PollEditor> {
  late final List<String> options = List.generate(4, (index) => index < widget.options.length ? widget.options[index] : '');
  late String question = widget.question;
  late int visibleOptions = widget.options.length.clamp(2, 4).toInt();
  late int hours = widget.hours;
  String? error;

  Future<void> confirmDiscard() async {
    if (question == widget.question && options.where((s) => s.isNotEmpty).join('|') == widget.options.join('|') && hours == widget.hours) {
      Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Buang perubahan polling?'),
      content: const Text('Perubahan yang belum disimpan akan hilang.'),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batalkan')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: FamUi.error, shape: FamUi.controlShape), onPressed: () => Navigator.pop(context, true), child: const Text('Buang')),
      ],
    ));
    if (discard == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(children: [
      IconButton(tooltip: 'Tutup', onPressed: () => confirmDiscard(), icon: const Icon(Icons.close)),
      const Expanded(child: Text('Buat polling', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20))),
    ]),
    scrollable: true,
    content: SizedBox(width: 600, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextFormField(initialValue: question, autofocus: true, minLines: 2, maxLines: 5, maxLength: 2000,
        decoration: const InputDecoration(hintText: 'Ajukan pertanyaan', counterText: '', border: InputBorder.none),
        style: const TextStyle(fontSize: 19), onChanged: (value) => question = value),
      const SizedBox(height: 16),
      for (var index = 0; index < visibleOptions; index++)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: TextFormField(
          key: ValueKey(index), initialValue: options[index], maxLength: 60,
          decoration: InputDecoration(hintText: 'Pilihan ${index + 1}', counterText: '',
            fillColor: const Color(0xFFF5F6F5),
            border: const OutlineInputBorder(borderRadius: FamUi.controlRadius, borderSide: FamUi.controlSide)),
          onChanged: (value) => options[index] = value)),
      if (visibleOptions < 4) OutlinedButton.icon(
        onPressed: () => setState(() => visibleOptions++),
        style: OutlinedButton.styleFrom(shape: FamUi.controlShape, side: FamUi.controlSide),
        icon: const Icon(Icons.add), label: const Text('Tambahkan pilihan')),
      const SizedBox(height: 16),
      const Divider(),
      const SizedBox(height: 8),
      Center(child: DropdownButton<int>(value: hours, underline: const SizedBox.shrink(), items: [
        for (final duration in [1, 24, 72, 168])
          DropdownMenuItem(value: duration, child: Text('Berakhir dalam $duration jam')),
      ], onChanged: (value) { if (value != null) setState(() => hours = value); })),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])),
    actions: [
      TextButton(onPressed: confirmDiscard, child: const Text('Batal')),
      FilledButton(onPressed: () {
        if (question.trim().isEmpty) {
          setState(() => error = 'Tuliskan pertanyaan polling terlebih dahulu.');
          return;
        }
        final entries = options.map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
        if (entries.length < 2 || entries.map((s) => s.toLowerCase()).toSet().length != entries.length) {
          setState(() => error = 'Tambahkan minimal dua pilihan yang berbeda.');
          return;
        }
        Navigator.pop(context, (entries, hours, question.trim()));
      }, style: FilledButton.styleFrom(shape: FamUi.controlShape), child: const Text('Simpan polling')),
    ],
  );
}

class AlumniMentionPicker extends StatefulWidget {
  const AlumniMentionPicker({super.key, required this.sid, required this.uid});
  final String sid;
  final String uid;

  @override
  State<AlumniMentionPicker> createState() => _AlumniMentionPickerState();
}

class _AlumniMentionPickerState extends State<AlumniMentionPicker> {
  Timer? debounce;
  late Future<List<Map<String, dynamic>>> results;

  @override
  void initState() {
    super.initState();
    results = search('');
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> search(String term) async {
    var query = db.from('memberships').select('display_name,mention_handle')
        .eq('school_id', widget.sid).eq('status', 'approved').neq('user_id', widget.uid);
    final safe = term.replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ').trim();
    if (safe.isNotEmpty) query = query.or('display_name.ilike.%$safe%,mention_handle.ilike.%$safe%');
    return query.order('display_name').order('mention_handle').limit(20);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Sebut alumni'),
    content: SizedBox(width: 400, height: 320, child: Column(children: [
      TextField(autofocus: true, decoration: const InputDecoration(labelText: 'Nama atau username'),
        onChanged: (term) {
          debounce?.cancel();
          debounce = Timer(const Duration(milliseconds: 250), () => setState(() => results = search(term)));
        }),
      Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(
        future: results,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return const Center(child: Text('Pencarian gagal. Coba lagi.'));
          final alumni = snapshot.data ?? [];
          if (alumni.isEmpty) return const Center(child: Text('Alumni tidak ditemukan.'));
          return ListView.builder(itemCount: alumni.length, itemBuilder: (context, index) {
            final row = alumni[index];
            return ListTile(title: Text(row['display_name'].toString()),
              subtitle: Text('@${row['mention_handle']}'),
              onTap: () => Navigator.pop(context, row['mention_handle']));
          });
        },
      )),
    ])),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal'))],
  );
}

class FamAdminPage extends StatefulWidget {
  const FamAdminPage({super.key, required this.sid, required this.openReports, required this.openAnnouncements, required this.openAgenda, required this.openDirectory});
  final String sid;
  final Future<void> Function() openReports;
  final Future<void> Function() openAnnouncements, openAgenda, openDirectory;
  @override
  State<FamAdminPage> createState() => _FamAdminPageState();
}
class _FamAdminPageState extends State<FamAdminPage> {
  List<Map<String,dynamic>> rows = [];
  bool loading = true;
  bool more = false;
  String error = '';
  Map<String, dynamic> stats = {};
  bool statsError = false;

  Future<void> loadStats() async {
    try {
      final result = await db.rpc('fam_dashboard', params: {'sid': widget.sid}) as Map<String, dynamic>;
      if (mounted) setState(() { stats = result; statsError = false; });
    } catch (_) {
      if (mounted) setState(() { stats = {}; statsError = true; });
    }
  }

  @override
  void initState() { super.initState(); refresh(); }
  Future<void> refresh({bool append = false}) async {
    setState(() { loading = true; error = ''; });
    if (!append) unawaited(loadStats());
    try {
      final result = await db.rpc('fam_pending',params:{'sid':widget.sid,'page_offset':append ? rows.length : 0});
      final next = (result as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
      if (mounted) setState(() { rows = append ? [...rows,...next] : next; more = next.length == 30; });
    } catch (_) { if (mounted) setState(() => error = 'Tidak dapat memuat pendaftaran. Periksa hak akses dan koneksi.'); }
    finally { if (mounted) setState(() => loading = false); }
  }
  Future<void> decide(Map<String,dynamic> row, String decision) async {
    final yes = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(decision=='approved'?'Setujui anggota?':'Tolak pendaftaran?'),content:Text(row['display_name'].toString()),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Konfirmasi'))]));
    if (yes != true || !mounted || loading) return;
    setState(() { loading = true; error = ''; });
    try {
      await db.rpc('fam_decide',params:{'sid':widget.sid,'target':row['user_id'],'decision':decision});
      if (mounted) await refresh();
    } catch (_) { if (mounted) setState(() { loading = false; error = 'Keputusan gagal disimpan. Muat ulang daftar.'; }); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(
      backgroundColor: Colors.white,
      title: const Text('Admin FAM', style: TextStyle(fontWeight: FontWeight.w800)),
      actions: [
        IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => refresh(), icon: const Icon(Icons.refresh)),
        const SizedBox(width: 8),
      ],
    ),
    body: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        primary: true,
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Statistik komunitas', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          if (statsError) const Text('Statistik gagal dimuat. Ketuk muat ulang untuk mencoba lagi.'),
          if (stats.isNotEmpty) LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 560 ? 3 : (constraints.maxWidth >= 300 ? 2 : 1);
            final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final (key, label, icon) in const [
                ('approved', 'Alumni terverifikasi', Icons.people_outline),
                ('pending', 'Pendaftaran menunggu', Icons.how_to_reg_outlined),
                ('posts_7d', 'Postingan · 7 hari', Icons.article_outlined),
                ('comments_7d', 'Komentar · 7 hari', Icons.chat_bubble_outline),
                ('open_reports', 'Laporan terbuka', Icons.flag_outlined),
                ('announcements', 'Pengumuman resmi', Icons.campaign_outlined),
                ('upcoming_events', 'Agenda mendatang', Icons.event_outlined),
              ])
                Container(
                  width: width,
                  constraints: const BoxConstraints(minHeight: 108),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: FamUi.panelRadius,
                    border: Border.all(color: const Color(0xFFF0F2F1)),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(icon, size: 18, color: const Color(0xFF164D30)),
                    const SizedBox(height: 4),
                    Text('${stats[key] ?? '—'}', style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
                    Text(label, style: const TextStyle(color: Color(0xFF53665D))),
                  ]),
                ),
            ]);
          }),
          const SizedBox(height: 14),
          const Text('Peralatan pengelola', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final (icon, title, description, action) in [
            (Icons.flag_outlined, 'Laporan konten', 'Tinjau laporan dan moderasi postingan', widget.openReports),
            (Icons.campaign_outlined, 'Kelola pengumuman', 'Terbitkan, edit dan hapus pengumuman resmi', widget.openAnnouncements),
            (Icons.event_outlined, 'Kelola agenda', 'Atur jadwal kegiatan dan riwayat acara', widget.openAgenda),
            (Icons.people_outline, 'Direktori anggota', 'Lihat profil alumni terverifikasi', widget.openDirectory),
          ]) ...[
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              leading: Icon(icon, color: const Color(0xFF07543D)),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(description),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async { await action(); if (mounted) await loadStats(); },
            ),
            const Divider(height: 1, color: Color(0xFFF0F2F1)),
          ],
          const SizedBox(height: 22),
          const Text('Pendaftaran anggota', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (loading) const LinearProgressIndicator(),
          if (error.isNotEmpty) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (!loading && error.isEmpty && rows.isEmpty) const Text('Tidak ada pendaftaran menunggu.'),
          for (final row in rows) Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(row['display_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                Text([row['graduation_year'], row['city'], row['profession']].where((v) => v != null).join(' • ')),
                const SizedBox(height: 12),
                Wrap(spacing: 12, children: [
                  FilledButton(onPressed: loading ? null : () => decide(row, 'approved'), child: const Text('Setujui')),
                  OutlinedButton(onPressed: loading ? null : () => decide(row, 'rejected'), child: const Text('Tolak')),
                ]),
              ]),
            ),
          ),
          if (more) TextButton(onPressed: loading ? null : () => refresh(append: true), child: const Text('Muat berikutnya')),
        ],
      ),
    )),
  );
}

class FamReportsPage extends StatefulWidget {
  const FamReportsPage({super.key,required this.sid});
  final String sid;
  @override
  State<FamReportsPage> createState()=>_FamReportsPageState();
}
class _FamReportsPageState extends State<FamReportsPage> {
  List<Map<String,dynamic>> rows=[];
  bool busy=false;
  String error='';
  @override
  void initState(){super.initState(); refresh();}
  Future<void> refresh() async {
    setState(()=>busy=true);
    try {
      final result=await db.rpc('fam_reports_pending',params:{'sid':widget.sid});
      if(mounted) setState((){rows=(result as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();error='';});
    } catch(_){if(mounted)setState(()=>error='Gagal memuat laporan.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> resolve(Map<String,dynamic> row,bool remove) async {
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(remove?'Hapus postingan?':'Tutup laporan?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Konfirmasi'))]));
    if(ok!=true||!mounted||busy)return;
    setState(()=>busy=true);
    try{
      if(remove){await db.rpc('fam_manage_post',params:{'pid':row['post_id'],'action':'delete'});}
      else{await db.rpc('fam_resolve_report',params:{'sid':widget.sid,'rid':row['id']});}
      if(mounted)await refresh();
    }catch(_){if(mounted)setState((){busy=false;error='Tindakan gagal.';});}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Laporan konten'),actions:[IconButton(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh))]),body:ListView(primary: true,padding:const EdgeInsets.all(16),children:[
    if(busy)const LinearProgressIndicator(),
    if(error.isNotEmpty)Text(error),
    if(!busy&&error.isEmpty&&rows.isEmpty)const Text('Tidak ada laporan terbuka.'),
    for(final row in rows)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(row['body'].toString()),Text('Alasan: ${row['reason']}'),Wrap(spacing:8,children:[TextButton(onPressed:busy?null:()=>resolve(row,false),child:const Text('Tutup laporan')),OutlinedButton(onPressed:busy?null:()=>resolve(row,true),child:const Text('Hapus postingan'))])]))),
  ]));
}

class _DesktopScrollFrame extends StatefulWidget {
  const _DesktopScrollFrame({required this.child});
  final Widget child;
  @override
  State<_DesktopScrollFrame> createState() => _DesktopScrollFrameState();
}
class _DesktopScrollFrameState extends State<_DesktopScrollFrame> {
  late final ScrollController controller = ScrollController(
    onAttach: (_) => scheduleSync(),
    onDetach: (_) => scheduleSync(),
  );
  bool attached = false;
  bool scheduled = false;
  void scheduleSync() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (!mounted) return;
      final ready = controller.positions.length == 1;
      if (attached != ready) setState(() => attached = ready);
    });
  }
  @override
  void dispose() { controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => PrimaryScrollController(
    controller: controller,
    child: RawScrollbar(
      controller: controller,
      thumbVisibility: attached && controller.positions.length == 1,
      interactive: attached && controller.positions.length == 1,
      scrollbarOrientation: ScrollbarOrientation.right,
      thickness: 8,
      radius: const Radius.circular(8),
      thumbColor: const Color(0xFFB6BCB9),
      notificationPredicate: (n) => controller.positions.length == 1 &&
        n.depth == 0 && n.metrics.axis == Axis.vertical && n.context != null &&
        identical(Scrollable.maybeOf(n.context!)?.position, controller.position),
      child: widget.child,
    ),
  );
}
).hasMatch(number)) {
                update(() => error = 'Isi nama produk, harga, nomor WhatsApp yang valid, dan persetujuan publikasi nomor.'); return;
              }
              body = '$promotionPrefix\n${product.text.trim()}\nHarga: ${price.text.trim()}\n$body\nWhatsApp: https://wa.me/$number';
              if (body.length > 2000) { update(() => error = 'Total isi promosi maksimal 2000 karakter.'); return; }
            }
            if (photo == null && savedPostId == null) {
              if (db.auth.currentUser?.id != uid || school != sid) return;
              sending = true;
              queuedText = value.text.trim();
              queuedOptions = options == null ? null : List<String>.of(options!);
              queuedHours = hours;
              Navigator.pop(ctx, true);
              return;
            }
update(() { sending = true; error = null; });
                              try {
                                if (db.auth.currentUser?.id != uid || school != sid) {
                                  throw const FormatException('Sesi berakhir. Silakan masuk kembali.');
                                }
                                if (savedPostId == null) {
                                  final caption = value.text.trim();
                                  final row = await db.from('posts').insert({
                                    'school_id': sid,
                                    'body': caption.isEmpty ? 'Foto' : caption,
                                    if (options != null) ...{
                                      'poll_options': options,
                                      'poll_closes_at': DateTime.now().toUtc().add(Duration(hours: hours)).toIso8601String(),
                                    },
                                  }).select('id').single();
                                  savedPostId = row['id'] as String;
                                }
                                final attachment = photo;
                                if (attachment != null) await uploadPostPhoto(savedPostId!, uid, attachment);
                                if (ctx.mounted) Navigator.pop(ctx, true);
                              } catch (problem) {
                                if (ctx.mounted) update(() {
                                  sending = false;
                                  final detail = problem is FormatException ? problem.message
                                      : savedPostId != null ? 'Foto belum terunggah. Silakan coba lagi.'
                                      : 'Postingan gagal dikirim. Silakan coba lagi.';
                                  error = savedPostId == null ? detail : 'Postingan tersimpan. $detail';
                                });
                              }
                            
          }
          return PopScope(
            canPop: !sending,
            child: Dialog(
              alignment: Alignment.topCenter,
              backgroundColor: Colors.white,
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      IconButton(tooltip: 'Tutup', onPressed: sending ? null : () => Navigator.pop(ctx, false),
                        icon: const Icon(Icons.close)),
                      const SizedBox(width: 8),
                      const Text('Buat postingan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ]),
                    const SizedBox(height: 12),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      avatar(label, uid: uid),
                      const SizedBox(width: 12),
                      Expanded(child: CallbackShortcuts(bindings: {const SingleActivator(LogicalKeyboardKey.enter): () { unawaited(submitDraft()); }}, child: TextField(controller: draft, autofocus: !fromFeed, enabled: editing,
                        minLines: 3, maxLines: 8, maxLength: 2000,
                        textInputAction: TextInputAction.send, onSubmitted: (_) => unawaited(submitDraft()),
                        decoration: const InputDecoration(hintText: 'Apa yang sedang terjadi?',
                          border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 10, horizontal: 4), filled: false)))),
                    ]),
                    if (photo != null) ...[
                      const SizedBox(height: 8),
                      Stack(alignment: Alignment.topRight, children: [
                        SizedBox(
                          width: double.infinity,
                          child: ClipRRect(
                            borderRadius: FamUi.panelRadius,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 300),
                              child: Image.memory(photo!.bytes, fit: BoxFit.contain, semanticLabel: 'Pratinjau foto'),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Hapus foto',
                          style: IconButton.styleFrom(backgroundColor: Colors.white),
                          onPressed: editing ? () => update(() { photo = null; error = null; }) : null,
                          icon: const Icon(Icons.close),
                        ),
                      ]),
                      Text(photo!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                    if (options != null) ListTile(
                      title: Text(options!.join(' · ')),
                      subtitle: Text('Polling · $hours jam'),
                      trailing: IconButton(tooltip: 'Hapus polling',
                        onPressed: editing ? () => update(() => options = null) : null,
                        icon: const Icon(Icons.close)),
                    ),
                    if (error != null) Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                    ),
                    if (sending) const LinearProgressIndicator(),
                    const SizedBox(height: 10),
                    const Divider(height: 1, thickness: 0.7, color: Color(0xFFEFF1F0)),
                    const SizedBox(height: 10),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: draft,
                      builder: (context, value, child) => Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: 8,
                        children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            if (canAttachPostPhoto)
                              IconButton(
                                tooltip: photo == null ? 'Tambahkan foto' : 'Ganti foto',
                                icon: const Icon(Icons.image_outlined),
                                onPressed: !editing ? null : () async {
                                  update(() { picking = true; error = null; });
                                  try {
                                    final selected = await PostPhotoDraft.pick();
                                    if (ctx.mounted && selected != null) update(() => photo = selected);
                                  } on FormatException catch (problem) {
                                    if (ctx.mounted) update(() => error = problem.message);
                                  } catch (_) {
                                    if (ctx.mounted) update(() => error = 'Galeri tidak dapat dibuka. Coba lagi.');
                                  } finally {
                                    if (ctx.mounted) update(() => picking = false);
                                  }
                                },
                              ),
                            if (!legacyBackend) IconButton(tooltip: 'Sebut alumni', icon: const Icon(Icons.alternate_email),
                              onPressed: editing ? () => insertMention(draft, 2000) : null),
                            if (!legacyBackend) IconButton(tooltip: 'Buat polling', icon: const Icon(Icons.poll_outlined),
                              onPressed: !editing ? null : () async {
                                final result = await showDialog<(List<String>, int, String)>(
                                  context: ctx, builder: (_) => PollEditor(options: options ?? [], hours: hours, question: draft.text),
                                );
                                if (ctx.mounted && result != null) update(() { options = result.$1; hours = result.$2; draft.text = result.$3; });
                              }),
                          ]),
                          FilledButton(
                            onPressed: sending || picking || (photo == null && value.text.trim().isEmpty) || value.text.length > 2000 ? null : submitDraft,
                             style: FilledButton.styleFrom(shape: FamUi.controlShape),
                            child: Text(sending ? 'Mengirim…' : saved ? 'Coba unggah lagi' : 'Posting'),
                          ),
                        ],
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          );
        }),
      );
      await navigator.push(route);
      await route.completed;
      if (queuedText != null && mounted && db.auth.currentUser?.id == uid && school == sid) {
        returnToCommunityTab(0);
        unawaited(publishPopupText(uid, sid, queuedText!, queuedOptions, queuedHours));
      }
      if (savedPostId != null && mounted && db.auth.currentUser?.id == uid && school == sid) {
        if (fromFeed) {
          post.clear();
          setState(() => pollOptions = null);
        }
        returnToCommunityTab(0);
        await quietly('published:$savedPostId', () => refreshPublishedPost(savedPostId!, uid, sid));
      }
    } finally {
      draft.dispose();
      composerOpen = false;
    }
  }

  final FocusNode composerFocus = FocusNode();
  Widget desktopLayout(Widget center, String uid, String label, {String? destination}) {
    final tabs = [
      (Icons.home_outlined, 'Beranda', 'Beranda'),
      (Icons.people_outline, 'Alumni', 'Direktori alumni'),
      (Icons.person_outline, 'Profil', 'Profil saya'),
      (Icons.notifications_outlined, 'Notifikasi', 'Notifikasi'),
      (Icons.bookmark_border, 'Tersimpan', 'Tersimpan'),
      (Icons.search, 'Jelajahi', 'Jelajahi'),
    ];
    final active = destination ?? tabs[tab].$2;

    void searchFromSidebar() {
      returnToCommunity();
      setState(() => tab = 5);
      run(() => searchPosts());
    }

    Widget navItem(String title, Widget icon, VoidCallback onTap) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      minLeadingWidth: 24,
      horizontalTitleGap: 12,
      minTileHeight: 54,
      selected: active == title,
      selectedTileColor: FamUi.selected,
      selectedColor: FamUi.primary,
      hoverColor: const Color(0xFFF3F7F5),
      shape: RoundedRectangleBorder(borderRadius: FamUi.panelRadius),
      leading: icon,
      title: Text(title, style: TextStyle(
        fontSize: 18,
         fontWeight: active == title ? FontWeight.w700 : FontWeight.w500,
      )),
      onTap: onTap,
    );

    return _DesktopScrollFrame(
      child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1262),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const ValueKey('community-desktop-nav'),
              width: (MediaQuery.sizeOf(context).width * 260 / 1262).clamp(216.0, 260.0).toDouble(),
              child: LayoutBuilder(builder: (context, constraints) {
                final compact = constraints.maxHeight < 660;
                final visible = constraints.maxHeight < 460 ? [0, 3] :
                    compact ? [0, 5, 3, 2] : [0, 5, 1, 3, 4, 2];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(6, 4, 6, compact ? 4 : 14),
                      child: Row(children: [
                        famLogo(36),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('FAM FALUJA',
                          style: TextStyle(color: green, fontSize: 17, fontWeight: FontWeight.w800))),
                      ]),
                    ),
                    for (final index in visible)
                      navItem(tabs[index].$2, index == 3 ? notificationIcon() : Icon(tabs[index].$1),
                        () => returnToCommunityTab(index)),
                    PopupMenuButton<String>(
                      tooltip: 'Lainnya',
                      position: PopupMenuPosition.under,
                      constraints: BoxConstraints.tightFor(width: constraints.maxWidth - 28),
                      onSelected: (value) {
                        if (value == 'bulletin') { openBulletin(); }
                        else if (value == 'agenda') { openBulletin(agenda: true); }
                        else if (value == 'admin') { openAdmin(); }
                        else { returnToCommunityTab(int.parse(value)); }
                      },
                      itemBuilder: (_) => [
                        for (final (index, item) in tabs.indexed)
                          if (!visible.contains(index))
                            PopupMenuItem(value: '$index', child: Text(item.$2)),
                        if (!legacyBackend) ...[
                          const PopupMenuItem(value: 'bulletin', child: Text('Pengumuman FAM')),
                          const PopupMenuItem(value: 'agenda', child: Text('Agenda alumni')),
                        ],
                        if (isAdmin) const PopupMenuItem(value: 'admin', child: Text('Admin FAM')),
                      ],
                      child: const ListTile(
                        contentPadding: EdgeInsets.symmetric(horizontal: 12),
                        leading: Icon(Icons.more_horiz),
                        title: Text('Lainnya', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: busy ? null : () => openPostComposer(uid, label),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: FamUi.controlShape),
                      child: const Text('Posting'),
                    ),
                    const Spacer(),
                    PopupMenuButton<String>(
                      tooltip: 'Menu akun',
                      offset: const Offset(0, -210),
                      constraints: const BoxConstraints(minWidth: 250, maxWidth: 320),
                      onSelected: (value) {
                        if (value == 'profile') { returnToCommunityTab(2); }
                        if (value == 'logout' && !busy) { returnToCommunityTab(0); run(signOut); }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(enabled: false, child: Row(children: [avatar(label, uid: uid), const SizedBox(width: 12), Expanded(child: Text(label, style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w700))), const Icon(Icons.check, color: green)])),
                        const PopupMenuDivider(),
                        const PopupMenuItem(value: 'profile', child: Text('Profil saya')),
                        PopupMenuItem(value: 'logout', enabled: !busy, child: Text('Keluar dari $label')),
                      ],
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                        leading: avatar(label, uid: uid),
                        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: const Text('Anggota FAM'),
                        trailing: const Icon(Icons.more_horiz),
                      ),
                    ),
                  ]),
                );
              }),
            ),
            const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFF0F2F1)),
            Expanded(
              child: SizedBox(
                key: const ValueKey('community-desktop-content'),
                child: destination != null || tab == 5 ? center : Column(children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                    child: Text(tabs[tab].$3,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                  const Divider(height: 1, color: Color(0xFFF0F2F1)),
                  Expanded(child: center),
                ]),
              ),
            ),
            const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFF0F2F1)),
            SizedBox(
              key: const ValueKey('community-desktop-discovery'),
              width: (MediaQuery.sizeOf(context).width * 400 / 1262).clamp(320.0, 400.0).toDouble(),
              child: NotificationListener<ScrollNotification>(
                onNotification: (_) => true,
                child: ListView(
                primary: false,
                padding: const EdgeInsets.all(16),
                children: [
                  if (destination != null || tab != 5) ...[
                  TextField(
                    key: const ValueKey('desktop-search'),
                    onChanged: (value) {
                      postSearch = value;
                      postSearchEditor.text = value;
                    },
                    onSubmitted: (_) => searchFromSidebar(),
                    decoration: InputDecoration(
                      hintText: 'Cari postingan atau alumni',
                      filled: true,
                      fillColor: FamUi.field,
                      border: const OutlineInputBorder(borderRadius: FamUi.controlRadius, borderSide: FamUi.controlSide),
                      enabledBorder: const OutlineInputBorder(borderRadius: FamUi.controlRadius, borderSide: FamUi.controlSide),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(tooltip: 'Cari', icon: const Icon(Icons.arrow_forward), onPressed: searchFromSidebar),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ],
                  if (!legacyBackend) trendingPanel(),
                  Card(
                    elevation: 0,
                    color: FamUi.wash,
                    shape: RoundedRectangleBorder(borderRadius: FamUi.panelRadius,
                      side: FamUi.panelSide),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Kenali alumni', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        for (final d in directory.where((d) => d['user_id'] != uid).take(5))
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: avatar(d['display_name'].toString(), uid: d['user_id'].toString(), radius: 18),
                            title: Text(d['display_name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(d['city']?.toString() ?? 'Anggota FAM'),
                            onTap: () => openAlumniProfile(d['user_id'] as String),
                          ),
                        TextButton(onPressed: () => returnToCommunityTab(1), child: const Text('Lihat direktori alumni')),
                      ]),
                    ),
                  ),
                ],
              )),
            ),
          ],
        ),
      ),
    ));
  }

  Widget loginPage(BuildContext context) {
    final wide = kIsWeb && MediaQuery.sizeOf(context).width >= 960 && MediaQuery.sizeOf(context).height >= 520;
    final branding = Container(
      padding: const EdgeInsets.all(48),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [FamUi.selected, FamUi.wash],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                famLogo(76),
                const SizedBox(height: 24),
                const Text('FORUM ALUMNI AL MUTTAQIN', style: TextStyle(
                  color: FamUi.muted, letterSpacing: 1.4, fontWeight: FontWeight.w600,
                )),
                const SizedBox(height: 12),
                const Text('Satu almamater.\nSejuta cerita.', style: TextStyle(
                  color: FamUi.primary, fontSize: 44, height: 1.1, fontWeight: FontWeight.w800,
                )),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> authenticate(bool register) async {
      if (!email.text.trim().contains('@') || password.text.isEmpty) {
        setState(() => message = 'Masukkan email dan kata sandi terlebih dahulu.');
        return;
      }
      await run(() async {
        if (register) {
          final result = await db.auth.signUp(email: email.text.trim(), password: password.text, emailRedirectTo: 'https://mukhulwigati-ui.github.io/alumni-connect/');
          if (result.session != null) { await load(); }
          else if (mounted) { setState(() => message = 'Periksa email untuk konfirmasi, lalu masuk kembali.'); }
        } else {
          await db.auth.signInWithPassword(email: email.text.trim(), password: password.text);
          await load();
        }
      });
    }
    final form = Center(child: SingleChildScrollView(padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 360 ? 16 : 28, vertical: 24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: famLogo(72)),
      const SizedBox(height: 16),
      const Text('Masuk ke FAM FALUJA', textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      const Text('Terhubung kembali dengan keluarga alumni FAM.', textAlign: TextAlign.center, style: TextStyle(color: FamUi.muted)),
      const SizedBox(height: 28),
      if (busy) const LinearProgressIndicator(),
      if (message.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(message, style: const TextStyle(color: FamUi.error))),
      TextField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: const InputDecoration(labelText: 'Email')),
      const SizedBox(height: 14),
      TextField(
        controller: password,
        obscureText: !showPassword,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [AutofillHints.password],
        onSubmitted: (_) { if (!busy) authenticate(false); },
        decoration: InputDecoration(
          labelText: 'Kata sandi',
          suffixIcon: IconButton(
            tooltip: showPassword ? 'Sembunyikan kata sandi' : 'Lihat kata sandi',
            onPressed: () => setState(() => showPassword = !showPassword),
            icon: Icon(showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          ),
        ),
      ),
      const SizedBox(height: 20),
      SizedBox(height: 52, child: FilledButton(onPressed: busy ? null : () => authenticate(false), child: const Text('Masuk'))),
      const SizedBox(height: 12),
      SizedBox(height: 52, child: OutlinedButton(onPressed: busy ? null : () => authenticate(true), child: const Text('Buat akun baru'))),
      const SizedBox(height: 30),
      const Text('Forum Alumni Al Muttaqin • Jepara', textAlign: TextAlign.center, style: TextStyle(color: FamUi.muted, fontSize: 12)),
    ]))));
    return Scaffold(backgroundColor: Colors.white, body: SafeArea(child: wide
      ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: 11, child: branding), Expanded(flex: 9, child: form)])
      : form));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) {
      final user = db.auth.currentUser;
      if (user == null) return loginPage(context);
      if (loadedUser != user.id && !busy && message.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !busy && loadedUser != user.id) run(load); });
      }
      // Keep the initial authenticated loading state independent of membership layout.
      if (loadedUser != user.id && (busy || message.isEmpty)) {
        return Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(child: Center(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              famLogo(76),
              const SizedBox(height: 20),
              const SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: green)),
            ],
          ))),
        );
      }
      final membership = members.where((r) => r['school_id'] == school && r['user_id'] == user.id).firstOrNull;
      final approved = membership?['status'] == 'approved';
      final desktop = approved && MediaQuery.sizeOf(context).width >= desktopBreakpoint;
      return Scaffold(
        backgroundColor: Colors.white,
        bottomNavigationBar: approved && !desktop ? NavigationBar(selectedIndex: tab == 5 ? 1 : tab, onDestinationSelected: selectTab, destinations: [const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home, color: green), label: 'Beranda'), const NavigationDestination(icon: Icon(Icons.people_outline), label: 'Alumni'), const NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profil'), NavigationDestination(icon: notificationIcon(), label: 'Notifikasi'), const NavigationDestination(icon: Icon(Icons.bookmark_border), label: 'Simpan')]) : null,
        appBar: desktop ? null : AppBar(toolbarHeight: 68, backgroundColor: FamUi.wash, foregroundColor: FamUi.primary, title: Row(children: [famLogo(40), SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('FAM FALUJA', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: FamUi.primary), overflow: TextOverflow.ellipsis), Text('FORUM ALUMNI AL MUTTAQIN', style: TextStyle(color: FamUi.primary, fontWeight: FontWeight.w600, fontSize: 9, letterSpacing: .7), overflow: TextOverflow.ellipsis)]))]), actions: [
          if (approved) IconButton(tooltip: 'Cari alumni atau postingan', onPressed: () => selectTab(5), icon: const Icon(Icons.search)),
          PopupMenuButton<String>(
            tooltip: 'Menu FAM',
            icon: const Icon(Icons.menu_rounded, size: 28),
            onSelected: (value) {
              switch (value) {
                case 'admin': openAdmin(); break;
                case 'announcement': openBulletin(); break;
                case 'agenda': openBulletin(agenda: true); break;
                case 'profile': selectTab(2); break;
                case 'saved': selectTab(4); break;
                case 'logout': run(signOut); break;
              }
            },
            itemBuilder: (_) => [
              if (approved) const PopupMenuItem(value: 'profile', child: ListTile(leading: Icon(Icons.person_outline), title: Text('Profil saya'))),
              if (approved) const PopupMenuItem(value: 'saved', child: ListTile(leading: Icon(Icons.bookmark_border), title: Text('Tersimpan'))),
              if (approved && !legacyBackend) const PopupMenuItem(value: 'announcement', child: ListTile(leading: Icon(Icons.campaign_outlined), title: Text('Pengumuman FAM'))),
              if (approved && !legacyBackend) const PopupMenuItem(value: 'agenda', child: ListTile(leading: Icon(Icons.event_outlined), title: Text('Agenda alumni'))),
              if (approved && isAdmin) const PopupMenuItem(value: 'admin', child: ListTile(leading: Icon(Icons.admin_panel_settings_outlined), title: Text('Admin FAM'))),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'logout', enabled: !busy, child: const ListTile(leading: Icon(Icons.logout), title: Text('Keluar'))),
            ],
          )
        ]),
        body: Builder(builder: (context) {
          final items = <Widget>[

          if (loadedUser != user.id && (busy || message.isEmpty)) const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: Text('Memuat beranda...'))),
          if (busy) const LinearProgressIndicator(),
          if (message.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(message, style: const TextStyle(color: Colors.red))),
            if (loadedUser != user.id && !busy) OutlinedButton(onPressed: () => run(load), child: const Text('Coba lagi')),
            if (loadedUser == user.id) ...[
              if (school == null) const Text('Belum ada sekolah terdaftar. Hubungi pengelola.'),
              if (school != null && membership == null) ...[
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama alumni')),
                TextField(controller: year, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Tahun kelulusan (opsional)')),
                TextField(controller: cohort, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Angkatan ke- (opsional)')),
                TextField(controller: city, decoration: const InputDecoration(labelText: 'Kota domisili')),
                TextField(controller: profession, decoration: const InputDecoration(labelText: 'Profesi')),
                FilledButton(onPressed: busy ? null : () => run(() async {
                  final y = int.tryParse(year.text.trim());
                  final b = int.tryParse(cohort.text.trim());
                  if (cohort.text.trim().isNotEmpty && (b == null || b < 1 || b > 999)) { setState(() => message = 'Angkatan tidak valid.'); return; }
                  if (name.text.trim().length < 2 || (year.text.trim().isNotEmpty && (y == null || y < 1900 || y > 2100))) { setState(() => message = 'Periksa nama dan tahun kelulusan.'); return; }
                  await db.from('memberships').insert({'school_id': school, 'user_id': user.id, 'display_name': name.text.trim(), 'graduation_year': y, if (b != null) 'cohort_number': b, 'city': city.text.trim(), 'profession': profession.text.trim()});
                  await load();
                }), child: const Text('Ajukan keanggotaan')),
              ],
              if (membership != null && membership['status'] != 'approved') Text('Status keanggotaan: ${membership['status']}'),
              if (approved && tab == 0) ...[
                if (!desktop && !legacyBackend) ListTile(leading: const Icon(Icons.campaign_outlined),
                  title: const Text('Pengumuman FAM'), onTap: () => openBulletin()),
                if (!desktop && !legacyBackend) ListTile(leading: const Icon(Icons.event_outlined),
                  title: const Text('Agenda alumni'), onTap: () => openBulletin(agenda: true)),
                Container(color: Colors.white, child: Padding(padding: const EdgeInsets.all(14), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  avatar(membership?['display_name']?.toString() ?? 'Alumni', uid: user.id),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    CallbackShortcuts(bindings: {const SingleActivator(LogicalKeyboardKey.enter): () { unawaited(submitFeed()); }}, child: TextField(controller: post, focusNode: composerFocus, minLines: 1, maxLines: 8, maxLength: 2000, textInputAction: TextInputAction.send, onSubmitted: (_) => unawaited(submitFeed()), decoration: const InputDecoration(hintText: 'Apa yang sedang terjadi?', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 10), counterText: ''))),
                    if (pollOptions != null)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(pollOptions!.join(' · ')),
                        subtitle: Text('Polling · $pollHours jam'),
                        trailing: IconButton(tooltip: 'Hapus polling', icon: const Icon(Icons.close),
                          onPressed: busy ? null : () => setState(() => pollOptions = null)),
                        onTap: busy ? null : editPoll,
                      ),
                    const Divider(height: 16, thickness: 0.6, color: Color(0xFFEFF3F4)),
                    ValueListenableBuilder<TextEditingValue>(valueListenable: post, builder: (context, value, _) => Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      if (canAttachPostPhoto) IconButton(
                        tooltip: 'Posting foto', icon: const Icon(Icons.image_outlined),
                        onPressed: busy ? null : () => openPostComposer(
                          user.id, membership?['display_name']?.toString() ?? 'Alumni', fromFeed: true,
                        ),
                      ),
                      if (!legacyBackend) IconButton(tooltip: 'Sebut alumni', icon: const Icon(Icons.alternate_email),
                        onPressed: busy ? null : () => insertMention(post, 2000)),
                      if (!legacyBackend) IconButton(tooltip: 'Buat polling', icon: const Icon(Icons.poll_outlined),
                        onPressed: busy ? null : editPoll),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text('${value.text.length}/2000', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ),
                      FilledButton(onPressed: busy || feedSubmitting || value.text.trim().isEmpty ? null : submitFeed, style: FilledButton.styleFrom(shape: FamUi.controlShape), child: const Text('Posting')),
                    ])),
                  ])),
                ]))),
                if (posts.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada cerita. Mulai berbagi!'))),
                const Divider(height: 1, thickness: 0.6, color: Color(0xFFEFF3F4)),

              ],
              if (approved && tab == 4) ...[
                heading('Postingan tersimpan', 'PRIBADI'),
                if (savedPosts.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada postingan tersimpan.')),
                for (final p in savedPosts) feedCard(p),
                if (moreSaved) TextButton(onPressed: busy ? null : () => run(() => loadSaved(append:true)), child: const Text('Muat berikutnya')),
              ],
              if (approved && tab == 5) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(controller: postSearchEditor,
                    onChanged: (v) => postSearch = v,
                    onSubmitted: (_) => run(() => searchPosts()),
                    decoration: InputDecoration(
                      hintText: 'Cari di FAM FALUJA',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(tooltip: 'Cari', onPressed: busy ? null : () => run(() => searchPosts()), icon: const Icon(Icons.arrow_forward)),
                      border: const OutlineInputBorder(borderRadius: FamUi.controlRadius, borderSide: FamUi.controlSide),
                    )),
                ),
                Row(children: [
                  for (final entry in [(0, 'Jelajahi'), (1, 'Sedang tren'), (2, 'Postingan'), (3, 'Alumni')])
                    Expanded(child: InkWell(
                      onTap: () {
                        if (entry.$1 == 3) {
                          search = postSearchEditor.text;
                          selectTab(1);
                          run(() => refreshDirectory());
                        } else {
                          setState(() => exploreMode = entry.$1);
                          if (entry.$1 == 2) run(() => searchPosts());
                        }
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(
                          color: exploreMode == entry.$1 ? green : const Color(0xFFF0F2F1),
                          width: exploreMode == entry.$1 ? 2 : 1))),
                        child: Text(entry.$2, style: TextStyle(fontSize: 13, fontWeight: exploreMode == entry.$1 ? FontWeight.w700 : FontWeight.w500)),
                      ),
                    )),
                ]),
                if (exploreMode == 0 && activePostSearch.isEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(24),
                    color: const Color(0xFFF1F7F4),
                    child: Row(children: [
                      famLogo(64),
                      const SizedBox(width: 16),
                      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Jelajahi FAM FALUJA', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: green)),
                        SizedBox(height: 6),
                        Text('Satu almamater, sejuta cerita. Temukan kabar dan kegiatan keluarga alumni.'),
                      ])),
                    ]),
                  ),
                  if (!legacyBackend) ...[
                    ListTile(leading: const Icon(Icons.campaign_outlined), title: const Text('Pengumuman FAM'), trailing: const Icon(Icons.chevron_right), onTap: () => openBulletin()),
                    ListTile(leading: const Icon(Icons.event_outlined), title: const Text('Agenda alumni'), trailing: const Icon(Icons.chevron_right), onTap: () => openBulletin(agenda: true)),
                    trendingPanel(),
                  ],
                  const Padding(padding: EdgeInsets.all(16), child: Text('Kabar terbaru alumni', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
                  for (final p in posts.take(5)) feedCard(p),
                ] else if (exploreMode == 1) ...[
                  if (!legacyBackend) trendingPanel(),
                ] else ...[
                  if (!busy && foundPosts.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada postingan yang cocok. Coba kata kunci lain.')),
                  for (final p in foundPosts) feedCard(p),
                  if (moreFound) TextButton(onPressed: busy ? null : () => run(() => searchPosts(append:true)), child: const Text('Muat berikutnya')),
                ],
              ],
              if (approved && tab == 1) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (!desktop) heading('Temukan alumni', 'JARINGAN FAM'),
                    searchModeSelector(),
                    TextField(
                      key: ValueKey('search-$school'),
                      enabled: !busy,
                      onChanged: (value) => search = value,
                      onSubmitted: (_) => run(() => refreshDirectory()),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Cari nama, angkatan, kota atau profesi',
                        suffixIcon: IconButton(
                          tooltip: 'Cari alumni',
                          onPressed: busy ? null : () => run(() => refreshDirectory()),
                          icon: const Icon(Icons.arrow_forward),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ]),
                ),
                for (final d in directory) ...[
                  const Divider(indent: 16, endIndent: 16),
                  ListTile(
                    onTap: () => openAlumniProfile(d['user_id'] as String),
                    leading: avatar(d['display_name'].toString(), uid: d['user_id'].toString()),
                    title: Text(d['display_name'].toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: legacyBackend || d['user_id'] == user.id ? null : PopupMenuButton<String>(
                      enabled: !busy,
                      onSelected: (kind) => setMemberPreference(d['user_id'], d['display_name'], kind),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'mute', child: Text('Mute alumni')),
                        PopupMenuItem(value: 'block', child: Text('Blokir alumni')),
                      ],
                    ),
                    subtitle: Text([
                      if (!legacyBackend) '@${d['mention_handle']}',
                      d['graduation_year'], d['city'], d['profession'],
                    ].where((value) => value != null && value.toString().isNotEmpty).join(' • ')),
                  ),
                ],
                if (moreDirectory) OutlinedButton(onPressed: busy ? null : () => run(() => refreshDirectory(append: true)), child: const Text('Muat 30 alumni berikutnya')),
              ],
              if (approved && tab == 3) ...[
                if (!desktop) heading('Notifikasi', 'AKTIVITAS ALUMNI'),
                if (notificationError) const Padding(padding: EdgeInsets.all(16), child: Text('Notifikasi belum dapat dimuat. Tarik untuk mencoba lagi.')),
                if (!notificationError && notifications.isEmpty && mentionNotifications.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada notifikasi baru.')),
                for (final n in mentionNotifications)
                  ListTile(
                    tileColor: n['read_at'] == null ? FamUi.wash : Colors.white,
                    leading: const Icon(Icons.alternate_email, color: FamUi.primary),
                    title: Text('${feedNames[n['actor_id']] ?? 'Alumni'} menyebut Anda'),
                    subtitle: Text(relativeTime(n['created_at'])),
                    onTap: busy ? null : () => openNotification(n, mention: true),
                  ),
                for (final n in notifications)
                  ListTile(tileColor: n['read_at'] == null ? FamUi.wash : Colors.white,
                    leading: const Icon(Icons.chat_bubble_outline, color: FamUi.primary),
                    title: Text('${feedNames[n['post_comments']['author_id'].toString()] ?? 'Alumni'} membalas percakapan Anda'),
                    subtitle: Text('${n['post_comments']['body']} · ${relativeTime(n['post_comments']['created_at'])}', maxLines: 3, overflow: TextOverflow.ellipsis),
                    onTap: busy ? null : () => openNotification(n)),
              ],
              if (approved && tab == 2) ...[
                AlumniProfileHeader(
                  profile: membership!,
                  avatar: avatar(membership['display_name']?.toString() ?? 'Alumni', radius: 48, uid: user.id),
                  email: user.email,
                  editable: true,
                  showPreferences: !legacyBackend,
                  onEdit: busy ? null : editProfile,
                  banner: profileBanner(user.id, user.id),
                  onBannerEdit: busy ? null : editBanner,
                  onAvatarEdit: busy ? null : () => run(uploadAvatar),
                  onPreferences: busy ? null : openMemberPreferences,
                ),
                profileActivity(school!, user.id, user.id, membership['display_name']?.toString() ?? 'Alumni'),
              ],
            ],
        ];
          final showFeed = approved && tab == 0 && loadedUser == user.id;
          if (showFeed) for (final entry in pendingPostText.entries.toList().reversed) {
            items.add(ListTile(key: ValueKey('pending-post-${entry.key}'), title: Text(entry.value), subtitle: const Text('Mengirim…')));
          }
          final center = RefreshIndicator(onRefresh: () => run(load), child: NotificationListener<ScrollNotification>(onNotification: (n) {
            if (showFeed && n.depth == 0 && n.metrics.extentAfter < 500 && !feedError && !busy && !feedLoading && moreFeed) {
              WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) loadMoreFeed(); });
            }
            return false;
          }, child: ListView.builder(primary: desktop, key: PageStorageKey('page-$tab'), physics: const AlwaysScrollableScrollPhysics(), padding: desktop || tab == 2 ? EdgeInsets.zero : const EdgeInsets.all(12), itemCount: items.length + (showFeed ? posts.length + 1 : 0), itemBuilder: (context, index) {
            if (index < items.length) return items[index];
            final i = index - items.length;
            if (i < posts.length) return feedCard(posts[i]);
            if (feedLoading) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
            if (moreFeed) return TextButton(onPressed: busy ? null : loadMoreFeed, child: Text(feedError ? 'Coba lagi' : 'Muat postingan berikutnya'));
            return const SizedBox(height: 24);
          })));
          return desktop ? desktopLayout(center, user.id, membership?['display_name']?.toString() ?? 'Alumni') : center;
        }),
      );
    },
  );
}

class MemberPreferencesPage extends StatefulWidget {
  const MemberPreferencesPage({super.key, required this.sid});
  final String sid;

  @override
  State<MemberPreferencesPage> createState() => _MemberPreferencesPageState();
}

class _MemberPreferencesPageState extends State<MemberPreferencesPage> {
  List<Map<String, dynamic>> rows = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({Map<String, dynamic>? remove}) async {
    setState(() { loading = true; error = null; });
    try {
      if (remove != null) {
        await db.from('member_preferences').delete().eq('school_id', widget.sid)
            .eq('target_id', remove['target_id']).eq('kind', remove['kind']);
      }
      final data = await db.rpc('fam_member_preferences', params: {'sid': widget.sid}) as List;
      if (mounted) setState(() => rows = data.cast<Map<String, dynamic>>());
    } catch (_) {
      if (mounted) setState(() => error = 'Pengaturan gagal dimuat. Coba lagi.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Blokir dan mute'), actions: [
      IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => load(), icon: const Icon(Icons.refresh)),
    ]),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680),
      child: ListView(primary: true, padding: const EdgeInsets.all(16), children: [
        if (loading) const LinearProgressIndicator(),
        if (error != null) Text(error!),
        if (!loading && error == null && rows.isEmpty) const Text('Belum ada alumni yang diblokir atau dimute.'),
        for (final row in rows) ListTile(
          title: Text(row['display_name'].toString()),
          subtitle: Text(row['kind'] == 'block' ? 'Diblokir' : 'Dimute'),
          trailing: TextButton(onPressed: loading ? null : () => load(remove: row),
            child: Text(row['kind'] == 'block' ? 'Buka blokir' : 'Aktifkan kembali')),
        ),
      ]),
    )),
  );
}

class PostImpression extends StatefulWidget {
  const PostImpression({super.key, required this.onVisible, required this.child});
  final VoidCallback onVisible;
  final Widget child;

  @override
  State<PostImpression> createState() => _PostImpressionState();
}

class _PostImpressionState extends State<PostImpression> {
  final visibilityKey = UniqueKey();

  @override
  Widget build(BuildContext context) => VisibilityDetector(
    key: visibilityKey,
    onVisibilityChanged: (info) {
      if (mounted && info.visibleFraction >= 0.35 && ModalRoute.of(context)?.isCurrent == true) {
        widget.onVisible();
      }
    },
    child: widget.child,
  );
}

class PollEditor extends StatefulWidget {
  const PollEditor({super.key, required this.options, required this.hours, this.question = ''});
  final String question;
  final List<String> options;
  final int hours;

  @override
  State<PollEditor> createState() => _PollEditorState();
}

class _PollEditorState extends State<PollEditor> {
  late final List<String> options = List.generate(4, (index) => index < widget.options.length ? widget.options[index] : '');
  late String question = widget.question;
  late int visibleOptions = widget.options.length.clamp(2, 4).toInt();
  late int hours = widget.hours;
  String? error;

  Future<void> confirmDiscard() async {
    if (question == widget.question && options.where((s) => s.isNotEmpty).join('|') == widget.options.join('|') && hours == widget.hours) {
      Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Buang perubahan polling?'),
      content: const Text('Perubahan yang belum disimpan akan hilang.'),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batalkan')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: FamUi.error, shape: FamUi.controlShape), onPressed: () => Navigator.pop(context, true), child: const Text('Buang')),
      ],
    ));
    if (discard == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(children: [
      IconButton(tooltip: 'Tutup', onPressed: () => confirmDiscard(), icon: const Icon(Icons.close)),
      const Expanded(child: Text('Buat polling', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20))),
    ]),
    scrollable: true,
    content: SizedBox(width: 600, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextFormField(initialValue: question, autofocus: true, minLines: 2, maxLines: 5, maxLength: 2000,
        decoration: const InputDecoration(hintText: 'Ajukan pertanyaan', counterText: '', border: InputBorder.none),
        style: const TextStyle(fontSize: 19), onChanged: (value) => question = value),
      const SizedBox(height: 16),
      for (var index = 0; index < visibleOptions; index++)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: TextFormField(
          key: ValueKey(index), initialValue: options[index], maxLength: 60,
          decoration: InputDecoration(hintText: 'Pilihan ${index + 1}', counterText: '',
            fillColor: const Color(0xFFF5F6F5),
            border: const OutlineInputBorder(borderRadius: FamUi.controlRadius, borderSide: FamUi.controlSide)),
          onChanged: (value) => options[index] = value)),
      if (visibleOptions < 4) OutlinedButton.icon(
        onPressed: () => setState(() => visibleOptions++),
        style: OutlinedButton.styleFrom(shape: FamUi.controlShape, side: FamUi.controlSide),
        icon: const Icon(Icons.add), label: const Text('Tambahkan pilihan')),
      const SizedBox(height: 16),
      const Divider(),
      const SizedBox(height: 8),
      Center(child: DropdownButton<int>(value: hours, underline: const SizedBox.shrink(), items: [
        for (final duration in [1, 24, 72, 168])
          DropdownMenuItem(value: duration, child: Text('Berakhir dalam $duration jam')),
      ], onChanged: (value) { if (value != null) setState(() => hours = value); })),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ])),
    actions: [
      TextButton(onPressed: confirmDiscard, child: const Text('Batal')),
      FilledButton(onPressed: () {
        if (question.trim().isEmpty) {
          setState(() => error = 'Tuliskan pertanyaan polling terlebih dahulu.');
          return;
        }
        final entries = options.map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
        if (entries.length < 2 || entries.map((s) => s.toLowerCase()).toSet().length != entries.length) {
          setState(() => error = 'Tambahkan minimal dua pilihan yang berbeda.');
          return;
        }
        Navigator.pop(context, (entries, hours, question.trim()));
      }, style: FilledButton.styleFrom(shape: FamUi.controlShape), child: const Text('Simpan polling')),
    ],
  );
}

class AlumniMentionPicker extends StatefulWidget {
  const AlumniMentionPicker({super.key, required this.sid, required this.uid});
  final String sid;
  final String uid;

  @override
  State<AlumniMentionPicker> createState() => _AlumniMentionPickerState();
}

class _AlumniMentionPickerState extends State<AlumniMentionPicker> {
  Timer? debounce;
  late Future<List<Map<String, dynamic>>> results;

  @override
  void initState() {
    super.initState();
    results = search('');
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> search(String term) async {
    var query = db.from('memberships').select('display_name,mention_handle')
        .eq('school_id', widget.sid).eq('status', 'approved').neq('user_id', widget.uid);
    final safe = term.replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ').trim();
    if (safe.isNotEmpty) query = query.or('display_name.ilike.%$safe%,mention_handle.ilike.%$safe%');
    return query.order('display_name').order('mention_handle').limit(20);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Sebut alumni'),
    content: SizedBox(width: 400, height: 320, child: Column(children: [
      TextField(autofocus: true, decoration: const InputDecoration(labelText: 'Nama atau username'),
        onChanged: (term) {
          debounce?.cancel();
          debounce = Timer(const Duration(milliseconds: 250), () => setState(() => results = search(term)));
        }),
      Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(
        future: results,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return const Center(child: Text('Pencarian gagal. Coba lagi.'));
          final alumni = snapshot.data ?? [];
          if (alumni.isEmpty) return const Center(child: Text('Alumni tidak ditemukan.'));
          return ListView.builder(itemCount: alumni.length, itemBuilder: (context, index) {
            final row = alumni[index];
            return ListTile(title: Text(row['display_name'].toString()),
              subtitle: Text('@${row['mention_handle']}'),
              onTap: () => Navigator.pop(context, row['mention_handle']));
          });
        },
      )),
    ])),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal'))],
  );
}

class FamAdminPage extends StatefulWidget {
  const FamAdminPage({super.key, required this.sid, required this.openReports, required this.openAnnouncements, required this.openAgenda, required this.openDirectory});
  final String sid;
  final Future<void> Function() openReports;
  final Future<void> Function() openAnnouncements, openAgenda, openDirectory;
  @override
  State<FamAdminPage> createState() => _FamAdminPageState();
}
class _FamAdminPageState extends State<FamAdminPage> {
  List<Map<String,dynamic>> rows = [];
  bool loading = true;
  bool more = false;
  String error = '';
  Map<String, dynamic> stats = {};
  bool statsError = false;

  Future<void> loadStats() async {
    try {
      final result = await db.rpc('fam_dashboard', params: {'sid': widget.sid}) as Map<String, dynamic>;
      if (mounted) setState(() { stats = result; statsError = false; });
    } catch (_) {
      if (mounted) setState(() { stats = {}; statsError = true; });
    }
  }

  @override
  void initState() { super.initState(); refresh(); }
  Future<void> refresh({bool append = false}) async {
    setState(() { loading = true; error = ''; });
    if (!append) unawaited(loadStats());
    try {
      final result = await db.rpc('fam_pending',params:{'sid':widget.sid,'page_offset':append ? rows.length : 0});
      final next = (result as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
      if (mounted) setState(() { rows = append ? [...rows,...next] : next; more = next.length == 30; });
    } catch (_) { if (mounted) setState(() => error = 'Tidak dapat memuat pendaftaran. Periksa hak akses dan koneksi.'); }
    finally { if (mounted) setState(() => loading = false); }
  }
  Future<void> decide(Map<String,dynamic> row, String decision) async {
    final yes = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(decision=='approved'?'Setujui anggota?':'Tolak pendaftaran?'),content:Text(row['display_name'].toString()),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Konfirmasi'))]));
    if (yes != true || !mounted || loading) return;
    setState(() { loading = true; error = ''; });
    try {
      await db.rpc('fam_decide',params:{'sid':widget.sid,'target':row['user_id'],'decision':decision});
      if (mounted) await refresh();
    } catch (_) { if (mounted) setState(() { loading = false; error = 'Keputusan gagal disimpan. Muat ulang daftar.'; }); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(
      backgroundColor: Colors.white,
      title: const Text('Admin FAM', style: TextStyle(fontWeight: FontWeight.w800)),
      actions: [
        IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => refresh(), icon: const Icon(Icons.refresh)),
        const SizedBox(width: 8),
      ],
    ),
    body: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        primary: true,
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Statistik komunitas', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          if (statsError) const Text('Statistik gagal dimuat. Ketuk muat ulang untuk mencoba lagi.'),
          if (stats.isNotEmpty) LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 560 ? 3 : (constraints.maxWidth >= 300 ? 2 : 1);
            final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final (key, label, icon) in const [
                ('approved', 'Alumni terverifikasi', Icons.people_outline),
                ('pending', 'Pendaftaran menunggu', Icons.how_to_reg_outlined),
                ('posts_7d', 'Postingan · 7 hari', Icons.article_outlined),
                ('comments_7d', 'Komentar · 7 hari', Icons.chat_bubble_outline),
                ('open_reports', 'Laporan terbuka', Icons.flag_outlined),
                ('announcements', 'Pengumuman resmi', Icons.campaign_outlined),
                ('upcoming_events', 'Agenda mendatang', Icons.event_outlined),
              ])
                Container(
                  width: width,
                  constraints: const BoxConstraints(minHeight: 108),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: FamUi.panelRadius,
                    border: Border.all(color: const Color(0xFFF0F2F1)),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(icon, size: 18, color: const Color(0xFF164D30)),
                    const SizedBox(height: 4),
                    Text('${stats[key] ?? '—'}', style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
                    Text(label, style: const TextStyle(color: Color(0xFF53665D))),
                  ]),
                ),
            ]);
          }),
          const SizedBox(height: 14),
          const Text('Peralatan pengelola', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final (icon, title, description, action) in [
            (Icons.flag_outlined, 'Laporan konten', 'Tinjau laporan dan moderasi postingan', widget.openReports),
            (Icons.campaign_outlined, 'Kelola pengumuman', 'Terbitkan, edit dan hapus pengumuman resmi', widget.openAnnouncements),
            (Icons.event_outlined, 'Kelola agenda', 'Atur jadwal kegiatan dan riwayat acara', widget.openAgenda),
            (Icons.people_outline, 'Direktori anggota', 'Lihat profil alumni terverifikasi', widget.openDirectory),
          ]) ...[
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              leading: Icon(icon, color: const Color(0xFF07543D)),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(description),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async { await action(); if (mounted) await loadStats(); },
            ),
            const Divider(height: 1, color: Color(0xFFF0F2F1)),
          ],
          const SizedBox(height: 22),
          const Text('Pendaftaran anggota', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (loading) const LinearProgressIndicator(),
          if (error.isNotEmpty) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (!loading && error.isEmpty && rows.isEmpty) const Text('Tidak ada pendaftaran menunggu.'),
          for (final row in rows) Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(row['display_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                Text([row['graduation_year'], row['city'], row['profession']].where((v) => v != null).join(' • ')),
                const SizedBox(height: 12),
                Wrap(spacing: 12, children: [
                  FilledButton(onPressed: loading ? null : () => decide(row, 'approved'), child: const Text('Setujui')),
                  OutlinedButton(onPressed: loading ? null : () => decide(row, 'rejected'), child: const Text('Tolak')),
                ]),
              ]),
            ),
          ),
          if (more) TextButton(onPressed: loading ? null : () => refresh(append: true), child: const Text('Muat berikutnya')),
        ],
      ),
    )),
  );
}

class FamReportsPage extends StatefulWidget {
  const FamReportsPage({super.key,required this.sid});
  final String sid;
  @override
  State<FamReportsPage> createState()=>_FamReportsPageState();
}
class _FamReportsPageState extends State<FamReportsPage> {
  List<Map<String,dynamic>> rows=[];
  bool busy=false;
  String error='';
  @override
  void initState(){super.initState(); refresh();}
  Future<void> refresh() async {
    setState(()=>busy=true);
    try {
      final result=await db.rpc('fam_reports_pending',params:{'sid':widget.sid});
      if(mounted) setState((){rows=(result as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();error='';});
    } catch(_){if(mounted)setState(()=>error='Gagal memuat laporan.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> resolve(Map<String,dynamic> row,bool remove) async {
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(remove?'Hapus postingan?':'Tutup laporan?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Konfirmasi'))]));
    if(ok!=true||!mounted||busy)return;
    setState(()=>busy=true);
    try{
      if(remove){await db.rpc('fam_manage_post',params:{'pid':row['post_id'],'action':'delete'});}
      else{await db.rpc('fam_resolve_report',params:{'sid':widget.sid,'rid':row['id']});}
      if(mounted)await refresh();
    }catch(_){if(mounted)setState((){busy=false;error='Tindakan gagal.';});}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Laporan konten'),actions:[IconButton(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh))]),body:ListView(primary: true,padding:const EdgeInsets.all(16),children:[
    if(busy)const LinearProgressIndicator(),
    if(error.isNotEmpty)Text(error),
    if(!busy&&error.isEmpty&&rows.isEmpty)const Text('Tidak ada laporan terbuka.'),
    for(final row in rows)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(row['body'].toString()),Text('Alasan: ${row['reason']}'),Wrap(spacing:8,children:[TextButton(onPressed:busy?null:()=>resolve(row,false),child:const Text('Tutup laporan')),OutlinedButton(onPressed:busy?null:()=>resolve(row,true),child:const Text('Hapus postingan'))])]))),
  ]));
}

class _DesktopScrollFrame extends StatefulWidget {
  const _DesktopScrollFrame({required this.child});
  final Widget child;
  @override
  State<_DesktopScrollFrame> createState() => _DesktopScrollFrameState();
}
class _DesktopScrollFrameState extends State<_DesktopScrollFrame> {
  late final ScrollController controller = ScrollController(
    onAttach: (_) => scheduleSync(),
    onDetach: (_) => scheduleSync(),
  );
  bool attached = false;
  bool scheduled = false;
  void scheduleSync() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (!mounted) return;
      final ready = controller.positions.length == 1;
      if (attached != ready) setState(() => attached = ready);
    });
  }
  @override
  void dispose() { controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => PrimaryScrollController(
    controller: controller,
    child: RawScrollbar(
      controller: controller,
      thumbVisibility: attached && controller.positions.length == 1,
      interactive: attached && controller.positions.length == 1,
      scrollbarOrientation: ScrollbarOrientation.right,
      thickness: 8,
      radius: const Radius.circular(8),
      thumbColor: const Color(0xFFB6BCB9),
      notificationPredicate: (n) => controller.positions.length == 1 &&
        n.depth == 0 && n.metrics.axis == Axis.vertical && n.context != null &&
        identical(Scrollable.maybeOf(n.context!)?.position, controller.position),
      child: widget.child,
    ),
  );
}

Future<void> openFamLink(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tautan tidak dapat dibuka.')));
}
class FamLinkedText extends StatefulWidget {
  const FamLinkedText({super.key, required this.value, this.style});
  final String value;
  final TextStyle? style;
  @override
  State<FamLinkedText> createState() => _FamLinkedTextState();
}
class _FamLinkedTextState extends State<FamLinkedText> {
  final List<TapGestureRecognizer> links = [];
  static final pattern = RegExp(r'https?://[^\s<>]+|www\.[^\s<>]+|@alumni[0-9]+', caseSensitive: false);
  void clearLinks() { for (final link in links) { link.dispose(); } links.clear(); }
  @override
  void dispose() { clearLinks(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    clearLinks();
    final spans = <InlineSpan>[];
    var offset = 0;
    for (final match in pattern.allMatches(widget.value)) {
      spans.add(TextSpan(text: widget.value.substring(offset, match.start)));
      final raw = match[0]!;
      if (raw.startsWith('@')) {
        spans.add(TextSpan(text: raw, style: const TextStyle(color: Color(0xFF164D30), fontWeight: FontWeight.w700)));
      } else {
        final clean = raw.replaceFirst(RegExp(r'[.,!?;:)\]]+$'), '');
        final uri = Uri.tryParse(clean.toLowerCase().startsWith('www.') ? 'https://$clean' : clean);
        if (uri != null && uri.host.isNotEmpty && uri.userInfo.isEmpty && {'http', 'https'}.contains(uri.scheme)) {
          final recognizer = TapGestureRecognizer()..onTap = () => openFamLink(context, uri);
          links.add(recognizer);
          spans.add(TextSpan(text: clean, style: const TextStyle(color: Color(0xFF1565C0), decoration: TextDecoration.underline), recognizer: recognizer));
          spans.add(TextSpan(text: raw.substring(clean.length)));
        } else { spans.add(TextSpan(text: raw)); }
      }
      offset = match.end;
    }
    spans.add(TextSpan(text: widget.value.substring(offset)));
    return Text.rich(TextSpan(style: widget.style, children: spans));
  }
}
