import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FamBulletinPage extends StatefulWidget {
  const FamBulletinPage({super.key, required this.sid, required this.isAdmin, this.agenda = false});
  final String sid;
  final bool isAdmin;
  final bool agenda;

  @override
  State<FamBulletinPage> createState() => _FamBulletinPageState();
}

class _FamBulletinPageState extends State<FamBulletinPage> {
  static const pageSize = 20;
  String get table => widget.agenda ? 'alumni_events' : 'fam_announcements';
  String get entry => widget.agenda ? 'kegiatan' : 'pengumuman';
  String get title => widget.agenda ? 'Agenda alumni' : 'Pengumuman FAM';
  bool past = false;
  DateTime cutoff = DateTime.now().toUtc();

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
      final field = widget.agenda ? 'starts_at' : 'created_at';
      final ascending = widget.agenda && !past;
      if (widget.agenda) {
        if (!append) cutoff = DateTime.now().toUtc();
        final instant = cutoff.toIso8601String();
        query = past
          ? query.or('ends_at.lt.$instant,and(ends_at.is.null,starts_at.lt.$instant)')
          : query.or('ends_at.gte.$instant,and(ends_at.is.null,starts_at.gte.$instant)');
      }
      if (append && rows.isNotEmpty) {
        final last = rows.last;
        final op = ascending ? 'gt' : 'lt';
        query = query.or('$field.$op.${last[field]},and($field.eq.${last[field]},id.$op.${last['id']})');
      }
      final data = await query.order(field, ascending: ascending).order('id', ascending: ascending).limit(pageSize);
      if (!mounted) return;
      setState(() {
        rows = append ? [...rows, ...data] : data;
        more = data.length == pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Daftar $entry gagal dimuat.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit([Map<String, dynamic>? row]) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _BulletinEditor(row: row, agenda: widget.agenda),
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
        title: Text('Hapus $entry?'),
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
    backgroundColor: Colors.white,
    appBar: AppBar(
      backgroundColor: Colors.white,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      actions: [
        IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => load(), icon: const Icon(Icons.refresh)),
        const SizedBox(width: 8),
      ],
    ),
    body: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: ListView(
        primary: false,
        padding: const EdgeInsets.all(16),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Text(widget.agenda ? 'Temukan jadwal silaturahmi dan kegiatan keluarga alumni.' : 'Informasi resmi dari pengurus Forum Alumni Al Muttaqin.', style: const TextStyle(fontSize: 15, color: Color(0xFF68736D))),
          ),
          if (widget.isAdmin) Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: loading ? null : () => edit(),
              icon: const Icon(Icons.add),
              label: Text('Buat $entry'),
            ),
          ),
          if (widget.isAdmin && widget.agenda) const SizedBox(height: 12),
          if (widget.agenda)
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Mendatang')),
                ButtonSegment(value: true, label: Text('Riwayat')),
              ],
              selected: {past},
              onSelectionChanged: loading ? null : (selected) {
                setState(() { past = selected.single; rows = []; more = false; });
                load();
              },
            ),
          if (widget.isAdmin || widget.agenda) const SizedBox(height: 14),
          if (loading) const LinearProgressIndicator(),
          if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (!loading && error == null && rows.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F7F5),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(children: [
                Icon(widget.agenda ? Icons.event_outlined : Icons.campaign_outlined, color: const Color(0xFF164D30)),
                const SizedBox(height: 8),
                Text(widget.agenda ? 'Belum ada kegiatan dalam daftar ini.' : 'Belum ada pengumuman resmi.',
                  textAlign: TextAlign.center),
              ]),
            ),
          for (final row in rows)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: Color(0xFFF0F2F1), width: 0.7),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    widget.agenda ? bulletinDate(context, DateTime.parse(row['starts_at']).toLocal())
                        : MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(row['created_at']).toLocal()),
                    style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  Text(row['title'].toString(),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  if (widget.agenda) ...[
                    const SizedBox(height: 6),
                    if (row['ends_at'] != null)
                      Text('Selesai ${bulletinDate(context, DateTime.parse(row['ends_at']).toLocal())}'),
                    Row(children: [
                      const Icon(Icons.location_on_outlined, size: 17),
                      const SizedBox(width: 4),
                      Expanded(child: Text(row['location'].toString())),
                    ]),
                  ],
                  const SizedBox(height: 10),
                  SelectableText(row['body'].toString()),
                  if (widget.isAdmin) Wrap(children: [
                    TextButton.icon(onPressed: loading ? null : () => edit(row), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit')),
                    TextButton.icon(onPressed: loading ? null : () => remove(row), icon: const Icon(Icons.delete_outline, size: 18), label: const Text('Hapus')),
                  ]),
                ]),
              ),
            ),
          if (more) TextButton(onPressed: loading ? null : () => load(append: true), child: const Text('Muat berikutnya')),
        ],
      ),
    )),
  );
}

String bulletinDate(BuildContext context, DateTime time) {
  final localizations = MaterialLocalizations.of(context);
  final date = localizations.formatMediumDate(time);
  final clock = localizations.formatTimeOfDay(TimeOfDay.fromDateTime(time));
  return '$date · $clock';
}

class _BulletinEditor extends StatefulWidget {
  const _BulletinEditor({required this.row, required this.agenda});
  final Map<String, dynamic>? row;
  final bool agenda;

  @override
  State<_BulletinEditor> createState() => _BulletinEditorState();
}

class _BulletinEditorState extends State<_BulletinEditor> {
  final form = GlobalKey<FormState>();
  late String title = widget.row?['title'] ?? '';
  late String body = widget.row?['body'] ?? '';
  late String location = widget.row?['location'] ?? '';
  late DateTime? startsAt = parseDate(widget.row?['starts_at']);
  late DateTime? endsAt = parseDate(widget.row?['ends_at']);
  String? dateError;
  String get entry => widget.agenda ? 'kegiatan' : 'pengumuman';

  DateTime? parseDate(String? value) => value == null ? null : DateTime.parse(value).toLocal();

  Future<void> pickDate({required bool end}) async {
    final now = DateTime.now();
    final start = (end ? endsAt ?? startsAt : startsAt) ?? now;
    final day = await showDatePicker(context: context, initialDate: start,
      firstDate: DateTime(2000), lastDate: DateTime(now.year + 10, 12, 31));
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    if (time == null || !mounted) return;
    setState(() {
      final date = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      if (end) {
        endsAt = date;
      } else {
        startsAt = date;
      }
      dateError = null;
    });
  }

  void submit() {
    if (!form.currentState!.validate()) return;
    final start = startsAt;
    final end = endsAt;
    if (widget.agenda && (start == null || (end != null && !end.isAfter(start)))) {
      setState(() => dateError = 'Pilih waktu mulai dan, jika diisi, waktu selesai setelahnya.');
      return;
    }
    Navigator.pop(context, {
      'title': title.trim(), 'body': body.trim(),
      if (widget.agenda) ...{
        'location': location.trim(),
        'starts_at': start!.toUtc().toIso8601String(),
        'ends_at': end?.toUtc().toIso8601String(),
      },
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.row == null ? 'Buat $entry' : 'Edit $entry'),
    scrollable: true,
    content: SizedBox(width: 500, child: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextFormField(initialValue: title, maxLength: 160, autofocus: true,
        decoration: const InputDecoration(labelText: 'Judul'),
        validator: (value) => value!.trim().isEmpty ? 'Judul wajib diisi' : null,
        onChanged: (value) => title = value),
      TextFormField(initialValue: body, maxLength: 5000, minLines: 3, maxLines: 8,
        decoration: InputDecoration(labelText: 'Deskripsi $entry'),
        validator: (value) => value!.trim().isEmpty ? 'Isi wajib diisi' : null,
        onChanged: (value) => body = value),
      if (widget.agenda) ...[
        TextFormField(initialValue: location, maxLength: 200,
          decoration: const InputDecoration(labelText: 'Lokasi atau tautan'),
          validator: (value) => value!.trim().isEmpty ? 'Lokasi wajib diisi' : null,
          onChanged: (value) => location = value),
        OutlinedButton(onPressed: () => pickDate(end: false),
          child: Text(startsAt == null ? 'Pilih waktu mulai' : 'Mulai ${bulletinDate(context, startsAt!)}')),
        OutlinedButton(onPressed: () => pickDate(end: true),
          child: Text(endsAt == null ? 'Pilih waktu selesai (opsional)' : 'Selesai ${bulletinDate(context, endsAt!)}')),
        if (endsAt != null) TextButton(onPressed: () => setState(() => endsAt = null), child: const Text('Hapus waktu selesai')),
        if (dateError != null) Text(dateError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    ]))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
      FilledButton(onPressed: submit, child: Text(widget.row == null ? 'Terbitkan' : 'Simpan')),
    ],
  );
}
