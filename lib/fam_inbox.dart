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
    required this.startConversation, required this.onUnreadChanged, this.initialPeer});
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

  Widget messageRow(Map<String,dynamic> row) {
    final mine = row['sender_id'] == widget.viewer;
    final colors = Theme.of(context).colorScheme;
    final bubble = Container(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      padding: const EdgeInsets.fromLTRB(12,8,12,6),
      constraints: const BoxConstraints(maxWidth: 400),
      decoration: BoxDecoration(color: mine ? colors.primaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        // Plain text only. Do not linkify, embed, or render media.
        Text(row['body']?.toString() ?? ''),
        const SizedBox(height: 2),
        Text(timeLabel(row['created_at']), style: Theme.of(context).textTheme.labelSmall),
      ]),
    );
    return Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end, children: [
        Flexible(child: bubble),
        if (!mine) IconButton(tooltip: 'Laporkan pesan', onPressed: loading || sending ? null : () => reportMessage(row),
          icon: const Icon(Icons.outlined_flag, size: 18)),
      ]);
  }

  Widget conversation() => Column(children: [
    Expanded(child: messages.isEmpty && !loading && !failed
      ? const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('Belum ada pesan. Sapa alumni dengan ramah.')))
      : ListView.builder(reverse: true, padding: const EdgeInsets.all(8),
        itemCount: messages.length + (more ? 1 : 0),
        itemBuilder: (context,index) => index == messages.length
          ? TextButton(onPressed: loading ? null : () => refresh(older:true), child: const Text('Muat pesan sebelumnya'))
          : messageRow(messages[index]))),
    if (!failed)
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(8), child: Row(
        crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: TextField(key: const ValueKey('inbox-message-editor'), controller: editor,
            enabled: !sending, maxLength: 2000, minLines: 1, maxLines: 4,
            decoration: const InputDecoration(labelText: 'Tulis pesan teks…', counterText: ''),
            onChanged: (_) => setState(() {}))),
          const SizedBox(width: 6),
          IconButton.filled(tooltip: 'Kirim pesan', onPressed: loading || sending || editor.text.trim().isEmpty ? null : sendMessage,
            icon: const Icon(Icons.send_outlined)),
        ],
      ))),
  ]);

  @override
  Widget build(BuildContext context) {
    if (!widget.isCurrent()) return Scaffold(
      appBar: AppBar(title: const Text('Inbox')),
      body: const Center(child: Text('Halaman tidak tersedia.')),
    );
    return Scaffold(
      appBar: AppBar(
        leading: peer == null ? null : IconButton(tooltip: 'Daftar percakapan', onPressed: sending ? null : () => choose(null), icon: const Icon(Icons.arrow_back)),
        title: Text(peer?.name ?? 'Inbox', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (peer != null) IconButton(onPressed: sending || loading ? null : blockPeer, icon: const Icon(Icons.block), tooltip: 'Blokir alumni'),
          IconButton(onPressed: loading || sending ? null : () => refresh(), icon: const Icon(Icons.refresh), tooltip: 'Muat ulang pesan'),
        ],
      ),
      body: Column(children: [
        if (loading) const LinearProgressIndicator(),
        if (failed) Padding(padding: const EdgeInsets.all(12), child: TextButton.icon(
          onPressed: loading ? null : () => refresh(), icon: const Icon(Icons.refresh),
          label: const Text('Pesan tidak tersedia. Coba lagi.'))),
        Expanded(child: peer == null ? threadList() : conversation()),
      ]),
    );
  }
}
