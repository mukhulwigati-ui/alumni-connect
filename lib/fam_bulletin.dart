import 'fam_theme.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Compact navigation, deliberately outside the post composer.
class FamBulletinShortcuts extends StatelessWidget {
  const FamBulletinShortcuts({
    super.key,
    required this.onAnnouncements,
    required this.onAgenda,
  });

  final VoidCallback onAnnouncements;
  final VoidCallback onAgenda;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget action(IconData icon, String label, VoidCallback onTap) =>
        Expanded(child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            foregroundColor: colors.onSurfaceVariant,
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18),
            const SizedBox(width: 6),
            Flexible(child: Text(label, textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
          ]),
        ));
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [
          action(Icons.campaign_outlined, 'Pengumuman', onAnnouncements),
          SizedBox(height: 24, child: VerticalDivider(width: 1, color: colors.outlineVariant)),
          action(Icons.event_outlined, 'Agenda Alumni', onAgenda),
        ]),
      ),
    );
  }
}

class FamBulletinPage extends StatefulWidget {
  const FamBulletinPage({super.key, required this.sid, required this.isAdmin, this.agenda = false, this.ensureTerms});
  final String sid;
  final bool isAdmin;
  final bool agenda;
  final Future<bool> Function()? ensureTerms;

  @override
  State<FamBulletinPage> createState() => _FamBulletinPageState();
}

class _FamBulletinPageState extends State<FamBulletinPage> {
  static const pageSize = 20;
  String get table => widget.agenda ? 'alumni_events' : 'fam_announcements';
  String get entry => widget.agenda ? 'kegiatan' : 'pengumuman';
  String get title => widget.agenda ? 'Agenda alumni' : 'Pengumuman';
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
    if (widget.ensureTerms != null && !await widget.ensureTerms!()) return;
    if (!mounted) return;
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
    backgroundColor: Theme.of(context).colorScheme.surface,
    appBar: AppBar(
      backgroundColor: Theme.of(context).colorScheme.surface,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      actions: [
        IconButton(tooltip: 'Muat ulang', onPressed: loading ? null : () => load(), icon: const Icon(Icons.refresh)),
        const SizedBox(width: 8),
      ],
    ),
    body: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: ListView(
        primary: true,
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.agenda)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                borderRadius: FamUi.panelRadius,
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.calendar_month_outlined, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(child: Text(
                    'Temukan jadwal silaturahmi dan kegiatan keluarga alumni.',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  )),
                ]),
                if (widget.isAdmin) ...[
                  const SizedBox(height: 12),
                  Align(alignment: Alignment.centerRight, child: _createButton()),
                ],
              ]),
            )
          else ...[
            const Padding(
              padding: EdgeInsets.only(bottom: 18),
              child: Text('Informasi resmi dari pengurus Forum Alumni Al Muttaqin.',
                style: TextStyle(fontSize: 15, color: Color(0xFF68736D))),
            ),
            if (widget.isAdmin) Align(alignment: Alignment.centerRight, child: _createButton()),
          ],
          if (widget.agenda)
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.event_outlined), label: Text('Mendatang')),
                ButtonSegment(value: true, icon: Icon(Icons.history), label: Text('Riwayat')),
              ],
              showSelectedIcon: false,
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
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: FamUi.panelRadius,
              ),
              child: Column(children: [
                Icon(widget.agenda ? Icons.event_outlined : Icons.campaign_outlined, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 8),
                Text(widget.agenda
                  ? (past ? 'Belum ada kegiatan yang selesai.' : 'Belum ada kegiatan mendatang.')
                  : 'Belum ada pengumuman resmi.',
                  textAlign: TextAlign.center),
              ]),
            ),
          for (final row in rows)
            if (widget.agenda)
              _AgendaCard(row: row, actions: widget.isAdmin ? _entryActions(row) : null)
            else Card(
              margin: const EdgeInsets.only(bottom: 12),
              elevation: 0,
              color: Theme.of(context).colorScheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: FamUi.panelRadius,
                side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(row['created_at']).toLocal()),
                    style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  Text(row['title'].toString(),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  SelectableText(row['body'].toString()),
                  if (widget.isAdmin) _entryActions(row),
                ]),
              ),
            ),
          if (more) TextButton(onPressed: loading ? null : () => load(append: true), child: const Text('Muat berikutnya')),
        ],
      ),
    )),
  );

  Widget _createButton() => FilledButton.icon(
    onPressed: loading ? null : () => edit(),
    icon: const Icon(Icons.add),
    label: Text('Buat $entry'),
  );

  Widget _entryActions(Map<String, dynamic> row) => Wrap(
    spacing: 8,
    children: [
      TextButton.icon(
        onPressed: loading ? null : () => edit(row),
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: const Text('Edit'),
      ),
      TextButton.icon(
        onPressed: loading ? null : () => remove(row),
        icon: const Icon(Icons.delete_outline, size: 18),
        label: const Text('Hapus'),
      ),
    ],
  );
}

class _AgendaCard extends StatelessWidget {
  const _AgendaCard({required this.row, this.actions});

  final Map<String, dynamic> row;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final start = DateTime.parse(row['starts_at'] as String).toLocal();
    final endValue = row['ends_at'] as String?;
    final end = endValue == null ? null : DateTime.parse(endValue).toLocal();
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: FamUi.panelRadius,
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minWidth: 56),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: FamUi.controlRadius,
                ),
                child: Column(children: [
                  Text('${start.day}', style: text.headlineSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800, height: 1.05,
                  )),
                  const SizedBox(height: 3),
                  Text(_agendaMonths[start.month - 1].substring(0, 3), style: text.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700,
                  )),
                ]),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(row['title'].toString(), style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(_agendaDay(start), style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          _AgendaDetail(
            icon: Icons.schedule_outlined,
            label: _agendaTime(start, end),
          ),
          const SizedBox(height: 7),
          _AgendaDetail(icon: Icons.location_on_outlined, label: row['location'].toString()),
          const SizedBox(height: 12),
          SelectableText(row['body'].toString(), style: text.bodyMedium?.copyWith(height: 1.45)),
          if (actions != null) ...[
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 4),
            actions!,
          ],
        ]),
      ),
    );
  }
}

class _AgendaDetail extends StatelessWidget {
  const _AgendaDetail({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
      const SizedBox(width: 8),
      Expanded(child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
    ],
  );
}

const _agendaMonths = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
];
const _agendaWeekdays = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];

String _agendaDay(DateTime date) =>
    '${_agendaWeekdays[date.weekday - 1]}, ${date.day} ${_agendaMonths[date.month - 1]} ${date.year}';

String _agendaTime(DateTime start, DateTime? end) {
  String clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}.${time.minute.toString().padLeft(2, '0')}';
  final startTime = 'Pukul ${clock(start)}';
  if (end == null) return startTime;
  if (DateUtils.isSameDay(start, end)) return '$startTime–${clock(end)}';
  return '$startTime sampai ${_agendaDay(end)}, pukul ${clock(end)}';
}

String _agendaDateTime(DateTime time) => '${_agendaDay(time)} · ${_agendaTime(time, null)}';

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
          child: Text(startsAt == null ? 'Pilih waktu mulai' : 'Mulai ${_agendaDateTime(startsAt!)}')),
        OutlinedButton(onPressed: () => pickDate(end: true),
          child: Text(endsAt == null ? 'Pilih waktu selesai (opsional)' : 'Selesai ${_agendaDateTime(endsAt!)}')),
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

