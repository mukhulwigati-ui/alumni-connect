import 'fam_theme.dart';
import 'fam_social.dart';
import 'fam_management_center.dart';
import 'fam_statistic_navigation.dart';
import 'fam_egress.dart';
import 'fam_quota_forecast.dart';
import 'fam_role_directory.dart';
import 'fam_konsul.dart';
import 'fam_inbox_entry.dart';
import 'fam_emoji.dart';
import 'fam_youtube.dart';
import 'fam_link_preview.dart';
import 'fam_smart_timeline.dart';
import 'fam_share.dart';
import 'alumni_profile.dart';
import 'fam_pinned_profile.dart';
import 'post_photo.dart';
import 'push.dart';
import 'fam_bulletin.dart';
import 'fam_password.dart';
import 'fam_auth_links.dart';
import 'fam_open_app_stub.dart'
  if (dart.library.js_interop) 'fam_open_app_web.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:shared_preferences/shared_preferences.dart';

final db = Supabase.instance.client;

class OnlineHome extends StatefulWidget {
  const OnlineHome({super.key, this.onToggleTheme});
  final VoidCallback? onToggleTheme;
  @override
  State<OnlineHome> createState() => _OnlineHomeState();
}

class _OnlineHomeState extends State<OnlineHome> {
  ColorScheme get colors => Theme.of(context).colorScheme;

  Widget themeToggle() {
    final dark = colors.brightness == Brightness.dark;
    return IconButton(
      tooltip: dark ? 'Aktifkan mode terang' : 'Aktifkan mode gelap',
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
      onPressed: widget.onToggleTheme,
    );
  }

  final email = TextEditingController();
  final password = TextEditingController();
  bool showPassword = false;
  bool legacyBackend = false;
  final name = TextEditingController();
  final post = TextEditingController();
  final localDrafts = FamLocalDraftStore();
  String? inlineDraftScope;
  bool restoringDraft = false;

  void persistInlineDraft() {
    final key = inlineDraftScope;
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (restoringDraft || key == null || uid == null || sid == null ||
        key != FamLocalDraftStore.keyFor(uid, sid, 'feed')) return;
    unawaited(localDrafts.write(key, post.text));
  }

  Future<void> restoreInlineDraft(String uid, String sid) async {
    final key = FamLocalDraftStore.keyFor(uid, sid, 'feed');
    if (inlineDraftScope == key) return;
    inlineDraftScope = null;
    final text = await localDrafts.read(key);
    if (!mounted || db.auth.currentUser?.id != uid || school != sid || inlineDraftScope != null) return;
    restoringDraft = true;
    if (post.text.isEmpty && text.length <= 2000) post.text = text;
    inlineDraftScope = key;
    restoringDraft = false;
    persistInlineDraft();
  }

  final year = TextEditingController();
  final cohort = TextEditingController();
  final city = TextEditingController();
  final profession = TextEditingController();
  String search = '';
  String activeSearch = '';
  final directorySearchEditor = TextEditingController();
  FamDirectoryFilter directoryFilter = FamDirectoryFilter.all;
  FamDirectoryFilter activeDirectoryFilter = FamDirectoryFilter.all;
  bool moreDirectory = false;
  static const pageSize = 30;

  Future<List<Map<String, dynamic>>> directoryPage(String id, int offset, {bool? legacy}) async {
    final useLegacy = legacy ?? legacyBackend;
    const fields = 'user_id,display_name,graduation_year,city,profession';
    final columns = useLegacy ? fields : '$fields,mention_handle,cohort_number';
    final filter = FamDirectoryQuery(activeSearch, activeDirectoryFilter, legacy: useLegacy);
    if (filter.impossible) return [];
    var q = db.from('memberships').select(columns).eq('school_id', id).eq('status', 'approved');
    if (filter.exactHandle != null) {
      q = q.eq('mention_handle', filter.exactHandle!);
    } else if (activeDirectoryFilter == FamDirectoryFilter.cohort) {
      q = q.eq('cohort_number', filter.number!);
    } else if (activeDirectoryFilter == FamDirectoryFilter.graduation) {
      q = q.eq('graduation_year', filter.number!);
    } else if (filter.orExpression != null) {
      q = q.or(filter.orExpression!);
    }
    return await q.order('display_name').order('user_id').range(offset, offset + pageSize - 1);
  }

  Future<void> refreshDirectory({bool append = false}) async {
    final id = school;
    final uid = db.auth.currentUser?.id;
    if (id == null || uid == null) return;
    if (!append) { activeSearch = search; activeDirectoryFilter = directoryFilter; }
    final rows = await directoryPage(id, append ? directory.length : 0);
    if (!mounted || school != id || db.auth.currentUser?.id != uid) return;
    setState(() { directory = append ? [...directory, ...rows] : rows; moreDirectory = rows.length == pageSize; });
    final ids = rows.map((v) => v['user_id'].toString()).toList();
    await Future.wait<void>([loadAvatars(ids), loadFeedRoleBadges(ids, id, uid)]);
  }
  Future<void> openKonsul() async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (uid == null || sid == null) return;
    bool canRead() => mounted && school == sid && db.auth.currentUser?.id == uid &&
        members.any((r) => r['school_id'] == sid && r['user_id'] == uid && r['status'] == 'approved');
    if (!canRead()) return;
    final own = members.firstWhere((r) => r['school_id'] == sid && r['user_id'] == uid);
    final reader = FamKonsulReader(client: db, schoolId: sid, viewerId: uid, canRead: canRead, legacy: legacyBackend);
    await openCommunityPage('Konsul', (_) => FamKonsulPage(
      ownKey: konsulKey(own['city']),
      readMembers: reader.readMembers,
      canRead: canRead,
      verifyAccess: reader.verifyAccess,
      readPosts: (group, kind, before) => reader.readPosts(group, kind, before: before),
      openMember: (target) async { if (canRead()) await openAlumniProfile(target); },
      openPost: (id) async { if (canRead()) await openPostDetail(id); },
      editDomicile: () { if (canRead()) returnToCommunityTab(2); },
    ));
  }

  List<Map<String, dynamic>> directory = [];
  String? school;
  int tab = 0;
  // Saved remains accessible from the menu, but no longer occupies a modern
  // mobile destination. Retain the originating primary highlight on that page.
  int savedOriginTab = 0;
  static const famId = '7612b62c-9db4-46a8-8fb2-77be080e25d1';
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
  // UX-only debounce; the Auth server remains the authority for rate limits.
  final Map<String, DateTime> loginEmailRequests = {};

  bool allowLoginEmailRequest(String address) {
    final now = DateTime.now();
    loginEmailRequests.removeWhere((_, time) => now.difference(time) >= const Duration(seconds: 60));
    final key = address.toLowerCase();
    if (loginEmailRequests.containsKey(key)) {
      setState(() => message = 'Tunggu minimal 60 detik sejak permintaan terakhir, lalu coba lagi.');
      return false;
    }
    loginEmailRequests[key] = now;
    return true;
  }

  List<Map<String, dynamic>> schools = [];
  List<Map<String, dynamic>> members = [];
  List<Map<String, dynamic>> posts = [];
  List<Map<String, dynamic>> rankedFeedPosts = [];
  String? loadedUser;
  bool isAdmin = false;
  FamManagementRole? managementRole;
  bool managementRoleChecking = false;
  bool managementRoleUnavailable = false;
  int managementRoleEpoch = 0;

  void resetManagementRole({bool checking = false}) {
    managementRoleEpoch++;
    managementRole = null;
    isAdmin = false;
    registrationNotifications.clear();
    managementRoleChecking = checking;
    managementRoleUnavailable = false;
  }

  String? get managementRoleBadge {
    if (managementRoleChecking) return 'checking';
    if (managementRoleUnavailable) return 'unavailable';
    return switch (managementRole) {
      FamManagementRole.superAdmin => 'super_admin',
      FamManagementRole.admin => 'admin',
      FamManagementRole.moderator => 'moderator',
      null => null,
    };
  }

  Future<void> checkAdmin(String? sid, String uid) async {
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
    setState(() => resetManagementRole(checking: sid != null));
    if (sid == null) return;
    final epoch = managementRoleEpoch;
    bool isCurrent() => mounted && db.auth.currentUser?.id == uid &&
        school == sid && managementRoleEpoch == epoch;
    final result = await verifyFamManagementRole(
      () async => await db.rpc('fam_management_role', params: {'sid': sid}),
      isCurrent: isCurrent,
    );
    if (!isCurrent()) return;
    setState(() {
      managementRole = result.role;
      isAdmin = result.role == FamManagementRole.admin ||
          result.role == FamManagementRole.superAdmin;
      managementRoleChecking = false;
      managementRoleUnavailable = !result.verified;
    });
  }

  Future<void> retryManagementRole() async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (uid == null || sid == null || managementRoleChecking ||
        !members.any((r) => r['school_id'] == sid && r['status'] == 'approved')) {
      return;
    }
    await checkAdmin(sid, uid);
    if (mounted && isAdmin) await loadNotifications();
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
            backgroundColor: colors.surface,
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

  String? termsAcceptedScope;
  bool termsPromptOpen = false;

  Future<bool> ensureTerms([BuildContext? dialogContext]) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (uid == null || sid == null || !mounted) return false;
    final scope = '$sid:$uid:$famTermsVersion';
    bool current() => mounted && db.auth.currentUser?.id == uid && school == sid;
    if (termsAcceptedScope == scope) return current();
    if (termsPromptOpen) return false;
    termsPromptOpen = true;
    try {
      final params = {'sid': sid, 'version_id': famTermsVersion, 'accept_now': false};
      final accepted = await db.rpc('fam_terms_receipt', params: params);
      if (!mounted || !current()) return false;
      if (accepted != true) {
        final ctx = dialogContext ?? context;
        if (!ctx.mounted || !await askFamTerms(ctx, () => openPolicyPage('/ketentuan/'))) return false;
        if (!current()) return false;
        final saved = await db.rpc('fam_terms_receipt', params: {...params, 'accept_now': true});
        if (saved != true || !current()) return false;
      }
      termsAcceptedScope = scope;
      return current();
    } catch (_) {
      if (mounted && current()) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Persetujuan belum dapat disimpan. Coba lagi sebelum berbagi.')));
      return false;
    } finally {
      termsPromptOpen = false;
    }
  }

  int inboxUnreadCount = 0;
  String? inboxUnreadScope;
  bool inboxUnreadLoading = false;
  int get inboxUnread => inboxUnreadScope == '$school:${db.auth.currentUser?.id}' ? inboxUnreadCount : 0;

  Future<void> refreshInboxUnread() async {
    final viewer = db.auth.currentUser?.id;
    final sid = school;
    if (!mounted || viewer == null || sid == null || legacyBackend || quotaMode >= 4 ||
        inboxUnreadLoading || !members.any((r) => r['school_id'] == sid && r['user_id'] == viewer && r['status'] == 'approved')) return;
    bool current() => mounted && db.auth.currentUser?.id == viewer && school == sid;
    inboxUnreadLoading = true;
    try {
      final result = await db.rpc('fam_dm_unread', params: {'sid': sid});
      if (current()) setState(() {
        inboxUnreadScope = '$sid:$viewer';
        inboxUnreadCount = result is num && result >= 0 ? result.toInt() : 0;
      });
    } catch (_) {
      if (current()) setState(() { inboxUnreadScope = null; inboxUnreadCount = 0; });
    } finally { inboxUnreadLoading = false; }
  }

  Future<void> openInbox({FamInboxPeer? initialPeer}) async {
    final viewer = db.auth.currentUser?.id;
    final sid = school;
    if (viewer == null || sid == null || legacyBackend) return;
    bool current() => mounted && db.auth.currentUser?.id == viewer && school == sid &&
        members.any((r) => r['school_id'] == sid && r['user_id'] == viewer && r['status'] == 'approved');
    void guard() { if (!current()) throw StateError('Inbox tidak tersedia.'); }
    Future<List<Map<String,dynamic>>> readRows(String method, Map<String,dynamic> params) async {
      guard();
      final result = await db.rpc(method,params: {'sid':sid,...params});
      guard();
      return (result as List).map((row) => Map<String,dynamic>.from(row as Map)).toList();
    }
    if (!current()) return;
    await openCommunityPage('Inbox', (pageContext) => FamInboxPage(
      viewer: viewer, isCurrent: current, initialPeer: initialPeer,
      readThreads: (offset) => readRows('fam_dm_threads',{'page_offset':offset}),
      readMessages: (peer,before) => readRows('fam_dm_read',{'peer':peer,'before_id':before}),
      readRemoved: (peer,ids) => readRows('fam_dm_removed',{'peer':peer,'mids':ids}),
      deleteMessage: (peer,mid,forAll) async {
        guard();
        await db.rpc('fam_dm_delete',params: {'sid':sid,'peer':peer,'mid':mid,'for_all':forAll});
        guard();
      },
      readAvatarUrls: (ids) async {
        guard();
        // Reuse the existing private-bucket signed URL cache. No public URLs,
        // privileged credentials, or change to Storage policies.
        await loadAvatars(ids);
        guard();
        return {for (final id in ids) if (avatarUrls[id] != null) id: avatarUrls[id]!};
      },
      send: (peer,body) async {
        guard();
        if (!await ensureTerms(pageContext)) return false;
        guard();
        final result = await db.rpc('fam_dm_send',params: {'sid':sid,'peer':peer,'message_text':body});
        guard();
        return result is num && result > 0;
      },
      markRead: (peer,through) async {
        guard();
        await db.rpc('fam_dm_mark_read',params: {'sid':sid,'peer':peer,'through_id':through});
        guard();
      },
      report: (mid,reason) async {
        guard();
        await db.rpc('fam_dm_report',params: {'sid':sid,'mid':mid,'why':reason});
        guard();
      },
      block: (peer) async {
        guard();
        try {
          await db.from('member_preferences').insert({'school_id':sid,'target_id':peer,'kind':'block'});
        } on PostgrestException catch (e) {
          if (e.code != '23505') rethrow;
        }
        guard();
        openPostDetails.removeWhere((row) => row['author_id'] == peer);
        unawaited(quietly('inbox-block-refresh', load));
      },
      startConversation: () { if (current()) returnToCommunityTab(1); },
      managePreferences: () async { if (current()) await openMemberPreferences(); },
      onUnreadChanged: () { if (current()) unawaited(refreshInboxUnread()); },
    ));
    if (current()) await refreshInboxUnread();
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
      if (own.containsKey('nickname')) 'nickname',
      if (own.containsKey('pinned_post_id')) 'pinned_post_id',
      if (!legacyBackend) 'mention_handle',
      if (own.containsKey('bio')) 'bio,cohort_number',
    ].join(',');
    await openCommunityPage('Alumni', (_) => AlumniProfilePage(
      readProfile: () async {
        final profile = await db.from('memberships').select(fields)
            .eq('school_id', sid).eq('user_id', target).eq('status', 'approved').maybeSingle();
        if (profile == null || !mounted || db.auth.currentUser?.id != viewer) return null;
        final verifiedProfile = Map<String,dynamic>.from(profile);
        try {
          final result = await db.rpc('fam_profile_management_badge', params: {'sid': sid, 'target_id': target});
          if (FamManagementRole.fromServer(result) != null) {
            verifiedProfile['verified_management_role'] = result;
          }
        } catch (_) {
          // Badge unavailable: never display an unverified elevated role.
        }
        if (!mounted || db.auth.currentUser?.id != viewer || school != sid) return null;
        await loadAvatars([target]);
        return mounted && db.auth.currentUser?.id == viewer && school == sid ? verifiedProfile : null;
      },
      avatarBuilder: (label) => avatar(label, radius: 48, uid: target),
       loadAvatarPhoto: () => loadFullProfileAvatar(target, viewer, sid),
      banner: profileBanner(target, viewer),
      onReport: legacyBackend ? null : (profile) => reportProfile(target, profile['display_name'].toString()),
      onMessage: legacyBackend ? null : (profile) => openInbox(initialPeer: FamInboxPeer(target, profile['display_name']?.toString() ?? 'Alumni')),
      activity: (profile) => profileActivity(sid, target, viewer, profile['display_name'].toString(), role: profile['verified_management_role'], pinId: profile['pinned_post_id'] as String?),
    ));
  }

  Widget profileActivity(String sid, String target, String viewer, String authorName, {Object? role, String? pinId}) {
    bool current() => mounted && db.auth.currentUser?.id == viewer && school == sid &&
        members.any((member) => member['school_id'] == sid &&
            member['user_id'] == viewer && member['status'] == 'approved');
    Widget buildRow(ProfileActivityTab activity, Map<String, dynamic> row) {
      if (!current()) return const SizedBox.shrink();
      final reply = activity == ProfileActivityTab.replies;
      final id = row['id'] as String;
      Future<void> openDiscussion(String postId, String? commentId) async {
        if (!current()) return;
        await openPostDetail(postId, commentId: commentId);
      }
      final original = row['original'] as Map<String, dynamic>?;
      final originalBody = original?['body']?.toString();
      final repost = activity == ProfileActivityTab.reposts;
      final hasPhoto = PostPhotoClient.enabled && row['photo_attached'] == true && row['body'] != '[Komentar dihapus oleh pengelola]';
      final originalPhotoId = original?['photo_attached'] == true && original?['id'] is String
          ? original!['id'] as String : null;
      final body = repost ? (originalBody ?? 'Postingan asli tidak tersedia') : row['body'].toString();
      final promotion = !reply && !repost ? FamPromotionInfo.parse(body) : null;
      final muted = TextStyle(color: colors.onSurfaceVariant, fontSize: 12);
      Widget photo(String photoId, {bool catalog = false}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: ProfilePostPhoto(
          key: ValueKey(photoId), id: photoId, manual: manualPostPhotos, catalog: catalog,
          readToken: () => mounted && school == sid && db.auth.currentUser?.id == viewer
              ? db.auth.currentSession?.accessToken : null,
        ),
      );
      return Column(
        key: ValueKey(id),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            hoverColor: colors.onSurface.withValues(alpha: 0.035),
            onTap: busy ? null : () => openDiscussion(reply ? row['post_id'] as String : id, reply ? id : null),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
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
                            Text(authorName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                            FamProfileRoleBadge(role: role, compact: true),
                            Text('· ${relativeTime(row['created_at'])}', style: muted),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: _PostKindLabel(
                            label: reply ? 'BALASAN' : repost ? 'POSTING ULANG' : 'POSTINGAN',
                            icon: reply ? Icons.reply_rounded : repost ? Icons.repeat : Icons.article_outlined,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (promotion != null)
                          promotionCard(promotion, photo: hasPhoto ? photo(id, catalog: true) : null)
                        else ...[
                          if (body.isNotEmpty && !(reply && hasPhoto && body == _photoOnlyReplyBody)) Text(body, maxLines: 8, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, height: 1.4)),
                          if (hasPhoto) photo(reply ? 'comment:$id' : id),
                        ],
                        if (repost && PostPhotoClient.enabled && originalPhotoId != null)
                          photo(originalPhotoId),
                        if (!repost && row['original_post_id'] != null)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 9),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLow,
                              border: Border.all(color: colors.outlineVariant),
                              borderRadius: FamUi.panelRadius,
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(originalBody ?? 'Postingan asli tidak tersedia',
                                maxLines: 5, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(height: 1.4)),
                              if (PostPhotoClient.enabled && originalPhotoId != null)
                                photo(originalPhotoId),
                            ]),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  if (!reply && !repost && row['is_repost'] != true && target == viewer && canPinOwnPost({...row, 'author_id': target}))
                    PopupMenuButton<String>(tooltip: 'Opsi sematkan postingan', enabled: !busy,
                      onSelected: (_) => setPinnedPost(id),
                      itemBuilder: (_) => [PopupMenuItem(value: 'pin',
                        child: Text(ownPinnedPostId == id ? 'Lepas sematan' : 'Sematkan ke profil'))])
                  else Icon(Icons.chevron_right, size: 17, color: colors.onSurfaceVariant),
                ],
              ),
            ),
          ),
          if (!reply && !repost && body.startsWith(promotionPrefix))
            Align(alignment: Alignment.centerLeft, child: Padding(
              padding: const EdgeInsets.only(left: 56),
              child: TextButton.icon(
                icon: const Icon(Icons.storefront_outlined),
                label: const Text('Lihat dagangan'),
                onPressed: busy ? null : () => openDiscussion(id, null),
              ),
            )),
          _ProfileInlineDiscussion(
            key: ValueKey((sid, viewer, target, activity, id)),
            home: this, sid: sid, viewer: viewer, target: target,
            postId: reply ? row['post_id'] as String : id,
            commentId: reply ? id : null,
          ),
          const Divider(height: 1),
        ],
      );

    }
    Widget buildActivity(String? visiblePin) => AlumniProfileActivity(
    key: ValueKey((sid, target, viewer, legacyBackend, visiblePin)),
    tabs: [
      ProfileActivityTab.posts,
      ProfileActivityTab.replies,
      if (!legacyBackend) ProfileActivityTab.reposts,
      if (!legacyBackend && PostPhotoClient.enabled) ProfileActivityTab.media,
    ],
    readPage: (activity, offset) {
      if (!current()) return Future.value([]);
      final end = offset + AlumniProfileActivity.pageSize - 1;
      if (activity == ProfileActivityTab.replies) {
        return db.from('post_comments').select('*,posts!inner(school_id)')
            .eq('author_id', target).eq('posts.school_id', sid)
            .order('created_at', ascending: false).order('id', ascending: false).range(offset, end);
      }
      final fields = [
        'id,body,created_at',
        if (!legacyBackend) 'is_repost,photo_attached,original_post_id,original:original_post(id,body,photo_attached)',
      ].join(',');
      var query = db.from('posts').select(fields).eq('school_id', sid).eq('author_id', target);
      if (!legacyBackend) {
        if (activity == ProfileActivityTab.media) query = query.eq('photo_attached', true);
        if (activity != ProfileActivityTab.media) {
          query = query.eq('is_repost', activity == ProfileActivityTab.reposts);
        }
      }
      if (visiblePin != null && (activity == ProfileActivityTab.posts || activity == ProfileActivityTab.media)) {
        query = query.neq('id', visiblePin);
      }
      return query.order('created_at', ascending: false).order('id', ascending: false).range(offset, end);
    },
    buildItem: buildRow,
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!legacyBackend && quotaMode < 2) FamProfileActivityCounts(
        key: ValueKey((sid, target, viewer, ifOwnPinRevision(target, viewer))),
        readCounts: () async {
          if (!current()) return null;
          final result = await db.rpc('fam_profile_activity_counts', params: {'sid': sid, 'target': target});
          if (!current() || result is! List || result.isEmpty || result.first is! Map) return null;
          return Map<String, dynamic>.from(result.first as Map);
        },
      ),
      FamPinnedProfile(
      key: ValueKey((sid, target, viewer, pinId, ifOwnPinRevision(target, viewer))),
      pinId: pinId,
      readPin: (id) async {
        if (!current()) return null;
        final row = await db.from('posts').select('id,body,created_at,is_repost,photo_attached,original_post_id,original:original_post(id,body,photo_attached)')
          .eq('id', id).eq('school_id', sid).eq('author_id', target).eq('is_repost', false).maybeSingle();
        if (!current()) return null;
        return row;
      },
      buildPinned: (row) => buildRow(ProfileActivityTab.posts, row),
      buildActivity: buildActivity,
    ),]);

  }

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
      agenda ? 'Agenda alumni' : 'Pengumuman',
      (_) => FamBulletinPage(sid: sid, isAdmin: isAdmin, agenda: agenda, ensureTerms: ensureTerms, manualPhotos: manualPostPhotos),
    );
  }

  Future<void> openAdmin({Map<String,dynamic>? registration}) async {
    final sid = school;
    final uid = db.auth.currentUser?.id;
    if (sid == null || uid == null) return;
    await checkAdmin(sid, uid);
    if (!mounted || school != sid || db.auth.currentUser?.id != uid) return;
    final role = managementRole;
    if (role == null) {
      if (managementRoleUnavailable) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Hak akses belum dapat diverifikasi. Periksa ulang jabatan.'),
        ));
      }
      return;
    }
    final canAdmin = role != FamManagementRole.moderator;
    bool currentSession() => mounted && db.auth.currentUser?.id == uid && school == sid;
    Future<bool> verifyAccess({bool moderation = false}) async {
      if (!currentSession()) return false;
      await checkAdmin(sid, uid);
      if (!currentSession()) return false;
      final allowed = moderation ? managementRole != null : isAdmin;
      if (!allowed) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hak akses pengelolaan belum dapat diverifikasi.')),
      );
      return allowed;
    }
    Future<void> reports({String initialKind = 'post'}) async {
      if (await verifyAccess(moderation: true)) {
        await openCommunityPage('Laporan konten', (_) => FamReportsPage(sid: sid, openProfile: openAlumniProfile, initialKind: initialKind));
      }
    }
    Future<void> bulletin({bool agenda = false}) async {
      if (await verifyAccess()) await openBulletin(agenda: agenda);
    }
    Future<void> detail(FamDashboardMetric metric) async {
      final moderation = metric == FamDashboardMetric.resolved;
      if (!await verifyAccess(moderation: moderation)) return;
      bool detailAuthorized = true;
      bool canRead() => currentSession() && detailAuthorized &&
          (moderation ? managementRole != null : isAdmin);
      // The child can request its first page during its own initState. Verify
      // on the server without rebuilding the parent while the child is mounting.
      Future<bool> verifyDetailRead() async {
        final result = await verifyFamManagementRole(
          () async => await db.rpc('fam_management_role', params: {'sid': sid}),
          isCurrent: currentSession,
        );
        final current = result.role;
        return currentSession() && result.verified && current != null &&
            (moderation || current == FamManagementRole.admin || current == FamManagementRole.superAdmin);
      }
      await openCommunityPage(metric.destination, (_) => FamStatisticDetailPage(
        metric: metric,
        isCurrent: canRead,
        readPage: (snapshot, offset) async {
          if (!await verifyDetailRead()) {
            detailAuthorized = false;
            throw StateError('Access denied');
          }
          final start = snapshot.subtract(const Duration(days: 7)).toIso8601String();
          final end = snapshot.toIso8601String();
          final last = offset + FamStatisticDetailPage.pageSize - 1;
          final List<Map<String,dynamic>> rows;
          switch (metric) {
            case FamDashboardMetric.approved:
              rows = await db.from('memberships')
                  .select('user_id,display_name,graduation_year,city,profession')
                  .eq('school_id', sid).eq('status', 'approved')
                  .order('display_name').order('user_id').range(offset, last);
              break;
            case FamDashboardMetric.posts:
              rows = await db.from('posts').select('id,body,created_at')
                  .eq('school_id', sid).gte('created_at', start).lte('created_at', end)
                  .order('created_at', ascending: false).order('id', ascending: false).range(offset, last);
              break;
            case FamDashboardMetric.comments:
              rows = await db.from('post_comments').select('id,body,created_at,post_id,posts!inner(school_id)')
                  .eq('posts.school_id', sid).gte('created_at', start).lte('created_at', end)
                  .order('created_at', ascending: false).order('id', ascending: false).range(offset, last);
              break;
            case FamDashboardMetric.resolved:
              final result = await db.rpc('fam_my_resolved_reports', params: {'sid': sid, 'page_offset': offset});
              rows = (result as List).map((row) => Map<String,dynamic>.from(row as Map)).toList();
              break;
            default:
              throw StateError('Unsupported detail');
          }
          if (!canRead()) throw StateError('Session changed');
          return rows;
        },
        openItem: (row) async {
          if (!await verifyAccess(moderation: moderation)) {
            detailAuthorized = false;
            throw StateError('Access denied');
          }
          switch (metric) {
            case FamDashboardMetric.approved:
              await openAlumniProfile(row['user_id'] as String);
              break;
            case FamDashboardMetric.posts:
              await openPostDetail(row['id'] as String);
              break;
            case FamDashboardMetric.comments:
              await openPostDetail(row['post_id'] as String, commentId: row['id'] as String);
              break;
            case FamDashboardMetric.resolved:
              await openPostDetail(row['post_id'] as String);
              break;
            default:
              throw StateError('Unsupported detail');
          }
        },
      ));
    }
    Future<void> administration() async {
      await checkAdmin(sid, uid);
      if (!mounted || db.auth.currentUser?.id != uid || school != sid || !isAdmin) return;
      await openCommunityPage('Administrasi FAM', (_) => FamAdminPage(
        sid: sid,
        canEditQuota: managementRole == FamManagementRole.superAdmin,
        openReports: reports,
        openAnnouncements: () => bulletin(),
        openAgenda: () => bulletin(agenda: true),
        openDirectory: () => detail(FamDashboardMetric.approved),
        openPosts: () => detail(FamDashboardMetric.posts),
        openComments: () => detail(FamDashboardMetric.comments),
      ));
    }
    if (registration != null) {
      if (!canAdmin || registration['school_id'] != sid) return;
      try {
        if (registration['read_at'] == null) {
          await db.from('fam_registration_notifications')
              .update({'read_at': DateTime.now().toUtc().toIso8601String()})
              .eq('school_id', sid).eq('id', registration['id']);
        }
      } catch (_) {
        // The authorization is rechecked on opening the administration page.
      }
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      await administration();
      if (mounted) await run(load);
      return;
    }
    await openCommunityPage(role.title, (_) => FamManagementCenter(
      role: role,
      loadSummary: () async {
        if (db.auth.currentUser?.id != uid || school != sid) throw StateError('Session changed');
        final result = await db.rpc('fam_management_summary', params: {'sid': sid});
        if (db.auth.currentUser?.id != uid || school != sid) throw StateError('Session changed');
        return Map<String,dynamic>.from(result as Map);
      },
      openAdministration: canAdmin ? administration : null,
      openReports: reports,
      openProfileReports: () => reports(initialKind: 'profile'),
      openMessageReports: () => reports(initialKind: 'message'),
      openDirectory: canAdmin ? () => detail(FamDashboardMetric.approved) : null,
      openPosts: canAdmin ? () => detail(FamDashboardMetric.posts) : null,
      openResolvedReports: () => detail(FamDashboardMetric.resolved),
      openRoles: canAdmin ? () async {
        await checkAdmin(sid, uid);
        if (!mounted || school != sid || db.auth.currentUser?.id != uid) return;
        final current = managementRole;
        if (current != FamManagementRole.admin && current != FamManagementRole.superAdmin) return;
        await openCommunityPage('Kelola jabatan', (_) => FamRoleDirectory(sid: sid, role: current!));
      } : null,
      openAudit: role == FamManagementRole.superAdmin ? () async {
        await checkAdmin(sid, uid);
        if (!mounted || school != sid || db.auth.currentUser?.id != uid ||
            managementRole != FamManagementRole.superAdmin) return;
        await openCommunityPage('Riwayat audit', (_) => FamRoleAudit(sid: sid));
      } : null,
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

  Widget famLogo(double size, {Key? key}) => Container(
    key: key,
    width: size, height: size,
    padding: EdgeInsets.all(size * .08),
    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
    child: Image.asset('assets/images/fam_logo_ui.png', fit: BoxFit.contain, semanticLabel: 'Logo FAMEDIA'),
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
      if (value == 4 && tab != 4) savedOriginTab = tab >= 5 ? 1 : tab;
      tab = value;
      if (value == 5) { exploreMode = 0; activePostSearch = ''; }
    });
    if (value == 3) unawaited(loadNotifications());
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
  bool sharingAvailable = true;
  bool feedPublic = false;
  String get activePostFields => legacyBackend ? legacyPostFields :
      (sharingAvailable ? 'is_public,status_id,$postFields' : postFields);
  bool smartTimeline = true;
  String? activeTimelineTopic;
  final Set<String> pinnedTimelineTopics = {};
  static const timelineTopics = <String, List<String>>{
    'UMKM Alumni': ['umkm', 'usaha', 'jualan', 'dagang'],
    'Informasi Pesantren': ['pesantren', 'pondok', 'almuttaqin', 'al muttaqin'],
    'Keagamaan': ['kajian', 'ngaji', 'sholat', 'salat', 'doa', 'keagamaan'],
    'Agenda Alumni': ['agenda', 'reuni', 'silaturahmi', 'kopdar'],
    'Lowongan Pekerjaan': ['loker', 'lowongan', 'karir', 'karier'],
    'Kabar Alumni': ['kabar alumni', 'alumni', 'keluarga fam'],
    'Diskusi Umum': ['diskusi', 'tanya', 'pendapat', 'sharing'],
  };

  bool matchesTimelineTopic(Map<String, dynamic> row, String topic) {
    final body = row['body'].toString().toLowerCase();
    return (timelineTopics[topic] ?? const <String>[]).any(body.contains);
  }

  String? timelineTopicsLoadedFor;
  String timelineTopicsKey(String uid) => 'fam.timeline.pinned.v1.$uid';

  Future<void> restoreTimelineTopics(String uid) async {
    if (timelineTopicsLoadedFor == uid) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(timelineTopicsKey(uid)) ?? const <String>[];
      if (!mounted || db.auth.currentUser?.id != uid || timelineTopicsLoadedFor == uid) return;
      setState(() {
        timelineTopicsLoadedFor = uid;
        pinnedTimelineTopics..clear()..addAll(saved.where(timelineTopics.containsKey));
        if (!pinnedTimelineTopics.contains(activeTimelineTopic)) activeTimelineTopic = null;
      });
    } catch (_) {
      // Local preferences are optional; never block the feed.
    }
  }

  Future<void> openTimelineTopics() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    await restoreTimelineTopics(uid);
    if (!mounted || db.auth.currentUser?.id != uid) return;
    final selected = Set<String>.of(pinnedTimelineTopics);
    String query = '';
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, update) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 650),
          child: SizedBox(
            width: 600,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Expanded(child: Text('Timeline', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                    IconButton(tooltip: 'Tutup timeline', onPressed: () => Navigator.pop(dialogContext), icon: const Icon(Icons.close)),
                  ]),
                  TextField(
                    onChanged: (value) => update(() => query = value.toLowerCase().trim()),
                    decoration: const InputDecoration(hintText: 'Cari topik', prefixIcon: Icon(Icons.search)),
                  ),
                  const SizedBox(height: 12),
                  Flexible(child: ListView(shrinkWrap: true, children: [
                    if (selected.isNotEmpty) ...[
                      const Text('Disematkan'),
                      for (final topic in selected.where((t) => t.toLowerCase().contains(query)))
                        ListTile(title: Text(topic), trailing: IconButton(
                          tooltip: 'Lepas sematan $topic',
                          icon: const Icon(Icons.push_pin),
                          onPressed: () => update(() => selected.remove(topic)),
                        )),
                    ],
                    const Text('Topik'),
                    for (final topic in timelineTopics.keys.where((t) => !selected.contains(t) && t.toLowerCase().contains(query)))
                      ListTile(title: Text(topic), trailing: IconButton(
                        tooltip: 'Sematkan $topic',
                        icon: const Icon(Icons.push_pin_outlined),
                        onPressed: () => update(() => selected.add(topic)),
                      )),
                  ])),
                  const SizedBox(height: 8),
                  FilledButton(onPressed: () => Navigator.pop(dialogContext, selected), child: const Text('Simpan')),
                ],
              ),
            ),
          ),
        ),
      )),
    );
    if (!mounted || result == null || db.auth.currentUser?.id != uid) return;
    setState(() {
      timelineTopicsLoadedFor = uid;
      pinnedTimelineTopics..clear()..addAll(result);
      if (!pinnedTimelineTopics.contains(activeTimelineTopic)) activeTimelineTopic = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(timelineTopicsKey(uid), result.toList())) {
        throw StateError('Local preferences not saved');
      }
    } catch (_) {
      if (mounted && db.auth.currentUser?.id == uid) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sematan belum tersimpan di perangkat ini. Coba simpan lagi.')));
      }
    }
  }
  static const feedPageSize = 30;
  static const feedPrefetchDistance = 2500.0;
  bool moreFeed = false;
  bool feedLoading = false;
  bool feedError = false;
  Future<List<Map<String,dynamic>>> feedPage(String id, {Map<String,dynamic>? cursor, bool? legacy, bool? sharing}) async {
    final fields = (legacy ?? legacyBackend) ? legacyPostFields :
        ((sharing ?? sharingAvailable) ? 'is_public,status_id,$postFields' : postFields);
    var q = db.from('posts').select(fields).eq('school_id', id);
    if (cursor != null) {
      final time = cursor['created_at'];
      final key = cursor['id'];
      q = q.lte('created_at', time).or('created_at.lt.$time,and(created_at.eq.$time,id.lt.$key)');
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
      final existing = posts.map((p) => p['id']).toSet();
      final added = rows.where((p) => existing.add(p['id'])).toList();
      if (added.isNotEmpty) {
        await quietly('feed-interactions:${cursor['id']}', () => loadInteractions(added));
      }
      if (!mounted || school != id || db.auth.currentUser?.id != uid || posts.isEmpty || !identical(posts.last, cursor)) return;
      final rankedPage = rankFamTimeline(added, feedMetrics, now: DateTime.now());
      setState(() {
        posts = [...posts, ...added];
        rankedFeedPosts = [...rankedFeedPosts, ...rankedPage];
        moreFeed = rows.length == feedPageSize && added.isNotEmpty;
      });
    } catch (_) {
      if (mounted && db.auth.currentUser?.id == uid) setState(() => feedError = true);
    } finally {
      if (mounted) setState(() => feedLoading = false);
    }
  }


  Timer? notificationTimer;
  Timer? pushDebounce;
  bool dataSaver = false;
  int quotaMode = 0;
  int mediaQuotaMode = 0;
  bool quotaChecking = false;
  bool maintenanceAdmin = false;
  Timer? quotaRecoveryTimer;
  void updateQuotaMode(int mode, [int? media]) {
    if (!mounted) return;
    final nextMedia = media ?? mediaQuotaMode;
    if (quotaMode != mode || mediaQuotaMode != nextMedia) {
      setState(() { quotaMode = mode; mediaQuotaMode = nextMedia; });
    }
    if (mode >= 2 || nextMedia >= 2) {
      quotaRecoveryTimer ??= Timer.periodic(const Duration(minutes: 15), (_) {
        if (mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) unawaited(refreshQuotaMode());
      });
    } else {
      quotaRecoveryTimer?.cancel();
      quotaRecoveryTimer = null;
    }
  }
  Future<void> refreshQuotaMode() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null || quotaChecking) return;
    quotaChecking = true;
    try {
      final result = await db.rpc('fam_quota_mode');
      if (mounted && db.auth.currentUser?.id == uid && result is num) {
        final mode = result.toInt();
        int? media;
        try {
          final read = await db.rpc('fam_media_quota_mode', params: {'writing': false});
          if (read is num) media = read.toInt();
        } catch (_) {
          // Keep the last known media mode; the Worker still enforces its own quota.
        }
        if (!mounted || db.auth.currentUser?.id != uid) return;
        updateQuotaMode(mode, media);
        if (mode >= 4) {
          final allowed = await db.rpc('fam_is_admin', params: {'sid': famId}) == true;
          if (mounted && db.auth.currentUser?.id == uid && quotaMode >= 4) {
            setState(() => maintenanceAdmin = allowed);
          }
        } else if (maintenanceAdmin) {
          setState(() => maintenanceAdmin = false);
        }
      }
    } on PostgrestException catch (e) {
      if (e.code == '402' && mounted && db.auth.currentUser?.id == uid) updateQuotaMode(4);
    } catch (_) {} finally { quotaChecking = false; }
  }
  String get dataSaverMenuLabel => dataSaver
    ? 'Matikan hemat data pribadi'
    : 'Aktifkan hemat data pribadi';
  // Photos load automatically while both the community and media quotas are safe.
  // Photos stay automatic in Normal and Economy (modes 0-2); only Protection (3+) or the
  // person's own data saver makes them manual. YouTube thumbnails come from YouTube's CDN
  // and only follow the personal data saver.
  bool get effectiveDataSaver => dataSaver || quotaMode >= 3 || mediaQuotaMode >= 3;
  // Read reservations remain enforced by the Worker. Level 3 allows reads.
  bool get manualPostPhotos => dataSaver || mediaQuotaMode >= 4 || quotaMode >= 4;
  DateTime? lastNotificationFetch;
  void schedulePushRefresh() {
    pushDebounce ??= Timer(const Duration(seconds: 3), () {
      pushDebounce = null;
      if (mounted) unawaited(loadNotifications());
    });
  }
  void toggleDataSaver() {
    setState(() => dataSaver = !dataSaver);
    if (!dataSaver && effectiveDataSaver) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Hemat data pribadi nonaktif. Foto tertentu mungkin tetap perlu dimuat manual.'),
      ));
      unawaited(refreshQuotaMode());
    }
  }
  List<Map<String,dynamic>> notifications = [];
  List<Map<String,dynamic>> mentionNotifications = [];
  List<Map<String,dynamic>> registrationNotifications = [];
  String? notificationUser;
  bool notificationLoading = false;
  bool notificationError = false;
  int get unread => inboxUnread + (notificationUser == db.auth.currentUser?.id ? [...notifications, ...mentionNotifications, if (isAdmin) ...registrationNotifications].where((n) => n['read_at'] == null).length : 0);
  Widget notificationIcon({IconData icon = Icons.notifications_outlined}) => Badge(
    isLabelVisible: unread > 0,
    backgroundColor: colors.primary, textColor: colors.onPrimary,
    label: Text(unread > 99 ? '99+' : '$unread'),
    child: Icon(icon),
  );

  Widget inboxNavigationIcon(IconData icon) => Badge(
    isLabelVisible: inboxUnread > 0,
    backgroundColor: colors.primary, textColor: colors.onPrimary,
    label: Text(inboxUnread > 99 ? '99+' : '$inboxUnread'),
    child: Icon(icon),
  );
  Future<void> loadNotifications() async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (uid == null || sid == null || quotaMode >= 4 || notificationLoading || !members.any((m) => m['user_id'] == uid && m['school_id'] == school && m['status'] == 'approved')) return;
    notificationLoading = true;
    if (!legacyBackend) unawaited(refreshInboxUnread());
    try {
      final rows = await db.from('reply_notifications').select('comment_id,read_at,post_comments!inner(id,body,author_id,created_at,post_id)').eq('recipient_id',uid).order('read_at',nullsFirst:true).limit(100);
      final mentions = legacyBackend ? <Map<String, dynamic>>[] : await db.from('alumni_mentions').select('id,actor_id,post_id,comment_id,read_at,created_at')
          .order('read_at', nullsFirst: true).order('created_at', ascending: false).limit(100);
      final roleEpoch = managementRoleEpoch;
      var registrations = <Map<String,dynamic>>[];
      if (isAdmin && !legacyBackend) {
        try {
          registrations = await db.from('fam_registration_notifications')
              .select('id,school_id,registration_status,created_at,read_at')
              .eq('school_id',sid).order('read_at', nullsFirst: true)
              .order('created_at', ascending: false).limit(100);
        } on PostgrestException catch (e) {
          // Application may precede the database migration. Other errors surface normally.
          if (!{'42P01','PGRST205'}.contains(e.code)) rethrow;
        }
      }
      final ids = {
        for (final n in rows) n['post_comments']['author_id'].toString(),
        for (final n in mentions) n['actor_id'].toString(),
      }.toList();
      final names = ids.isEmpty ? <Map<String,dynamic>>[] : await db.from('memberships').select('user_id,display_name').eq('school_id',sid).inFilter('user_id',ids);
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      setState(() { registrationNotifications = isAdmin && roleEpoch == managementRoleEpoch ? registrations : []; lastNotificationFetch = DateTime.now(); notificationUser = uid; notificationError = false; notifications = rows; mentionNotifications = mentions; for (final n in names) { feedNames[n['user_id'].toString()] = n['display_name'].toString(); } });
    } catch (_) { if (mounted && db.auth.currentUser?.id == uid) setState(() => notificationError = true); } finally { notificationLoading = false; }
  }
  List<Widget> buildNotificationGroups() {
    final entries = famNotificationEntries(isAdmin: isAdmin,
      registrations: registrationNotifications, mentions: mentionNotifications, replies: notifications);
    Widget row(FamNotificationEntry entry) {
      final n = entry.row;
      final registration = entry.kind == FamNotificationKind.registration;
      final mention = entry.kind == FamNotificationKind.mention;
      final reply = n['post_comments'] as Map?;
      final title = registration
          ? (n['registration_status'] == 'approved' ? 'Alumni baru bergabung' : 'Pendaftaran anggota baru')
          : mention ? '${feedNames[n['actor_id']] ?? 'Alumni'} menyebut Anda'
          : '${feedNames[reply?['author_id']?.toString()] ?? 'Alumni'} membalas percakapan Anda';
      final subtitle = registration
          ? '${n['registration_status'] == 'approved' ? 'Terverifikasi otomatis' : 'Perlu ditinjau'} · ${relativeTime(n['created_at'])}'
          : mention ? relativeTime(n['created_at'])
          : '${reply?['body'] ?? ''} · ${relativeTime(reply?['created_at'])}';
      return ListTile(
        leading: CircleAvatar(backgroundColor: colors.secondaryContainer,
          child: Icon(registration ? Icons.person_add_alt_1_outlined : mention ? Icons.alternate_email : Icons.chat_bubble_outline,
            color: colors.onSecondaryContainer)),
        title: Text(title, style: TextStyle(fontWeight: entry.unread ? FontWeight.w700 : FontWeight.w500)),
        subtitle: Text(subtitle, maxLines: 3, overflow: TextOverflow.ellipsis),
        trailing: entry.unread
            ? Icon(Icons.circle, size: 9, color: colors.primary)
            : const Icon(Icons.chevron_right, size: 18),
        onTap: busy ? null : () => registration
          ? openRegistrationNotification(n)
          : openNotification(n, mention: mention),
      );
    }
    return [
      if (!legacyBackend && inboxUnread > 0) ListTile(
        leading: const Icon(Icons.mail_outline),
        title: const Text('Pesan pribadi baru'),
        subtitle: Text('$inboxUnread pesan belum dibaca'),
        trailing: const Icon(Icons.chevron_right), onTap: () => openInbox(),
      ),
      FamNotificationGroup(label: 'Belum dibaca', entries: entries.where((e) => e.unread).toList(), buildRow: row),
      FamNotificationGroup(label: 'Sudah dibaca', entries: entries.where((e) => !e.unread).toList(), buildRow: row),
    ];
  }

  Future<void> openRegistrationNotification(Map<String,dynamic> n) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (uid == null || sid == null || n['school_id'] != sid) return;
    await openAdmin(registration: n);
  }

  final postDetailChanges = ValueNotifier<int>(0);
  final openPostDetails = Set<Map<String, dynamic>>.identity();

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
    openPostDetails.add(p);
    final replyEditor = GlobalKey<_PostReplyEditorState>();
    final commentTarget = commentId == null ? null : GlobalKey();
    if (commentTarget != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final targetContext = commentTarget.currentContext;
        if (targetContext != null && targetContext.mounted) {
          unawaited(Scrollable.ensureVisible(
            targetContext,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ));
        }
      });
    }
    final olderComment = target;
    if (onOpened != null) {
      unawaited(onOpened(uid).catchError((Object _) {
        // The item stays unread and can be marked read on its next opening.
      }));
    }
    try {
      await openCommunityPage('Posting', (pageContext) {
        final mobileReply = MediaQuery.sizeOf(pageContext).width < 600;
        return Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: 'Tutup detail postingan',
            onPressed: () => Navigator.of(pageContext).pop(),
            icon: const Icon(Icons.arrow_back),
          ),
          centerTitle: true,
          title: const Text('Posting', key: ValueKey('post-detail-heading'),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ),
        body: ListenableBuilder(
          listenable: postDetailChanges,
          builder: (context, child) {
            if (!openPostDetails.contains(p) ||
                db.auth.currentUser?.id != uid || school != sid) {
              return const Center(child: Text('Postingan tidak tersedia.'));
            }
            return LayoutBuilder(
              builder: (context, constraints) => ListView(
              primary: false,
              padding: EdgeInsets.zero,
              children: [
                if (busy) const LinearProgressIndicator(),
                if (message.isNotEmpty) ListTile(
                  title: Text(message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
                if (olderComment != null &&
                    !(feedComments[p['id']] ?? []).any((c) => c['id'] == olderComment['id']))
                  ColoredBox(
                    key: commentTarget,
                    color: colors.secondaryContainer,
                    child: ListTile(
                      title: Text(feedNames[olderComment['author_id']] ?? 'Alumni'),
                      subtitle: mentionText(olderComment['body'].toString()),
                    ),
                  ),
                feedCard(p, highlightedComment: commentId, commentTarget: commentTarget, replyEditor: replyEditor, mobileReply: mobileReply),
                // Keep the last reply scrollable toward the top, like a social thread.
                if (constraints.hasBoundedHeight)
                  SizedBox(height: constraints.maxHeight * 0.90),
              ],
              ),
            );
          },
        ),
        bottomNavigationBar: mobileReply ? ListenableBuilder(
          listenable: postDetailChanges,
          builder: (context, _) {
            if (!openPostDetails.contains(p) || db.auth.currentUser?.id != uid || school != sid) {
              return const SizedBox.shrink();
            }
            return SafeArea(
              top: false,
              child: Container(
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border(top: BorderSide(color: colors.outlineVariant, width: .6)),
                ),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Material(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: busy ? null : () => writeComment(p),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Row(children: [
                        replyAvatar(),
                        const SizedBox(width: 10),
                        Expanded(child: Text('Tulis komentar pada postingan',
                          style: TextStyle(fontSize: 15, color: colors.onSurfaceVariant),
                          maxLines: 1, overflow: TextOverflow.ellipsis)),
                        Icon(Icons.open_in_full, size: 18, color: colors.onSurfaceVariant),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          },
        ) : null,
      );
      });
    } finally {
      openPostDetails.remove(p);
    }
  }
  StreamSubscription<void>? pushTap;
  StreamSubscription<void>? pushForeground;
  bool pendingInbox = Push.openInboxOnLaunch;

  static const officialSite = 'https://famedia.web.id';
  Uri sharePostUri(Map<String, dynamic> post) => famPostShareUri(
    id: post['id'].toString(),
    handle: feedHandles[post['author_id']?.toString()] ?? '',
    status: post['status_id']?.toString() ?? '',
    isPublic: post['is_public'] == true,
    hasPhoto: post['photo_attached'] == true,
  );
  static const linksChannel = MethodChannel('fam/links');
  String? pendingLinkedPost;
  String? pendingStatusId;
  bool resolvingStatusLink = false;

  FamActivationLink? nativeActivation;
  bool nativeActivationBusy = false;
  String? nativePasswordUser;
  String? passwordAlreadyCreatedFor;
  final activationPassword = TextEditingController();
  final activationConfirmation = TextEditingController();

  void receiveNativeLink(String? value) {
    final uri = Uri.tryParse(value ?? '');
    if (uri != null && isFamAuthCallback(uri)) {
      // Never replace an existing account with one received from an email
      // link. Verify only after the user explicitly continues in the app.
      if (nativeActivationBusy || nativePasswordUser != null) return;
      if (db.auth.currentUser != null) {
        if (mounted) setState(() => message = 'Keluar dahulu dari akun saat ini, lalu buka kembali tautan aktivasi.');
        return;
      }
      final link = FamActivationLink.parse(uri);
      if (mounted) setState(() {
        nativeActivation = link;
        message = link == null ? 'Tautan tidak valid atau kedaluwarsa. Minta tautan baru.' : '';
      });
      return;
    }
    // The credential-free /buka-aplikasi/ link opens the current app home
    // with its own account session (or the login form if signed out).
    receivePostLink(value);
  }

  Future<void> continueNativeActivation() async {
    final link = nativeActivation;
    if (link == null || busy || nativeActivationBusy || db.auth.currentUser != null) return;
    setState(() { nativeActivationBusy = true; message = ''; });
    try {
      var needsPassword = link.kind == FamActivationKind.invite || link.kind == FamActivationKind.recovery;
      if (link.kind == FamActivationKind.pkce) {
        final response = await db.auth.exchangeCodeForSession(link.value);
        needsPassword = response.redirectType == AuthChangeEvent.passwordRecovery.name;
      } else {
        await db.auth.verifyOTP(
          tokenHash: link.value,
          type: switch (link.kind) {
            FamActivationKind.signup => OtpType.signup,
            FamActivationKind.invite => OtpType.invite,
            FamActivationKind.recovery => OtpType.recovery,
            FamActivationKind.pkce => throw StateError('Unexpected callback type'),
          },
        );
      }
      final uid = db.auth.currentUser?.id;
      if (!mounted || uid == null) throw StateError('Missing verified session');
      setState(() {
        nativeActivation = null;
        password.clear();
        if (needsPassword) {
          nativePasswordUser = uid;
          activationPassword.clear();
          activationConfirmation.clear();
        } else {
          // Signup already collected a password; no duplicate prompt.
          passwordAlreadyCreatedFor = uid;
        }
      });
    } catch (_) {
      if (mounted) setState(() {
        nativeActivation = null;
        message = 'Tautan tidak dapat digunakan. Buka email terbaru di perangkat yang sama, atau minta tautan baru.';
      });
    } finally {
      if (mounted) setState(() => nativeActivationBusy = false);
    }
  }

  Future<void> saveNativeActivationPassword() async {
    final uid = nativePasswordUser;
    if (uid == null || db.auth.currentUser?.id != uid || nativeActivationBusy) return;
    if (activationPassword.text.length < 10 || activationPassword.text != activationConfirmation.text) {
      setState(() => message = 'Password minimal 10 karakter dan kedua isian harus sama.');
      return;
    }
    setState(() { nativeActivationBusy = true; message = ''; });
    try {
      await db.auth.updateUser(UserAttributes(password: activationPassword.text));
      if (!mounted || db.auth.currentUser?.id != uid) return;
      setState(() {
        passwordAlreadyCreatedFor = uid;
        nativePasswordUser = null;
        activationPassword.clear();
        activationConfirmation.clear();
      });
    } catch (_) {
      if (mounted) setState(() => message = 'Password belum berhasil disimpan. Periksa koneksi dan coba lagi.');
    } finally {
      if (mounted) setState(() => nativeActivationBusy = false);
    }
  }

  Widget nativeActivationPage() => Scaffold(
    appBar: AppBar(title: const Text('Aktivasi akun FAMEDIA')),
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: famLogo(72)),
          const SizedBox(height: 20),
          const Text('Selesaikan aktivasi di aplikasi', textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          if (nativeActivationBusy) const LinearProgressIndicator(),
          if (message.isNotEmpty) Text(message),
          if (nativePasswordUser != null) ...[
            const Text('Buat password pribadi minimal 10 karakter.'),
            const SizedBox(height: 12),
            TextField(controller: activationPassword, enabled: !nativeActivationBusy,
              obscureText: true, enableSuggestions: false, autocorrect: false,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: 'Password baru')),
            const SizedBox(height: 12),
            TextField(controller: activationConfirmation, enabled: !nativeActivationBusy,
              obscureText: true, enableSuggestions: false, autocorrect: false,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: 'Ulangi password baru')),
            const SizedBox(height: 12),
            FilledButton(onPressed: nativeActivationBusy ? null : saveNativeActivationPassword,
              child: const Text('Simpan password')),
            TextButton(onPressed: nativeActivationBusy ? null : () async {
              setState(() => nativeActivationBusy = true);
              try {
                await db.auth.signOut(scope: SignOutScope.local);
              } catch (_) {
                // Supabase removes the local session before the remote request.
              } finally {
                if (mounted) setState(() {
                  if (db.auth.currentUser == null) {
                    nativePasswordUser = null;
                    activationPassword.clear();
                    activationConfirmation.clear();
                  }
                  nativeActivationBusy = false;
                  message = '';
                });
              }
            }, child: const Text('Batal dan keluar')),
          ] else ...[
            const Text('Lanjutkan hanya jika Anda membuka tautan untuk akun FAMEDIA Anda sendiri.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: nativeActivationBusy || nativeActivation == null || busy
                ? null : continueNativeActivation, child: const Text('Lanjutkan di aplikasi')),
            TextButton(onPressed: nativeActivationBusy ? null : () {
              setState(() { nativeActivation = null; message = ''; });
            }, child: const Text('Kembali ke halaman masuk')),
          ],
        ],
      )),
    ))),
  );


  void receivePostLink(String? value) {
    final uri = Uri.tryParse(value ?? '');
    if (uri == null || uri.scheme != 'https' ||
        !const ['famedia.web.id', 'www.famedia.web.id', 'fam-media-api.mukhulwigati.workers.dev'].contains(uri.host)) return;
    if (uri.pathSegments.length == 3 && uri.pathSegments[1] == 'status' &&
        RegExp(r'^[a-z0-9_]{3,30}$').hasMatch(uri.pathSegments.first) &&
        RegExp(r'^[0-9]{1,19}$').hasMatch(uri.pathSegments.last)) {
      pendingLinkedPost = null;
      pendingStatusId = uri.pathSegments.last;
      if (mounted) setState(() {});
      tryOpenLinkedPost();
      return;
    }
    final linkedStatus = uri.path.isEmpty || uri.path == '/' ? uri.queryParameters['status'] : null;
    if (linkedStatus != null && RegExp(r'^[0-9]{1,19}$').hasMatch(linkedStatus)) {
      pendingLinkedPost = null;
      pendingStatusId = linkedStatus;
      if (mounted) setState(() {});
      tryOpenLinkedPost();
      return;
    }
    final String? id = (uri.pathSegments.length == 2 || uri.pathSegments.length == 3) && uri.pathSegments.first == 'post'
        ? uri.pathSegments.last
        : (uri.path.isEmpty || uri.path == '/' ? uri.queryParameters['post'] : null);
    if (id == null) return;
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(id)) return;
    pendingStatusId = null;
    pendingLinkedPost = id.toLowerCase();
    if (mounted) setState(() {});
    tryOpenLinkedPost();
  }

  void tryOpenLinkedPost() {
    final uid = db.auth.currentUser?.id;
    if (!mounted || (pendingLinkedPost == null && pendingStatusId == null) || busy || uid == null ||
        loadedUser != uid || school == null || quotaMode >= 4 ||
        !members.any((m) => m['user_id'] == uid && m['school_id'] == school && m['status'] == 'approved')) return;
    if (pendingStatusId != null) {
      if (!resolvingStatusLink) unawaited(resolveStatusLink(uid));
      return;
    }
    final id = pendingLinkedPost!;
    pendingLinkedPost = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && db.auth.currentUser?.id == uid && !busy) {
        unawaited(openPostDetail(id));
      } else if (mounted && db.auth.currentUser?.id == uid) {
        pendingLinkedPost ??= id;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> resolveStatusLink(String uid) async {
    final status = pendingStatusId;
    if (status == null || resolvingStatusLink) return;
    resolvingStatusLink = true;
    try {
      final row = await db.from('posts').select('id').eq('status_id', status).maybeSingle();
      if (!mounted || db.auth.currentUser?.id != uid || pendingStatusId != status) return;
      pendingStatusId = null;
      pendingLinkedPost = row?['id']?.toString();
    } on PostgrestException {
      if (mounted && db.auth.currentUser?.id == uid && pendingStatusId == status) pendingStatusId = null;
    } finally {
      resolvingStatusLink = false;
      if (mounted && db.auth.currentUser?.id == uid && pendingStatusId == null) tryOpenLinkedPost();
    }
  }

  Future<void> initializePostLinks() async {
    if (kIsWeb) {
      receivePostLink(Uri.base.toString());
      return;
    }
    linksChannel.setMethodCallHandler((call) async {
      if (call.method == 'link' && mounted) receiveNativeLink(call.arguments as String?);
    });
    try {
      final initial = await linksChannel.invokeMethod<String>('initialLink');
      if (mounted) receiveNativeLink(initial);
    } on MissingPluginException {
      // Other platforms and widget tests do not have the Android channel.
    }
  }

  @override
  void initState() {
    super.initState();
    post.addListener(persistInlineDraft);
    unawaited(initializePostLinks());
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
    pushForeground = Push.foreground.listen((_) => schedulePushRefresh());
  }

  @override
  void dispose() {
    famEgressMeter.deactivate();
    if (!kIsWeb) linksChannel.setMethodCallHandler(null);
    quotaRecoveryTimer?.cancel();
    pushTap?.cancel();
    pushForeground?.cancel();
    pushDebounce?.cancel();
    notificationTimer?.cancel();
    viewTimer?.cancel();
    commentViewTimer?.cancel();
    postDetailChanges.dispose();
    composerFocus.dispose();
    email.dispose();
    password.dispose();
    activationPassword.dispose();
    activationConfirmation.dispose();
    name.dispose();
    post.removeListener(persistInlineDraft);
    post.dispose();
    postSearchEditor.dispose();
    directorySearchEditor.dispose();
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
      if (e.code == '402' && mounted) updateQuotaMode(4);
      if (mounted) setState(() => message = e.message == 'Community quota limited'
        ? 'Posting dan interaksi dibatasi sementara. Coba lagi nanti.'
        : e.code == '23505' ? 'Data sudah digunakan. Pilih username lain jika sedang mengedit profil.' : 'Operasi gagal. Periksa data dan izin akses.');
    } on StorageException catch (e) {
      if (mounted) setState(() => message = 'Penyimpanan foto: ${e.message}');
    } on PlatformException catch (e) {
      if (mounted) setState(() => message = 'Pemilih foto: ${e.message ?? e.code}');
    } on AuthException catch (e) {
      if (mounted) setState(() => message = switch (e.code) {
        'over_email_send_rate_limit' => 'Permintaan email dibatasi sementara. Tunggu minimal 60 detik sejak permintaan terakhir, lalu coba lagi.',
        'email_not_confirmed' => 'Email belum dikonfirmasi. Pilih Kirim ulang link aktivasi, lalu periksa email.',
        'invalid_credentials' => 'Email atau kata sandi tidak sesuai. Jika sudah punya akun, pilih Buat / Lupa password.',
        _ => e.message,
      });
    } catch (_) {
      if (mounted) setState(() => message = 'Operasi gagal. Periksa koneksi dan izin akses.');
    } finally {
      if (mounted) {
        updatePostDetail(() => busy = false);
        tryOpenLinkedPost();
      }
    }
  }

  Future<void> signOut() async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    inlineDraftScope = null;
    if (uid != null && sid != null) {
      await localDrafts.write(FamLocalDraftStore.keyFor(uid, sid, 'feed'), '');
      await localDrafts.write(FamLocalDraftStore.keyFor(uid, sid, 'popup'), '');
    }
    await Push.unregister();
    await db.auth.signOut();
    if (mounted) setState(clearAccount);
  }

  void clearAccount() {
    termsAcceptedScope = null;
    inlineDraftScope = null;
    nativeActivation = null;
    nativePasswordUser = null;
    passwordAlreadyCreatedFor = null;
    activationPassword.clear();
    activationConfirmation.clear();
    famEgressMeter.deactivate();
    openPostDetails.clear();
    pushDebounce?.cancel();
    pushDebounce = null;
    lastNotificationFetch = null;
    dataSaver = false;
    quotaMode = 0;
    mediaQuotaMode = 0;
    maintenanceAdmin = false;
    quotaRecoveryTimer?.cancel();
    quotaRecoveryTimer = null;
    notificationTimer?.cancel();
    notificationTimer = null;
    pendingInbox = false;
    schools = [];
    members = [];
    posts = [];
    rankedFeedPosts = [];
    smartTimeline = true;
    activeTimelineTopic = null;
    pinnedTimelineTopics.clear();
    timelineTopicsLoadedFor = null;
    promotions = [];
    morePromotions = false;
    promotionCategory = null;
    pendingCommentText.clear();
    pendingPostText.clear();
    directory = [];
    uploadedBanner = null;
    PostPhotoClient.clearCache();
    avatarUrls.clear();
    avatarBytes.clear();
    avatarExpires.clear();
    avatarRetryAfter.clear();
    avatarsLoading.clear();
    feedComments.clear();
    feedMetrics.clear();
    moreComments.clear();
    commentCursors.clear();
    commentSort.clear();
    feedNames.clear();
    feedRoleBadges.clear();
    feedRoleChecked.clear();
    feedRoleLoading.clear();
    feedHandles.clear();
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
    registrationNotifications.clear();
    notificationUser = null;
    inboxUnreadCount = 0;
    inboxUnreadScope = null;
    inboxUnreadLoading = false;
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
    directorySearchEditor.clear();
    directoryFilter = FamDirectoryFilter.all;
    activeDirectoryFilter = FamDirectoryFilter.all;
    school = null;
    loadedUser = null;
    resetManagementRole();
    tab = 0;
    savedOriginTab = 0;
    password.clear();
    showPassword = false;
    legacyBackend = false;
    sharingAvailable = true;
    feedPublic = false;
  }

  Future<void> load() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    if (loadedUser != null && loadedUser != uid) setState(clearAccount);
    await refreshQuotaMode();
    if (quotaMode >= 4) return;
    final [s, initialMemberships] = await Future.wait([
      db.from('schools').select('id,name').order('name'),
      db.from('memberships').select().eq('user_id', uid),
    ]);
    if (!mounted || db.auth.currentUser?.id != uid) return;
    final next = s.any((r) => r['id'] == famId) ? famId : null;
    var m = initialMemberships;
    var activatedAlumni = false;
    if (next != null && !m.any((r) => r['school_id'] == next)) {
      // The database verifies the caller's confirmed email against the private
      // imported roster. No email, user id, or role can be supplied by the app.
      try {
        activatedAlumni = await db.rpc('fam_claim_imported_alumni') == true;
        if (activatedAlumni) {
          m = await db.from('memberships').select().eq('user_id', uid);
        }
      } on PostgrestException catch (error) {
        if (error.code != 'PGRST202') rethrow;
        // Older installations may not have the verified-claim RPC yet.
      }
    }
    if (!mounted || db.auth.currentUser?.id != uid) return;
    final approved = m.any((r) => r['school_id'] == next && r['status'] == 'approved');
    if (approved && next != null) {
      famEgressMeter.activate(uid, next);
    } else {
      famEgressMeter.deactivate();
    }
    var useLegacy = false;
    var canShare = true;
    var d = <Map<String, dynamic>>[];
    var p = <Map<String, dynamic>>[];
    if (approved) {
      final schoolId = next!;
      Future<List<List<Map<String, dynamic>>>> pages(bool legacy) => Future.wait([
        directoryPage(schoolId, 0, legacy: legacy),
        feedPage(schoolId, legacy: legacy, sharing: canShare),
      ]);
      try {
        try {
          [d, p] = await pages(false);
        } on PostgrestException catch (error) {
          if (error.code != '42703' || !(error.message.contains('is_public') || error.message.contains('status_id'))) rethrow;
          canShare = false;
          [d, p] = await pages(false);
        }
      } on PostgrestException catch (error) {
        if (!{'42703', 'PGRST204', 'PGRST200'}.contains(error.code)) rethrow;
        useLegacy = true;
        [d, p] = await pages(true);
      }
    }
    if (!mounted || db.auth.currentUser?.id != uid) return;
    setState(() { schools = s; members = m; school = next; posts = p; rankedFeedPosts = p; moreFeed = p.length == feedPageSize; feedError = false; directory = d; moreDirectory = d.length == pageSize; loadedUser = uid; resetManagementRole(checking: approved); legacyBackend = useLegacy; sharingAvailable = canShare && !useLegacy;
      if (!sharingAvailable) feedPublic = false;
      showPassword = false; password.clear(); });
    if (approved) {
      await restoreTimelineTopics(uid);
      if (next != null) await restoreInlineDraft(uid, next);
    }
    if (!mounted || db.auth.currentUser?.id != uid) return;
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
    notificationTimer ??= Timer.periodic(const Duration(minutes: 2), (_) {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      if (quotaMode >= 4) return;
      unawaited(refreshQuotaMode());
      if (managementRoleUnavailable) unawaited(retryManagementRole());
      unawaited(famEgressMeter.flush(db));
      final last = lastNotificationFetch;
      final interval = switch (quotaMode) {
        >= 3 => const Duration(minutes: 20),
        2 => const Duration(minutes: 10),
        1 => const Duration(minutes: 6),
        _ => tab == 3 ? const Duration(minutes: 2) : const Duration(minutes: 5),
      };
      if (last == null || DateTime.now().difference(last) >= interval) unawaited(loadNotifications());
    });
    await Future.wait([
      checkAdmin(next, uid).then((_) => loadNotifications()),
      quietly('initial-feed-interactions', () => loadInteractions(p)),
      if (!useLegacy) loadTrending(),
      loadAvatars([uid, ...d.map((row) => row['user_id'] as String)]),
      if (next != null) loadFeedRoleBadges(d.map((row) => row['user_id'] as String).toList(), next, uid),
    ]);
    if (mounted && db.auth.currentUser?.id == uid && identical(posts, p)) {
      setState(() => rankedFeedPosts = rankFamTimeline(p, feedMetrics, now: DateTime.now()));
    }
    if (activatedAlumni && approved && mounted && db.auth.currentUser?.id == uid && passwordAlreadyCreatedFor != uid) {
      setState(() => tab = 2);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && db.auth.currentUser?.id == uid) {
          unawaited(changePassword(firstActivation: true));
        }
      });
    }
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
                      child: ColoredBox(color: selected == index + 1 ? const Color(0xFFE0EEE6) : colors.outlineVariant))),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Row(children: [
                      Expanded(child: Text(option, style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w600))),
                      if (selected == index + 1) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.check_circle_outline, size: 17, color: colors.primary)),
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
  final Map<String, String> feedRoleBadges = {};
  final Map<String, DateTime> feedRoleChecked = {};
  final Set<String> feedRoleLoading = {};
  final Map<String, String> feedHandles = {};
  final Set<String> expanded = {};
  final Set<String> expandedReplies = {};
  final Set<String> moreComments = {};
  final Map<String, Map<String, dynamic>> commentCursors = {};
  final Map<String, String> commentSort = {};
  static const commentPageSize = 30;

  Future<void> loadNames(Iterable<String> ids) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    final authors = ids.toSet().toList();
    final missing = authors.where((id) => !feedNames.containsKey(id)).toList();
    if (sid == null || uid == null || authors.isEmpty) return;
    final fields = legacyBackend ? 'user_id,display_name' : 'user_id,display_name,mention_handle';
    final names = missing.isEmpty ? <Map<String, dynamic>>[] : await db.from('memberships')
        .select(fields).eq('school_id', sid).inFilter('user_id', missing);
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
    setState(() {
      for (final name in names) {
        final author = name['user_id'] as String;
        feedNames[author] = name['display_name'] as String;
        final handle = name['mention_handle'] as String?;
        if (handle != null && handle.isNotEmpty) feedHandles[author] = handle;
      }
    });
    await Future.wait<void>([loadAvatars(authors), loadFeedRoleBadges(authors, sid, uid)]);
  }

  Future<void> loadFeedRoleBadges(List<String> authors, String sid, String viewer) async {
    if (legacyBackend || !mounted || school != sid || db.auth.currentUser?.id != viewer) return;
    final cutoff = DateTime.now().subtract(const Duration(minutes: 5));
    final pending = authors.where((id) =>
      (feedRoleChecked[id]?.isAfter(cutoff) != true) && !feedRoleLoading.contains(id)).toList();
    if (pending.isEmpty) return;
    feedRoleLoading.addAll(pending);
    try {
      for (var start = 0; start < pending.length; start += 100) {
        if (!mounted || school != sid || db.auth.currentUser?.id != viewer) return;
        final batch = pending.skip(start).take(100).toList();
        final response = await db.rpc('fam_feed_management_badges', params: {'sid': sid, 'target_ids': batch});
        if (!mounted || school != sid || db.auth.currentUser?.id != viewer) return;
        final roles = <String,String>{};
        for (final row in response as List) {
          final id = row['user_id'].toString();
          final role = row['management_role'];
          if (batch.contains(id) && FamManagementRole.fromServer(role) != null) roles[id] = role as String;
        }
        setState(() {
          for (final id in batch) {
            feedRoleBadges.remove(id);
            feedRoleChecked[id] = DateTime.now();
          }
          feedRoleBadges.addAll(roles);
        });
      }
    } catch (_) {
      if (mounted && school == sid && db.auth.currentUser?.id == viewer) {
        setState(() {
          for (final id in pending) {
            feedRoleBadges.remove(id);
            feedRoleChecked[id] = DateTime.now();
          }
        });
      }
    } finally {
      if (school == sid && db.auth.currentUser?.id == viewer) feedRoleLoading.removeAll(pending);
    }
  }

  Widget feedRoleBadge(String uid) => FamProfileRoleBadge(role: feedRoleBadges[uid], compact: true);

  Future<void> loadMetrics(List<Map<String, dynamic>> rows) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    final ids = rows.map((p) => p['id'] as String).toList();
    if (uid == null || sid == null || ids.isEmpty) return;
    final result = legacyBackend ? await loadLegacyMetrics(ids, uid)
        : (await db.rpc('fam_post_metrics', params: {'ids': ids}) as List).cast<Map<String, dynamic>>();
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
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
    final sid = school;
    bool current() => mounted && uid != null && sid != null &&
        db.auth.currentUser?.id == uid && school == sid;
    if (!current()) return null;
    final previous = append ? feedComments[id] ?? [] : <Map<String, dynamic>>[];
    const fields = '*'; // Optional photo metadata; text replies remain compatible with old schemas.
    var query = db.from('post_comments').select(fields).eq('post_id', id);
    final cursor = append ? commentCursors[id] : null;
    if (append && cursor == null) return null;
    if (cursor != null) {
      final time = cursor['created_at'];
      final key = cursor['id'];
      query = query.lte('created_at', time).or('created_at.lt.$time,and(created_at.eq.$time,id.lt.$key)');
    }
    final page = await query.order('created_at', ascending: false)
        .order('id', ascending: false).limit(commentPageSize);
    if (!current()) return null;
    Map<String, dynamic>? opened;
    if (firstCommentId != null && !page.any((c) => c['id'] == firstCommentId)) {
      opened = await db.from('post_comments').select(fields).eq('post_id', id).eq('id', firstCommentId).maybeSingle();
    }
    final merged = <String, Map<String, dynamic>>{
      for (final row in [...previous, ...page]) row['id'] as String: row,
    };
    // Keep the exact notification target separate from the paginated list.
    final targetRows = [if (opened != null) opened];
    if (!current()) return null;
    await loadNames([...page, ...targetRows].map((c) => c['author_id'] as String));
    if (!current()) return null;
    setState(() {
      feedComments[id] = merged.values.toList();
      if (page.isNotEmpty) commentCursors[id] = page.last;
      if (page.isEmpty && !append) commentCursors.remove(id);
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
  Future<void> writeComment(Map<String, dynamic> post, {String? parent, Map<String,dynamic>? replyTarget}) async {
    final id = post['id'] as String;
    if (pendingCommentText.containsKey(id)) return;
    final target = parent == null ? post : (replyTarget?['id'] == parent ? replyTarget :
        (feedComments[id] ?? []).where((comment) => comment['id'] == parent).firstOrNull);
    if (target == null) return; // Never quote the wrong parent.
    final author = target['author_id'] as String;
    final label = feedNames[author] ?? 'Alumni';
    await showDialog<void>(
      context: context,
      barrierColor: FamUi.scrim,
      barrierDismissible: false,
      builder: (dialogContext) => Dialog(
        insetPadding: MediaQuery.sizeOf(dialogContext).width < 600
            ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(
          MediaQuery.sizeOf(dialogContext).width < 600 ? 0 : 20)),
        backgroundColor: colors.surface,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: SizedBox(
            width: 600,
            height: MediaQuery.sizeOf(dialogContext).width < 600 ? double.infinity : 500,
            child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: _PostReplyEditor(
              composer: true,
              onClose: () => Navigator.of(dialogContext).pop(),
              avatar: replyAvatar(),
              replyingToComment: parent != null,
              target: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(width: 42, child: Column(children: [
                    avatar(label, uid: author, radius: 21),
                    const SizedBox(height: 5),
                    Expanded(child: Container(width: 2, color: colors.outlineVariant)),
                  ])),
                  const SizedBox(width: 12),
                  Expanded(child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _PostKindLabel(label: parent == null ? 'POSTINGAN' : 'KOMENTAR YANG DIBALAS',
                        icon: parent == null ? Icons.article_outlined : Icons.reply_rounded),
                      const SizedBox(height: 5),
                      Wrap(spacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        if (feedHandles[author] case final handle?)
                          Text('@$handle', style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13)),
                        Text('· ${relativeTime(target['created_at'])}', style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
                      ]),
                      const SizedBox(height: 4),
                      Text(target['body'].toString(), maxLines: 6, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, height: 1.4)),
                    ]),
                  )),
                ]),
              ),
              replyingTo: feedHandles[author] == null ? label : '@${feedHandles[author]}',
              onMention: legacyBackend ? null : (editor) => insertMention(editor, 4000),
              allowPhoto: canAttachPostPhoto,
              onSubmit: (body, submissionId, photo) => submitComment(post, body, submissionId, parent: parent, photo: photo),
            ),
            ),
          ),
        ),
      ),
    );
  }

  Widget replyAvatar({double radius = 21}) {
    final uid = db.auth.currentUser?.id;
    final member = members.where((row) => row['user_id'] == uid && row['school_id'] == school).firstOrNull;
    return avatar(member?['display_name']?.toString() ?? 'Alumni', uid: uid, radius: radius);
  }

  Future<bool> submitComment(Map<String, dynamic> post, String body, String submissionId, {
    String? parent, bool Function()? canSubmit, BuildContext? dialogContext, PostPhotoDraft? photo,
  }) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    final id = post['id'] as String;
    if (uid == null || sid == null || pendingCommentText.containsKey(id) || canSubmit?.call() == false) return false;
    if (!await ensureTerms(dialogContext) || !mounted || db.auth.currentUser?.id != uid || school != sid ||
        pendingCommentText.containsKey(id) || canSubmit?.call() == false) return false;
    updatePostDetail(() => pendingCommentText[id] = body);
    try {
      const fields = '*'; // Optional photo metadata; text replies remain compatible with old schemas.
      final values = {'post_id': id, 'parent_id': parent, 'body': body};
      Map<String, dynamic> row;
      try {
        row = await db.from('post_comments').insert({'id': submissionId, ...values})
            .select(fields).single();
      } on PostgrestException catch (error) {
        if (error.code == '23505') {
          final saved = await db.from('post_comments').select(fields)
              .eq('id', submissionId).eq('author_id', uid).eq('post_id', id).maybeSingle();
          if (saved == null || saved['parent_id'] != parent || saved['body'] != body) rethrow;
          row = saved;
        } else if (error.code == '42501' && error.message == 'permission denied for table post_comments') {
          // Backends predating the column grant still generate reply IDs.
          if (!mounted || db.auth.currentUser?.id != uid || school != sid || canSubmit?.call() == false) return false;
          row = await db.from('post_comments').insert(values).select(fields).single();
        } else {
          rethrow;
        }
      }
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return photo == null;
      bool attached = photo == null || row['photo_attached'] == true;
      if (photo != null && !attached && canSubmit?.call() != false) {
        final session = db.auth.currentSession;
        if (session != null && session.user.id == uid) {
          try {
            final status = await PostPhotoClient.put('comment:${row['id']}', session.accessToken,
              photo.bytes, photo.contentType);
            attached = status == 200 || status == 201;
            if (attached) row = {...row, 'photo_attached': true};
          } catch (_) { /* Keep the draft and retry the same comment id. */ }
        }
      }
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return attached;
      updatePostDetail(() {
        final comments = feedComments[id] ?? [];
        if (!comments.any((comment) => comment['id'] == row['id'])) {
          feedComments[id] = [row, ...comments];
          final metrics = feedMetrics[id];
          if (metrics != null) {
            feedMetrics[id] = {...metrics, 'comments': ((metrics['comments'] as num?)?.toInt() ?? 0) + 1};
          }
        } else {
          feedComments[id] = comments.map((comment) => comment['id'] == row['id'] ? row : comment).toList();
        }
        final member = members.where((item) => item['user_id'] == uid && item['school_id'] == sid).firstOrNull;
        feedNames[uid] = member?['display_name']?.toString() ?? 'Alumni';
        if (parent != null) expandedReplies.add(parent);
      });
      return attached;
    } catch (_) {
      return false;
    } finally {
      if (mounted && db.auth.currentUser?.id == uid && school == sid) {
        updatePostDetail(() => pendingCommentText.remove(id));
      }
    }
  }
  final Set<String> pendingCommentViews = {};
  final Set<String> recordedCommentViews = {};
  final Map<String, int> commentViewCounts = {};
  Timer? commentViewTimer;
  String? commentViewDay;

  void queueCommentView(String id) {
    if (legacyBackend || quotaMode >= 2 || !mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    if (commentViewDay != today) {
      recordedCommentViews.clear();
      commentViewDay = today;
    }
    if (recordedCommentViews.contains(id) || !pendingCommentViews.add(id)) return;
    if (commentViewTimer?.isActive != true) {
      commentViewTimer = Timer(const Duration(seconds: 5), flushCommentViews);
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
      commentViewTimer = Timer(const Duration(seconds: 5), flushCommentViews);
    }
  }

  Widget commentRow(Map<String,dynamic> p, Map<String,dynamic> c, Map<String?, List<Map<String,dynamic>>> children, {
    int depth=0, String? highlightedComment, GlobalKey? commentTarget,
    ValueChanged<Map<String,dynamic>>? onInlineReply, Map<String,dynamic>? parentComment,
    String? activeReplyId,
  }) {
    final id = c['id'].toString();
    final uid = c['author_id'].toString();
    final label = feedNames[uid] ?? 'Alumni';
    final replies = children[id] ?? [];
    final isReply = c['parent_id'] != null;
    final selected = id == activeReplyId;
    final highlighted = id == highlightedComment;
    final parentName = parentComment == null ? null : (feedNames[parentComment['author_id']] ?? 'Alumni');
    final canReport = !legacyBackend && uid != db.auth.currentUser?.id &&
        c['body'] != '[Komentar dihapus oleh pengelola]';
    final muted = colors.onSurfaceVariant;
    final title = TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: colors.onSurface);
    final meta = TextStyle(fontSize: 11.5, color: muted);
    final bubbleColor = selected || highlighted ? colors.secondaryContainer : colors.surface;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, constraints) {
        // Indent just the comment row, not its whole subtree. Bound indentation
        // so deep conversations keep readable width even on small phones.
        final compact = constraints.maxWidth < 400;
        final level = isReply ? max(1, depth) : 0;
        final indent = min(level, compact ? 2 : 3) * (compact ? 14.0 : 20.0);
        return Padding(
          key: ValueKey('comment-indent-$id'),
          padding: EdgeInsets.fromLTRB(indent, 5, 0, 5),
          child: PostImpression(
            key: ValueKey('comment-$id'),
            onVisible: () => queueCommentView(id),
            child: _CommentHoverSurface(
              key: highlighted ? commentTarget : null,
              background: colors.surfaceContainerLow,
              hoverColor: colors.onSurface.withValues(alpha: .025),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: isReply ? Border(left: BorderSide(color: colors.outlineVariant, width: 2)) : null,
                ),
                child: Padding(
                  padding: EdgeInsets.only(left: isReply ? 7 : 0),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: profileLink(uid, label, avatar(label, radius: isReply ? 13 : 16, uid: uid)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Container(
                        key: ValueKey('comment-bubble-$id'),
                        padding: const EdgeInsets.fromLTRB(10, 6, 8, 9),
                        decoration: BoxDecoration(
                          color: bubbleColor,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: selected ? colors.primary : colors.outlineVariant,
                            width: selected ? 1.5 : .7),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(child: Wrap(spacing: 5, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              profileLink(uid, label, Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: title)),
                              if (feedRoleBadges.containsKey(uid)) feedRoleBadge(uid),
                              if (feedHandles[uid] case final handle?)
                                Text('@$handle', maxLines: 1, overflow: TextOverflow.ellipsis, style: meta),
                              Text('· ${relativeTime(c['created_at'])}', style: meta),
                            ])),
                            if (canReport) PopupMenuButton<String>(
                              tooltip: 'Opsi komentar',
                              enabled: !busy,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 160),
                              iconSize: 18,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                child: Icon(Icons.more_horiz, size: 18, color: muted),
                              ),
                              onSelected: (_) => reportComment(id),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'report', child: Text('Laporkan komentar')),
                              ],
                            ),
                          ]),
                          if (isReply) Padding(
                            padding: const EdgeInsets.only(top: 3, bottom: 2),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Icon(Icons.subdirectory_arrow_right_rounded, size: 15, color: muted),
                              const SizedBox(width: 3),
                              Expanded(child: Text(parentName == null ? 'Balasan · komentar induk belum dimuat' : 'Membalas $parentName',
                                key: ValueKey('comment-parent-$id'),
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: muted))),
                            ]),
                          ),
                          if (selected) Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text('Sedang dibalas', style: TextStyle(fontSize: 11.5,
                              fontWeight: FontWeight.w700, color: colors.onSecondaryContainer)),
                          ),
                          const SizedBox(height: 4),
                          if (c['body'] != _photoOnlyReplyBody || c['photo_attached'] != true)
                            mentionText(c['body'].toString(), style: TextStyle(fontSize: 14, height: 1.4, color: colors.onSurface)),
                          if (c['photo_attached'] == true && c['body'] != '[Komentar dihapus oleh pengelola]' && PostPhotoClient.enabled)
                            Padding(padding: const EdgeInsets.only(top: 8), child: PostPhoto(
                              key: ValueKey('comment-photo-$id'), id: 'comment:$id',
                              readToken: () => db.auth.currentSession?.accessToken, manual: manualPostPhotos)),

                        ]),
                      ),
                      Wrap(spacing: 8, runSpacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Tooltip(
                          message: 'Balas komentar',
                          child: TextButton.icon(
                            onPressed: busy ? null : () {
                              if (onInlineReply != null) {
                                onInlineReply(c);
                              } else {
                                unawaited(writeComment(p, parent: id, replyTarget: c));
                              }
                            },
                            icon: const Icon(Icons.reply_rounded, size: 17),
                            label: const Text('Balas'),
                            style: TextButton.styleFrom(minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ),
                        if (replies.isNotEmpty) TextButton(
                          onPressed: () => updatePostDetail(() => expandedReplies.contains(id) ? expandedReplies.remove(id) : expandedReplies.add(id)),
                          style: TextButton.styleFrom(minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 7), alignment: Alignment.centerLeft,
                            textStyle: const TextStyle(fontSize: 12)),
                          child: Text(expandedReplies.contains(id) ? 'Sembunyikan balasan' : 'Lihat ${replies.length} balasan'),
                        ),
                        if (commentViewCounts.containsKey(id))
                          Tooltip(message: 'Tayangan', child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.bar_chart, size: 15, color: muted),
                            const SizedBox(width: 3),
                            Text('${commentViewCounts[id]}', style: meta),
                          ])),
                      ]),
                    ])),
                  ]),
                ),
              ),
            ),
          ),
        );
      }),
      if (expandedReplies.contains(id)) for (final reply in replies)
        commentRow(p, reply, children, depth: depth + 1, highlightedComment: highlightedComment,
          commentTarget: commentTarget, onInlineReply: onInlineReply, parentComment: c,
          activeReplyId: activeReplyId),
    ]);
  }
  Widget actionIcon(IconData icon, String? count, String hint, VoidCallback? action, {bool active=false}) {
    return Flexible(child: Tooltip(message:hint,child:GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: action == null ? () {} : null,
      excludeFromSemantics: true,
      child: InkWell(onTap:action,borderRadius:FamUi.controlRadius,child:Padding(padding:const EdgeInsets.symmetric(vertical:12,horizontal:3),child:Row(mainAxisSize:MainAxisSize.min,children:[
      Icon(icon,size:19,color:active ? colors.primary : colors.onSurfaceVariant),
      if(count!=null) ...[const SizedBox(width:3),Flexible(child:Text(count,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:12,color:active ? colors.primary : colors.onSurfaceVariant)))],
    ]))))));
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

  bool canChangeVisibility(Map<String, dynamic> row) =>
      sharingAvailable && !legacyBackend && row['author_id'] == db.auth.currentUser?.id &&
      row['is_repost'] != true && row['original_post_id'] == null;

  Future<void> setPhotoPreview(Map<String, dynamic> post) async {
    if (!canChangeVisibility(post) || post['is_public'] == true || post['photo_attached'] != true) return;
    final choice = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
      constraints: const BoxConstraints(maxWidth: 380),
      title: const Text('Pratinjau foto', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      content: const Text('Jika diaktifkan, siapa pun dengan tautan bisa melihat foto. Teks dan komentar tetap khusus anggota. Salinan di aplikasi lain bisa tetap terlihat setelah dinonaktifkan.', style: TextStyle(fontSize: 13, height: 1.45)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Batal')),
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Nonaktifkan')),
        FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Aktifkan')),
      ],
    ));
    if (choice == null || !mounted || (choice && !await ensureTerms()) || !mounted) return;
    await run(() async {
      final ok = await db.rpc('fam_set_photo_preview', params: {'target': post['id'], 'enabled': choice});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok != true
          ? 'Izin foto gagal diubah.' : choice ? 'Pratinjau foto aktif. Salin tautan baru melalui Bagikan.' : 'Pratinjau foto dinonaktifkan.')));
    });
  }

  Future<bool> confirmPublicSharing({bool promotion = false}) async => await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      constraints: const BoxConstraints(maxWidth: 400),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      title: const Text('Jadikan postingan publik?',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      content: Text(promotion ? 'Siapa saja, termasuk bukan anggota FAM, dapat melihat username, produk, harga, foto, dan nomor WhatsApp usaha. Mesin pencari dan layanan berbagi dapat menyimpan salinannya. Saya memiliki izin untuk mempublikasikan kontak usaha ini.' : 'Siapa saja dapat melihat username, isi dan foto postingan. Mesin pencari dan layanan berbagi dapat menyimpan salinannya. Pastikan Anda memiliki izin atas informasi dan foto yang dibagikan.',
        style: const TextStyle(fontSize: 13, height: 1.5)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
          onPressed: () => Navigator.pop(context, true), child: const Text('Jadikan publik')),
      ],
    ),
  ) == true;

  Widget visibilityPicker(bool isPublic, Future<void> Function(bool)? onChanged) =>
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final value in [false, true])
                Semantics(
                  selected: value == isPublic,
                  child: TextButton(
                    key: ValueKey('post-visibility-$value'),
                    onPressed: onChanged == null ? null : () {
                      if (value != isPublic) unawaited(onChanged(value));
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: value == isPublic ? colors.primary : colors.onSurfaceVariant,
                      backgroundColor: value == isPublic ? colors.secondaryContainer : Colors.transparent,
                      minimumSize: const Size(0, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      visualDensity: VisualDensity.standard,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                      shape: const StadiumBorder(),
                      side: BorderSide(color: value == isPublic ? Colors.transparent : colors.outlineVariant),
                    ),
                    child: Text(value ? 'Publik' : 'Khusus FAM', textAlign: TextAlign.center),
                  ),
                ),
            ],
          ),
        ),
      );

  Future<void> changePostVisibility(Map<String, dynamic> row) async {
    final uid = db.auth.currentUser?.id;
    if (!canChangeVisibility(row)) return;
    final publish = row['is_public'] != true;
    if (publish && !await ensureTerms()) return;
    if (!mounted || db.auth.currentUser?.id != uid) return;
    if (publish && !await confirmPublicSharing(promotion: row['body'].toString().startsWith(promotionPrefix))) return;
    if (!mounted || db.auth.currentUser?.id != uid) return;
    await run(() async {
      final id = row['id'];
      final saved = await db.from('posts').update({'is_public': publish})
          .eq('id', id).select('is_public').single();
      if (!mounted || db.auth.currentUser?.id != uid) return;
      updatePostDetail(() {
        row['is_public'] = saved['is_public'];
        for (final collection in [posts, rankedFeedPosts, savedPosts, foundPosts, promotions, openPostDetails]) {
          for (final item in collection.where((item) => item['id'] == id)) {
            item['is_public'] = saved['is_public'];
          }
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        publish ? 'Postingan sekarang publik.' : 'Postingan sekarang khusus anggota FAM.',
      )));
    });
  }

  int profilePinRevision = 0;
  int ifOwnPinRevision(String target, String viewer) => target == viewer ? profilePinRevision : 0;
  Map<String, dynamic>? get ownPinMembership => members.where((m) =>
    m['school_id'] == school && m['user_id'] == db.auth.currentUser?.id &&
    m['status'] == 'approved' && m.containsKey('pinned_post_id')).firstOrNull;
  String? get ownPinnedPostId => ownPinMembership?['pinned_post_id'] as String?;
  bool canPinOwnPost(Map<String, dynamic> p) => !legacyBackend && ownPinMembership != null &&
    p['author_id'] == db.auth.currentUser?.id && p['is_repost'] != true;

  Future<void> setPinnedPost(String id) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    if (uid == null || sid == null || ownPinMembership == null || busy) return;
    final next = ownPinnedPostId == id ? null : id;
    await run(() async {
      final result = await db.rpc('fam_set_pinned_post', params: {'sid': sid, 'pid': next});
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      if (result != next) throw StateError('Pin result changed');
      setState(() {
        members = members.map((m) => m['school_id'] == sid && m['user_id'] == uid
            ? {...m, 'pinned_post_id': next} : m).toList();
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(next == null ? 'Sematan dilepas' : 'Postingan disematkan ke profil')));
    });
  }

  Future<void> managePost(Map<String,dynamic> p, String action) async {
    String body = p['body'].toString();
    final edit = action == 'edit';
    final viewer = db.auth.currentUser?.id;
    final sid = school;
    if (edit && !await ensureTerms()) return;
    if (!mounted || viewer == null || sid == null || db.auth.currentUser?.id != viewer || school != sid) return;
    final confirmed = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(edit?'Edit postingan':'Hapus postingan?'),
      content:edit?TextFormField(initialValue:body,maxLines:5,maxLength:5000,onChanged:(v)=>body=v):const Text('Postingan akan dihapus secara permanen.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Batal')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(edit?'Simpan':'Hapus'))]));
    if (confirmed != true || !mounted || db.auth.currentUser?.id != viewer || school != sid || (edit && body.trim().isEmpty)) return;
    await run(() async {
      await db.rpc('fam_manage_post',params:{'pid':p['id'],'action':action,'new_body':edit?body.trim():null});
      if (!mounted) return;
      setState(() {
        if (edit) {
          if (p['id'] == ownPinnedPostId) profilePinRevision++;
          p['body'] = body.trim();
          for (final detail in openPostDetails.where((row) => row['id'] == p['id'])) {
            detail['body'] = body.trim();
          }
        } else {
          openPostDetails.removeWhere((row) => row['id'] == p['id']);
        }
        for(final list in [posts,rankedFeedPosts,savedPosts,foundPosts]) {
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
      openPostDetails.removeWhere((row) => row['author_id'] == target);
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

  Future<void> reportProfile(String target, String label) async {
    final viewer = db.auth.currentUser?.id;
    final sid = school;
    if (viewer == null || sid == null || target == viewer || legacyBackend) return;
    String reason = '';
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
      StatefulBuilder(builder: (ctx, update) => AlertDialog(
        title: const Text('Laporkan profil'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Laporkan akun $label kepada pengelola.'),
          TextField(maxLength: 500, maxLines: 3,
            decoration: const InputDecoration(labelText: 'Alasan laporan', helperText: 'Minimal 8 karakter'),
            onChanged: (value) => update(() => reason = value.trim())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: reason.length < 8 ? null : () => Navigator.pop(ctx, true), child: const Text('Kirim')),
        ],
      )));
    if (confirmed != true || !mounted || db.auth.currentUser?.id != viewer || school != sid) return;
    try {
      await db.rpc('fam_report_profile', params: {'sid': sid, 'target': target, 'why': reason});
      if (mounted && db.auth.currentUser?.id == viewer && school == sid) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laporan profil dikirim untuk ditinjau.')));
    } catch (_) {
      if (mounted && db.auth.currentUser?.id == viewer && school == sid) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laporan profil belum dapat dikirim. Coba lagi nanti.')));
    }
  }

  Future<void> reportComment(String cid) async {
    final viewer = db.auth.currentUser?.id;
    final sid = school;
    if (viewer == null || sid == null) return;
    String reason = '';
    final result = await showDialog<bool>(context: context, builder: (ctx) =>
      StatefulBuilder(builder: (ctx, update) => AlertDialog(
        title: const Text('Laporkan komentar'),
        content: TextField(maxLength: 500, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Alasan laporan', helperText: 'Minimal 8 karakter'),
          onChanged: (value) => update(() => reason = value.trim())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: reason.length < 8 ? null : () => Navigator.pop(ctx, true), child: const Text('Kirim')),
        ],
      )));
    if (result != true || !mounted || db.auth.currentUser?.id != viewer || school != sid) return;
    try {
      await db.rpc('fam_report_comment', params: {'cid': cid, 'why': reason});
      if (mounted && db.auth.currentUser?.id == viewer) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laporan komentar dikirim.')));
    } catch (_) {
      if (mounted && db.auth.currentUser?.id == viewer) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laporan tidak dapat dikirim. Coba lagi.')));
    }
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
  String? promotionCategory;
  Future<void> loadPromotions({bool append = false}) async {
    final sid = school;
    final uid = db.auth.currentUser?.id;
    if (sid == null || uid == null) return;
    final offset = append ? promotions.length : 0;
    final selectedCategory = promotionCategory;
    var query = db.from('posts').select(activePostFields).eq('school_id', sid).like('body', '$promotionPrefix%');
    if (selectedCategory != null && famUmkmCategories.contains(selectedCategory)) {
      query = query.like('body', '$promotionPrefix%\nKategori: $selectedCategory\nStatus: %');
    }
    final rows = await query.order('created_at', ascending: false)
      .order('id', ascending: false).range(offset, offset + 19);
    if (!mounted || school != sid || db.auth.currentUser?.id != uid || promotionCategory != selectedCategory) return;
    setState(() { promotions = append ? [...promotions, ...rows] : rows; morePromotions = rows.length == 20; });
    await loadInteractions(rows);
  }
  Future<void> updatePromotionStock(Map<String,dynamic> row) async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    final body = row['body'].toString();
    final currentStatus = famPromotionMetadata(body, 'Status', famUmkmStatuses);
    if (uid == null || sid == null || row['author_id'] != uid || currentStatus == null ||
        !await ensureTerms() || !mounted || db.auth.currentUser?.id != uid || school != sid) return;
    final next = currentStatus == 'Tersedia' ? 'Habis' : 'Tersedia';
    final confirm = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Ubah ketersediaan menjadi $next?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
      ],
    ));
    if (confirm != true || !mounted || db.auth.currentUser?.id != uid || school != sid) return;
    await run(() async {
      // Refresh body first; do not overwrite a concurrent edit.
      final live = await db.from('posts').select('body').eq('school_id', sid).eq('id', row['id']).eq('author_id', uid).single();
      if (live['body'] != body || !mounted || db.auth.currentUser?.id != uid || school != sid) {
        throw const FormatException('Postingan telah berubah; muat ulang.');
      }
      final lines = body.split('\n')..[4] = 'Status: $next';
      await db.from('posts').update({'body': lines.join('\n')}).eq('school_id', sid)
        .eq('id', row['id']).eq('author_id', uid).eq('body', body).select('id').single();
      final updated = lines.join('\n');
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      updatePostDetail(() {
        row['body'] = updated;
        for (final collection in [posts, rankedFeedPosts, savedPosts, foundPosts, promotions, openPostDetails]) {
          for (final cached in collection.where((item) => item['id'] == row['id'])) { cached['body'] = updated; }
        }
        if (row['id'] == ownPinnedPostId) profilePinRevision++;
      });
    });
  }

  Widget promotionContact(String body) {
    final match = RegExp(r'^WhatsApp: (https://wa[.]me/[1-9][0-9]{7,14})$', multiLine: true).firstMatch(body);
    if (match == null) return const SizedBox.shrink();
    return promotionContactLink(Uri.parse(match[1]!));
  }

  Widget promotionContactLink(Uri contact) {
    final uri = contact.replace(queryParameters: {'text': 'Assalamualaikum, saya anggota FAM. Saya tertarik dengan produk Anda di ALUMNI CONNECT.'});
    return Padding(padding: const EdgeInsets.only(top: 10), child: SizedBox(width: double.infinity,
      child: FilledButton(
        onPressed: () => openFamLink(context, uri),
        style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
        child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.chat_outlined, size: 19),
          SizedBox(width: 7),
          Flexible(child: Text('Hubungi via WhatsApp', textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
        ]),
      )));
  }

  Widget promotionCard(FamPromotionInfo info, {Widget? photo}) => FamPromotionCard(
    info: info,
    photo: photo,
    descriptionBuilder: (description) => mentionText(description,
      style: const TextStyle(fontSize: 14, height: 1.45)),
    contact: info.contactUri == null ? null : promotionContactLink(info.contactUri!),
  );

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
    if (!await ensureTerms() || !mounted || db.auth.currentUser?.id != uid || school != sid) return;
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
        if (youtubeCaption(original['body'].toString()).isNotEmpty)
          mentionText(youtubeCaption(original['body'].toString())),
        if (youtubeVideoId(original['body'].toString()) case final String videoId)
          FamYoutubeAttachment(key: ValueKey('youtube-original-$videoId'), videoId: videoId, manual: dataSaver),
        if (original['is_public'] == true && original['photo_attached'] != true &&
            youtubeVideoId(original['body'].toString()) == null)
          if (famPreviewLink(original['body'].toString()) case final Uri target)
            FamLinkPreview(postId: original['id'].toString(), target: target, isPublic: true, manual: effectiveDataSaver),
        if (PostPhotoClient.enabled && original['photo_attached'] == true)
          PostPhoto(id: original['id'] as String, manual: manualPostPhotos, readToken: () => db.auth.currentSession?.accessToken),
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
    if (legacyBackend || quotaMode >= 2 || !mounted || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    if (viewDay != today) {
      recordedViews.clear();
      viewDay = today;
    }
    if (recordedViews.contains(id) || !pendingViews.add(id)) return;
    if (viewTimer?.isActive != true) {
      viewTimer = Timer(const Duration(seconds: 5), flushViews);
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
      viewTimer = Timer(const Duration(seconds: 5), flushViews);
    }
  }

  Widget feedCard(Map<String,dynamic> p, {String? highlightedComment, GlobalKey? commentTarget, GlobalKey<_PostReplyEditorState>? replyEditor, bool mobileReply = false}) => PostImpression(
    key: ValueKey(p['id']), onVisible: () => queueView(p['id'] as String),
    child: Material(
      color: colors.surface,
      child: InkWell(
        hoverColor: colors.onSurface.withValues(alpha: 0.035),
        mouseCursor: replyEditor != null || busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onTap: replyEditor != null || busy ? null : () => openPostDetail(p['id'].toString()),
        child: buildFeedCard(p, highlightedComment: highlightedComment, commentTarget: commentTarget, replyEditor: replyEditor, mobileReply: mobileReply),
      ),
    ),
  );

  Widget buildFeedCard(Map<String,dynamic> p, {String? highlightedComment, GlobalKey? commentTarget, GlobalKey<_PostReplyEditorState>? replyEditor, bool mobileReply = false}) {
    final showThread = replyEditor != null;
    final id=p['id'].toString();
    final uid=p['author_id'].toString();
    final label=feedNames[uid]??directory.where((d)=>d['user_id']==uid).firstOrNull?['display_name']?.toString()??'Alumni';
    final comments = showThread ? (feedComments[id] ?? []) : <Map<String, dynamic>>[];
    final commentIds = comments.map((c) => c['id']).toSet();
    final children = <String?, List<Map<String, dynamic>>>{};
    for (final comment in comments) {
      final parent = comment['parent_id'] as String?;
      (children[commentIds.contains(parent) ? parent : null] ??= []).add(comment);
    }
    final sort = commentSort[id] ?? 'newest';
    final roots = [...?children[null]];
    if (sort == 'oldest') {
      roots.sort((a, b) {
        final time = a['created_at'].toString().compareTo(b['created_at'].toString());
        return time != 0 ? time : a['id'].toString().compareTo(b['id'].toString());
      });
    } else if (sort == 'active') {
      roots.sort((a, b) {
        final count = (children[b['id'].toString()]?.length ?? 0)
            .compareTo(children[a['id'].toString()]?.length ?? 0);
        if (count != 0) return count;
        final time = b['created_at'].toString().compareTo(a['created_at'].toString());
        return time != 0 ? time : b['id'].toString().compareTo(a['id'].toString());
      });
    }
    // Keep replies in chronological order within each conversation.
    for (final entry in children.entries) {
      if (entry.key != null) {
        entry.value.sort((a, b) {
          final time = a['created_at'].toString().compareTo(b['created_at'].toString());
          return time != 0 ? time : a['id'].toString().compareTo(b['id'].toString());
        });
      }
    }
    final metrics = feedMetrics[id];
    final rawCommentCount = metrics?['comments'];
    final totalComments = rawCommentCount ?? 0;
    final liked = metrics?['liked'] == true;
    PopupMenuItem<String> menuAction(String key, IconData icon, String title) {
      final tint = key == 'delete' ? colors.error : colors.onSurface;
      return PopupMenuItem<String>(
        value: key, height: kIsWeb && MediaQuery.sizeOf(context).width >= 700 ? 34 : 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: key == 'delete' ? tint : colors.onSurfaceVariant),
          const SizedBox(width: 9),
          Flexible(child: Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: tint))),
        ]),
      );
    }
    final header = Row(children:[Expanded(child: Wrap(spacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [profileLink(uid, label, Text(label, maxLines:1, overflow:TextOverflow.ellipsis, style:const TextStyle(fontWeight:FontWeight.w700,fontSize:15))), if (feedRoleBadges.containsKey(uid)) feedRoleBadge(uid), if (!showThread) if (feedHandles[uid] case final String handle) profileLink(uid, label, Text('@$handle', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)))])), if (!showThread) ...[const SizedBox(width:6), Text('· ${relativeTime(p['created_at'])}',style:TextStyle(color:colors.onSurfaceVariant,fontSize:12))], PopupMenuButton<String>(
        enabled: !busy, tooltip: 'Opsi postingan', iconSize: 19, elevation: 5,
        menuPadding: const EdgeInsets.symmetric(vertical: 4),
        constraints: const BoxConstraints(minWidth: 156, maxWidth: 210),
        color: colors.surface, surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black26,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: .55))),
        onSelected: (v) {
          switch (v) {
            case 'report': reportPost(p);
            case 'report-profile': reportProfile(uid, label);
            case 'pin': setPinnedPost(id);
            case 'stock': updatePromotionStock(p);
            case 'photo': run(() => attachPostPhoto(p));
            case 'visibility': unawaited(changePostVisibility(p));
            case 'preview': unawaited(setPhotoPreview(p));
            case 'block':
            case 'mute': setMemberPreference(uid, label, v);
            default: managePost(p, v);
          }
        },
        itemBuilder: (_) => [
          if (uid != db.auth.currentUser?.id) ...[
            menuAction('report', Icons.outlined_flag, 'Laporkan postingan'),
            if (!legacyBackend) menuAction('report-profile', Icons.person_search_outlined, 'Laporkan profil'),
            if (!legacyBackend) menuAction('mute', Icons.volume_off_outlined, 'Mute alumni'),
            if (!legacyBackend) menuAction('block', Icons.block, 'Blokir alumni'),
          ],
          if (canAttachPostPhoto && uid == db.auth.currentUser?.id &&
              p['is_repost'] != true && p['photo_attached'] != true)
            menuAction('photo', Icons.add_photo_alternate_outlined, 'Tambahkan foto'),
          if (canChangeVisibility(p))
            menuAction('visibility', p['is_public'] == true ? Icons.lock_outline : Icons.public,
              p['is_public'] == true ? 'Jadikan khusus anggota' : 'Jadikan publik'),
          if (canChangeVisibility(p) && p['photo_attached'] == true && p['is_public'] != true)
            menuAction('preview', Icons.image_outlined, 'Pratinjau foto'),
          if (canPinOwnPost(p))
            menuAction('pin', Icons.push_pin_outlined, ownPinnedPostId == id ? 'Lepas sematan' : 'Sematkan ke profil'),
          if (uid == db.auth.currentUser?.id && p['is_repost'] != true &&
              famPromotionMetadata(p['body'].toString(), 'Status', famUmkmStatuses) != null)
            menuAction('stock', Icons.inventory_2_outlined, 'Ubah ketersediaan'),
          if (uid == db.auth.currentUser?.id && p['is_repost'] != true)
            menuAction('edit', Icons.edit_outlined, 'Edit postingan'),
          if (uid == db.auth.currentUser?.id || isAdmin)
            menuAction('delete', Icons.delete_outline, 'Hapus postingan'),
        ])]);
      // Detail content is laid out independently of the author avatar.
      final promotion = p['is_repost'] != true ? FamPromotionInfo.parse(p['body'].toString()) : null;
      final content = <Widget>[
      if (showThread) const Padding(
        padding: EdgeInsets.only(bottom: 5),
        child: _PostKindLabel(label: 'POSTINGAN', icon: Icons.article_outlined),
      ),
      if (p['is_public'] == true) Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.public, size: 13, color: colors.onSurfaceVariant),
        const SizedBox(width: 4),
        Text('Publik', style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
      ]),
      const SizedBox(height:4),
      if (p['is_repost'] == true) Text('Memposting ulang', style: TextStyle(color: colors.onSurfaceVariant)),
      if (promotion != null)
        promotionCard(promotion, photo: PostPhotoClient.enabled && p['photo_attached'] == true
            ? PostPhoto(key: ValueKey(id), id: id, manual: manualPostPhotos, catalog: true,
                readToken: () => db.auth.currentSession?.accessToken)
            : null)
      else ...[
        if (p['is_repost'] != true && youtubeCaption(p['body'].toString()).isNotEmpty)
          SizedBox(width: double.infinity, child: mentionText(youtubeCaption(p['body'].toString()),
            style: TextStyle(fontSize: showThread ? 17 : 15, height: 1.4))),
        if (p['is_repost'] != true)
          if (youtubeVideoId(p['body'].toString()) case final String videoId)
            FamYoutubeAttachment(key: ValueKey('youtube-$id-$videoId'), videoId: videoId, manual: dataSaver),
        if (p['is_public'] == true && p['is_repost'] != true && p['photo_attached'] != true &&
            youtubeVideoId(p['body'].toString()) == null)
          if (famPreviewLink(p['body'].toString()) case final Uri target)
            FamLinkPreview(postId: id, target: target, isPublic: true, manual: effectiveDataSaver),
        if (PostPhotoClient.enabled && p['photo_attached'] == true)
          PostPhoto(key: ValueKey(id), id: id, manual: manualPostPhotos, readToken: () => db.auth.currentSession?.accessToken),
        if (p['body'].toString().startsWith(promotionPrefix)) ...[
          FamPromotionBadges(body: p['body'].toString()),
          promotionContact(p['body'].toString()),
        ],
      ],
      if (promotion != null)
        if (youtubeVideoId(p['body'].toString()) case final String videoId)
          FamYoutubeAttachment(key: ValueKey('youtube-$id-$videoId'), videoId: videoId, manual: dataSaver),
      if (p['poll_options'] != null) pollCard(p),
      if (p['original_post_id'] != null || p['is_repost'] == true)
        originalPost(p['original'] as Map<String, dynamic>?),
      if ((showThread ? DateTime.tryParse(p['created_at'].toString()) : null) case final DateTime postedAt)
        Builder(builder: (context) {
          final date = postedAt.toLocal();
          const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
          String two(int n) => n.toString().padLeft(2, '0');
          final views = ((viewCounts[id] ?? p['view_count'] ?? 0) as num).toInt().toString()
              .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
          final muted = TextStyle(color: colors.onSurfaceVariant, fontSize: 14);
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text.rich(TextSpan(style: muted, children: [
              TextSpan(text: '${two(date.hour)}.${two(date.minute)} · ${date.day} ${months[date.month - 1]} ${date.year} · '),
              TextSpan(text: views, style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w700)),
              const TextSpan(text: ' Tayangan'),
            ])),
          );
        }),
      if (showThread) Divider(height: 16, thickness: .6, color: colors.outlineVariant),
      Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
        actionIcon(Icons.chat_bubble_outline, '$totalComments', 'Balas postingan', busy ? null : () {
          if (replyEditor == null || mobileReply) {
            unawaited(writeComment(p));
          } else {
            replyEditor.currentState?.focus.requestFocus();
          }
        }),
        if (!legacyBackend) actionIcon(Icons.repeat, null, 'Repost atau kutip', busy ? null : () => sharePost(p)),
        actionIcon(liked?Icons.favorite:Icons.favorite_border, '${metrics?['likes'] ?? 0}', 'Suka', busy || metrics == null || pendingLikes.contains(id) ? null:()=>toggleLike(p), active:liked),
        if (!legacyBackend && !showThread) actionIcon(Icons.bar_chart, '${viewCounts[id] ?? p['view_count'] ?? 0}', 'Tayangan', null),
        actionIcon(savedIds.contains(id) ? Icons.bookmark : Icons.bookmark_border, null, 'Simpan postingan', busy ? null : () => run(() => toggleSaved(p)), active: savedIds.contains(id)),
        FamShareButton(
          isPublic: p['is_public'] == true,
          link: sharePostUri(p),
          publicText: p['is_public'] == true && p['is_repost'] != true
              ? p['body']?.toString() : null,
          cachedPhoto: p['is_public'] == true && p['photo_attached'] == true
              ? () => PostPhotoClient.peek(id, db.auth.currentSession?.accessToken)
              : null,
        ),
      ]),
    ];
    final authorAvatar = profileLink(uid, label, avatar(label, uid: uid, radius: 21));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
        child: showThread
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [authorAvatar, const SizedBox(width: 10), Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  header,
                  if (feedHandles[uid] case final String handle)
                    profileLink(uid, label, Text('@$handle', style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant))),
                ],
              ))]),
              const SizedBox(height: 8),
              ...content,
            ])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              authorAvatar, const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                header,
                ...content,
              ])),
            ]),
      ),
      Divider(height: 1, thickness: 0.6, color: colors.outlineVariant),
      if (showThread)
        _CommentPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _CommentSectionHeading(
              count: rawCommentCount is num ? rawCommentCount.toInt() : null,
              trailing: PopupMenuButton<String>(
                tooltip: 'Urutkan komentar yang dimuat',
                initialValue: sort,
                onSelected: (value) => updatePostDetail(() => commentSort[id] = value),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'newest', child: Text('Terbaru')),
                  PopupMenuItem(value: 'active', child: Text('Terbanyak balasan')),
                  PopupMenuItem(value: 'oldest', child: Text('Terlama')),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 13),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(switch (sort) {
                      'active' => 'Terbanyak balasan',
                      'oldest' => 'Terlama',
                      _ => 'Terbaru',
                    }, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13,
                      fontWeight: FontWeight.w600)),
                    const SizedBox(width: 3),
                    Icon(Icons.keyboard_arrow_down, size: 16, color: colors.onSurfaceVariant),
                  ]),
                ),
              ),
            ),
            if (!mobileReply)
              _CommentComposerCard(
                label: 'Komentar baru pada postingan',
                child: _PostReplyEditor(
                  key: replyEditor,
                  avatar: replyAvatar(radius: 15),
                  replyingTo: feedHandles[uid] == null ? label : '@${feedHandles[uid]}',
                  onMention: legacyBackend ? null : (editor) => insertMention(editor, 4000),
                  allowPhoto: canAttachPostPhoto,
                  onSubmit: (body, submissionId, photo) => submitComment(p, body, submissionId, photo: photo),
                ),
              ),
            if (roots.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('Belum ada komentar. Mulai percakapan.',
                  style: TextStyle(color: colors.onSurfaceVariant)),
              ),
            for (final c in roots)
              commentRow(p, c, children, highlightedComment: highlightedComment, commentTarget: commentTarget),
            if (moreComments.contains(id)) TextButton(
              onPressed: busy ? null : () => quietly('comments:$id', () async { await loadComments(id, append: true); if (mounted) updatePostDetail(() {}); }),
              child: const Text('Muat komentar berikutnya'),
            ),
          ]),
        ),
    ]);
  }

  final Map<String, String> avatarUrls = {};
  final Map<String, Uint8List> avatarBytes = {};
  final Map<String, DateTime> avatarExpires = {};
  final Set<String> avatarsLoading = {};
  final Map<String, DateTime> avatarRetryAfter = {};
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
    } catch (_) {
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
    if (uid == null || bannerEditorOpen || !await ensureTerms() || !mounted || db.auth.currentUser?.id != uid || bannerEditorOpen) return;
    bannerEditorOpen = true;
    try {
      final image = await PostPhotoDraft.pick(width: 1500, height: 500, targetBytes: 150000);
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

  Future<void> changePassword({bool firstActivation = false}) async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return;
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FamPasswordDialog(firstActivation: firstActivation, changePassword: (value) async {
        if (db.auth.currentUser?.id != uid) throw StateError('Session changed');
        await db.auth.updateUser(UserAttributes(password: value));
        if (db.auth.currentUser?.id != uid) throw StateError('Session changed');
      }),
    );
    if (changed == true && mounted && db.auth.currentUser?.id == uid) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password berhasil diubah.')));
    }
  }

  Future<void> editProfile() async {
    final uid = db.auth.currentUser?.id;
    final sid = school;
    final membership = members.where((r) => r['school_id'] == sid && r['user_id'] == uid).firstOrNull;
    if (uid == null || sid == null || membership == null) return;
    if (membership['status'] == 'approved' && (!await ensureTerms() || !mounted || db.auth.currentUser?.id != uid || school != sid)) return;
    String n = membership['display_name']?.toString() ?? '';
    final supportsNickname = membership.containsKey('nickname');
    String nickname = membership['nickname']?.toString() ?? '';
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
        if (supportsNickname) TextFormField(
          initialValue: nickname, maxLength: 80,
          decoration: const InputDecoration(labelText: 'Nama panggilan (opsional)'),
          onChanged: (v) => nickname = v,
        ),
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
      actions: [
        TextButton.icon(
          onPressed: () => changePassword(),
          icon: const Icon(Icons.lock_outline), label: const Text('Ubah Password'),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () { if (key.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('Simpan perubahan')),
      ],
    ));
    if (result != true || !mounted || db.auth.currentUser?.id != uid) return;
    await run(() async {
      final updated = await db.from('memberships').update({
        if (supportsNickname) 'nickname': nickname.trim().isEmpty ? null : nickname.trim(),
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
    if (uid == null || postRow['author_id'] != uid || !await ensureTerms() || !mounted || db.auth.currentUser?.id != uid) return;
    try {
      final isUmkm = postRow['body'].toString().startsWith(promotionPrefix);
      final photo = await PostPhotoDraft.pick(targetBytes: isUmkm ? 300000 : 200000);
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
    if (uid == null || !await ensureTerms() || !mounted || db.auth.currentUser?.id != uid) return;
    final image = await PostPhotoDraft.pick(width: 512, height: 512, targetBytes: 50000);
    if (image == null || !mounted || db.auth.currentUser?.id != uid) return;
    final bytes = image.bytes;
    await db.storage.from('fam-avatars').uploadBinary('$uid/avatar', bytes, fileOptions: FileOptions(upsert: true, contentType: image.contentType, cacheControl: '60'));
    if (mounted && db.auth.currentUser?.id == uid) {
      final old = avatarUrls.remove(uid);
      if (old != null) await NetworkImage(old).evict();
      final signed = await db.storage.from('fam-avatars').createSignedUrl('$uid/avatar', avatarUrlSeconds);
      if (!mounted || db.auth.currentUser?.id != uid) return;
      setState(() { avatarUrls[uid] = signed; avatarExpires[uid] = DateTime.now().add(const Duration(seconds: avatarUrlSeconds - 45)); avatarBytes[uid] = bytes; });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Foto profil berhasil disimpan.')));
    }
  }

  void retryAvatar(String uid, String failedUrl) {
    final viewer = db.auth.currentUser?.id;
    if (viewer == null || avatarUrls[uid] != failedUrl ||
        (avatarRetryAfter[uid]?.isAfter(DateTime.now()) ?? false)) return;
    // A failed signed URL may have expired while a screen was open. Refresh
    // it only once per minute, not on every image rebuild.
    avatarRetryAfter[uid] = DateTime.now().add(const Duration(minutes: 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || db.auth.currentUser?.id != viewer || avatarUrls[uid] != failedUrl) return;
      avatarExpires.remove(uid);
      unawaited(loadAvatars([uid]));
    });
  }

  Future<Uint8List?> loadFullProfileAvatar(String owner, String viewer, String sid) async {
    bool current() => mounted && db.auth.currentUser?.id == viewer && school == sid &&
        members.any((member) => member['school_id'] == sid &&
            member['user_id'] == viewer && member['status'] == 'approved');
    if (!current()) return null;
    // Reuse the same private storage path and viewer authorization as the avatar.
    // No public URL, additional stored copy, or new cache.
    try {
      final bytes = await db.storage.from('fam-avatars').download('$owner/avatar');
      return current() ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  Widget avatar(String label, {double radius = 22, String? uid}) {
    final url = avatarUrls[uid];
    final fallback = Text(label.trim().isEmpty ? 'A' : label.trim().substring(0,1).toUpperCase(),
      style: const TextStyle(fontWeight: FontWeight.w800));
    return CircleAvatar(radius: radius, backgroundColor: colors.secondaryContainer,
      foregroundColor: colors.primary, child: ClipOval(child:
        avatarBytes[uid] != null ? Image.memory(avatarBytes[uid]!, width: radius*2, height: radius*2,
          fit: BoxFit.cover, errorBuilder: (_, error, stack) => fallback)
        : url == null ? fallback : Image.network(url, width: radius*2, height: radius*2,
          fit: BoxFit.cover, errorBuilder: (_, error, stack) {
            if (uid != null) retryAvatar(uid, url);
            return fallback;
          })));
  }


  Widget banner(String title, String subtitle) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(borderRadius: FamUi.panelRadius, color: colors.secondaryContainer),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('FAM / JEPARA', style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
      const SizedBox(height: 14),
      Text(title, style: const TextStyle(color: FamUi.text, fontSize: 27, height: 1.15, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text(subtitle, style: TextStyle(color: colors.onSurfaceVariant, height: 1.5)),
    ]),
  );

  Widget heading(String title, String subtitle) => Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(subtitle, style: const TextStyle(color: Color(0xFF65796F), fontSize: 11, letterSpacing: 1.3, fontWeight: FontWeight.w700)), const SizedBox(height: 4), Text(title, style: TextStyle(color: colors.primary, fontSize: 26, fontWeight: FontWeight.w800))]));

  Future<void> refreshPublishedPost(String id, String uid, String sid, {int? preview}) async {
    final row = await db.from('posts').select(activePostFields).eq('id', id).eq('school_id', sid).single();
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
    updatePostDetail(() {
      if (preview != null) pendingPostText.remove(preview);
      posts = [row, ...posts.where((p) => p['id'] != id)];
      rankedFeedPosts = [row, ...rankedFeedPosts.where((p) => p['id'] != id)];
      if (row['body'].toString().startsWith(promotionPrefix)) {
        promotions = [
          if (promotionCategory == null || famPromotionMetadata(row['body'].toString(), 'Kategori', famUmkmCategories) == promotionCategory) row,
          ...promotions.where((p) => p['id'] != id),
        ];
      }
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
    if (quotaMode >= 3) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Posting dibatasi sementara untuk menghemat kuota.'))); return; }
    if (busy || feedSubmitting || uid == null || sid == null || value.text.trim().isEmpty || value.text.length > 2000) return;
    feedSubmitting = true;
    if (!await ensureTerms() || !mounted || db.auth.currentUser?.id != uid || school != sid) { feedSubmitting = false; return; }
    final publish = sharingAvailable && !legacyBackend && feedPublic;
    final preview = ++pendingPostSequence;
    updatePostDetail(() => pendingPostText[preview] = value.text.trim());
    try {
      final row = await db.from('posts').insert({
        'school_id': sid, 'body': value.text.trim(),
        if (publish) 'is_public': true,
        if (pollOptions != null) ...{
          'poll_options': pollOptions,
          'poll_closes_at': DateTime.now().toUtc().add(Duration(hours: pollHours)).toIso8601String(),
        },
      }).select('id').single();
      if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
      if (post.value == value) {
        post.clear();
        setState(() { pollOptions = null; feedPublic = false; });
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

  Future<void> publishPopupText(String uid, String sid, String body, List<String>? options, int hours, bool publish, {String? draftKey, String? draftText}) async {
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) return;
    final preview = ++pendingPostSequence;
    updatePostDetail(() => pendingPostText[preview] = body);
    try {
      final row = await db.from('posts').insert({
        'school_id': sid, 'body': body,
        if (publish) 'is_public': true,
        if (options != null) ...{
          'poll_options': options,
          'poll_closes_at': DateTime.now().toUtc().add(Duration(hours: hours)).toIso8601String(),
        },
      }).select('id').single();
      if (draftKey != null && await localDrafts.read(draftKey) == draftText) {
        if (mounted && db.auth.currentUser?.id == uid && school == sid &&
            draftKey == inlineDraftScope && post.text == draftText) {
          post.clear();
          setState(() { pollOptions = null; feedPublic = false; });
        }
        await localDrafts.write(draftKey, '');
      }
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

  Future<void> openPostComposer(String uid, String label, {bool fromFeed = false, bool promote = false, bool pickPhoto = false}) async {
    final sid = school;
    if (quotaMode >= 3) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Posting dibatasi sementara untuk menghemat kuota.'))); return; }
    if (sid == null || db.auth.currentUser?.id != uid || composerOpen) return;
    composerOpen = true;
    final draftKey = FamLocalDraftStore.keyFor(uid, sid, fromFeed ? 'feed' : 'popup');
    final stored = fromFeed ? post.text : promote ? '' : await localDrafts.read(draftKey);
    if (!mounted || db.auth.currentUser?.id != uid || school != sid) { composerOpen = false; return; }
    final draft = TextEditingController(text: stored.length <= 2000 ? stored : '');
    final draftFocus = FocusNode(debugLabel: 'post-composer');
    final product = TextEditingController();
    final price = TextEditingController();
    final whatsapp = TextEditingController();
    var promotion = promote;
    void saveTextDraft() {
      if (promote || promotion || !mounted || db.auth.currentUser?.id != uid || school != sid) return;
      if (fromFeed) {
        if (post.text != draft.text) post.text = draft.text;
      } else {
        unawaited(localDrafts.write(draftKey, draft.text));
      }
    }
    draft.addListener(saveTextDraft);
    var category = famUmkmCategories.first;
    var availability = famUmkmStatuses.first;
    var publish = !promote && fromFeed && pickPhoto && feedPublic;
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
      if (fromFeed && pickPhoto) {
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
            if (!await ensureTerms(ctx) || !ctx.mounted || db.auth.currentUser?.id != uid || school != sid || sending || picking) return;
            var body = value.text.trim();
            if (promotion && savedPostId == null) {
              var number = whatsapp.text.trim().replaceAll(RegExp(r'[ +()-]'), '');
              if (number.startsWith('0')) number = '62${number.substring(1)}';
              if (!consent || product.text.trim().isEmpty || price.text.trim().isEmpty || product.text.contains('\n') || price.text.contains('\n') || !RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(number)) {
                update(() => error = 'Isi nama produk, harga, nomor WhatsApp yang valid, dan persetujuan publikasi nomor.'); return;
              }
              body = '$promotionPrefix\n${product.text.trim()}\nHarga: ${price.text.trim()}\nKategori: $category\nStatus: $availability\n$body\nWhatsApp: https://wa.me/$number';
              if (body.length > 2000) { update(() => error = 'Total isi promosi maksimal 2000 karakter.'); return; }
            }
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
                                if (publish) {
                                  await db.from('posts').update({'is_public': true}).eq('id', savedPostId!).select('id').single();
                                }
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
          final compact = MediaQuery.sizeOf(ctx).width < desktopBreakpoint;
          Future<void> changeAudience(bool value) async {
            if (!editing || value == publish) return;
            if (value && !await confirmPublicSharing(promotion: promotion)) return;
            if (ctx.mounted && db.auth.currentUser?.id == uid && school == sid) {
              update(() { publish = value; if (promotion) consent = false; });
            }
          }
          final header = ValueListenableBuilder<TextEditingValue>(
            valueListenable: draft,
            builder: (context, value, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(children: [
                IconButton(tooltip: 'Tutup', onPressed: sending || picking ? null : () => Navigator.pop(ctx, false),
                  icon: const Icon(Icons.close)),
                const Spacer(),
                if (!promotion && !promote && !saved)
                  TextButton(
                    onPressed: editing && value.text.trim().isNotEmpty ? () {
                      saveTextDraft();
                      Navigator.pop(ctx, false);
                    } : null,
                    child: const Text('Draf'),
                  ),
                const SizedBox(width: 5),
                FilledButton(
                  key: const ValueKey('post-composer-submit'),
                  onPressed: sending || picking || (!promotion && photo == null && value.text.trim().isEmpty) || value.text.length > 2000 ? null : submitDraft,
                  style: FilledButton.styleFrom(shape: const StadiumBorder()),
                  child: Text(sending ? 'Mengirim…' : saved ? 'Coba unggah lagi' : 'Posting'),
                ),
              ]),
            ),
          );
          final form = SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                avatar(label, uid: uid),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (sharingAvailable && !legacyBackend && compact)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Tooltip(
                        message: 'Pilih audiens',
                        child: OutlinedButton(
                          key: const ValueKey('post-composer-audience'),
                          onPressed: editing ? () async {
                            draftFocus.unfocus();
                            final selected = await showModalBottomSheet<bool>(
                              context: ctx,
                              useRootNavigator: true,
                              useSafeArea: true,
                              isScrollControlled: true,
                              showDragHandle: true,
                              backgroundColor: colors.surface,
                              builder: (sheetContext) => SafeArea(
                                top: false,
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                  child: Column(
                                    key: const ValueKey('post-audience-sheet'),
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Row(children: [
                                        const Expanded(child: Text('Pilih audiens',
                                          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
                                        IconButton(
                                          tooltip: 'Tutup pilihan audiens',
                                          onPressed: () => Navigator.pop(sheetContext),
                                          icon: const Icon(Icons.close),
                                        ),
                                      ]),
                                      Text('Siapa yang dapat melihat postingan ini?',
                                        style: TextStyle(color: colors.onSurfaceVariant,
                                          fontSize: 14, height: 1.4)),
                                      const SizedBox(height: 12),
                                      for (final value in [false, true])
                                        Semantics(
                                          selected: value == publish,
                                          child: ListTile(
                                            key: ValueKey('post-visibility-$value'),
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                                            leading: CircleAvatar(
                                              radius: 23,
                                              backgroundColor: value == publish
                                                ? colors.primary : colors.surfaceContainerHighest,
                                              foregroundColor: value == publish
                                                ? colors.onPrimary : colors.onSurfaceVariant,
                                              child: Icon(value ? Icons.public : Icons.groups_outlined),
                                            ),
                                            title: Text(value ? 'Publik' : 'Khusus FAM',
                                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                            subtitle: Text(value
                                              ? 'Siapa saja, termasuk bukan anggota FAM.'
                                              : 'Hanya anggota FAM yang dapat melihat.',
                                              style: TextStyle(color: colors.onSurfaceVariant,
                                                fontSize: 13, height: 1.35)),
                                            trailing: Icon(value == publish
                                              ? Icons.check_circle : Icons.radio_button_unchecked,
                                              color: value == publish ? colors.primary : colors.outline),
                                            onTap: () => Navigator.pop(sheetContext, value),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                            if (selected != null && ctx.mounted) {
                              await changeAudience(selected);
                            }
                          } : null,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.primary,
                            side: BorderSide(color: colors.outlineVariant),
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(publish ? Icons.public : Icons.groups_outlined, size: 18),
                            const SizedBox(width: 5),
                            Text(publish ? 'Publik' : 'Khusus FAM'),
                            const SizedBox(width: 2),
                            const Icon(Icons.expand_more, size: 18),
                          ]),
                        ),
                      ),
                    )
                  else if (sharingAvailable && !legacyBackend)
                    visibilityPicker(publish, editing ? changeAudience : null)
                  else
                    Padding(padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text('Khusus FAM', style: TextStyle(color: colors.primary, fontWeight: FontWeight.w600))),
                  TextField(
                    key: const ValueKey('post-composer-input'),
                    controller: draft, focusNode: draftFocus, autofocus: !pickPhoto, enabled: editing,
                    minLines: compact ? 5 : 3, maxLines: 10, maxLength: 2000,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    style: TextStyle(fontSize: compact ? 20 : 17, height: 1.42),
                    decoration: const InputDecoration(hintText: 'Apa yang sedang terjadi?',
                      border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                      filled: false, counterText: ''),
                  ),
                ])),
              ]),
                    FamYoutubeDraftPreview(controller: draft, manual: dataSaver),
                    if (!compact)
                      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Jualan / Promosi usaha'), value: promotion, onChanged: editing ? (v) => update(() { promotion = v; if (v) { options = null; publish = false; } }) : null),
                    if (compact && promotion)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text('Jualan / Promosi usaha', style: TextStyle(
                          color: colors.primary, fontWeight: FontWeight.w700)),
                      ),
                    if (promotion) ...[
                      TextField(controller: product, enabled: editing, maxLength: 100, decoration: const InputDecoration(labelText: 'Nama produk / jasa')),
                      TextField(controller: price, enabled: editing, maxLength: 40, decoration: const InputDecoration(labelText: 'Harga (contoh Rp75.000)')),
                      DropdownButtonFormField<String>(initialValue: category,
                        decoration: const InputDecoration(labelText: 'Kategori usaha'),
                        items: [for (final c in famUmkmCategories) DropdownMenuItem(value: c, child: Text(c))],
                        onChanged: editing ? (value) { if (value != null) update(() => category = value); } : null),
                      DropdownButtonFormField<String>(initialValue: availability,
                        decoration: const InputDecoration(labelText: 'Ketersediaan'),
                        items: [for (final status in famUmkmStatuses) DropdownMenuItem(value: status, child: Text(status))],
                        onChanged: editing ? (value) { if (value != null) update(() => availability = value); } : null),
                      TextField(controller: whatsapp, enabled: editing, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor WhatsApp (08… atau +62…)')),
                      CheckboxListTile(contentPadding: EdgeInsets.zero, value: consent, onChanged: editing ? (v) => update(() => consent = v == true) : null, title: Text(publish ? 'Saya mengizinkan nomor WhatsApp usaha ini ditampilkan kepada masyarakat umum, termasuk mesin pencari.' : 'Saya setuju nomor WhatsApp usaha ini ditampilkan kepada anggota FAM.')),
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
                          style: IconButton.styleFrom(backgroundColor: colors.surface),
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
            ]),
          );
          final toolbar = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Divider(height: 1, color: colors.outlineVariant),
              if (compact)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                  child: Row(children: [
                    Icon(publish ? Icons.public : Icons.lock_outline,
                      color: colors.primary, size: 16),
                    const SizedBox(width: 6),
                    Expanded(child: Text(publish ? 'Postingan publik' : 'Khusus anggota FAM',
                      style: TextStyle(color: colors.primary, fontSize: 12, fontWeight: FontWeight.w600))),
                    if (!promotion) Flexible(child: Text('Draf hanya teks',
                      textAlign: TextAlign.end, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11))),
                  ]),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: draft,
                  builder: (context, value, child) => Row(
                    key: const ValueKey('post-composer-toolbar'),
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: IconButtonTheme(
                        data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: colors.primary)),
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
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
                            FamEmojiButton(
                              controller: draft, focusNode: draftFocus, maxLength: 2000,
                              enabled: editing, limitCodeUnits: true,
                              canInsert: () => ctx.mounted && db.auth.currentUser?.id == uid && school == sid,
                              onChanged: () {},
                            ),
                            if (compact)
                              IconButton(
                                tooltip: 'Jualan / Promosi usaha',
                                isSelected: promotion,
                                icon: const Icon(Icons.storefront_outlined),
                                selectedIcon: const Icon(Icons.storefront),
                                onPressed: editing ? () => update(() {
                                  promotion = !promotion;
                                  if (promotion) { options = null; publish = false; }
                                }) : null,
                              ),
                          ],
                        ),
                      )),
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: Semantics(
                          label: '${value.text.length} dari 2000 karakter',
                          child: ExcludeSemantics(child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(width: 24, height: 24, child: CircularProgressIndicator(
                                value: (value.text.length / 2000).clamp(0.0, 1.0).toDouble(),
                                strokeWidth: 2.5, backgroundColor: colors.outlineVariant,
                                color: value.text.length >= 2000 ? colors.error : colors.primary,
                              )),
                              Text('${2000 - value.text.length}',
                                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 10)),
                            ],
                          )),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
          return PopScope(
            canPop: !sending && !picking,
            child: compact
              ? Dialog.fullscreen(
                  key: const ValueKey('mobile-post-composer'),
                  backgroundColor: colors.surface,
                  child: SafeArea(child: Column(children: [
                    header,
                    Divider(height: 1, color: colors.outlineVariant),
                    Expanded(child: form),
                    toolbar,
                  ])),
                )
              : Dialog(
                  alignment: Alignment.topCenter,
                  backgroundColor: colors.surface,
                  insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600, maxHeight: 720),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      header,
                      Flexible(child: form),
                      toolbar,
                    ]),
                  ),
                ),
          );
        }),
      );
      await navigator.push(route);
      await route.completed;
      if (queuedText != null && mounted && db.auth.currentUser?.id == uid && school == sid) {
        returnToCommunityTab(0);
        unawaited(publishPopupText(uid, sid, queuedText!, queuedOptions, queuedHours, publish,
          draftKey: !promotion && !promote ? draftKey : null, draftText: draft.text));
      }
      if (savedPostId != null && mounted && db.auth.currentUser?.id == uid && school == sid) {
        if (!promotion && !fromFeed && !promote) await localDrafts.write(draftKey, '');
        if (fromFeed) {
          post.clear();
          setState(() { pollOptions = null; feedPublic = false; });
        }
        returnToCommunityTab(0);
        await quietly('published:$savedPostId', () => refreshPublishedPost(savedPostId!, uid, sid));
      }
    } finally {
      draft.removeListener(saveTextDraft);
      draft.dispose();
      draftFocus.dispose();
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
      selectedTileColor: colors.secondaryContainer,
      selectedColor: colors.primary,
      hoverColor: colors.surfaceContainerLow,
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
                        famLogo(compact ? 44 : 48, key: const ValueKey('desktop-fam-logo')),
                        const SizedBox(width: 8),
                        Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                          child: Text('FAM FAALUJA', maxLines: 1,
                            style: TextStyle(color: colors.primary, fontSize: 17, fontWeight: FontWeight.w800)))),
                        if (widget.onToggleTheme != null) themeToggle(),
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
                        if (value == 'data-saver') { toggleDataSaver(); }
                        else if (value == 'bulletin') { openBulletin(); }
                        else if (value == 'agenda') { openBulletin(agenda: true); }
                        else if (value == 'konsul') { openKonsul(); }
                        else if (value == 'inbox') { openInbox(); }
                        else if (value == 'admin') { openAdmin(); }
                        else if (value == 'retry-role') { retryManagementRole(); }
                        else { returnToCommunityTab(int.parse(value)); }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'data-saver', child: Text(dataSaverMenuLabel)),
                        const PopupMenuItem(value: 'konsul', child: Text('Konsul')),
                        if (!legacyBackend) PopupMenuItem(value: 'inbox', child: Text(inboxUnread > 0 ? 'Inbox ($inboxUnread)' : 'Inbox')),
                        for (final (index, item) in tabs.indexed)
                          if (!visible.contains(index))
                            PopupMenuItem(value: '$index', child: Text(item.$2)),
                        if (!legacyBackend) ...[
                          const PopupMenuItem(value: 'bulletin', child: Text('Pengumuman')),
                          const PopupMenuItem(value: 'agenda', child: Text('Agenda alumni')),
                        ],
                        if (managementRole != null) PopupMenuItem(value: 'admin', child: Text(managementRole!.title)),
                        if (managementRoleChecking)
                          const PopupMenuItem(value: 'retry-role', enabled: false, child: Text('Memeriksa jabatan…')),
                        if (managementRoleUnavailable)
                          const PopupMenuItem(value: 'retry-role', child: Text('Periksa ulang jabatan')),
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
                        if (value == 'privacy') { openPolicyPage('/privasi/'); }
                        if (value == 'terms') { openPolicyPage('/ketentuan/'); }
                        if (value == 'delete-account') { openPolicyPage('/hapus-akun/'); }
                        if (value == 'logout' && !busy) { returnToCommunityTab(0); run(signOut); }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(enabled: false, child: Row(children: [avatar(label, uid: uid), const SizedBox(width: 12), Expanded(child: Text(label, style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w700))), Icon(Icons.check, color: colors.primary)])),
                        const PopupMenuDivider(),
                        const PopupMenuItem(value: 'profile', child: Text('Profil saya')),
                        const PopupMenuItem(value: 'privacy', child: Text('Kebijakan Privasi')),
                        const PopupMenuItem(value: 'terms', child: Text('Ketentuan Layanan')),
                        const PopupMenuItem(value: 'delete-account', child: Text('Hapus akun')),
                        const PopupMenuDivider(),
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
            VerticalDivider(width: 1, thickness: 1, color: colors.outlineVariant),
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
                  Divider(height: 1, color: colors.outlineVariant),
                  Expanded(child: center),
                ]),
              ),
            ),
            VerticalDivider(width: 1, thickness: 1, color: colors.outlineVariant),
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
                      fillColor: colors.surfaceContainerHighest,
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
                    color: colors.surfaceContainerLow,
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
                            title: Wrap(spacing: 5, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Text(d['display_name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                              if (feedRoleBadges.containsKey(d['user_id'].toString())) feedRoleBadge(d['user_id'].toString()),
                            ]),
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

  Widget guestReaderButton() {
    final uri = famGuestReaderUri(id: pendingLinkedPost, status: pendingStatusId);
    if (uri == null) return const SizedBox.shrink();
    return TextButton.icon(
      icon: const Icon(Icons.public),
      label: const Text('Baca postingan publik tanpa masuk'),
      onPressed: () async {
        try {
          if (await launchUrl(uri, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank')) return;
        } catch (_) {
          // Keep the login form usable if the browser cannot be opened.
        }
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Browser belum bisa dibuka.')),
        );
      },
    );
  }

  Future<void> openPolicyPage(String path) async {
    const allowed = ['/tentang/', '/privasi/', '/ketentuan/', '/hapus-akun/'];
    if (!allowed.contains(path)) return;
    final uri = Uri.parse('$officialSite$path');
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank')) return;
    } catch (_) {}
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Buka ${uri.toString()} di browser.')),
    );
  }

  Widget loginPolicyLinks() => Wrap(
    alignment: WrapAlignment.center,
    spacing: 4,
    children: [
      if (kIsWeb) TextButton(onPressed: () => openPolicyPage('/tentang/'), child: const Text('Tentang FAMEDIA')),
      TextButton(onPressed: () => openPolicyPage('/privasi/'), child: const Text('Kebijakan Privasi')),
      TextButton(onPressed: () => openPolicyPage('/ketentuan/'), child: const Text('Ketentuan Layanan')),
      TextButton(onPressed: () => openPolicyPage('/hapus-akun/'), child: const Text('Hapus akun')),
    ],
  );

  Widget loginPage(BuildContext context) {
    final wide = kIsWeb && MediaQuery.sizeOf(context).width >= 960 && MediaQuery.sizeOf(context).height >= 520;
    final branding = Container(
      padding: const EdgeInsets.all(48),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [colors.secondaryContainer, colors.surfaceContainerLow],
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
                Text('FORUM ALUMNI AL MUTTAQIN', style: TextStyle(
                  color: colors.onSurfaceVariant, letterSpacing: 1.4, fontWeight: FontWeight.w600,
                )),
                const SizedBox(height: 12),
                Text('Satu almamater.\nSejuta cerita.', style: TextStyle(
                  color: colors.primary, fontSize: 44, height: 1.1, fontWeight: FontWeight.w800,
                )),
              ],
            ),
          ),
        ),
      ),
    );
    Uri registrationRedirect() {
      final targetPost = pendingLinkedPost;
      return kIsWeb
          ? Uri.parse('$officialSite/').replace(
              queryParameters: targetPost == null ? null : {'post': targetPost})
          : Uri.parse(famAuthCallback);
    }

    const activationGuidance = 'Jika pendaftaran membutuhkan konfirmasi, link aktivasi akan dikirim. Periksa Kotak Masuk, Spam dan Promosi. Gunakan email terbaru di perangkat ini. Jika email sudah aktif, pilih Buat / Lupa password.';
    Future<void> resendActivation() async {
      final address = email.text.trim();
      if (!address.contains('@')) {
        setState(() => message = 'Masukkan alamat email yang digunakan untuk mendaftar.');
        return;
      }
      if (busy || !allowLoginEmailRequest(address)) return;
      await run(() async {
        try {
          await db.auth.resend(
            type: OtpType.signup, email: address, emailRedirectTo: registrationRedirect().toString(),
          );
        } on AuthException catch (e) {
          // Do not distinguish nonexistent or already-active accounts in the signed-out UI.
          if (!const {'user_not_found', 'user_already_exists', 'email_exists', 'email_not_confirmed'}.contains(e.code)) rethrow;
        }
        if (mounted) setState(() => message = activationGuidance);
      });
    }

    Future<void> authenticate(bool register) async {
      final address = email.text.trim();
      if (!address.contains('@') || password.text.isEmpty) {
        setState(() => message = register
            ? 'Untuk membuat akun baru, isi email dan buat kata sandi terlebih dahulu.'
            : 'Masukkan email dan kata sandi terlebih dahulu.');
        return;
      }
      if (busy || (register && !allowLoginEmailRequest(address))) return;
      await run(() async {
        if (register) {
          final result = await db.auth.signUp(email: address, password: password.text, emailRedirectTo: registrationRedirect().toString());
          if (result.session != null) {
            passwordAlreadyCreatedFor = result.session!.user.id;
            await load();
          }
          else if (mounted) {
            setState(() => message = activationGuidance);
          }
        } else {
          final linkedContent = pendingLinkedPost != null || pendingStatusId != null;
          await db.auth.signInWithPassword(email: email.text.trim(), password: password.text);
          final uid = db.auth.currentUser?.id;
          await load();
          // Allow the web session to persist before browser fallback can reload
          // the page; keep explicit post/status navigation in the active web tab.
          if (mounted && uid != null && db.auth.currentUser?.id == uid &&
              !linkedContent && famAndroidBrowser && Uri.base.queryParameters['app'] != 'web') {
            openInstalledFamApp();
          }
        }
      });
    }
    final form = Center(child: SingleChildScrollView(padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 360 ? 16 : 28, vertical: 24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: famLogo(72)),
      const SizedBox(height: 16),
      const Text('Masuk ke FAM FAALUJA', textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      Text('Terhubung kembali dengan keluarga Alumni Almuttaqin.', textAlign: TextAlign.center, style: TextStyle(color: colors.onSurfaceVariant)),
      guestReaderButton(),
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
      const SizedBox(height: 8),
      Text('Baru mendaftar? Isi email dan buat kata sandi. Setelah itu konfirmasi melalui email.', textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
      TextButton(onPressed: busy ? null : resendActivation, child: const Text('Kirim ulang link aktivasi')),
      if (famAndroidBrowser) TextButton.icon(onPressed: busy ? null : openInstalledFamApp,
        icon: const Icon(Icons.open_in_new), label: const Text('Buka aplikasi FAMEDIA')),
      TextButton(onPressed: busy ? null : () async {
        if (!kIsWeb) {
          final address = email.text.trim();
          if (!address.contains('@')) {
            setState(() => message = 'Masukkan email akun FAMEDIA terlebih dahulu.');
            return;
          }
          if (busy || !allowLoginEmailRequest(address)) return;
          await run(() async {
            await db.auth.resetPasswordForEmail(address, redirectTo: famAuthCallback);
            if (mounted) setState(() => message = 'Jika email terdaftar, buka tautan di perangkat ini untuk membuat password di aplikasi.');
          });
          return;
        }
        try {
          if (await launchUrl(Uri.parse('$officialSite/aktivasi/'), mode: LaunchMode.externalApplication, webOnlyWindowName: '_self')) return;
        } catch (_) {}
        if (mounted) setState(() => message = 'Buka famedia.web.id/aktivasi/ di browser untuk membuat password.');
      }, child: const Text('Buat / Lupa password')),
      const SizedBox(height: 30),
      Text('Forum Alumni Al Muttaqin • Jepara', textAlign: TextAlign.center, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
      loginPolicyLinks(),
    ]))));
    return Scaffold(body: SafeArea(child: Stack(fit: StackFit.expand, children: [
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 11, child: branding),
          Expanded(flex: 9, child: form),
        ])
      else form,
      if (widget.onToggleTheme != null)
        Positioned(top: 4, right: 8, child: themeToggle()),
    ])));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) {
      final user = db.auth.currentUser;
      if (!kIsWeb && (nativeActivationBusy ||
          (nativePasswordUser != null && nativePasswordUser == user?.id) ||
          (nativeActivation != null && user == null))) return nativeActivationPage();
      if (user == null) return loginPage(context);
      if (quotaMode >= 4) {
        return Scaffold(body: SafeArea(child: Center(child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            famLogo(76),
            const SizedBox(height: 20),
            const Text('Pemeliharaan sementara',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text('Untuk menjaga ALUMNI CONNECT tetap gratis, layanan dibatasi sementara.',
              textAlign: TextAlign.center),
            const SizedBox(height: 20),
            OutlinedButton(onPressed: quotaChecking ? null : refreshQuotaMode,
              child: const Text('Periksa kembali')),
            if (maintenanceAdmin)
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const FamAdminPage.quotaOnly(sid: famId),
                )),
                child: const Text('Pantau kuota administrator'),
              ),
            TextButton(onPressed: () => run(signOut), child: const Text('Keluar')),
          ]),
        ))));
      }
      if (loadedUser != user.id && !busy && message.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !busy && loadedUser != user.id) run(load); });
      }
      // Keep the initial authenticated loading state independent of membership layout.
      if (loadedUser != user.id && (busy || message.isEmpty)) {
        return Scaffold(
          backgroundColor: colors.surface,
          body: SafeArea(child: Center(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              famLogo(76),
              const SizedBox(height: 20),
              SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary)),
            ],
          ))),
        );
      }
      final membership = members.where((r) => r['school_id'] == school && r['user_id'] == user.id).firstOrNull;
      final approved = membership?['status'] == 'approved';
      final desktop = approved && MediaQuery.sizeOf(context).width >= desktopBreakpoint;
      return Scaffold(
        backgroundColor: colors.surface,
        floatingActionButton: approved && !desktop && tab == 0 && loadedUser == user.id && quotaMode < 3
            ? FloatingActionButton(
                key: const ValueKey('mobile-post-fab'),
                tooltip: 'Buat postingan',
                onPressed: busy || feedSubmitting || pendingPostText.isNotEmpty ? null : () => openPostComposer(
                    user.id, membership?['display_name']?.toString() ?? 'Alumni', fromFeed: true),
                shape: const CircleBorder(),
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                child: const Icon(Icons.add_rounded, size: 32),
              )
            : null,
        bottomNavigationBar: approved && !desktop ? DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(border: Border(top: BorderSide(color: colors.outlineVariant, width: .8))),
          child: NavigationBar(
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            selectedIndex: tab >= 5 ? 1 : tab == 4 && !legacyBackend ? savedOriginTab : tab,
            onDestinationSelected: (value) {
              if (value == 4 && !legacyBackend) {
                // Inbox is a community route; Back returns to the originating tab.
                unawaited(openInbox());
              } else {
                selectTab(value);
              }
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Beranda',
              ),
              const NavigationDestination(
                icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups_rounded), label: 'Alumni',
              ),
              const NavigationDestination(
                icon: Icon(Icons.account_circle_outlined), selectedIcon: Icon(Icons.account_circle_rounded), label: 'Profil',
              ),
              NavigationDestination(
                icon: notificationIcon(icon: Icons.notifications_none_rounded),
                selectedIcon: notificationIcon(icon: Icons.notifications_rounded), label: 'Notifikasi',
              ),
              if (legacyBackend)
                const NavigationDestination(
                  icon: Icon(Icons.bookmark_border_rounded), selectedIcon: Icon(Icons.bookmark_rounded), label: 'Simpan',
                )
              else
                NavigationDestination(
                  key: const ValueKey('mobile-inbox-destination'),
                  icon: inboxNavigationIcon(Icons.chat_bubble_outline_rounded),
                  selectedIcon: inboxNavigationIcon(Icons.chat_bubble_rounded),
                  label: 'Inbox',
                ),
            ],
          )) : null,
        appBar: desktop ? null : AppBar(toolbarHeight: 72, backgroundColor: colors.surfaceContainerLow, foregroundColor: colors.primary, titleSpacing: 8, title: Row(children: [famLogo(52, key: const ValueKey('mobile-fam-logo')), const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('FAM FAALUJA', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: colors.primary), maxLines: 1, overflow: TextOverflow.ellipsis)), FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('FORUM ALUMNI AL MUTTAQIN', style: TextStyle(color: colors.primary, fontWeight: FontWeight.w600, fontSize: 8, letterSpacing: .15), maxLines: 1, overflow: TextOverflow.ellipsis))]))]), actions: [
          if (widget.onToggleTheme != null) themeToggle(),
          if (approved) IconButton(tooltip: 'Cari alumni atau postingan', onPressed: () => selectTab(5), icon: const Icon(Icons.search)),
          PopupMenuButton<String>(
            tooltip: 'Menu FAM',
            icon: const Icon(Icons.menu_rounded, size: 28),
            onSelected: (value) {
              switch (value) {
                case 'admin': openAdmin(); break;
                case 'retry-role': retryManagementRole(); break;
                case 'announcement': openBulletin(); break;
                case 'agenda': openBulletin(agenda: true); break;
                case 'konsul': openKonsul(); break;
                case 'inbox': openInbox(); break;
                case 'profile': selectTab(2); break;
                case 'saved': selectTab(4); break;
                 case 'umkm': selectTab(6); break;
                 case 'data-saver': toggleDataSaver(); break;
                case 'privacy': openPolicyPage('/privasi/'); break;
                case 'terms': openPolicyPage('/ketentuan/'); break;
                case 'delete-account': openPolicyPage('/hapus-akun/'); break;
                case 'logout': run(signOut); break;
              }
            },
            itemBuilder: (_) => [
              if (approved) const PopupMenuItem(value: 'profile', child: ListTile(leading: Icon(Icons.person_outline), title: Text('Profil saya'))),
              if (approved) PopupMenuItem(value: 'data-saver', child: ListTile(leading: const Icon(Icons.data_saver_on), title: Text(dataSaverMenuLabel))),
               if (approved) const PopupMenuItem(value: 'umkm', child: ListTile(leading: Icon(Icons.storefront_outlined), title: Text('UMKM Alumni'))),
              if (approved) const PopupMenuItem(value: 'saved', child: ListTile(leading: Icon(Icons.bookmark_border), title: Text('Tersimpan'))),
              if (approved && !legacyBackend) const PopupMenuItem(value: 'announcement', child: ListTile(leading: Icon(Icons.campaign_outlined), title: Text('Pengumuman'))),
              if (approved && !legacyBackend) const PopupMenuItem(value: 'agenda', child: ListTile(leading: Icon(Icons.event_outlined), title: Text('Agenda alumni'))),
              if (approved) const PopupMenuItem(value: 'konsul', child: ListTile(leading: Icon(Icons.location_city_outlined), title: Text('Konsul'))),
              if (approved && !legacyBackend) PopupMenuItem(value: 'inbox', child: ListTile(leading: const Icon(Icons.mail_outline), title: Text(inboxUnread > 0 ? 'Inbox ($inboxUnread)' : 'Inbox'))),
              if (approved && managementRole != null) PopupMenuItem(value: 'admin', child: ListTile(leading: const Icon(Icons.admin_panel_settings_outlined), title: Text(managementRole!.title))),
              if (approved && managementRoleChecking)
                const PopupMenuItem(value: 'retry-role', enabled: false, child: ListTile(leading: Icon(Icons.hourglass_top), title: Text('Memeriksa jabatan…'))),
              if (approved && managementRoleUnavailable)
                const PopupMenuItem(value: 'retry-role', child: ListTile(leading: Icon(Icons.refresh), title: Text('Periksa ulang jabatan'))),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'privacy', child: ListTile(leading: Icon(Icons.privacy_tip_outlined), title: Text('Kebijakan Privasi'))),
              const PopupMenuItem(value: 'terms', child: ListTile(leading: Icon(Icons.description_outlined), title: Text('Ketentuan Layanan'))),
              const PopupMenuItem(value: 'delete-account', child: ListTile(leading: Icon(Icons.person_remove_outlined), title: Text('Hapus akun'))),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'logout', enabled: !busy, child: const ListTile(leading: Icon(Icons.logout), title: Text('Keluar'))),
            ],
          )
        ]),
        body: Builder(builder: (context) {
          final items = <Widget>[
          if (famAndroidBrowser && (!approved || tab == 0))
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: OutlinedButton.icon(onPressed: openInstalledFamApp,
                icon: const Icon(Icons.open_in_new), label: const Text('Buka aplikasi FAMEDIA'))),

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
              if (!approved) guestReaderButton(),
              if (approved && tab == 0) ...[
                if (!desktop && !legacyBackend) ...[
                  FamBulletinShortcuts(
                    onAnnouncements: () => openBulletin(),
                    onAgenda: () => openBulletin(agenda: true),
                  ),
                  Divider(height: 1, thickness: 0.6, color: colors.outlineVariant),
                ],
                if (desktop) Container(color: colors.surface, child: Padding(padding: const EdgeInsets.all(14), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  avatar(membership?['display_name']?.toString() ?? 'Alumni', uid: user.id),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    CallbackShortcuts(bindings: {const SingleActivator(LogicalKeyboardKey.enter): () { unawaited(submitFeed()); }}, child: TextField(controller: post, focusNode: composerFocus, minLines: 1, maxLines: 8, maxLength: 2000, textInputAction: TextInputAction.send, onSubmitted: (_) => unawaited(submitFeed()), decoration: const InputDecoration(hintText: 'Apa yang sedang terjadi?', helperText: 'Draf teks disimpan di perangkat ini', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 10), counterText: ''))),
                    if (sharingAvailable && !legacyBackend)
                      visibilityPicker(feedPublic, busy || feedSubmitting ? null : (value) async {
                        if (value && !await confirmPublicSharing()) return;
                        if (mounted && db.auth.currentUser?.id == user.id) setState(() => feedPublic = value);
                      }),
                    FamYoutubeDraftPreview(controller: post, manual: dataSaver),
                    if (pollOptions != null)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(pollOptions!.join(' · ')),
                        subtitle: Text('Polling · $pollHours jam'),
                        trailing: IconButton(tooltip: 'Hapus polling', icon: const Icon(Icons.close),
                          onPressed: busy ? null : () => setState(() => pollOptions = null)),
                        onTap: busy ? null : editPoll,
                      ),
                    Divider(height: 16, thickness: 0.6, color: colors.outlineVariant),
                    ValueListenableBuilder<TextEditingValue>(valueListenable: post, builder: (context, value, _) => Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      IconButton(tooltip: 'Promosi usaha', icon: const Icon(Icons.storefront_outlined), onPressed: busy ? null : () => openPostComposer(user.id, membership?['display_name']?.toString() ?? 'Alumni', promote: true)),
                      if (canAttachPostPhoto) IconButton(
                        tooltip: 'Posting foto', icon: const Icon(Icons.image_outlined),
                        onPressed: busy ? null : () => openPostComposer(
                          user.id, membership?['display_name']?.toString() ?? 'Alumni', fromFeed: true, pickPhoto: true,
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
                if (!desktop) ValueListenableBuilder<TextEditingValue>(
                  valueListenable: post,
                  builder: (context, value, child) => value.text.trim().isEmpty
                      ? const SizedBox.shrink()
                      : ListTile(
                          key: const ValueKey('mobile-resume-post-draft'),
                          leading: const Icon(Icons.edit_note),
                          title: const Text('Lanjutkan draf'),
                          subtitle: Text(value.text, maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: busy || feedSubmitting || pendingPostText.isNotEmpty ? null : () => openPostComposer(
                            user.id, membership?['display_name']?.toString() ?? 'Alumni', fromFeed: true),
                        ),
                ),
                if (posts.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada cerita. Mulai berbagi!'))),
                Divider(height: 1, thickness: 0.6, color: colors.outlineVariant),

              ],
              if (approved && tab == 6) ...[
                Container(
                  margin: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('BELANJA SESAMA ALUMNI', style: TextStyle(color: colors.primary,
                      fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .7)),
                    const SizedBox(height: 4),
                    Text('UMKM Alumni', style: TextStyle(color: colors.onSecondaryContainer,
                      fontSize: 25, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 5),
                    Text('Temukan produk dan jasa dari sesama alumni.', style: TextStyle(color: colors.onSecondaryContainer)),
                    const SizedBox(height: 12),
                    FilledButton.icon(onPressed: busy ? null : () => openPostComposer(user.id,
                      membership?['display_name']?.toString() ?? 'Alumni', promote: true),
                      icon: const Icon(Icons.add_business_outlined), label: const Text('Promosikan usaha')),
                  ]),
                ),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Wrap(spacing: 6, runSpacing: 4, children: [
                    for (final category in <String?>[null, ...famUmkmCategories])
                      ChoiceChip(label: Text(category ?? 'Semua'), selected: category == promotionCategory,
                        onSelected: busy ? null : (_) {
                          if (promotionCategory == category) return;
                          setState(() { promotionCategory = category; promotions = []; morePromotions = false; });
                          unawaited(run(() => loadPromotions()));
                        }),
                  ])),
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
                      hintText: 'Cari di FAM FAALUJA',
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
                          directorySearchEditor.text = search;
                          directoryFilter = FamDirectoryFilter.all;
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
                          color: exploreMode == entry.$1 ? colors.primary : colors.outlineVariant,
                          width: exploreMode == entry.$1 ? 2 : 1))),
                        child: Text(entry.$2, style: TextStyle(fontSize: 13, fontWeight: exploreMode == entry.$1 ? FontWeight.w700 : FontWeight.w500)),
                      ),
                    )),
                ]),
                if (exploreMode == 0 && activePostSearch.isEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(24),
                    color: colors.surfaceContainerLow,
                    child: Row(children: [
                      famLogo(64),
                      const SizedBox(width: 16),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Jelajahi FAM FAALUJA', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: colors.primary)),
                        SizedBox(height: 6),
                        Text('Satu almamater, sejuta cerita. Temukan kabar dan kegiatan keluarga alumni.'),
                      ])),
                    ]),
                  ),
                  ListTile(leading: const Icon(Icons.location_city_outlined), title: const Text('Konsul'),
                    subtitle: const Text('Temukan alumni berdasarkan daerah'), trailing: const Icon(Icons.chevron_right), onTap: openKonsul),
                  ListTile(leading: const Icon(Icons.storefront_outlined), title: const Text('UMKM Alumni'),
                    trailing: const Icon(Icons.chevron_right), onTap: () => selectTab(6)),
                  ListTile(leading: const Icon(Icons.work_outline), title: const Text('Lowongan pekerjaan'),
                    trailing: const Icon(Icons.chevron_right), onTap: () {
                      postSearch = 'lowongan';
                      postSearchEditor.text = postSearch;
                      run(() => searchPosts());
                    }),
                  if (!legacyBackend) ...[
                    ListTile(leading: const Icon(Icons.campaign_outlined), title: const Text('Pengumuman'), trailing: const Icon(Icons.chevron_right), onTap: () => openBulletin()),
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
                    OutlinedButton.icon(onPressed: busy ? null : openKonsul,
                      icon: const Icon(Icons.location_city_outlined), label: const Text('Jelajahi Konsul')),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, children: [
                      for (final filter in FamDirectoryFilter.values)
                        if (!legacyBackend || filter != FamDirectoryFilter.cohort)
                          ChoiceChip(
                            label: Text(switch (filter) {
                              FamDirectoryFilter.all => 'Semua',
                              FamDirectoryFilter.cohort => 'Angkatan',
                              FamDirectoryFilter.graduation => 'Tahun lulus',
                            }),
                            selected: directoryFilter == filter,
                            onSelected: busy ? null : (_) {
                              setState(() => directoryFilter = filter);
                              run(() => refreshDirectory());
                            },
                          ),
                    ]),
                    const SizedBox(height: 8),
                    TextField(
                      key: ValueKey('search-$school'),
                      controller: directorySearchEditor,
                      keyboardType: directoryFilter == FamDirectoryFilter.all ? TextInputType.text : TextInputType.number,
                      enabled: !busy,
                      onChanged: (value) => search = value,
                      onSubmitted: (_) => run(() => refreshDirectory()),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: switch (directoryFilter) {
                          FamDirectoryFilter.all => 'Cari nama, @username, kota atau profesi',
                          FamDirectoryFilter.cohort => 'Masukkan nomor angkatan',
                          FamDirectoryFilter.graduation => 'Masukkan tahun kelulusan',
                        },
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
                if (!busy && directory.isEmpty)
                  Padding(padding: const EdgeInsets.all(20), child: Text(
                    activeDirectoryFilter == FamDirectoryFilter.cohort && activeSearch.isEmpty ? 'Masukkan nomor angkatan untuk mencari alumni.' :
                    activeDirectoryFilter == FamDirectoryFilter.graduation && activeSearch.isEmpty ? 'Masukkan tahun kelulusan untuk mencari alumni.' :
                    'Belum ada alumni yang cocok. Coba kata kunci atau filter lain.')),
                for (final d in directory) ...[
                  const Divider(indent: 16, endIndent: 16),
                  ListTile(
                    onTap: () => openAlumniProfile(d['user_id'] as String),
                    leading: avatar(d['display_name'].toString(), uid: d['user_id'].toString()),
                    title: Wrap(spacing: 5, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              Text(d['display_name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                              if (feedRoleBadges.containsKey(d['user_id'].toString())) feedRoleBadge(d['user_id'].toString()),
                            ]),
                    trailing: legacyBackend || d['user_id'] == user.id ? null : PopupMenuButton<String>(
                      enabled: !busy,
                      onSelected: (kind) => setMemberPreference(d['user_id'], d['display_name'], kind),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'mute', child: Text('Mute alumni')),
                        PopupMenuItem(value: 'block', child: Text('Blokir alumni')),
                      ],
                    ),
                    subtitle: Text([
                      if (!legacyBackend && d['mention_handle'] != null) '@${d['mention_handle']}',
                      if (d['cohort_number'] != null) 'Angkatan ${d['cohort_number']}',
                      if (d['graduation_year'] != null) 'Lulus ${d['graduation_year']}',
                      d['city'], d['profession'],
                    ].where((value) => value != null && value.toString().isNotEmpty).join(' • ')),
                  ),
                ],
                if (moreDirectory) OutlinedButton(onPressed: busy ? null : () => run(() => refreshDirectory(append: true)), child: const Text('Muat 30 alumni berikutnya')),
              ],
              if (approved && tab == 3) ...[
                if (!desktop) heading('Notifikasi', 'AKTIVITAS ALUMNI'),
                if (notificationError) const Padding(padding: EdgeInsets.all(16), child: Text('Notifikasi belum dapat dimuat. Tarik untuk mencoba lagi.')),
                if (!notificationError && inboxUnread == 0 && notifications.isEmpty && mentionNotifications.isEmpty && (!isAdmin || registrationNotifications.isEmpty)) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada notifikasi baru.')),
                if (notificationUser == user.id) ...buildNotificationGroups(),
              ],
              if (approved && tab == 2) ...[
                AlumniProfileHeader(
                  profile: {
                    ...membership!,
                    'verified_management_role': managementRoleBadge,
                  },
                  avatar: avatar(membership['display_name']?.toString() ?? 'Alumni', radius: 48, uid: user.id),
                   loadAvatarPhoto: () async {
                     final sid = school;
                     return sid == null ? null : loadFullProfileAvatar(user.id, user.id, sid);
                   },
                  email: user.email,
                  editable: true,
                  showPreferences: !legacyBackend,
                  onEdit: busy ? null : editProfile,
                  banner: profileBanner(user.id, user.id),
                  onBannerEdit: busy ? null : editBanner,
                  onAvatarEdit: busy ? null : () => run(uploadAvatar),
                  onPreferences: busy ? null : openMemberPreferences,
                ),
                if (managementRoleUnavailable)
                  ListTile(
                    leading: const Icon(Icons.refresh),
                    title: const Text('Periksa ulang jabatan'),
                    subtitle: const Text('Hak akses belum dapat diverifikasi.'),
                    onTap: retryManagementRole,
                  ),
                ListTile(
                  leading: const Icon(Icons.person_remove_outlined),
                  title: const Text('Hapus akun'),
                  subtitle: const Text('Ajukan penghapusan akun dan data terkait'),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => openPolicyPage('/hapus-akun/'),
                ),
                profileActivity(school!, user.id, user.id, membership['display_name']?.toString() ?? 'Alumni',
                  pinId: membership['pinned_post_id'] as String?, role: switch (managementRole) {
                    FamManagementRole.superAdmin => 'super_admin',
                    FamManagementRole.admin => 'admin',
                    FamManagementRole.moderator => 'moderator',
                    null => null,
                  }),
              ],
            ],
        ];
          final showFeed = approved && tab == 0 && loadedUser == user.id;
          final displayedPosts = activeTimelineTopic == null
              ? (smartTimeline ? rankedFeedPosts : posts)
              : posts.where((p) => matchesTimelineTopic(p, activeTimelineTopic!)).toList();
          if (showFeed) for (final entry in pendingPostText.entries.toList().reversed) {
            items.add(ListTile(key: ValueKey('pending-post-${entry.key}'), title: Text(entry.value), subtitle: const Text('Mengirim…')));
          }
          final scrollContent = RefreshIndicator(onRefresh: () => run(load), child: NotificationListener<ScrollNotification>(onNotification: (n) {
            if (showFeed && n.depth == 0 && n.metrics.extentAfter < (effectiveDataSaver ? 900 : feedPrefetchDistance) && !feedError && !busy && !feedLoading && moreFeed) {
              WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) loadMoreFeed(); });
            }
            return false;
          }, child: ListView.builder(primary: desktop, key: PageStorageKey('page-$tab'), physics: const AlwaysScrollableScrollPhysics(), padding: desktop || tab == 2 ? EdgeInsets.zero : tab == 0 ? const EdgeInsets.only(bottom: 88) : const EdgeInsets.all(12), itemCount: items.length + (showFeed ? displayedPosts.length + 1 : 0), itemBuilder: (context, index) {
            if (index < items.length) return items[index];
            final i = index - items.length;
            if (i < displayedPosts.length) return feedCard(displayedPosts[i]);
            if (activeTimelineTopic != null && displayedPosts.isEmpty && !moreFeed && !feedLoading) return const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada postingan yang cocok dengan topik ini.')));
            if (feedLoading) return const SizedBox(height: 32);
            if (moreFeed) return TextButton(onPressed: busy ? null : loadMoreFeed, child: Text(feedError ? 'Coba lagi' : 'Muat postingan berikutnya'));
            return const SizedBox(height: 24);
          })));
          final center = showFeed ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Material(
                key: const ValueKey('sticky-timeline-tabs'),
                color: colors.surface,
                child: Column(
                  children: [
                    Row(children: [
                      Expanded(child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          for (final entry in ['Untuk Anda', 'Terbaru', ...pinnedTimelineTopics])
                            Semantics(
                              button: true,
                              selected: activeTimelineTopic == entry || (activeTimelineTopic == null && (entry == 'Untuk Anda' && smartTimeline || entry == 'Terbaru' && !smartTimeline)),
                              child: InkWell(
                                hoverColor: colors.onSurface.withValues(alpha: 0.035),
                                onTap: () => setState(() {
                                  activeTimelineTopic = timelineTopics.containsKey(entry) ? entry : null;
                                  if (activeTimelineTopic == null) smartTimeline = entry == 'Untuk Anda';
                                }),
                                child: SizedBox(
                                  height: 54,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Expanded(child: Center(child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 22),
                                        child: Text(entry, style: TextStyle(fontSize: 15,
                                          fontWeight: (activeTimelineTopic == entry || (activeTimelineTopic == null && (entry == 'Untuk Anda' && smartTimeline || entry == 'Terbaru' && !smartTimeline))) ? FontWeight.w700 : FontWeight.w500,
                                          color: colors.onSurface,
                                        )),
                                      ))),
                                      Container(height: 4, width: 80, decoration: BoxDecoration(
                                        color: (activeTimelineTopic == entry || (activeTimelineTopic == null && (entry == 'Untuk Anda' && smartTimeline || entry == 'Terbaru' && !smartTimeline))) ? colors.primary : Colors.transparent,
                                        borderRadius: BorderRadius.circular(2),
                                      )),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ]),
                      )),
                      IconButton(tooltip: 'Atur timeline', onPressed: openTimelineTopics, icon: const Icon(Icons.add)),
                    ]),
                    Divider(height: 1, thickness: 0.6, color: colors.outlineVariant),
                  ],
                ),
              ),
              Expanded(child: scrollContent),
            ],
          ) : scrollContent;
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
  const FamAdminPage({super.key, required this.sid, required this.openReports,
    required this.openAnnouncements, required this.openAgenda, required this.openDirectory, this.openPosts, this.openComments, this.canEditQuota = false}) : quotaOnly = false;
  const FamAdminPage.quotaOnly({super.key, required this.sid, this.canEditQuota = false})
    : quotaOnly = true, openReports = null, openAnnouncements = null, openAgenda = null, openDirectory = null, openPosts = null, openComments = null;
  final bool quotaOnly;
  final bool canEditQuota;
  final String sid;
  final Future<void> Function()? openReports, openAnnouncements, openAgenda, openDirectory, openPosts, openComments;
  @override
  State<FamAdminPage> createState() => _FamAdminPageState();
}
class _FamAdminPageState extends State<FamAdminPage> {
  final ScrollController adminScroll = ScrollController();
  bool openingMetric = false;
  List<Map<String,dynamic>> rows = [];
  bool loading = true;
  bool more = false;
  String error = '';
  Map<String, dynamic> stats = {};
  bool statsError = false;
  Map<String, dynamic> quotaStats = {};
  bool quotaError = false;
  bool quotaRefreshing = false;
  Timer? quotaRefreshTimer;

  bool savingMediaOverride = false;

  Future<void> editMediaOverride(int current) async {
    if (!widget.canEditQuota) return;
    var mode = current;
    var reason = '';
    final result = await showDialog<(int, String)>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('Pembatasan media sementara'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Berlaku hingga 2 jam. Pembatasan otomatis tetap mengikuti hasil pengukuran.'),
          const SizedBox(height: 12),
          DropdownButton<int>(
            value: mode,
            isExpanded: true,
            items: const [
              DropdownMenuItem(value: 0, child: Text('Ikuti pengukuran otomatis')),
              DropdownMenuItem(value: 2, child: Text('Muat foto secara manual')),
              DropdownMenuItem(value: 3, child: Text('Batasi unggah foto')),
              DropdownMenuItem(value: 4, child: Text('Jeda layanan foto')),
            ],
            onChanged: (next) => update(() => mode = next ?? mode),
          ),
          TextField(
            maxLength: 240,
            decoration: const InputDecoration(labelText: 'Alasan perubahan'),
            onChanged: (value) => update(() => reason = value.trim()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(
            onPressed: reason.length < 8 ? null : () => Navigator.pop(context, (mode, reason)),
            child: const Text('Terapkan'),
          ),
        ],
      )),
    );
    if (result == null || !mounted || savingMediaOverride) return;
    setState(() => savingMediaOverride = true);
    try {
      await db.rpc('fam_set_media_quota_override', params: {
        'sid': widget.sid, 'requested_mode': result.$1, 'reason': result.$2,
      });
      if (mounted) await loadQuota();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pembatasan media gagal disimpan. Coba lagi.')),
      );
    } finally {
      if (mounted) setState(() => savingMediaOverride = false);
    }
  }

  Future<void> loadQuota() async {
    if (quotaRefreshing) return;
    quotaRefreshing = true;
    try {
      final result = await db.rpc('fam_quota_dashboard', params: {'sid': widget.sid}) as Map<String, dynamic>;
      if (mounted) setState(() { quotaStats = result; quotaError = false; });
    } catch (_) {
      if (mounted) setState(() { quotaStats = {}; quotaError = true; });
    } finally {
      quotaRefreshing = false;
    }
  }

  Widget appEgressPanel(Map<String, dynamic> data) {
    final reports = data['reports'] as num?;
    final last = DateTime.tryParse('${data['last_observed']}')?.toLocal();
    final first = DateTime.tryParse('${data['first_observed']}')?.toLocal();
    final cached = data['cached_bytes'] as num?;
    final uncached = data['uncached_bytes'] as num?;
    final unclassified = data['unclassified_bytes'] as num?;
    String amount(num n) => '${(n / 1000000).toStringAsFixed(2)} MB';
    String date(DateTime d) => d.toString().substring(0, 16);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Bandwidth terpantau aplikasi', style: TextStyle(fontWeight: FontWeight.w700)),
        const Text('Estimasi respons HTTP SDK · 30 hari terakhir, bukan kuota tagihan'),
        if (reports == null || last == null || cached == null || uncached == null || unclassified == null)
          const Text('Menunggu laporan pertama dari aplikasi yang mendukung pengukuran.')
        else ...[
          Text('Total terpantau: ${amount(cached + uncached + unclassified)}'),
          Text('Tanpa cache (terklasifikasi): ${amount(uncached)}'),
          Text('Dari cache (terklasifikasi): ${amount(cached)}'),
          Text('Cache tidak diketahui: ${amount(unclassified)}'),
          if (first != null) Text('Terpantau sejak ${date(first)}'),
          Text('Laporan terakhir ${date(last)} · ${reports.toInt()} laporan'),
          if (DateTime.now().difference(last) > const Duration(days: 1))
            const Text('Tidak ada laporan baru dalam 24 jam terakhir.'),
        ],
        const Text('Diperbarui berkala saat aplikasi aktif. Tidak mencakup semua trafik Supabase, termasuk Realtime dan klien lama; tidak mengubah pembatasan kuota.'),
      ]),
    );
  }

  Widget cleanupHealthPanel(Map<String, dynamic> health) {
    final mode = health['mode'];
    final candidates = health['candidates'] as num?;
    final queued = health['queued'] as num?;
    final verified = DateTime.tryParse('${health['verified_preview_at']}')?.toLocal();
    final lastBatch = DateTime.tryParse('${health['last_batch_at']}')?.toLocal();
    final armed = health['auto_enable_after_preview'] == true;
    final status = switch (mode) {
      'live' => 'Aktif',
      'dry-run' when armed => 'Menunggu verifikasi dry-run',
      'dry-run' => 'Dry-run',
      'off' => 'Nonaktif',
      _ => 'Belum tersedia',
    };
    return Padding(padding: const EdgeInsets.only(top: 14, bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Retensi foto R2', style: TextStyle(fontWeight: FontWeight.w700)),
        Text(status),
        if (candidates != null && queued != null)
          Text('${candidates.toInt()} kandidat · ${queued.toInt()} dalam antrean'),
        if (mode == 'dry-run' && candidates == 0)
          const Text('Belum ada postingan yang memenuhi syarat retensi. Tidak ada penghapusan.'),
        if (verified != null) Text('Dry-run terverifikasi: ${verified.toString().substring(0, 16)}'),
        if (lastBatch != null) Text('Batch terakhir: ${lastBatch.toString().substring(0, 16)} · ${health['last_outcome'] ?? 'Menunggu hasil'}'),
      ]));
  }

  Widget quotaPanel() {
    final metrics = quotaStats['metrics'] as List?;
    final mode = (quotaStats['mode'] as num?)?.toInt();
    return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('FAM Zero Bill Guard', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (quotaError)
          const Text('Data kuota belum tersedia. Muat ulang untuk mencoba lagi.')
        else if (quotaStats.isEmpty)
          const Text('Memuat pemantauan kuota…')
        else ...[
          if (mode != null)
            Text('Pembatasan komunitas: ${quotaStatus(mode)}', style: const TextStyle(fontWeight: FontWeight.bold)),
          if (quotaStats['media_read_mode'] case final num read)
            Text('Foto otomatis: ${read < 2 && (mode ?? 0) < 2 ? 'Aktif' : 'Manual'} · Mode media ${quotaStatus(read.toInt())}'),
          if (quotaStats['media_write_mode'] case final num write)
            Text('Unggah foto: ${write < 3 ? 'Diizinkan' : 'Dibatasi'} · Mode unggah ${quotaStatus(write.toInt())}'),
          if (quotaStats['manual_mode'] case final num manual when manual > 0)
            Text('Pembatasan darurat manual aktif: ${quotaStatus(manual.toInt())}'),
          if (quotaStats['media_override'] case final Map<String, dynamic> control) ...[
            if (control['expires_at'] case final String expiry)
              Text('Pembatasan media berakhir ${DateTime.parse(expiry).toLocal().toString().substring(0, 16)}'),
            if (!widget.canEditQuota) const Text('Hanya Super Admin yang dapat mengubah pembatasan media.'),
            if (widget.canEditQuota) OutlinedButton(
              onPressed: savingMediaOverride ? null : () => editMediaOverride((control['mode'] as num).toInt()),
              child: const Text('Atur pembatasan media'),
            ),
          ],
          if (quotaStats['app_egress'] case final Map<String, dynamic> egress)
            appEgressPanel(egress),
          if (quotaStats['cleanup_health'] case final Map<String, dynamic> health)
            cleanupHealthPanel(health),
          if (metrics == null)
            const Text('Rincian kuota belum tersedia.')
          else
            for (final item in metrics.whereType<Map<String, dynamic>>()) quotaMetric(item),
        ],
      ],
    )));
  }

  String quotaStatus(int mode) => switch (mode) {
    0 => 'Normal',
    1 => 'Hemat',
    2 => 'Hemat maksimum',
    3 => 'Pembatasan',
    _ => 'Pemeliharaan',
  };

  Widget quotaMetric(Map<String, dynamic> item) {
    final id = item['id'] as String;
    final used = item['used'] as num?;
    final limit = item['limit'] as num?;
    final estimate = item['estimated_upper'] as num?;
    final mode = (item['mode'] as num?)?.toInt();
    final stale = item['stale'] == true;
    final reset = DateTime.tryParse('${item['reset_at']}');
    final checked = DateTime.tryParse('${item['checked_at']}')?.toLocal();
    final ratio = used != null && limit != null ? used / limit : null;
    final forecast = FamQuotaForecast.fromMetric(item, DateTime.now());
    final label = switch (id) {
      'database_bytes' => 'Database Supabase',
      'storage_bytes' => 'Storage Supabase',
      'supabase_uncached_egress' => 'Egress Supabase tanpa cache',
      'supabase_cached_egress' => 'Egress Supabase dari cache',
      'r2_storage_bytes' => 'Kapasitas R2',
      'r2_class_a' => 'Operasi R2 Kelas A',
      'r2_class_b' => 'Operasi R2 Kelas B',
      'worker_requests' => 'Permintaan Cloudflare Workers',
      'github_actions_minutes' => 'Menit GitHub Actions',
      'github_actions_cache_bytes' => 'Cache GitHub Actions',
      'github_actions_artifact_bytes' => 'Artefak GitHub Actions',
      'fcm_messages' => 'Pesan Firebase Cloud Messaging',
      _ => id,
    };
    final bytes = id.endsWith('_bytes') || id.endsWith('egress');
    String amount(num value) => bytes ? '${(value / 1000000).toStringAsFixed(2)} MB' : value.toString();
    String date(DateTime value) => value.toString().substring(0, 16);
    final source = switch (item['source']) {
      'provider' => 'Metrik penyedia',
      'database' => 'Pengukuran database',
      'estimate' => 'Estimasi',
      _ => 'Sumber belum tersedia',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (used == null) ...[
          Text(limit == null ? 'Belum terukur' : 'Belum terukur · Batas ${amount(limit)}'),
          if (item['scope'] == 'egress')
            const Text('Tidak dihitung sebagai 0%. Mode minimal Hemat berlaku. Periksa Usage di dashboard Supabase.'),
        ]
        else if (stale)
          Text('Kedaluwarsa · Pengukuran terakhir ${amount(used)}')
        else if (limit != null && ratio != null) ...[
          Text('Terpakai ${amount(used)} dari ${amount(limit)} · ${(ratio * 100).toStringAsFixed(1)}%'),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: ratio.clamp(0.0, 1.0).toDouble()),
          Text('Sisa ${amount((limit - used).clamp(0, limit))} · ${quotaStatus(mode ?? 0)}'),
          if (estimate != null && estimate > used)
            Text('Estimasi pembatasan termasuk reservasi ${amount(estimate)}'),
        ] else
          Text('Terpakai ${amount(used)} · Batas belum tersedia'),
        Text([
          source,
          if (checked != null) 'Diperbarui ${date(checked)}',
          if (reset != null) 'Reset ${date(reset.toUtc())} UTC'
          else if (item['cadence'] == 'capacity') 'Kapasitas tersimpan'
          else 'Waktu reset belum tersedia',
        ].join(' · ')),
        if (forecast != null) ...[
          Text('Prediksi akhir siklus: ${amount(forecast.projected.round())} · ${(forecast.ratio * 100).toStringAsFixed(1)}% dari batas'),
          if (forecast.exhaustion case final DateTime exhaustion)
            Text('Perkiraan mencapai batas: ${date(exhaustion.toLocal())}', style: const TextStyle(fontWeight: FontWeight.bold)),
          if (forecast.ratio >= .75)
            const Text('Peringatan dini: laju terukur berpotensi mendekati batas. Tinjau penggunaan.'),
          const Text('Prakiraan linear, bukan tagihan atau jaminan.'),
        ],
        if ((mode ?? 0) >= 3)
          const Text('Mendekati batas operasional. Periksa potensi biaya di dashboard penyedia.'),
      ]),
    );
  }

  Future<void> loadStats() async {
    try {
      final result = await db.rpc('fam_dashboard', params: {'sid': widget.sid}) as Map<String, dynamic>;
      if (mounted) setState(() { stats = result; statsError = false; });
    } catch (_) {
      if (mounted) setState(() { stats = {}; statsError = true; });
    }
  }

  @override
  void initState() {
    super.initState();
    refresh();
    quotaRefreshTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) unawaited(loadQuota());
    });
  }
  @override
  void dispose() {
    quotaRefreshTimer?.cancel();
    adminScroll.dispose();
    super.dispose();
  }
  Future<void> refresh({bool append = false}) async {
    setState(() { loading = true; error = ''; });
    if (widget.quotaOnly) {
      await loadQuota();
      if (mounted) setState(() => loading = false);
      return;
    }
    if (!append) { unawaited(loadStats()); unawaited(loadQuota()); }
    try {
      final result = await db.rpc('fam_pending',params:{'sid':widget.sid,'page_offset':append ? rows.length : 0});
      final next = (result as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
      if (mounted) setState(() { rows = append ? [...rows,...next] : next; more = next.length == 30; });
    } catch (_) { if (mounted) setState(() {
      rows = [];
      more = false;
      error = 'Tidak dapat memuat pendaftaran. Periksa hak akses dan koneksi.';
    }); }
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
  Future<void> reviewPending() async {
    if (adminScroll.hasClients) {
      await adminScroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
    if (mounted && !loading) await refresh();
  }

  Future<void> navigateMetric(Future<void> Function() action) async {
    if (openingMetric) return;
    setState(() => openingMetric = true);
    try {
      await action();
      if (mounted) await loadStats();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rincian tidak dapat dibuka. Coba lagi.')),
      );
    } finally {
      if (mounted) setState(() => openingMetric = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    appBar: AppBar(
      backgroundColor: Theme.of(context).colorScheme.surface,
      title: const Text('Admin FAM', style: TextStyle(fontWeight: FontWeight.w800)),
      actions: [
        IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => refresh(), icon: const Icon(Icons.refresh)),
        const SizedBox(width: 8),
      ],
    ),
    body: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: ListView(
        controller: adminScroll,
        padding: const EdgeInsets.all(16),
        children: [
          if (!widget.quotaOnly) ...[
          Text('Pendaftaran anggota', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('Tinjau data calon alumni sebelum menyetujui atau menolak.', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          if (stats['pending'] is num)
            Text('${stats['pending']} menunggu pemeriksaan', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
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
          const SizedBox(height: 16),
          const Text('Statistik komunitas', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Ketuk setiap kartu untuk melihat atau mengelola rinciannya.'),
          const SizedBox(height: 12),
          if (statsError) const Text('Statistik gagal dimuat. Ketuk muat ulang untuk mencoba lagi.'),
          if (stats.isNotEmpty) LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 560 ? 3 : (constraints.maxWidth >= 300 ? 2 : 1);
            final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final (metric, action) in <(FamDashboardMetric, Future<void> Function()?)>[
                (FamDashboardMetric.approved, widget.openDirectory),
                (FamDashboardMetric.pending, reviewPending),
                (FamDashboardMetric.posts, widget.openPosts),
                (FamDashboardMetric.comments, widget.openComments),
                (FamDashboardMetric.reports, widget.openReports),
                (FamDashboardMetric.announcements, widget.openAnnouncements),
                (FamDashboardMetric.agenda, widget.openAgenda),
              ])
                SizedBox(
                  width: width,
                  child: FamStatisticCard(
                    key: ValueKey('admin-${metric.field}'),
                    metric: metric,
                    value: stats[metric.field],
                    onTap: action == null || openingMetric ? null : () => navigateMetric(action),
                  ),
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
              onTap: action == null || openingMetric ? null : () => navigateMetric(action),
            ),
            const Divider(height: 1),
          ],
          const SizedBox(height: 22),
          ],
          quotaPanel(),
        ],
      ),
    )),
  );
}

class FamReportsPage extends StatefulWidget {
  const FamReportsPage({super.key,required this.sid,this.openProfile,this.initialKind = 'post'});
  final String sid;
  final Future<void> Function(String target)? openProfile;
  final String initialKind;
  @override
  State<FamReportsPage> createState()=>_FamReportsPageState();
}
class _FamReportsPageState extends State<FamReportsPage> {
  List<Map<String,dynamic>> rows = [];
  bool busy = false;
  late String reportKind = {'post','comment','profile','message'}.contains(widget.initialKind) ? widget.initialKind : 'post';
  bool get comments => reportKind == 'comment';
  bool get profiles => reportKind == 'profile';
  bool get messageReports => reportKind == 'message';
  String error = '';
  @override
  void initState() { super.initState(); refresh(); }

  Future<void> refresh() async {
    final viewer = db.auth.currentUser?.id;
    if (viewer == null) return;
    setState(() { busy = true; error = ''; rows = []; });
    try {
      final result = await db.rpc(messageReports ? 'fam_dm_reports_pending' : profiles ? 'fam_pending_profile_reports' : comments ? 'fam_pending_comment_reports' : 'fam_reports_pending', params: {'sid': widget.sid});
      if (mounted && db.auth.currentUser?.id == viewer) setState(() {
        rows = (result as List).map((v) => Map<String,dynamic>.from(v as Map)).toList();
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Gagal memuat laporan. Coba muat ulang.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resolve(Map<String,dynamic> row, bool remove) async {
    final viewer = db.auth.currentUser?.id;
    final kind = reportKind;
    final isComment = comments;
    final isProfile = profiles;
    final isMessage = messageReports;
    if (viewer == null || busy || ((isProfile || isMessage) && remove)) return;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(remove ? (isComment ? 'Hapus isi komentar?' : 'Hapus postingan?') : 'Tutup laporan?'),
      content: Text(remove && isComment ? 'Isi komentar akan diganti, tetapi rangkaian balasan tetap tersedia.' : 'Tindakan ini akan dicatat oleh sistem moderasi.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Konfirmasi')),
      ],
    ));
    if (ok != true || !mounted || busy || reportKind != kind || db.auth.currentUser?.id != viewer) return;
    setState(() => busy = true);
    try {
      if (isMessage) {
        await db.rpc('fam_dm_resolve_report', params: {'sid': widget.sid, 'rid': row['id']});
      } else if (isProfile) {
        await db.rpc('fam_resolve_profile_report', params: {'sid': widget.sid, 'rid': row['id']});
      } else if (isComment) {
        await db.rpc('fam_act_comment_report', params: {'sid': widget.sid, 'rid': row['id'], 'decision': remove ? 'remove' : 'resolve'});
      } else {
        await db.rpc(remove ? 'fam_remove_reported_post' : 'fam_resolve_report', params: {'sid': widget.sid, 'rid': row['id']});
      }
      if (mounted && db.auth.currentUser?.id == viewer) await refresh();
    } catch (_) {
      if (mounted) setState(() { busy = false; error = 'Tindakan gagal. Coba lagi.'; });
    } finally {
      if (mounted && busy) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Laporan konten'), actions: [
      IconButton(tooltip: 'Muat ulang', onPressed: busy ? null : refresh, icon: const Icon(Icons.refresh)),
    ]),
    body: ListView(primary: true, padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 8, children: [
        for (final (value, label) in [('post', 'Postingan'), ('comment', 'Komentar'), ('profile', 'Profil'), ('message', 'Pesan')])
          ChoiceChip(label: Text(label), selected: reportKind == value, onSelected: busy ? null : (_) {
            if (reportKind == value) return;
            setState(() => reportKind = value);
            refresh();
          }),
      ]),
      const SizedBox(height: 12),
      if (busy) const LinearProgressIndicator(),
      if (error.isNotEmpty) Text(error),
      if (!busy && error.isEmpty && rows.isEmpty) const Text('Tidak ada laporan terbuka.'),
      for (final row in rows) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(row['body'].toString()),
          const SizedBox(height: 8),
          Text('Alasan: ${row['reason']}'),
          Wrap(spacing: 8, children: [
            if ((profiles || messageReports) && widget.openProfile != null && row['target_id'] is String)
              OutlinedButton(onPressed: busy ? null : () => widget.openProfile!(row['target_id'] as String), child: const Text('Tinjau profil')),
            TextButton(onPressed: busy ? null : () => resolve(row, false), child: const Text('Tutup laporan')),
            if (!profiles && !messageReports) OutlinedButton(onPressed: busy ? null : () => resolve(row, true), child: Text(comments ? 'Hapus isi komentar' : 'Hapus postingan')),
          ]),
        ],
      ))),
    ]),
  );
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

/// Compact role marker that distinguishes an activity from its discussion
/// without relying on colour alone.
class _PostKindLabel extends StatelessWidget {
  const _PostKindLabel({required this.label, required this.icon});
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center, spacing: 4,
      children: [
        Icon(icon, size: 12, color: colors.onSurfaceVariant),
        Text(label, style: TextStyle(fontSize: 10.5, letterSpacing: .65,
          fontWeight: FontWeight.w700, color: colors.onSurfaceVariant)),
      ],
    );
  }
}

class _CommentPanel extends StatelessWidget {
  const _CommentPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 5, 10, 12),
      padding: const EdgeInsets.fromLTRB(9, 5, 9, 9),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: child,
    );
  }
}

class _CommentSectionHeading extends StatelessWidget {
  const _CommentSectionHeading({this.count, this.trailing});
  final int? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final heading = Semantics(header: true, child: Wrap(
      spacing: 6, crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(Icons.chat_bubble_outline, size: 19, color: colors.primary),
        Text(count == null ? 'Komentar' : 'Komentar ($count)',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: colors.onSurface)),
      ],
    ));
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 5),
      child: LayoutBuilder(builder: (context, constraints) {
        if (trailing == null) return Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: heading);
        final compact = constraints.maxWidth < 430 || MediaQuery.textScalerOf(context).scale(1) > 1.5;
        if (compact) return Wrap(
          alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8, children: [heading, trailing!],
        );
        return Row(children: [Expanded(child: heading), trailing!]);
      }),
    );
  }
}

class _CommentComposerCard extends StatelessWidget {
  const _CommentComposerCard({
    required this.label, required this.child, this.quote, this.onCancel,
  });
  final String label;
  final Widget child;
  final String? quote;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final replying = quote != null;
    return Container(
      key: const ValueKey('comment-composer-card'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: replying ? colors.primary : colors.outlineVariant,
          width: replying ? 1.2 : .8),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Icon(replying ? Icons.reply_rounded : Icons.edit_outlined,
            color: colors.primary, size: 17),
          const SizedBox(width: 6),
          Expanded(child: Text(label, style: TextStyle(fontWeight: FontWeight.w700,
            fontSize: 13, color: colors.onSurface))),
          if (replying)
            IconButton(tooltip: 'Batal membalas komentar', onPressed: onCancel,
              icon: const Icon(Icons.close, size: 18)),
        ]),
        if (quote case final quoted?)
          Container(
            key: const ValueKey('comment-composer-target'),
            margin: const EdgeInsets.only(top: 4, bottom: 7),
            padding: const EdgeInsets.fromLTRB(9, 5, 8, 5),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(left: BorderSide(color: colors.primary, width: 3)),
            ),
            child: Text(quoted, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, height: 1.35, color: colors.onSurfaceVariant)),
          ),
        const SizedBox(height: 6),
        child,
      ]),
    );
  }
}

/// An on-demand, school-scoped discussion inside a profile activity tile.
/// A fresh visible-post read gates every load and send. No comment cache is
/// rendered until that read and the first comment page have succeeded.
class _ProfileInlineDiscussion extends StatefulWidget {
  const _ProfileInlineDiscussion({
    super.key, required this.home, required this.sid, required this.viewer,
    required this.target, required this.postId, this.commentId,
  });

  final _OnlineHomeState home;
  final String sid, viewer, target, postId;
  final String? commentId;

  @override
  State<_ProfileInlineDiscussion> createState() => _ProfileInlineDiscussionState();
}

class _ProfileInlineDiscussionState extends State<_ProfileInlineDiscussion> {
  _OnlineHomeState get home => widget.home;
  bool expanded = false, loading = false, failed = false, unavailable = false;
  bool countReady = false;
  int editorEpoch = 0;
  Map<String, dynamic>? post, olderTarget, replyTarget;
  GlobalKey<_PostReplyEditorState> editorKey = GlobalKey<_PostReplyEditorState>();

  bool get current => mounted && home.mounted && db.auth.currentUser?.id == widget.viewer &&
      home.school == widget.sid && home.members.any((member) =>
        member['school_id'] == widget.sid && member['user_id'] == widget.viewer &&
        member['status'] == 'approved');

  Future<Map<String,dynamic>?> readVisiblePost() async {
    if (!current) return null;
    var query = db.from('posts').select(home.activePostFields)
        .eq('school_id', widget.sid).eq('id', widget.postId);
    if (widget.commentId == null) query = query.eq('author_id', widget.target);
    final row = await query.maybeSingle();
    if (!current || row == null || row['id'] != widget.postId ||
        row['school_id'] != widget.sid ||
        (widget.commentId == null && row['author_id'] != widget.target)) return null;
    return row;
  }

  List<Map<String,dynamic>> get rows {
    final page = home.feedComments[widget.postId] ?? [];
    return [
      ...page,
      if (olderTarget != null && !page.any((row) => row['id'] == olderTarget!['id'])) olderTarget!,
    ];
  }

  void clearPost() {
    final previous = post;
    if (previous != null) home.openPostDetails.remove(previous);
    post = null;
  }

  bool get postInvalidated => post != null && !home.openPostDetails.contains(post);

  @override
  void dispose() {
    clearPost();
    super.dispose();
  }

  void hide() {
    if (!mounted) return;
    setState(() {
      expanded = false;
      editorEpoch++;
      clearPost();
      olderTarget = null;
      replyTarget = null;
      failed = false;
      unavailable = false;
      editorKey = GlobalKey<_PostReplyEditorState>();
    });
  }

  Future<void> load({bool append = false}) async {
    if (!current || loading || !expanded) return;
    setState(() {
      loading = true;
      failed = false;
      unavailable = false;
      if (!append) {
        editorEpoch++;
        countReady = false;
        clearPost();
        olderTarget = null;
        replyTarget = null;
        editorKey = GlobalKey<_PostReplyEditorState>();
      }
    });
    var locked = false;
    Map<String,dynamic>? reading;
    try {
      final visible = await readVisiblePost();
      if (!current || !expanded) return;
      if (visible == null) {
        setState(() { clearPost(); olderTarget = null; unavailable = true; });
        return;
      }
      // Share the post-detail invalidation set: deleting or blocking a post
      // while another route is on top also invalidates this inline thread.
      reading = visible;
      home.openPostDetails.add(visible);
      locked = home.pendingCommentLoads.add(widget.postId);
      if (!locked) throw StateError('Komentar sedang dimuat.');
      final older = await home.loadComments(widget.postId, append: append,
        firstCommentId: append ? null : widget.commentId);
      if (!current || !expanded) return;
      if (!home.openPostDetails.contains(visible)) {
        setState(() { clearPost(); olderTarget = null; unavailable = true; });
        return;
      }
      final page = home.feedComments[widget.postId] ?? [];
      final wanted = widget.commentId;
      // A reply activity must still point to an accessible comment by the
      // profile owner, not a stale or mismatched post/comment pair.
      if (wanted != null) {
        final selected = page.where((row) => row['id'] == wanted).firstOrNull ??
            (append ? olderTarget : older);
        if (selected == null || selected['id'] != wanted || selected['author_id'] != widget.target) {
          setState(() { clearPost(); olderTarget = null; unavailable = true; });
          return;
        }
        final byId = {for (final row in page) row['id']: row};
        final seen = <String>{};
        var parent = selected['parent_id'] as String?;
        while (parent != null && seen.add(parent)) {
          home.expandedReplies.add(parent);
          parent = byId[parent]?['parent_id'] as String?;
        }
      }
      var metricsLoaded = countReady;
      if (!append) {
        try {
          await home.loadMetrics([visible]);
          metricsLoaded = true;
        } catch (_) {
          // A missing count must not disable an otherwise readable thread.
        }
      }
      if (!current || !expanded) return;
      if (!home.openPostDetails.contains(visible)) {
        setState(() { clearPost(); olderTarget = null; unavailable = true; });
        return;
      }
      setState(() {
        clearPost();
        post = visible;
        reading = null; // retain the registered post until collapse/dispose
        countReady = metricsLoaded;
        if (!append) olderTarget = older;
      });
      home.updatePostDetail(() {});
    } catch (_) {
      if (current && expanded) {
        // Fail closed: don't leave previously loaded comments visible after
        // an access or network failure. Retrying revalidates the post.
        setState(() { clearPost(); olderTarget = null; failed = true; });
      }
    } finally {
      if (reading != null) home.openPostDetails.remove(reading);
      if (locked) home.pendingCommentLoads.remove(widget.postId);
      if (mounted) setState(() => loading = false);
    }
  }

  void chooseReply(Map<String,dynamic>? comment) {
    if (!current || !expanded || loading || post == null || postInvalidated ||
        home.pendingCommentText.containsKey(widget.postId)) return;
    if (replyTarget?['id'] != comment?['id']) {
      setState(() {
        replyTarget = comment;
        editorEpoch++;
        // A change of target must not reuse the previous draft's submission ID.
        editorKey = GlobalKey<_PostReplyEditorState>();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!current || !expanded) return;
      final editor = editorKey.currentState;
      final editorContext = editorKey.currentContext;
      if (editorContext != null && editorContext.mounted) {
        unawaited(Scrollable.ensureVisible(editorContext,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart));
      }
      editor?.focus.requestFocus();
    });
  }

  Future<bool> submit(String body, String submissionId, PostPhotoDraft? photo) async {
    final parent = replyTarget?['id'] as String?;
    final epoch = editorEpoch;
    bool canSubmit() => current && expanded && post != null && !postInvalidated &&
        !loading && editorEpoch == epoch &&
        replyTarget?['id'] == parent &&
        (parent == null || rows.any((row) => row['id'] == parent));
    if (!canSubmit()) return false;
    try {
      final visible = await readVisiblePost();
      if (!canSubmit()) return false;
      if (visible == null) {
        setState(() { clearPost(); olderTarget = null; unavailable = true; });
        return false;
      }
      return await home.submitComment(visible, body, submissionId, parent: parent,
          canSubmit: canSubmit, dialogContext: context, photo: photo);
    } catch (_) {
      return false;
    }
  }

  Widget thread(BuildContext context, Map<String,dynamic> visible) {
    final all = rows;
    final ids = all.map((row) => row['id']).toSet();
    final children = <String?,List<Map<String,dynamic>>>{};
    for (final row in all) {
      final parent = row['parent_id'] as String?;
      (children[ids.contains(parent) ? parent : null] ??= []).add(row);
    }
    // Newest top-level comments; nested replies in chronological order.
    int order(Map<String,dynamic> a, Map<String,dynamic> b) {
      final time = a['created_at'].toString().compareTo(b['created_at'].toString());
      return time == 0 ? a['id'].toString().compareTo(b['id'].toString()) : time;
    }
    for (final entry in children.entries) {
      entry.value.sort((a,b) => entry.key == null ? order(b,a) : order(a,b));
    }
    final selected = replyTarget;
    final tint = Theme.of(context).colorScheme;
    final sending = home.pendingCommentText.containsKey(widget.postId);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.commentId != null)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: tint.surface,
            border: Border.all(color: tint.outlineVariant),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _PostKindLabel(label: 'POSTINGAN YANG DIBALAS', icon: Icons.article_outlined),
            const SizedBox(height: 5),
            Text(visible['body']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.5, height: 1.4)),
          ]),
        ),
      _CommentComposerCard(
        label: selected == null ? 'Komentar baru pada postingan'
          : 'Membalas ${home.feedNames[selected['author_id']] ?? 'Alumni'}',
        quote: selected?['body']?.toString(),
        onCancel: sending ? null : () => chooseReply(null),
        child: _PostReplyEditor(
          key: editorKey,
          avatar: home.replyAvatar(radius: 15),
          replyingToComment: selected != null,
          allowPhoto: home.canAttachPostPhoto,
          onSubmit: submit,
          onClose: selected == null ? null : () {
            if (!current || !expanded || replyTarget?['id'] != selected['id']) return;
            setState(() {
              replyTarget = null;
              editorEpoch++;
              editorKey = GlobalKey<_PostReplyEditorState>();
            });
          },
          onMention: home.legacyBackend ? null : (editor) => home.insertMention(editor, 4000),
        ),
      ),
      if (all.isEmpty && !loading)
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text('Belum ada komentar. Mulai percakapan.',
            style: TextStyle(color: tint.onSurfaceVariant))),
      for (final comment in children[null] ?? <Map<String,dynamic>>[])
        home.commentRow(visible, comment, children,
          highlightedComment: widget.commentId, onInlineReply: chooseReply, activeReplyId: selected?['id'] as String?),
      if (home.moreComments.contains(widget.postId))
        TextButton(onPressed: loading || sending ? null : () => load(append: true),
          child: const Text('Muat komentar berikutnya')),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: home.postDetailChanges,
    builder: (context, _) {
      if (!current) return const SizedBox.shrink();
      final revoked = postInvalidated;
      final rawCount = unavailable || failed || revoked || !countReady ? null : home.feedMetrics[widget.postId]?['comments'];
      final visible = post;
      final count = rawCount is num ? rawCount.toInt() :
        (visible != null && !failed && !revoked && !home.moreComments.contains(widget.postId) ? rows.length : null);
      if (!expanded) return Padding(
        padding: const EdgeInsets.fromLTRB(44, 0, 12, 4),
        child: Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          style: TextButton.styleFrom(minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 12)),
          onPressed: home.busy || loading ? null : () {
            setState(() => expanded = true);
            unawaited(load());
          },
          icon: const Icon(Icons.chat_bubble_outline, size: 19),
          label: Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(widget.commentId == null ? 'Lihat & tulis komentar' : 'Lihat percakapan'),
            if (count != null) Text('· $count komentar'),
          ]),
        )),
      );
      return _CommentPanel(
        key: ValueKey('profile-comment-panel-${widget.postId}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _CommentSectionHeading(
            count: count,
            trailing: TextButton.icon(
              onPressed: home.busy ? null : hide,
              icon: const Icon(Icons.expand_less, size: 18),
              label: const Text('Sembunyikan komentar'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 7),
                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
          if (loading) const LinearProgressIndicator(minHeight: 2),
          if (failed || unavailable || revoked)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(children: [
                Text(unavailable || revoked ? 'Percakapan tidak tersedia.' : 'Komentar gagal dimuat.'),
                TextButton(onPressed: loading ? null : load,
                  child: const Text('Coba lagi')),
              ]),
            ),
          if (visible != null && !failed && !unavailable && !revoked) thread(context, visible),
        ]),
      );
    },
  );
}

class _PostReplyEditor extends StatefulWidget {
  const _PostReplyEditor({
    super.key,
    required this.avatar,
    required this.onSubmit,
    this.composer = false, this.replyingToComment = false,
    this.target,
    this.replyingTo,
    this.onClose,
    this.onMention, this.allowPhoto = false,
  });

  final Widget avatar;
  final Future<bool> Function(String body, String submissionId, PostPhotoDraft? photo) onSubmit;
  final bool allowPhoto;
  final bool composer;
  final bool replyingToComment;
  final Widget? target;
  final String? replyingTo;
  final VoidCallback? onClose;
  final Future<void> Function(TextEditingController editor)? onMention;

  @override
  State<_PostReplyEditor> createState() => _PostReplyEditorState();
}

const _photoOnlyReplyBody = '📷 Foto belum tersedia';

class _PostReplyEditorState extends State<_PostReplyEditor> {
  final editor = TextEditingController();
  final focus = FocusNode();
  bool sending = false;
  bool failed = false;
  String? submissionId;
  String? attemptedBody;
  PostPhotoDraft? attachment;
  bool picking = false;
  bool confirmingClose = false;
  bool get hasContent => editor.text.trim().isNotEmpty || attachment != null;
  bool get lockedPhotoRetry => failed && attachment != null && submissionId != null;
  Future<void> pickPhoto() async {
    if (picking || sending || lockedPhotoRetry) return;
    setState(() => picking = true);
    try {
      final photo = await PostPhotoDraft.pick(width: 1200, height: 1200, targetBytes: 160000);
      if (mounted && photo != null) setState(() { attachment = photo; failed = false; });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto tidak dapat dipilih. Gunakan JPG, PNG, atau WebP.')));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Widget get photoButton => IconButton(
    tooltip: 'Tambahkan gambar', icon: const Icon(Icons.image_outlined),
    onPressed: sending || picking || lockedPhotoRetry ? null : pickPhoto,
  );

  Widget photoPreview() => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 4, left: 52),
    child: Stack(alignment: Alignment.topRight, children: [
      ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(
        attachment!.bytes, width: double.infinity, height: 180, fit: BoxFit.contain)),
      IconButton.filledTonal(tooltip: 'Hapus gambar',
        onPressed: sending || lockedPhotoRetry ? null : () => setState(() => attachment = null),
        icon: const Icon(Icons.close)),
    ]),
  );

  String newSubmissionId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> requestClose() async {
    if (sending || picking || confirmingClose) return;
    if (lockedPhotoRetry) {
      confirmingClose = true;
      final leave = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Gambar belum terkirim'),
        content: const Text('Komentar mungkin sudah tersimpan tanpa gambar. Jika Anda menutup balasan, gambar tidak akan dikirim. Kembali untuk mencoba lagi.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Kembali')),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Tutup tanpa gambar')),
        ],
      ));
      confirmingClose = false;
      if (leave != true || !mounted) return;
    }
    widget.onClose?.call();
  }

  Future<void> submit() async {
    final typed = editor.text.trim();
    final value = typed.isEmpty && attachment != null ? _photoOnlyReplyBody : typed;
    if (sending || picking || value.isEmpty || value.length > 4000) return;
    setState(() {
      sending = true;
      failed = false;
    });
    if (attemptedBody != value) {
      submissionId = newSubmissionId();
      attemptedBody = value;
    }
    final sent = await widget.onSubmit(value, submissionId!, attachment);
    if (!mounted) return;
    if (sent) {
      submissionId = null;
      attemptedBody = null;
      attachment = null;
      editor.clear();
      widget.onClose?.call();
    }
    setState(() {
      sending = false;
      failed = !sent;
    });
  }

  @override
  void dispose() {
    editor.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tint = Theme.of(context).colorScheme;
    final hint = widget.replyingToComment ? 'Tulis balasan…' : 'Tulis komentar…';
    final sendLabel = widget.replyingToComment ? 'Kirim balasan' : 'Kirim komentar';
    final failure = attachment != null
      ? 'Gambar belum terkirim. Ketuk kirim lagi; komentar tidak akan digandakan.'
      : widget.replyingToComment ? 'Balasan gagal dikirim. Coba lagi.' : 'Komentar gagal dikirim. Coba lagi.';
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: tint.outlineVariant),
    );
    final emoji = FamEmojiButton(
      controller: editor, focusNode: focus, maxLength: 4000,
      limitCodeUnits: true, enabled: !sending && !lockedPhotoRetry,
      canInsert: () => mounted && !sending && !lockedPhotoRetry,
      onChanged: () => setState(() => failed = false),
    );
    if (!widget.composer) {
      final field = Expanded(child: TextField(
        key: const ValueKey('reply-inline-input'),
        controller: editor,
        focusNode: focus,
        readOnly: sending || lockedPhotoRetry,
        minLines: 1,
        maxLines: 6,
        maxLength: 4000,
        style: const TextStyle(fontSize: 14.5, height: 1.4),
        onChanged: (_) => setState(() => failed = false),
        decoration: InputDecoration(
          hintText: hint,
          filled: true, fillColor: tint.surfaceContainerLow, isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          border: inputBorder, enabledBorder: inputBorder,
          focusedBorder: inputBorder.copyWith(borderSide: BorderSide(color: tint.primary, width: 1.5)),
          counterText: '',
        ),
      ));
      final mention = widget.onMention == null ? null : IconButton(
        tooltip: 'Sebut alumni', icon: const Icon(Icons.alternate_email, size: 19),
        onPressed: sending || lockedPhotoRetry ? null : () async {
          await widget.onMention!(editor);
          if (mounted) setState(() => failed = false);
        },
      );
      final send = FilledButton(
        key: const ValueKey('reply-inline-submit'),
        onPressed: sending || picking || !hasContent ? null : submit,
        style: FilledButton.styleFrom(shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
        child: Text(sending ? 'Mengirim…' : sendLabel),
      );
      return LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 520 || MediaQuery.textScalerOf(context).scale(1) > 1.3;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            widget.avatar,
            const SizedBox(width: 10),
            field,
            if (!compact) ...[
              if (widget.allowPhoto) photoButton,
              emoji,
              if (mention != null) mention,
              const SizedBox(width: 4),
              send,
            ],
          ]),
          if (attachment != null) photoPreview(),
          if (compact) Align(
            alignment: Alignment.centerRight,
            child: Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4, runSpacing: 4, children: [if (widget.allowPhoto) photoButton, emoji, if (mention != null) mention, send]),
          ),
          if (failed) Padding(padding: const EdgeInsets.only(left: 52, top: 4),
            child: Text(failure,
              style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ]);
      });
    }
    return PopScope<void>(
      canPop: !sending && !picking && !lockedPhotoRetry,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && lockedPhotoRetry) unawaited(requestClose());
      },
      child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        IconButton(tooltip: 'Tutup', onPressed: sending || picking ? null : requestClose,
          icon: const Icon(Icons.close)),
        FilledButton(
          key: const ValueKey('reply-composer-submit'),
          onPressed: sending || picking || !hasContent ? null : submit,
          style: FilledButton.styleFrom(shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12)),
          child: Text(sending ? 'Mengirim…' : 'Balas'),
        ),
      ]),
      const SizedBox(height: 12),
      Expanded(child: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
      if (widget.target case final target?) target,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          widget.avatar,
          const SizedBox(width: 12),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.replyingTo case final recipient?)
                Text.rich(TextSpan(
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  children: [
                    TextSpan(text: widget.replyingToComment ? 'Membalas komentar ' : 'Komentar pada postingan '),
                    TextSpan(text: recipient, style: TextStyle(color: tint.primary, fontWeight: FontWeight.w600)),
                  ],
                )),
              TextField(
            key: ValueKey(widget.composer ? 'reply-composer-input' : 'reply-inline-input'),
            controller: editor,
            focusNode: focus,
            autofocus: widget.composer,
            readOnly: sending || lockedPhotoRetry,
            minLines: widget.composer ? 3 : 1,
            maxLines: 6,
            maxLength: 4000,
            style: const TextStyle(fontSize: 16, height: 1.4),
            onChanged: (_) => setState(() => failed = false),
            decoration: InputDecoration(
              hintText: hint,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              counterText: '',
            ),
              ),
            ],
          )),
        ],
      ),
      if (attachment != null) photoPreview(),
      if (failed) Text(
        failure,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
      ]))),
      const Divider(height: 16),
      Align(alignment: Alignment.centerLeft, child: Wrap(
        alignment: WrapAlignment.start, crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4, runSpacing: 4, children: [
        if (widget.allowPhoto) photoButton,
        emoji,
        if (widget.onMention != null) IconButton(
          tooltip: 'Sebut alumni',
          icon: const Icon(Icons.alternate_email),
          onPressed: sending || lockedPhotoRetry ? null : () async {
            await widget.onMention!(editor);
            if (mounted) setState(() => failed = false);
          },
        ),

      ])),
    ],
  ));
  }
}

class _CommentHoverSurface extends StatefulWidget {
  const _CommentHoverSurface({
    super.key,
    required this.background,
    required this.hoverColor,
    required this.child,
  });

  final Color background;
  final Color hoverColor;
  final Widget child;

  @override
  State<_CommentHoverSurface> createState() => _CommentHoverSurfaceState();
}

class _CommentHoverSurfaceState extends State<_CommentHoverSurface> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => hovered = true),
    onExit: (_) => setState(() => hovered = false),
    child: Material(
      color: hovered ? Color.alphaBlend(widget.hoverColor, widget.background) : widget.background,
      child: widget.child,
    ),
  );
}

