import 'fam_theme.dart';
import 'post_photo.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';

const alumniGenderLabels = {
  'male': 'Laki-laki',
  'female': 'Perempuan',
  'other': 'Lainnya',
};

String? normalizeWhatsApp(String input) {
  final value = input.trim();
  if (value.isEmpty || !RegExp(r'^\+?[0-9() -]+$').hasMatch(value)) return null;
  final digits = value.replaceAll(RegExp(r'[() -]'), '');
  final String number;
  if (digits.startsWith('+')) {
    number = digits;
  } else if (digits.startsWith('0')) {
    number = '+62${digits.substring(1)}';
  } else if (digits.startsWith('62')) {
    number = '+$digits';
  } else {
    return null;
  }
  return RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(number) ? number : null;
}

Uri? whatsAppUri(String? number) {
  if (number == null || !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(number)) return null;
  return Uri.https('wa.me', '/${number.substring(1)}');
}

class AlumniProfileDetails extends StatelessWidget {
  const AlumniProfileDetails({super.key, required this.profile});
  final Map<String, dynamic> profile;

  Future<void> openWhatsApp(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Show the same feedback if the platform has no handler or launch fails.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp tidak dapat dibuka.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final gender = alumniGenderLabels[profile['gender']];
    final number = profile['whatsapp_number'] as String?;
    final whatsapp = whatsAppUri(number);
    final city = profile['city']?.toString().trim() ?? '';
    final profession = profile['profession']?.toString().trim() ?? '';
    final nickname = profile['nickname']?.toString().trim() ?? '';
    final details = <(IconData, String)>[
      if (nickname.isNotEmpty) (Icons.badge_outlined, 'Panggilan: $nickname'),
      if (profile['graduation_year'] != null)
        (Icons.school_outlined, 'Lulus ${profile['graduation_year']}'),
      if (profile['cohort_number'] != null)
        (Icons.groups_outlined, 'Angkatan ke-${profile['cohort_number']}'),
      if (city.isNotEmpty) (Icons.location_on_outlined, city),
      if (profession.isNotEmpty) (Icons.work_outline, profession),
      if (gender != null) (Icons.person_outline, gender),
    ];
    final colors = Theme.of(context).colorScheme;
    final detailStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant, height: 1.35);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (details.isNotEmpty) Wrap(
          spacing: 14,
          runSpacing: 9,
          children: [
            for (final (icon, label) in details)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 17, color: colors.onSurfaceVariant),
                const SizedBox(width: 5),
                Flexible(child: Text(label, style: detailStyle)),
              ]),
          ],
        ),
        if (whatsapp != null) TextButton.icon(
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), minimumSize: const Size(0, 40)),
          onPressed: () => openWhatsApp(context, whatsapp),
          icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 19),
          label: const Text('WhatsApp'),
        ),
      ],
    );
  }
}

class AlumniBannerImage extends StatefulWidget {
  const AlumniBannerImage({super.key, required this.load, this.uploadedBytes});

  final Future<Uint8List?> Function() load;
  final Uint8List? uploadedBytes;

  @override
  State<AlumniBannerImage> createState() => _AlumniBannerImageState();
}

class _AlumniBannerImageState extends State<AlumniBannerImage> {
  late final Future<Uint8List?> image = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: image,
    builder: (context, snapshot) {
      final bytes = widget.uploadedBytes ?? snapshot.data;
      if (bytes != null && bytes.isNotEmpty) {
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          semanticLabel: 'Banner profil',
          errorBuilder: (context, error, stack) => const _DefaultProfileBanner(),
        );
      }
      // Do not flash a default banner before a custom banner is resolved.
      if (snapshot.connectionState != ConnectionState.done) {
        return const ColoredBox(color: Color(0xFF124C39));
      }
      return const _DefaultProfileBanner();
    },
  );
}

class AlumniProfileHeader extends StatelessWidget {
  const AlumniProfileHeader({
    super.key,
    required this.profile,
    required this.avatar,
    this.onEdit,
    this.onAvatarEdit,
    this.banner,
    this.onBannerEdit,
    this.onPreferences,
    this.email,
    this.editable = false,
    this.showPreferences = false,
  });

  final Map<String, dynamic> profile;
  final Widget avatar;
  final VoidCallback? onEdit;
  final VoidCallback? onAvatarEdit;
  final Widget? banner;
  final VoidCallback? onBannerEdit;
  final VoidCallback? onPreferences;
  final String? email;
  final bool editable;
  final bool showPreferences;

  @override
  Widget build(BuildContext context) {
    final handle = profile['mention_handle']?.toString();
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 500;
        final coverHeight = (constraints.maxWidth / 3).clamp(112.0, 210.0).toDouble();
        final colors = Theme.of(context).colorScheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: coverHeight + 58,
              child: Stack(
                children: [
                  Positioned(
                    top: 0, left: 0, right: 0, height: coverHeight,
                    child: ColoredBox(
                      color: const Color(0xFF124C39),
                      child: banner ?? const _DefaultProfileBanner(),
                    ),
                  ),
                  if (editable) Positioned(
                    top: 10,
                    right: 12,
                    child: Tooltip(
                      message: 'Ganti banner',
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.surface,
                          foregroundColor: Theme.of(context).colorScheme.primary,
                          disabledBackgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                          disabledForegroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: FamUi.controlShape,
                        ),
                        onPressed: onBannerEdit,
                        icon: Icon(Icons.photo_camera_outlined, size: 19, color: Theme.of(context).colorScheme.primary),
                        label: const Text('Edit banner', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    top: coverHeight - 46,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, shape: BoxShape.circle),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: editable
                            ? Tooltip(
                                message: 'Ganti foto profil',
                                child: InkWell(
                                  onTap: onAvatarEdit,
                                  customBorder: const CircleBorder(),
                                  child: Stack(alignment: Alignment.bottomRight, children: [
                                    avatar,
                                    const CircleAvatar(radius: 13, backgroundColor: Color(0xFF164D30),
                                      foregroundColor: Colors.white, child: Icon(Icons.photo_camera_outlined, size: 14)),
                                  ]),
                                ),
                              )
                            : avatar,
                      ),
                    ),
                  ),
                  if (editable) Positioned(
                    top: coverHeight + 6,
                    left: 124,
                    right: 12,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (showPreferences) ...[
                          IconButton(
                            tooltip: 'Blokir dan mute',
                            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.shield_outlined, size: 22),
                            onPressed: onPreferences,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: OutlinedButton(
                            onPressed: onEdit,
                            style: OutlinedButton.styleFrom(
                              shape: FamUi.controlShape,
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            child: const Text('Edit profil', maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 9,
                    runSpacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(profile['display_name']?.toString() ?? 'Alumni',
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontSize: wide ? 26 : 23, fontWeight: FontWeight.w800, height: 1.15)),
                      FamProfileRoleBadge(role: profile['verified_management_role']),
                    ],
                  ),
                  if (handle != null && handle.isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(handle.startsWith('@') ? handle : '@$handle',
                      style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14)),
                  ),
                  if ((profile['bio']?.toString().trim() ?? '').isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 13, bottom: 2),
                    child: Text(profile['bio'].toString(), style: const TextStyle(fontSize: 15, height: 1.45)),
                  ),
                  if (email != null && email!.isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(email!, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13)),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: FamUi.panelRadius,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tentang alumni', style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        AlumniProfileDetails(profile: profile),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }
}

class AlumniProfilePage extends StatefulWidget {
  const AlumniProfilePage({
    super.key,
    required this.readProfile,
    required this.avatarBuilder,
    this.activity,
    this.banner,
  });

  final Future<Map<String, dynamic>?> Function() readProfile;
  final Widget Function(String label) avatarBuilder;
  final Widget Function(Map<String, dynamic> profile)? activity;
  final Widget? banner;

  @override
  State<AlumniProfilePage> createState() => _AlumniProfilePageState();
}

class _AlumniProfilePageState extends State<AlumniProfilePage> {
  late Future<Map<String, dynamic>?> profile = widget.readProfile();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: Column(
              children: [
                AppBar(
                  title: const Text('Profil alumni', style: TextStyle(fontWeight: FontWeight.w800)),
                  backgroundColor: Theme.of(context).colorScheme.surface,
                ),
                const Divider(height: 1),
                Expanded(
                  child: FutureBuilder<Map<String, dynamic>?>(
                    future: profile,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(child: TextButton.icon(
                          onPressed: () => setState(() => profile = widget.readProfile()),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Profil gagal dimuat. Coba lagi'),
                        ));
                      }
                      final row = snapshot.data;
                      if (row == null) return const Center(child: Text('Profil tidak tersedia.'));
                      return ListView(primary: true,
                        padding: EdgeInsets.zero,
                        children: [
                          AlumniProfileHeader(
                            profile: row,
                            banner: widget.banner,
                            avatar: widget.avatarBuilder(row['display_name'] as String),
                          ),
                          if (widget.activity != null) widget.activity!(row),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

enum ProfileActivityTab {
  posts('Postingan', 'Belum ada postingan.'),
  replies('Balasan', 'Belum ada balasan.'),
  reposts('Posting ulang', 'Belum ada posting ulang.'),
  media('Media', 'Belum ada foto postingan.');

  const ProfileActivityTab(this.label, this.emptyMessage);
  final String label;
  final String emptyMessage;
}

class AlumniProfileActivity extends StatefulWidget {
  const AlumniProfileActivity({
    super.key,
    required this.tabs,
    required this.readPage,
    required this.buildItem,
  });

  static const pageSize = 12;
  final List<ProfileActivityTab> tabs;
  final Future<List<Map<String, dynamic>>> Function(ProfileActivityTab tab, int offset) readPage;
  final Widget Function(ProfileActivityTab tab, Map<String, dynamic> row) buildItem;

  @override
  State<AlumniProfileActivity> createState() => _AlumniProfileActivityState();
}

class _AlumniProfileActivityState extends State<AlumniProfileActivity> {
  ProfileActivityTab selected = ProfileActivityTab.posts;
  List<Map<String, dynamic>> rows = [];
  int request = 0;
  int offset = 0;
  bool loading = true;
  bool more = false;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    load(selected);
  }

  Future<void> load(ProfileActivityTab tab, {bool append = false}) async {
    final generation = ++request;
    setState(() {
      selected = tab;
      if (!append) {
        rows = [];
        offset = 0;
        more = false;
      }
      failed = false;
      loading = true;
    });
    try {
      final page = await widget.readPage(tab, offset);
      if (!mounted || request != generation) return;
      setState(() {
        final byId = {for (final row in [...rows, ...page]) row['id']: row};
        rows = byId.values.toList();
        offset += page.length;
        more = page.length == AlumniProfileActivity.pageSize;
        loading = false;
      });
    } catch (_) {
      if (!mounted || request != generation) return;
      setState(() {
        failed = true;
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surface,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(children: [
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Aktivitas alumni', style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800)),
                Text('Jelajahi postingan dan percakapan',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            )),
            IconButton(
              tooltip: 'Muat ulang aktivitas',
              onPressed: loading ? null : () => load(selected),
              icon: const Icon(Icons.refresh_outlined),
            ),
          ]),
        ),
        DefaultTabController(
          length: widget.tabs.length,
          child: TabBar(
            isScrollable: false,
            tabAlignment: TabAlignment.fill,
            labelPadding: EdgeInsets.zero,
            labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            labelColor: Theme.of(context).colorScheme.primary,
            unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
            indicatorSize: TabBarIndicatorSize.tab,
            onTap: (index) {
              final tab = widget.tabs[index];
              if (tab != selected) load(tab);
            },
            tabs: [for (final tab in widget.tabs) Tab(text: tab.label)],
          ),
        ),
        if (loading) const LinearProgressIndicator(),
        for (final row in rows) widget.buildItem(selected, row),
        if (!loading && (failed || more))
          TextButton(
            onPressed: () => load(selected, append: rows.isNotEmpty),
            child: Text(failed ? 'Aktivitas gagal dimuat. Coba lagi' : 'Muat berikutnya'),
          ),
        if (!loading && !failed && rows.isEmpty)
          Padding(padding: const EdgeInsets.all(20), child: Text(selected.emptyMessage)),
      ],
    ),
  );
}

/// Opens the same school-scoped post detail used by the community feed.
class ProfileDiscussionAction extends StatelessWidget {
  const ProfileDiscussionAction({
    super.key,
    required this.activity,
    required this.row,
    required this.openDiscussion,
    this.enabled = true,
  });

  final ProfileActivityTab activity;
  final Map<String, dynamic> row;
  final Future<void> Function(String postId, String? commentId) openDiscussion;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final reply = activity == ProfileActivityTab.replies;
    final postId = row[reply ? 'post_id' : 'id'];
    final commentId = reply ? row['id'] : null;
    final String? targetPost = postId is String && postId.isNotEmpty ? postId : null;
    final String? targetComment = commentId is String && commentId.isNotEmpty ? commentId : null;
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onPressed: enabled && targetPost != null && (!reply || targetComment != null)
            ? () async => openDiscussion(targetPost, targetComment)
            : null,
        icon: const Icon(Icons.chat_bubble_outline, size: 19),
        label: Text(reply ? 'Lihat percakapan' : 'Lihat & tulis komentar'),
      ),
    );
  }
}

/// Profile activity is a paged column, so its children may be built below
/// the viewport. Only start automatic photo requests when the tile is visible.
class ProfilePostPhoto extends StatefulWidget {
  const ProfilePostPhoto({super.key, required this.id, required this.readToken, required this.manual});

  final String id;
  final String? Function() readToken;
  final bool manual;

  @override
  State<ProfilePostPhoto> createState() => _ProfilePostPhotoState();
}

class _ProfilePostPhotoState extends State<ProfilePostPhoto> {
  bool visible = false;
  bool activated = false;

  @override
  void didUpdateWidget(covariant ProfilePostPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) activated = false;
    if (visible && !widget.manual) activated = true;
  }

  @override
  Widget build(BuildContext context) => VisibilityDetector(
    key: ObjectKey(this),
    onVisibilityChanged: (info) {
      if (!mounted) return;
      visible = info.visibleFraction > 0 && ModalRoute.of(context)?.isCurrent != false;
      if (visible && !widget.manual && !activated) {
        setState(() => activated = true);
      }
    },
    child: PostPhoto(
      key: ValueKey(widget.id),
      id: widget.id,
      readToken: widget.readToken,
      manual: widget.manual || !activated,
    ),
  );
}

class _DefaultProfileBanner extends StatelessWidget {
  const _DefaultProfileBanner();

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/peta-dunia.webp',
    fit: BoxFit.cover,
    semanticLabel: 'Banner default profil',
    errorBuilder: (context, error, stack) =>
      const ColoredBox(color: Color(0xFF124C39)),
  );
}

class FamProfileRoleBadge extends StatelessWidget {
  const FamProfileRoleBadge({super.key, this.role, this.compact = false});
  final Object? role;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (label, start, end, edge, foreground, icon) = switch (role) {
      'super_admin' => ('Super Admin', const Color(0xFF362604), const Color(0xFF765016), const Color(0xFFDDBB64), const Color(0xFFFFE6A3), Icons.verified_user_outlined),
      'admin' => ('Admin', const Color(0xFF073F32), const Color(0xFF136B50), const Color(0xFF69CBA4), const Color(0xFFE0FFF1), Icons.admin_panel_settings_outlined),
      'moderator' => ('Moderator', const Color(0xFF153353), const Color(0xFF245D92), const Color(0xFF8DC7F5), const Color(0xFFE7F4FF), Icons.shield_outlined),
      'checking' => ('Memeriksa jabatan…', colors.secondaryContainer, colors.secondaryContainer, colors.outlineVariant, colors.onSecondaryContainer, Icons.hourglass_top),
      'unavailable' => ('Jabatan belum terverifikasi', colors.errorContainer, colors.errorContainer, colors.outlineVariant, colors.onErrorContainer, Icons.info_outline),
      _ => ('Anggota FAM', colors.secondaryContainer, colors.secondaryContainer, colors.outlineVariant, colors.onSecondaryContainer, Icons.person_outline),
    };
    final elevated = role == 'super_admin' || role == 'admin' || role == 'moderator';
    if (compact && !elevated) return const SizedBox.shrink();
    return Semantics(
      label: 'Jabatan: $label',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 7, vertical: compact ? 2 : 3),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [start, end], begin: Alignment.topLeft, end: Alignment.bottomRight),
          border: Border.all(color: edge, width: 0.8),
          borderRadius: BorderRadius.circular(compact ? 9 : 11),
          boxShadow: elevated && !compact ? [
            BoxShadow(color: edge.withValues(alpha: 0.16), blurRadius: 4, offset: const Offset(0, 1)),
          ] : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (!compact) ...[
              Icon(icon, size: 12, color: foreground),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 10 : 11,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
