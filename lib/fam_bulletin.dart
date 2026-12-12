import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FamBulletinPage extends StatefulWidget {
  const FamBulletinPage({super.key, required this.sid, required this.isAdmin});
  final String sid;
  final bool isAdmin;

  @override
  State<FamBulletinPage> createState() => _FamBulletinPageState();
}

class _FamBulletinPageState extends State<FamBulletinPage> {
  static const pageSize = 20;
  static const table = 'fam_announcements';

  final db = Supabase.instance.client;
  List<Map<String, dynamic>> rows = [];
  bool loading = true;
  bool more = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool append = false}) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      var query = db.from(table).select().eq('school_id', widget.sid);
      if (append && rows.isNotEmpty) {
        final last = rows.last;
        query = query.or('created_at.lt.${last['created_at']},and(created_at.eq.${last['created_at']},id.lt.${last['id']})');
      }
      final data = await query.order('created_at', ascending: false).order('id', ascending: false).limit(pageSize);
      if (!mounted) return;
      setState(() {
        rows = append ? [...rows, ...data] : data;
        more = data.length == pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Pengumuman gagal dimuat.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit([Map<String, dynamic>? row]) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _BulletinEditor(row: row),
    );
    if (!mounted || values == null || loading) return;
    await save(() async {
      if (row == null) {
        await db.from(table).insert({'school_id': widget.sid, ...values});
      } else {
        await db.from(table).update(values).eq('school_id', widget.sid).eq('id', row['id']).select('id').single();
      }
    });
  }

  Future<void> remove(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus pengumuman?'),
        content: Text(row['title'].toString()),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (!mounted || confirmed != true || loading) return;
    await save(() async {
      await db.from(table).delete().eq('school_id', widget.sid).eq('id', row['id']).select('id').single();
    });
  }

  Future<void> save(Future<void> Function() action) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await action();
      if (mounted) await load();
    } catch (_) {
      if (mounted) setState(() {
        loading = false;
        error = 'Perubahan gagal disimpan. Periksa izin dan koneksi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pengumuman FAM'), actions: [
      IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => load(), icon: const Icon(Icons.refresh)),
    ]),
    body: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 700),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        if (widget.isAdmin)
          FilledButton.icon(onPressed: loading ? null : () => edit(),
            icon: const Icon(Icons.add), label: const Text('Buat pengumuman')),
        if (loading) const LinearProgressIndicator(),
        if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (!loading && error == null && rows.isEmpty) const Text('Belum ada pengumuman resmi.'),
        for (final row in rows) Card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Forum Alumni Al Muttaqin', style: TextStyle(color: Theme.of(context).colorScheme.primary)),
            const SizedBox(height: 4),
            Text(row['title'].toString(), style: Theme.of(context).textTheme.titleLarge),
            Text(MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(row['created_at']).toLocal())),
            const SizedBox(height: 8),
            SelectableText(row['body'].toString()),
            if (widget.isAdmin) Wrap(children: [
              TextButton(onPressed: loading ? null : () => edit(row), child: const Text('Edit')),
              TextButton(onPressed: loading ? null : () => remove(row), child: const Text('Hapus')),
            ]),
          ]),
        )),
        if (more) TextButton(onPressed: loading ? null : () => load(append: true), child: const Text('Muat berikutnya')),
      ]),
    )),
  );
}

class _BulletinEditor extends StatefulWidget {
  const _BulletinEditor({required this.row});
  final Map<String, dynamic>? row;

  @override
  State<_BulletinEditor> createState() => _BulletinEditorState();
}

class _BulletinEditorState extends State<_BulletinEditor> {
  final form = GlobalKey<FormState>();
  late String title = widget.row?['title'] ?? '';
  late String body = widget.row?['body'] ?? '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.row == null ? 'Buat pengumuman' : 'Edit pengumuman'),
    scrollable: true,
    content: SizedBox(width: 500, child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextFormField(initialValue: title, maxLength: 160, autofocus: true,
        decoration: const InputDecoration(labelText: 'Judul'),
        validator: (value) => value!.trim().isEmpty ? 'Judul wajib diisi' : null,
        onChanged: (value) => title = value),
      TextFormField(initialValue: body, maxLength: 5000, minLines: 3, maxLines: 8,
        decoration: const InputDecoration(labelText: 'Isi pengumuman'),
        validator: (value) => value!.trim().isEmpty ? 'Isi wajib diisi' : null,
        onChanged: (value) => body = value),
    ]))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
      FilledButton(onPressed: () {
        if (form.currentState!.validate()) Navigator.pop(context, {'title': title.trim(), 'body': body.trim()});
      }, child: Text(widget.row == null ? 'Terbitkan' : 'Simpan')),
    ],
  );
}
