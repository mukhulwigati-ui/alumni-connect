import 'fam_theme.dart';
import 'post_photo.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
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
    final details = <(IconData, String, String)>[
      if (nickname.isNotEmpty) (Icons.badge_outlined, 'Nama panggilan', nickname),
      if (profile['graduation_year'] != null)
        (Icons.school_outlined, 'Tahun kelulusan', 'Lulus ${profile['graduation_year']}'),
      if (profile['cohort_number'] != null)
        (Icons.groups_outlined, 'Angkatan', 'Angkatan ke-${profile['cohort_number']}'),
      if (city.isNotEmpty) (Icons.location_on_outlined, 'Domisili', city),
      if (profession.isNotEmpty) (Icons.work_outline, 'Profesi', profession),
      if (gender != null) (Icons.person_outline, 'Jenis kelamin', gender),
    ];
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    if (details.isEmpty && whatsapp == null) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('profile-details-panel'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tentang alumni', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 10),
            LayoutBuilder(builder: (context, constraints) {
              final columns = constraints.maxWidth >= 620 ? 3 : constraints.maxWidth >= 260 ? 2 : 1;
              final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (icon, label, value) in details)
                    SizedBox(
                      width: width,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: colors.secondaryContainer,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Icon(icon, size: 17, color: colors.onSecondaryContainer),
                          ),
                          const SizedBox(width: 7),
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label, style: text.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                              Text(value, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.3)),
                            ],
                          )),
                        ],
                      ),
                    ),
                ],
              );
            }),
          ],
          if (whatsapp != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => openWhatsApp(context, whatsapp),
              icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 19),
              label: const Text('WhatsApp'),
            ),
          ],
        ],
      ),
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
    this.loadAvatarPhoto,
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
  final Future<Uint8List?> Function()? loadAvatarPhoto;
  final Widget? banner;
  final VoidCallback? onBannerEdit;
  final VoidCallback? onPreferences;
  final String? email;
  final bool editable;
  final bool showPreferences;

  @override
  Widget build(BuildContext context) {
    final handle = profile['mention_handle']?.toString().trim() ?? '';
    final username = handle.isEmpty ? '' : handle.startsWith('@') ? handle : '@$handle';
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 500;
        final coverHeight = (constraints.maxWidth / 3).clamp(144.0, 264.0).toDouble();
        final colors = Theme.of(context).colorScheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: coverHeight + 64,
              child: Stack(
                children: [
                  Positioned(
                    top: 4, left: 4, right: 4, height: coverHeight - 4,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: Stack(fit: StackFit.expand, children: [
                        ColoredBox(
                          color: const Color(0xFF124C39),
                          child: banner ?? const _DefaultProfileBanner(),
                        ),
                        const IgnorePointer(child: DecoratedBox(
                          decoration: BoxDecoration(gradient: LinearGradient(
                            begin: Alignment.topCenter, end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Color(0x33000000)],
                          )),
                        )),
                      ]),
                    ),
                  ),
                  if (editable) Positioned(
                    top: 8,
                    right: 8,
                    child: Tooltip(
                      message: 'Ganti banner',
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.surface,
                          foregroundColor: Theme.of(context).colorScheme.primary,
                          disabledBackgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                          disabledForegroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          shape: FamUi.controlShape,
                        ),
                        onPressed: onBannerEdit,
                        icon: Icon(Icons.photo_camera_outlined, size: 15, color: colors.primary),
                        label: const Text('Edit banner', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 24,
                    top: coverHeight - 46,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: colors.surface, shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: colors.shadow.withValues(alpha: .18), blurRadius: 10, offset: const Offset(0, 3))]),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Stack(alignment: Alignment.bottomRight, children: [
                          if (loadAvatarPhoto == null)
                            avatar
                          else
                            Tooltip(
                              message: 'Lihat foto profil',
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => _AlumniAvatarViewer(load: loadAvatarPhoto!),
                                ),
                                child: avatar,
                              ),
                            ),
                          if (editable)
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: SizedBox.square(
                                dimension: 44,
                                child: IconButton(
                                  tooltip: 'Ganti foto profil',
                                  onPressed: onAvatarEdit,
                                  padding: EdgeInsets.zero,
                                  style: IconButton.styleFrom(
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    minimumSize: const Size(44, 44),
                                  ),
                                  icon: const CircleAvatar(
                                    radius: 13, backgroundColor: Color(0xFF164D30),
                                    foregroundColor: Colors.white,
                                    child: Icon(Icons.photo_camera_outlined, size: 14),
                                  ),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  ),
                  if (editable) Positioned(
                    top: coverHeight + 6,
                    left: 132,
                    right: 16,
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
                              shape: const StadiumBorder(),
                              foregroundColor: colors.primary,
                              side: BorderSide(color: colors.primary),
                              backgroundColor: colors.primaryContainer.withValues(alpha: .25),
                              minimumSize: const Size(0, 32),
                               padding: const EdgeInsets.symmetric(horizontal: 9),
                              textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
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
              padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 8, wide ? 24 : 16, 12),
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
                  if (username.isNotEmpty) Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(username,
                        style: TextStyle(color: colors.primary, fontSize: 14, fontWeight: FontWeight.w600))),
                      IconButton(
                        tooltip: 'Salin username',
                        icon: const Icon(Icons.copy_outlined, size: 17),
                        color: colors.primary,
                        onPressed: () async {
                          try {
                            await Clipboard.setData(ClipboardData(text: username));
                            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Username disalin.')));
                          } catch (_) {
                            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Username gagal disalin.')));
                          }
                        },
                      ),
                    ],
                  ),
                  if ((profile['bio']?.toString().trim() ?? '').isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 13, bottom: 2),
                    child: Text(profile['bio'].toString(), style: const TextStyle(fontSize: 15, height: 1.45)),
                  ),
                  if (editable && email != null && email!.isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(email!, style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13)),
                  ),
                  const SizedBox(height: 8),
                  AlumniProfileDetails(profile: profile),
                ],
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _AlumniAvatarViewer extends StatefulWidget {
  const _AlumniAvatarViewer({required this.load});
  final Future<Uint8List?> Function() load;

  @override
  State<_AlumniAvatarViewer> createState() => _AlumniAvatarViewerState();
}

class _AlumniAvatarViewerState extends State<_AlumniAvatarViewer> {
  late final Future<Uint8List?> photo = Future.sync(widget.load);

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: Colors.black,
    child: SafeArea(
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Tutup foto profil',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
              const Expanded(child: Text('Foto profil',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
            ],
          ),
          Expanded(
            child: FutureBuilder<Uint8List?>(
              future: photo,
              builder: (_, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator(color: Colors.white));
                }
                final bytes = snapshot.data;
                if (snapshot.hasError || bytes == null || bytes.isEmpty) {
                  return const Center(child: Text('Foto profil tidak tersedia.',
                    style: TextStyle(color: Colors.white)));
                }
                return InteractiveViewer(
                  minScale: 1, maxScale: 4,
                  child: Center(
                    child: SizedBox.expand(
                      child: Image.memory(bytes, fit: BoxFit.contain,
                        semanticLabel: 'Foto profil ukuran penuh',
                        errorBuilder: (_, error, stack) => const Center(
                          child: Text('Foto profil tidak dapat ditampilkan.',
                            style: TextStyle(color: Colors.white))),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class AlumniProfilePage extends StatefulWidget {
  const AlumniProfilePage({
    super.key,
    required this.readProfile,
    required this.avatarBuilder,
    this.loadAvatarPhoto,
    this.activity,
    this.banner,
    this.onReport,
    this.onMessage,
  });

  final Future<Map<String, dynamic>?> Function() readProfile;
  final Widget Function(String label) avatarBuilder;
  final Future<Uint8List?> Function()? loadAvatarPhoto;
  final Widget Function(Map<String, dynamic> profile)? activity;
  final Widget? banner;
  final Future<void> Function(Map<String, dynamic> profile)? onReport;
  final Future<void> Function(Map<String, dynamic> profile)? onMessage;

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
                             loadAvatarPhoto: widget.loadAvatarPhoto,
                          ),
                          if (widget.onReport != null || widget.onMessage != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: Wrap(spacing: 8, runSpacing: 6, children: [
                                if (widget.onMessage != null) FilledButton.icon(
                                  onPressed: () => widget.onMessage!(row),
                                  icon: const Icon(Icons.mail_outline, size: 18),
                                  label: const Text('Pesan'),
                                ),
                                if (widget.onReport != null) OutlinedButton.icon(
                                  onPressed: () => widget.onReport!(row),
                                  icon: const Icon(Icons.outlined_flag, size: 18),
                                  label: const Text('Laporkan profil'),
                                ),
                              ]),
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
  posts('Postingan', 'Belum ada postingan.', Icons.article_outlined),
  replies('Balasan', 'Belum ada balasan.', Icons.chat_bubble_outline),
  reposts('Posting ulang', 'Belum ada posting ulang.', Icons.repeat),
  media('Media', 'Belum ada foto postingan.', Icons.photo_library_outlined);

  const ProfileActivityTab(this.label, this.emptyMessage, this.icon);
  final String label;
  final String emptyMessage;
  final IconData icon;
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
            tabs: [for (final tab in widget.tabs) Tab(icon: Icon(tab.icon, size: 18), text: tab.label, height: 62)],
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(children: [
              CircleAvatar(radius: 22, backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                foregroundColor: Theme.of(context).colorScheme.onSecondaryContainer, child: Icon(selected.icon)),
              const SizedBox(height: 8),
              Text(selected.emptyMessage, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text('Aktivitas baru akan tampil di sini.', textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ]),
          ),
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
  const ProfilePostPhoto({super.key, required this.id, required this.readToken, required this.manual, this.catalog = false});

  final String id;
  final String? Function() readToken;
  final bool manual;
  final bool catalog;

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
      catalog: widget.catalog,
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
