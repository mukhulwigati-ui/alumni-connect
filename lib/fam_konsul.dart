import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum FamDirectoryFilter { all, cohort, graduation }

/// Search instructions are constrained before they reach PostgREST's OR
/// grammar. A handle is exact, while a numeric filter has a single meaning.
class FamDirectoryQuery {
  FamDirectoryQuery(String input, this.filter, {required this.legacy})
      : term = input.trim();

  final String term;
  final FamDirectoryFilter filter;
  final bool legacy;

  String? get exactHandle {
    if (legacy || filter != FamDirectoryFilter.all || !term.startsWith('@')) return null;
    final handle = term.substring(1).toLowerCase();
    return RegExp(r'^[a-z0-9_]{3,30}$').hasMatch(handle) ? handle : null;
  }

  int? get number => RegExp(r'^\d{1,4}$').hasMatch(term) ? int.tryParse(term) : null;
  bool get impossible {
    if (filter == FamDirectoryFilter.cohort) return legacy || number == null || number! < 1;
    if (filter == FamDirectoryFilter.graduation) return number == null || number! < 1900 || number! > 2100;
    if (term.startsWith('@')) return exactHandle == null;
    return term.isNotEmpty && safeTerm.isEmpty;
  }

  String get safeTerm => term.replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ').trim();

  String? get orExpression {
    if (filter != FamDirectoryFilter.all || term.isEmpty || term.startsWith('@') || impossible) return null;
    final safe = safeTerm;
    final value = number;
    return [
      'display_name.ilike.%$safe%',
      'city.ilike.%$safe%',
      'profession.ilike.%$safe%',
      if (!legacy && RegExp(r'^[a-z0-9_]{3,30}$').hasMatch(term.toLowerCase()))
        'mention_handle.eq.${term.toLowerCase()}',
      if (value != null && value >= 1900 && value <= 2100) 'graduation_year.eq.$value',
      if (!legacy && value != null && value > 0) 'cohort_number.eq.$value',
    ].join(',');
  }
}

/// A bare city and its "Kab." or "Kabupaten" spelling identify the same
/// Konsul. An explicitly designated Kota remains separate (e.g. Kota
/// Semarang versus Kabupaten Semarang). Do not mutate profile data.
String? konsulKey(Object? city) {
  final raw = city?.toString().trim().toLowerCase() ?? '';
  final safe = raw.replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'^kabupaten\s+|^kab\.?\s+'), '').trim();
  if (safe.isEmpty || safe == '-' || safe == 'belum diisi' || safe == 'tidak diketahui') return null;
  return safe;
}

String konsulLabel(String key) => key.split(' ').where((word) => word.isNotEmpty)
    .map((word) => word[0].toUpperCase() + word.substring(1)).join(' ');

class FamKonsulGroup {
  FamKonsulGroup(this.key, List<Map<String, dynamic>> members)
      : members = List.unmodifiable(members);
  final String key;
  final List<Map<String, dynamic>> members;
  String get label => konsulLabel(key);
}

List<FamKonsulGroup> groupKonsul(List<Map<String, dynamic>> rows, {String? ownKey}) {
  final grouped = <String, List<Map<String, dynamic>>>{};
  final seen = <String>{};
  for (final row in rows) {
    final id = row['user_id']?.toString() ?? '';
    final key = konsulKey(row['city']);
    if (key == null || id.isEmpty || !seen.add(id)) continue;
    grouped.putIfAbsent(key, () => []).add(row);
  }
  final result = grouped.entries.map((entry) => FamKonsulGroup(entry.key, entry.value
      ..sort((a,b) => (a['display_name']?.toString().toLowerCase() ?? '')
          .compareTo(b['display_name']?.toString().toLowerCase() ?? '')))).toList();
  result.sort((a,b) {
    if (a.key == ownKey && b.key != ownKey) return -1;
    if (b.key == ownKey && a.key != ownKey) return 1;
    return a.key.compareTo(b.key);
  });
  return result;
}

enum FamKonsulTab {
  members('Anggota'), discussion('Diskusi'), agenda('Agenda'), umkm('UMKM');
  const FamKonsulTab(this.label);
  final String label;
}

/// Only the preexisting authenticated, RLS-protected tables are read.
/// A user must still be an approved member of the current school before
/// and after each request. Posts additionally preserve the existing mute
/// and block policies; they are not a new publication audience.
class FamKonsulAccessDenied extends StateError {
  FamKonsulAccessDenied() : super('Konsul hanya untuk anggota terverifikasi.');
}

class FamKonsulReader {
  FamKonsulReader({
    required this.client,
    required this.schoolId,
    required this.viewerId,
    required this.canRead,
    required this.legacy,
  });

  final SupabaseClient client;
  final String schoolId;
  final String viewerId;
  final bool Function() canRead;
  final bool legacy;
  static const directoryPageSize = 200;
  static const postPageSize = 20;

  void requireScope() {
    if (!canRead()) throw FamKonsulAccessDenied();
  }

  Future<void> verifyAccess() async {
    requireScope();
    final membership = await client.from('memberships').select('status')
        .eq('school_id', schoolId).eq('user_id', viewerId).maybeSingle();
    requireScope();
    if (membership?['status'] != 'approved') throw FamKonsulAccessDenied();
  }

  Future<List<Map<String, dynamic>>> readMembers() async {
    final result = <Map<String, dynamic>>[];
    String? cursor;
    final fields = legacy ? 'user_id,display_name,city,profession,graduation_year' :
        'user_id,display_name,city,profession,graduation_year,mention_handle,cohort_number';
    while (true) {
      requireScope();
      var query = client.from('memberships').select(fields)
          .eq('school_id', schoolId).eq('status', 'approved');
      if (cursor != null) query = query.gt('user_id', cursor);
      final rows = await query.order('user_id').limit(directoryPageSize);
      requireScope();
      result.addAll(rows);
      if (rows.length < directoryPageSize) {
        await verifyAccess();
        if (!result.any((row) => row['user_id'] == viewerId)) throw FamKonsulAccessDenied();
        return result;
      }
      final next = rows.last['user_id']?.toString();
      if (next == null || next == cursor) throw StateError('Direktori tidak dapat dimuat.');
      cursor = next;
    }
  }

  Future<List<Map<String, dynamic>>> readPosts(FamKonsulGroup group, FamKonsulTab kind,
      {Map<String, dynamic>? before}) async {
    await verifyAccess();
    if (kind == FamKonsulTab.members) return [];
    final ids = group.members.map((r) => r['user_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty).toSet().toList();
    final result = <Map<String, dynamic>>[];
    // The URL length stays bounded even for a large Konsul. The newest
    // global page is a merge of the newest pages of disjoint author chunks.
    const chunkSize = 40;
    for (var offset = 0; offset < ids.length; offset += chunkSize) {
      requireScope();
      final end = (offset + chunkSize).clamp(0, ids.length).toInt();
      var q = client.from('posts').select('id,body,created_at,author_id')
          .eq('school_id', schoolId).inFilter('author_id', ids.sublist(offset, end));
      if (kind == FamKonsulTab.umkm) q = q.like('body', '[UMKM FAM]%');
      const agenda = 'body.ilike.%agenda%,body.ilike.%reuni%,body.ilike.%silaturahmi%,body.ilike.%kopdar%';
      String? cursor;
      if (before != null) {
        final date = DateTime.tryParse(before['created_at']?.toString() ?? '');
        final id = before['id']?.toString() ?? '';
        if (date == null || !RegExp(r'^[a-f0-9-]{36}$', caseSensitive: false).hasMatch(id)) {
          throw const FormatException('Halaman Konsul tidak valid.');
        }
        final timestamp = date.toUtc().toIso8601String();
        cursor = 'created_at.lt.$timestamp,and(created_at.eq.$timestamp,id.lt.$id)';
      }
      if (kind == FamKonsulTab.agenda && cursor != null) {
        q = q.or('and(or($agenda),or($cursor))');
      } else if (kind == FamKonsulTab.agenda) {
        q = q.or(agenda);
      } else if (cursor != null) {
        q = q.or(cursor);
      }
      final rows = await q.order('created_at', ascending: false).order('id', ascending: false).limit(postPageSize);
      requireScope();
      result.addAll(rows);
    }
    result.sort((a,b) {
      final ad = DateTime.tryParse(a['created_at']?.toString() ?? '');
      final bd = DateTime.tryParse(b['created_at']?.toString() ?? '');
      final date = ad != null && bd != null ? bd.compareTo(ad) : 0;
      return date != 0 ? date : b['id'].toString().compareTo(a['id'].toString());
    });
    await verifyAccess();
    return result.take(postPageSize).toList();
  }
}

class FamKonsulPage extends StatefulWidget {
  const FamKonsulPage({
    super.key, required this.ownKey, required this.readMembers,
    required this.readPosts, required this.openMember, required this.openPost,
    required this.editDomicile, required this.canRead, required this.verifyAccess,
  });

  final String? ownKey;
  final Future<List<Map<String, dynamic>>> Function() readMembers;
  final Future<List<Map<String, dynamic>>> Function(FamKonsulGroup, FamKonsulTab, Map<String,dynamic>?) readPosts;
  final Future<void> Function(String) openMember, openPost;
  final VoidCallback editDomicile;
  final bool Function() canRead;
  final Future<void> Function() verifyAccess;

  @override
  State<FamKonsulPage> createState() => _FamKonsulPageState();
}

class _FamKonsulPageState extends State<FamKonsulPage> {
  late Future<List<FamKonsulGroup>> directory;
  FamKonsulGroup? selected;
  FamKonsulTab tab = FamKonsulTab.members;
  String query = '';
  final queryEditor = TextEditingController();
  List<Map<String,dynamic>> posts = [];
  bool loadingPosts = false, failedPosts = false, morePosts = false, accessDenied = false;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    directory = loadDirectory();
  }

  void clearDenied() {
    generation++;
    selected = null;
    posts = [];
    directory = Future.value([]);
    loadingPosts = false;
    accessDenied = true;
  }

  @override
  void didUpdateWidget(FamKonsulPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.canRead()) clearDenied();
  }

  @override
  void dispose() {
    queryEditor.dispose();
    super.dispose();
  }

  Future<List<FamKonsulGroup>> loadDirectory() async =>
      groupKonsul(await widget.readMembers(), ownKey: widget.ownKey);

  void resetDirectory() {
    setState(() {
      generation++;
      selected = null;
      accessDenied = false;
      tab = FamKonsulTab.members;
      query = '';
      queryEditor.clear();
      posts = [];
      loadingPosts = false;
      directory = loadDirectory();
    });
  }

  void select(FamKonsulGroup group) {
    setState(() { generation++; selected = group; tab = FamKonsulTab.members; posts = []; });
  }

  Future<void> selectTab(FamKonsulTab next) async {
    setState(() {
      generation++;
      tab = next;
      loadingPosts = false;
      failedPosts = false;
      morePosts = false;
      posts = [];
    });
    if (next != FamKonsulTab.members) await fetchPosts();
  }

  Future<void> fetchPosts() async {
    final group = selected;
    final kind = tab;
    final currentGeneration = generation;
    if (group == null || kind == FamKonsulTab.members || loadingPosts) return;
    setState(() { loadingPosts = true; failedPosts = false; });
    try {
      final rows = await widget.readPosts(group, kind, posts.isEmpty ? null : posts.last);
      if (!mounted || currentGeneration != generation) return;
      final existing = posts.map((p) => p['id']).toSet();
      setState(() {
        posts = [...posts, ...rows.where((p) => existing.add(p['id']))];
        morePosts = rows.length == FamKonsulReader.postPageSize;
        loadingPosts = false;
      });
    } on FamKonsulAccessDenied {
      if (!mounted || currentGeneration != generation) return;
      setState(clearDenied);
    } catch (_) {
      if (!mounted || currentGeneration != generation) return;
      setState(() { failedPosts = true; loadingPosts = false; });
    }
  }

  Future<void> openItem(String id, Future<void> Function(String) open) async {
    final currentGeneration = generation;
    try {
      await widget.verifyAccess();
      if (!mounted || currentGeneration != generation) return;
      if (!widget.canRead()) { setState(clearDenied); return; }
      await open(id);
    } on FamKonsulAccessDenied {
      if (!mounted || currentGeneration != generation) return;
      setState(clearDenied);
    } catch (_) {
      if (!mounted || currentGeneration != generation) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Belum dapat membuka Konsul. Coba lagi.')));
    }
  }

  Widget _intro(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.location_city_outlined, size: 30),
      const SizedBox(height: 8),
      Text('Temukan alumni di daerah Anda', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('Konsul dikelompokkan otomatis dari domisili profil. Anggota alumni terverifikasi dapat menjelajahi seluruh Konsul.'),
      if (widget.ownKey == null)
        TextButton.icon(onPressed: widget.editDomicile, icon: const Icon(Icons.edit_location_alt_outlined),
          label: const Text('Isi domisili di profil')),
      if (widget.ownKey != null)
        TextButton.icon(onPressed: widget.editDomicile, icon: const Icon(Icons.edit_location_alt_outlined),
          label: const Text('Ubah domisili di profil')),
    ]),
  );

  Widget _directory(BuildContext context) => FutureBuilder<List<FamKonsulGroup>>(
    future: directory,
    builder: (context, state) {
      if (state.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (state.error is FamKonsulAccessDenied) return _denied();
      if (state.hasError) return Center(child: TextButton.icon(
        onPressed: resetDirectory, icon: const Icon(Icons.refresh),
        label: const Text('Konsul belum dapat dimuat. Coba lagi.'),
      ));
      final groups = state.data ?? [];
      final shown = groups.where((g) => g.key.contains(query.toLowerCase().trim())).toList();
      return ListView.builder(
        itemCount: 3 + (shown.isEmpty ? 1 : shown.length),
        itemBuilder: (context,index) {
          if (index == 0) return _intro(context);
          if (index == 1) return Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: TextField(
            key: const ValueKey('konsul-search'),
            controller: queryEditor,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Cari kota atau kabupaten'),
            onChanged: (value) => setState(() => query = value),
          ));
          if (index == 2) return Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child:
            Text('${groups.length} Konsul · ${groups.fold<int>(0, (n,g) => n+g.members.length)} alumni berdomisili',
              style: Theme.of(context).textTheme.labelLarge));
          if (shown.isEmpty) return const Padding(padding: EdgeInsets.all(24),
            child: Center(child: Text('Belum ada Konsul yang cocok.')));
          final group = shown[index-3];
          return Column(children: [
            ListTile(
              leading: CircleAvatar(child: Icon(group.key == widget.ownKey ? Icons.home_outlined : Icons.location_on_outlined)),
              title: Text('Konsul ${group.label}', maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${group.members.length} alumni${group.key == widget.ownKey ? ' · Konsul Anda' : ''}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => select(group),
            ),
            const Divider(height: 1, indent: 72),
          ]);
        },
      );
    },
  );

  Widget _group(BuildContext context, FamKonsulGroup group) {
    final colors = Theme.of(context).colorScheme;
    final showingMembers = tab == FamKonsulTab.members;
    final rows = showingMembers ? group.members : posts;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(padding: const EdgeInsets.all(16), color: colors.surfaceContainerLow,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Konsul ${group.label}', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          Text('${group.members.length} alumni${group.key == widget.ownKey ? ' · Konsul Anda' : ''}'),
          const SizedBox(height: 10),
          const Text('Domisili dari profil anggota, bukan lokasi perangkat.'),
        ])),
      Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 6), child: Wrap(spacing: 8, children: [
        for (final choice in FamKonsulTab.values)
          ChoiceChip(label: Text(choice.label), selected: tab == choice,
            onSelected: (_) => selectTab(choice)),
      ])),
      if (!showingMembers) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text(tab == FamKonsulTab.agenda
          ? 'Postingan bertema agenda dari anggota setempat, bukan daftar agenda resmi. Lihat Agenda alumni di menu utama.'
          : 'Postingan anggota Konsul ini dari linimasa FAMEDIA. Bukan ruang privat Konsul.')),
      Expanded(child: ListView.builder(itemCount: rows.length + 1, itemBuilder: (context,index) {
        if (index == rows.length) {
          if (showingMembers) return const SizedBox(height: 24);
          if (loadingPosts) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
          if (failedPosts) return TextButton.icon(onPressed: fetchPosts, icon: const Icon(Icons.refresh), label: const Text('Coba lagi'));
          if (morePosts) return TextButton(onPressed: fetchPosts, child: const Text('Muat postingan berikutnya'));
          if (rows.isEmpty) return const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada postingan untuk kategori ini.')));
          return const SizedBox(height: 24);
        }
        final row = rows[index];
        if (showingMembers) {
          final name = row['display_name']?.toString() ?? 'Alumni';
          return ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text([
              if (row['mention_handle'] != null) '@${row['mention_handle']}',
              if (row['cohort_number'] != null) 'Angkatan ${row['cohort_number']}',
              if (row['graduation_year'] != null) 'Lulus ${row['graduation_year']}',
              if (row['profession']?.toString().trim().isNotEmpty == true) row['profession'].toString(),
            ].join(' · ')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openItem(row['user_id'].toString(), widget.openMember),
          );
        }
        final name = group.members.where((m) => m['user_id'] == row['author_id']).firstOrNull?['display_name']?.toString() ?? 'Alumni';
        return Column(children: [
          ListTile(
            leading: Icon(tab == FamKonsulTab.umkm ? Icons.storefront_outlined :
              tab == FamKonsulTab.agenda ? Icons.event_outlined : Icons.chat_bubble_outline),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(row['body']?.toString() ?? '', maxLines: 4, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openItem(row['id'].toString(), widget.openPost),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16),
        ]);
      })),
    ]);
  }

  Widget _denied() => const Center(child: Padding(
    padding: EdgeInsets.all(24), child: Text('Konsul hanya untuk anggota terverifikasi.'),
  ));

  @override
  Widget build(BuildContext context) {
    final group = selected;
    return Scaffold(
      appBar: AppBar(
        leading: group == null ? null : IconButton(
          icon: const Icon(Icons.arrow_back), tooltip: 'Daftar Konsul',
          onPressed: () => setState(() { generation++; selected = null; query = ''; queryEditor.clear(); }),
        ),
        title: const Text('Konsul'),
        actions: [IconButton(onPressed: resetDirectory, tooltip: 'Muat ulang Konsul', icon: const Icon(Icons.refresh))],
      ),
      body: accessDenied || !widget.canRead() ? _denied() : group == null ? _directory(context) : _group(context, group),
    );
  }
}
