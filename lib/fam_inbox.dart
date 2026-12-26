import 'dart:async';

import 'package:flutter/material.dart';

class FamInboxPeer {
  const FamInboxPeer(this.id, this.name);
  final String id;
  final String name;
}

/// All returned values come from participant-scoped RPCs. This page never
/// stores messages in local preferences or fetches, parses, or embeds links.
class FamInboxPage extends StatefulWidget {
  const FamInboxPage({super.key, required this.viewer, required this.isCurrent,
    required this.readThreads, required this.readMessages, required this.send,
    required this.markRead, required this.report, required this.block,
    required this.startConversation, required this.onUnreadChanged, this.managePreferences, this.initialPeer});
  final String viewer;
  final bool Function() isCurrent;
  final Future<List<Map<String, dynamic>>> Function(int offset) readThreads;
  final Future<List<Map<String, dynamic>>> Function(String peer, int? before) readMessages;
  final Future<bool> Function(String peer, String body) send;
  final Future<void> Function(String peer, int through) markRead;
  final Future<void> Function(int id, String reason) report;
  final Future<void> Function(String peer) block;
  final VoidCallback startConversation;
  final VoidCallback onUnreadChanged;
  final Future<void> Function()? managePreferences;
  final FamInboxPeer? initialPeer;

  @override
  State<FamInboxPage> createState() => _FamInboxPageState();
}

class _FamInboxPageState extends State<FamInboxPage> {
  final editor = TextEditingController();
  FamInboxPeer? peer;
  List<Map<String,dynamic>> threads = [], messages = [];
  bool loading = false, failed = false, sending = false, more = false;
  int generation = 0;
  int? markedThrough;
  Timer? refreshTimer;

  bool get current => mounted && widget.isCurrent();

  @override
  void initState() {
    super.initState();
    peer = widget.initialPeer;
    unawaited(refresh());
    refreshTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (current && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true && !sending && !loading) {
        unawaited(refresh(background: true));
      }
    });
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    editor.dispose();
    super.dispose();
  }

  void choose(FamInboxPeer? next) {
    if (!current || sending) return;
    setState(() {
      generation++;
      peer = next;
      editor.clear();
      messages = [];
      threads = [];
      loading = false;
      failed = false;
      more = false;
      markedThrough = null;
    });
    unawaited(refresh());
  }

  int? messageId(Map<String,dynamic> row) => row['id'] is int ? row['id'] as int : int.tryParse(row['id'].toString());

  void clearUnavailable() {
    if (!mounted) return;
    setState(() {
      generation++;
      threads = [];
      messages = [];
      editor.clear();
      loading = false;
      sending = false;
      failed = true;
      more = false;
    });
  }

  Future<void> refresh({bool older = false, bool background = false}) async {
    if (!current || loading) return;
    final epoch = generation;
    final selected = peer;
    bool valid() => current && generation == epoch;
    setState(() { loading = true; failed = false; });
    try {
      final rows = selected == null
          ? await widget.readThreads(older ? threads.length : 0)
          : await widget.readMessages(selected.id, older && messages.isNotEmpty ? messageId(messages.last) : null);
      if (!valid()) { if (!current) clearUnavailable(); return; }
      setState(() {
        if (selected == null) {
          final seen = older ? threads.map((row) => row['peer']).toSet() : <Object?>{};
          threads = [if (older) ...threads, ...rows.where((row) => seen.add(row['peer']))];
        } else {
          final seen = <Object?>{};
          final combined = older ? [...messages, ...rows] : [...rows, if (background) ...messages];
          messages = combined.where((row) => seen.add(row['id'])).toList();
        }
        if (!background || rows.length < 50) more = rows.length == 50;
      });
      if (selected != null && ModalRoute.of(context)?.isCurrent == true) {
        final incoming = rows.where((row) => row['sender_id'] == selected.id).firstOrNull;
        final through = incoming == null ? null : messageId(incoming);
        if (through != null && (markedThrough == null || through > markedThrough!)) {
          await widget.markRead(selected.id, through);
          if (!valid()) { if (!current) clearUnavailable(); return; }
          markedThrough = through;
          widget.onUnreadChanged();
        }
      }
    } catch (_) {
      if (valid()) {
        // Never retain a message cache after failure; authorization may have changed.
        setState(() { threads = []; messages = []; failed = true; more = false; });
      } else if (!current) {
        clearUnavailable();
      }
    } finally {
      if (valid()) setState(() => loading = false);
    }
  }

  Future<void> sendMessage() async {
    final selected = peer;
    final body = editor.text.trim();
    if (selected == null || !current || sending || loading || failed || body.isEmpty) return;
    final epoch = generation;
    setState(() => sending = true);
    bool valid() => current && generation == epoch;
    try {
      final sent = await widget.send(selected.id, body);
      if (!valid()) { if (!current) clearUnavailable(); return; }
      if (sent) {
        editor.clear();
        await refresh();
      }
    } catch (_) {
      if (valid()) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Pesan belum terkirim. Periksa akses dan coba lagi.')));
        await refresh();
      }
    } finally {
      if (valid()) setState(() => sending = false);
    }
  }

  Future<void> reportMessage(Map<String,dynamic> row) async {
    final mid = messageId(row);
    if (mid == null || row['sender_id'] == widget.viewer || !current || sending || loading) return;
    final epoch = generation;
    String why = '';
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
      StatefulBuilder(builder: (ctx, update) => AlertDialog(
        title: const Text('Laporkan pesan'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Hanya pesan ini dan alasan laporan yang akan dilihat moderator yang berwenang, bukan isi percakapan lainnya.'),
          TextField(maxLength: 500, maxLines: 3,
            decoration: const InputDecoration(labelText: 'Alasan laporan', helperText: 'Minimal 8 karakter'),
            onChanged: (value) => update(() => why = value.trim())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Batal')),
          FilledButton(onPressed: why.length < 8 ? null : () => Navigator.pop(ctx,true), child: const Text('Kirim laporan')),
        ],
      )));
    if (!current || generation != epoch || confirmed != true) return;
    try {
      await widget.report(mid,why);
      if (current && generation == epoch) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laporan pesan dikirim.')));
    } catch (_) {
      if (current && generation == epoch) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laporan belum dapat dikirim. Coba lagi.')));
    }
  }

  Future<void> blockPeer() async {
    final selected = peer;
    if (selected == null || !current || sending || loading) return;
    final epoch = generation;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Blokir ${selected.name}?'),
      content: const Text('Anda tidak dapat lagi melihat percakapan atau berinteraksi dengan alumni ini. Anda dapat membuka blokir di pengaturan profil.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx,false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx,true), child: const Text('Blokir')),
      ],
    ));
    if (!current || generation != epoch || confirmed != true) return;
    setState(() => sending = true);
    try {
      await widget.block(selected.id);
      if (!current || generation != epoch) return;
      setState(() => sending = false);
      choose(null);
      widget.onUnreadChanged();
    } catch (_) {
      if (current && generation == epoch) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Blokir belum dapat disimpan. Coba lagi.')));
    } finally {
      if (current && generation == epoch) setState(() => sending = false);
    }
  }

  String timeLabel(Object? raw) {
    final time = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (time == null) return '';
    final day = '${time.day}/${time.month}/${time.year}';
    return '$day ${time.hour.toString().padLeft(2,'0')}:${time.minute.toString().padLeft(2,'0')}';
  }

  Widget threadList() => ListView(primary: true, padding: const EdgeInsets.all(12), children: [
    const Text('Pesan pribadi antaralumni terverifikasi. Teks saja, tanpa foto, video atau lampiran.'),
    const SizedBox(height: 12),
    OutlinedButton.icon(onPressed: widget.startConversation, icon: const Icon(Icons.person_search_outlined), label: const Text('Cari alumni untuk menyapa')),
    if (!loading && !failed && threads.isEmpty)
      const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Belum ada percakapan. Buka profil alumni, lalu pilih Pesan.'))),
    for (final row in threads)
      ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
        title: Text(row['display_name']?.toString() ?? 'Alumni', maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(timeLabel(row['latest_at'])),
        trailing: (row['unread'] is num && (row['unread'] as num)>0)
          ? Badge(label: Text((row['unread'] as num)>99 ? '99+' : row['unread'].toString()))
          : const Icon(Icons.chevron_right),
        onTap: () => choose(FamInboxPeer(row['peer'].toString(),row['display_name']?.toString() ?? 'Alumni')),
      ),
    if (more && !loading) TextButton(onPressed: () => refresh(older:true), child: const Text('Muat percakapan lainnya')),
  ]);

  DateTime? localTime(Object? raw) => DateTime.tryParse(raw?.toString() ?? '')?.toLocal();

  bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  String shortTime(DateTime? time) => time == null ? '' :
      '${time.hour.toString().padLeft(2,'0')}:${time.minute.toString().padLeft(2,'0')}';

  String dayLabel(DateTime time) {
    final now = DateTime.now();
    if (sameDay(time, now)) return 'Hari ini';
    if (sameDay(time, DateTime(now.year, now.month, now.day - 1))) return 'Kemarin';
    const months = ['Jan','Feb','Mar','Apr','Mei','Jun','Jul','Agu','Sep','Okt','Nov','Des'];
    return '${time.day} ${months[time.month - 1]} ${time.year}';
  }

  bool grouped(Map<String,dynamic> a, Map<String,dynamic>? b) {
    if (b == null || a['sender_id'] != b['sender_id']) return false;
    final first = localTime(a['created_at']), second = localTime(b['created_at']);
    return first != null && second != null && sameDay(first, second) &&
        first.difference(second).abs() <= const Duration(minutes: 5);
  }

  Widget chatAvatar(String name, {double radius = 18}) {
    final colors = Theme.of(context).colorScheme;
    final words = name.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    final initials = words.take(2).map((word) => String.fromCharCode(word.runes.first).toUpperCase()).join();
    return CircleAvatar(radius: radius, backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
      child: Text(initials.isEmpty ? 'A' : initials,
        style: TextStyle(fontSize: radius * .78, fontWeight: FontWeight.w700)));
  }

  Widget dateDivider(DateTime time) {
    final colors = Theme.of(context).colorScheme;
    return Padding(padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 24), child: Row(children: [
      Expanded(child: Divider(color: colors.outlineVariant)),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(dayLabel(time), style: Theme.of(context).textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w600, color: colors.onSurfaceVariant))),
      Expanded(child: Divider(color: colors.outlineVariant)),
    ]));
  }

  Widget messageRow(int index) {
    final row = messages[index];
    final mine = row['sender_id'] == widget.viewer;
    final older = index + 1 < messages.length ? messages[index + 1] : null;
    final newer = index > 0 ? messages[index - 1] : null;
    final previousGroup = grouped(row, older), nextGroup = grouped(row, newer);
    final time = localTime(row['created_at']), olderTime = localTime(older?['created_at']);
    final colors = Theme.of(context).colorScheme;
    final textColor = mine ? colors.onPrimary : colors.onSurface;
    final partTop = Radius.circular(previousGroup ? 6 : 19);
    final partBottom = Radius.circular(nextGroup ? 6 : 19);
    final bubble = Container(
      padding: const EdgeInsets.fromLTRB(13,9,13,7),
      constraints: const BoxConstraints(maxWidth: 440),
      decoration: BoxDecoration(
        color: mine ? colors.primary : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.only(
          topLeft: mine ? const Radius.circular(19) : partTop,
          topRight: mine ? partTop : const Radius.circular(19),
          bottomLeft: mine ? const Radius.circular(19) : partBottom,
          bottomRight: mine ? partBottom : const Radius.circular(19),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        // Plain text only; no linkification, media rendering, or status claims.
        Text(row['body']?.toString() ?? '', style: TextStyle(color: textColor, fontSize: 15, height: 1.35)),
        if (!nextGroup && time != null) Padding(padding: const EdgeInsets.only(top: 3),
          child: Text(shortTime(time), style: TextStyle(fontSize: 10, height: 1.15,
            color: mine ? colors.onPrimary.withValues(alpha: .86) : colors.onSurfaceVariant))),
      ]),
    );
    return Column(children: [
      if (time != null && (olderTime == null || !sameDay(time, olderTime))) dateDivider(time),
      Padding(padding: EdgeInsets.only(top: previousGroup ? 2 : 9, bottom: 2),
        child: LayoutBuilder(builder: (context, constraints) => Row(
          mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (!mine) SizedBox(width: 32, child: nextGroup ? null : chatAvatar(peer?.name ?? 'Alumni', radius: 14)),
            if (!mine) const SizedBox(width: 6),
            Flexible(child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: (constraints.maxWidth * .76).clamp(0.0,440.0).toDouble()),
              child: bubble,
            )),
            if (!mine) IconButton(tooltip: 'Laporkan pesan', onPressed: loading || sending ? null : () => reportMessage(row),
              icon: Icon(Icons.outlined_flag, size: 16, color: colors.onSurfaceVariant)),
          ],
        ))),
    ]);
  }

  Widget chatState(IconData icon, String title, String description, {bool retry = false}) {
    final colors = Theme.of(context).colorScheme;
    return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 340),
      child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          CircleAvatar(radius: 32, backgroundColor: colors.primaryContainer,
            child: Icon(icon, size: 30, color: colors.onPrimaryContainer)),
          const SizedBox(height: 15),
          Text(title, textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(description, textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13, height: 1.45)),
          if (retry) TextButton.icon(onPressed: loading ? null : () => refresh(),
            icon: const Icon(Icons.refresh), label: const Text('Coba lagi')),
        ],
      )),
    ));
  }

  Widget conversation() {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(color: Color.alphaBlend(colors.primary.withValues(alpha: .025), colors.surface),
      child: Column(children: [
        Expanded(child: failed
          ? chatState(Icons.chat_bubble_outline, 'Percakapan tidak tersedia', 'Periksa koneksi dan izin akses.', retry: true)
          : messages.isEmpty && loading
            ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(), SizedBox(height: 12), Text('Memuat pesan…'),
              ]))
            : messages.isEmpty
              ? chatState(Icons.waving_hand_outlined, 'Mulai percakapan', 'Sapa alumni dengan ramah. Pesan hanya berupa teks.')
              : ListView.builder(reverse: true, padding: const EdgeInsets.fromLTRB(12,8,12,12),
                itemCount: messages.length + (more ? 1 : 0),
                itemBuilder: (context,index) => index == messages.length
                  ? Center(child: TextButton(onPressed: loading ? null : () => refresh(older:true), child: const Text('Muat pesan sebelumnya')))
                  : messageRow(index))),
        if (!failed)
          DecoratedBox(decoration: BoxDecoration(color: colors.surface,
            border: Border(top: BorderSide(color: colors.outlineVariant))),
            child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12,10,12,9), child: Row(
              crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Semantics(label: 'Tulis pesan teks', child: TextField(key: const ValueKey('inbox-message-editor'), controller: editor,
                  enabled: !sending, maxLength: 2000, minLines: 1, maxLines: 4,
                  decoration: InputDecoration(hintText: 'Tulis pesan…', counterText: '',
                    filled: true, fillColor: colors.surfaceContainerHighest,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide(color: colors.primary))),
                  onChanged: (_) => setState(() {})))),
                const SizedBox(width: 8),
                IconButton.filled(tooltip: 'Kirim pesan', onPressed: loading || sending || editor.text.trim().isEmpty ? null : sendMessage,
                  style: IconButton.styleFrom(minimumSize: const Size(46,46)),
                  icon: Icon(sending ? Icons.hourglass_top_rounded : Icons.send_rounded, size: 21)),
              ],
            )))),
      ]));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) return Scaffold(
      appBar: AppBar(title: const Text('Inbox')),
      body: const Center(child: Text('Halaman tidak tersedia.')),
    );
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: peer == null ? null : 64 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0,3.0).toDouble(),
        leading: peer == null ? null : IconButton(tooltip: 'Daftar percakapan', onPressed: sending ? null : () => choose(null), icon: const Icon(Icons.arrow_back)),
        title: peer == null ? const Text('Inbox') : Row(children: [
          chatAvatar(peer!.name), const SizedBox(width: 10),
          Expanded(child: Tooltip(message: peer!.name, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(peer!.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text('Pesan pribadi', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]))),
        ]),
        actions: [
          if (peer != null) PopupMenuButton<String>(tooltip: 'Opsi percakapan', enabled: !sending && !loading,
            onSelected: (value) async {
              if (value == 'refresh') await refresh();
              if (value == 'block') await blockPeer();
              if (value == 'preferences') { await widget.managePreferences?.call(); if (current) await refresh(); }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'refresh', child: Text('Muat ulang pesan')),
              const PopupMenuItem(value: 'block', child: Text('Blokir alumni')),
              if (widget.managePreferences != null) const PopupMenuItem(value: 'preferences', child: Text('Kelola blokir dan mute')),
            ])
          else IconButton(onPressed: loading || sending ? null : () => refresh(), icon: const Icon(Icons.refresh), tooltip: 'Muat ulang pesan'),
        ],
      ),
      body: Column(children: [
        if (loading && (peer == null || messages.isNotEmpty)) const LinearProgressIndicator(minHeight: 2),
        if (failed && peer == null) Padding(padding: const EdgeInsets.all(12), child: TextButton.icon(
          onPressed: loading ? null : () => refresh(), icon: const Icon(Icons.refresh),
          label: const Text('Pesan tidak tersedia. Coba lagi.'))),
        Expanded(child: peer == null ? threadList() : conversation()),
      ]),
    );
  }
}
