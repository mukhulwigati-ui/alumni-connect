import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import 'fam_emoji.dart';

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
    required this.startConversation, required this.onUnreadChanged, this.managePreferences, this.initialPeer, this.readAvatarUrls, this.deleteMessage, this.readRemoved});
  final String viewer;
  final bool Function() isCurrent;
  final Future<List<Map<String, dynamic>>> Function(int offset) readThreads;
  final Future<List<Map<String, dynamic>>> Function(String peer, int? before) readMessages;
  final Future<bool> Function(String peer, String body) send;
  final Future<void> Function(String peer, int through) markRead;
  final Future<void> Function(int id, String reason) report;
  final Future<void> Function(String peer, int id, bool forAll)? deleteMessage;
  final Future<List<Map<String,dynamic>>> Function(String peer, List<int> ids)? readRemoved;
  final Future<void> Function(String peer) block;
  final VoidCallback startConversation;
  final VoidCallback onUnreadChanged;
  final Future<void> Function()? managePreferences;
  final FamInboxPeer? initialPeer;
  // Optional photo resolver; only invoked for peers returned by an authorized inbox read.
  final Future<Map<String,String>> Function(List<String> peerIds)? readAvatarUrls;

  @override
  State<FamInboxPage> createState() => _FamInboxPageState();
}

class _FamInboxPageState extends State<FamInboxPage> {
  final editor = TextEditingController();
  final editorFocus = FocusNode();
  final chatScroll = ScrollController();
  Map<String,String> peerAvatarUrls = {};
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
    editorFocus.dispose();
    chatScroll.dispose();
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
      peerAvatarUrls = {};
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
      peerAvatarUrls = {};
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
    final oldMax = chatScroll.hasClients ? chatScroll.position.maxScrollExtent : 0.0;
    final oldOffset = chatScroll.hasClients ? chatScroll.offset : 0.0;
    final followNewest = !background || oldMax - oldOffset < 100;
    bool valid() => current && generation == epoch;
    setState(() { loading = true; failed = false; });
    try {
      final rows = selected == null
          ? await widget.readThreads(older ? threads.length : 0)
          : await widget.readMessages(selected.id, older && messages.isNotEmpty ? messageId(messages.last) : null);
      if (!valid()) { if (!current) clearUnavailable(); return; }
      // Reconcile already-loaded older pages against server withdrawals or
      // self-deletions on another device. Never resurrect absent recent rows.
      var cached = <Map<String,dynamic>>[];
      final readRemoved = widget.readRemoved;
      if (selected != null && background && rows.length == 50) {
        final boundary = messageId(rows.last);
        if (boundary != null) {
          cached = messages.where((row) => (messageId(row) ?? boundary) < boundary).toList();
        }
        if (readRemoved != null && cached.isNotEmpty) {
          final ids = cached.map(messageId).whereType<int>().toList();
          final changes = <int,Map<String,dynamic>>{};
          for (var offset = 0; offset < ids.length; offset += 500) {
            final batch = ids.skip(offset).take(500).toList();
            final removed = await readRemoved(selected.id, batch);
            if (!valid()) { if (!current) clearUnavailable(); return; }
            for (final row in removed) {
              final id = messageId(row);
              if (id != null) changes[id] = row;
            }
          }
          cached = [
            for (final row in cached)
              if (changes[messageId(row)]?['hidden'] != true)
                if (changes[messageId(row)]?['deleted_for_all'] == true)
                  {...row, 'body': 'Pesan telah dihapus', 'deleted_for_all': true}
                else row,
          ];
        }
      }
      setState(() {
        if (selected == null) {
          final seen = older ? threads.map((row) => row['peer']).toSet() : <Object?>{};
          threads = [if (older) ...threads, ...rows.where((row) => seen.add(row['peer']))];
        } else {
          final seen = <Object?>{};
          final combined = older ? [...messages, ...rows] : [...rows, ...cached];
          messages = combined.where((row) => seen.add(row['id'])).toList();
        }
        if (!background || rows.length < 50 || (selected != null && cached.isEmpty)) more = rows.length == 50;
      });
      if (selected != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!valid() || !chatScroll.hasClients) return;
          final max = chatScroll.position.maxScrollExtent;
          if (older) {
            chatScroll.jumpTo((oldOffset + max - oldMax).clamp(0.0, max).toDouble());
          } else if (followNewest) {
            chatScroll.jumpTo(max);
          }
        });
      }
      // Photos are optional and must not interrupt read/mark-read or broaden authorization.
      final ids = selected == null
          ? threads.map((row) => row['peer']?.toString() ?? '').where((id) => id.isNotEmpty).toSet().toList()
          : [selected.id];
      final readAvatars = widget.readAvatarUrls;
      if (readAvatars != null && ids.isNotEmpty) {
        try {
          final urls = await readAvatars(ids);
          if (valid()) setState(() {
            peerAvatarUrls = {for (final id in ids) if (urls[id] != null) id: urls[id]!};
          });
        } catch (_) {
          if (valid()) setState(() => peerAvatarUrls = {});
        }
      }
      if (!valid()) { if (!current) clearUnavailable(); return; }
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
        setState(() { threads = []; messages = []; peerAvatarUrls = {}; failed = true; more = false; });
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

  Future<void> messageActions(Map<String,dynamic> row) async {
    final selected = peer;
    final mid = messageId(row);
    final remove = widget.deleteMessage;
    final mine = row['sender_id'] == widget.viewer;
    final withdrawn = row['deleted_for_all'] == true;
    if (selected == null || mid == null || !current || sending || loading) return;
    if (remove == null) {
      if (!mine && !withdrawn) await reportMessage(row);
      return;
    }
    final epoch = generation;
    final action = await showModalBottomSheet<String>(context: context, builder: (ctx) => SafeArea(
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Hapus untuk saya'),
          onTap: () => Navigator.pop(ctx, 'self')),
        if (mine && !withdrawn) ListTile(leading: const Icon(Icons.delete_forever_outlined),
          title: const Text('Hapus untuk semua'), onTap: () => Navigator.pop(ctx, 'all')),
        if (!mine && !withdrawn) ListTile(leading: const Icon(Icons.outlined_flag),
          title: const Text('Laporkan pesan'), onTap: () => Navigator.pop(ctx, 'report')),
        ListTile(leading: const Icon(Icons.close), title: const Text('Batal'), onTap: () => Navigator.pop(ctx)),
      ]))));
    if (!current || generation != epoch || action == null || sending || loading) return;
    if (action == 'report') { await reportMessage(row); return; }
    final forAll = action == 'all';
    if (forAll && (!mine || withdrawn)) return;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(forAll ? 'Hapus untuk semua?' : 'Hapus untuk saya?'),
      content: Text(forAll
        ? 'Isi pesan ini akan hilang dari percakapan kedua pihak. Pesan mungkin sudah dibaca atau disalin. Jika sudah dilaporkan, bukti laporan tetap dapat ditinjau moderator.'
        : 'Pesan ini hanya akan hilang dari inbox Anda. Lawan bicara tetap dapat melihatnya.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus')),
      ],
    ));
    if (!current || generation != epoch || confirmed != true || sending || loading) return;
    setState(() => sending = true);
    try {
      await remove(selected.id, mid, forAll);
      if (!current || generation != epoch) return;
      setState(() {
        if (forAll) {
          messages = [for (final item in messages)
            if (messageId(item) == mid) {...item, 'body': 'Pesan telah dihapus', 'deleted_for_all': true}
            else item];
        } else {
          messages = messages.where((item) => messageId(item) != mid).toList();
        }
      });
      widget.onUnreadChanged();
      await refresh(background: true);
    } catch (_) {
      if (current && generation == epoch) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pesan belum dapat dihapus. Coba lagi.')));
    } finally {
      if (current && generation == epoch) setState(() => sending = false);
    }
  }

  Future<void> reportMessage(Map<String,dynamic> row) async {
    final mid = messageId(row);
    if (mid == null || row['sender_id'] == widget.viewer || row['deleted_for_all'] == true || !current || sending || loading) return;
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
        leading: chatAvatar(FamInboxPeer(row['peer'].toString(), row['display_name']?.toString() ?? 'Alumni'), radius: 23),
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

  Widget chatAvatar(FamInboxPeer person, {double radius = 18}) {
    final colors = Theme.of(context).colorScheme;
    final words = person.name.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    final initials = words.take(2).map((word) => String.fromCharCode(word.runes.first).toUpperCase()).join();
    final fallback = Text(initials.isEmpty ? 'A' : initials,
      style: TextStyle(fontSize: radius * .72, fontWeight: FontWeight.w700));
    final url = peerAvatarUrls[person.id];
    return CircleAvatar(radius: radius, backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
      child: ClipOval(child: url == null ? fallback : Image.network(url,
        key: ValueKey('inbox-avatar-${person.id}-${radius.toInt()}'),
        width: radius * 2, height: radius * 2, fit: BoxFit.cover,
        errorBuilder: (_, error, stack) => fallback)));
  }

  Widget dateDivider(DateTime time) {
    final colors = Theme.of(context).colorScheme;
    return Padding(padding: const EdgeInsets.fromLTRB(12,22,12,10), child: Center(
      child: Text(dayLabel(time), style: Theme.of(context).textTheme.labelSmall?.copyWith(
        fontWeight: FontWeight.w500, color: colors.onSurfaceVariant))));
  }

  Widget conversationIntro() {
    final person = peer!;
    final colors = Theme.of(context).colorScheme;
    return Padding(padding: const EdgeInsets.fromLTRB(20,22,20,4), child: Column(children: [
      chatAvatar(person, radius: 34),
      const SizedBox(height: 9),
      Text(person.name, textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 3),
      Text('Awal percakapan', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
      if (widget.deleteMessage != null) Padding(padding: const EdgeInsets.only(top: 5),
        child: Text('Tekan lama pesan untuk melihat pilihan.', textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant))),
    ]));
  }

  Widget messageRow(int index) {
    final row = messages[index];
    final mine = row['sender_id'] == widget.viewer;
    final older = index + 1 < messages.length ? messages[index + 1] : null;
    final newer = index > 0 ? messages[index - 1] : null;
    final previousGroup = grouped(row, older), nextGroup = grouped(row, newer);
    final time = localTime(row['created_at']), olderTime = localTime(older?['created_at']);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final withdrawn = row['deleted_for_all'] == true;
    final body = withdrawn ? 'Pesan telah dihapus' : row['body']?.toString() ?? '';
    final emojiCount = famEmojiOnlyCount(body);
    final emojiOnly = emojiCount > 0;
    final textColor = mine && !emojiOnly ? Colors.white : colors.onSurface;
    final bubbleColor = mine ? const Color(0xFF087A66) :
      (theme.brightness == Brightness.light ? const Color(0xFFE8EDF0) : const Color(0xFF30373C));
    final partTop = Radius.circular(previousGroup ? 5 : 18);
    final partBottom = Radius.circular(nextGroup ? 5 : 18);
    final canReport = !mine && !withdrawn && !loading && !sending;
    final canDelete = widget.deleteMessage != null && !loading && !sending;
    final canAct = canReport || canDelete;
    final bubble = Semantics(
      customSemanticsActions: canAct ? {
        if (canDelete) const CustomSemanticsAction(label: 'Opsi pesan'): () => messageActions(row),
        if (canReport) const CustomSemanticsAction(label: 'Laporkan pesan'): () => reportMessage(row),
      } : null,
      child: GestureDetector(
        onLongPress: canAct ? () => messageActions(row) : null,
        onSecondaryTap: canAct ? () => messageActions(row) : null,
        child: Container(
          key: ValueKey('inbox-bubble-${row['id']}'),
          padding: emojiOnly ? const EdgeInsets.symmetric(horizontal: 4, vertical: 3) :
            const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: emojiOnly ? null : BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: mine ? const Radius.circular(18) : partTop,
              topRight: mine ? partTop : const Radius.circular(18),
              bottomLeft: mine ? const Radius.circular(18) : partBottom,
              bottomRight: mine ? partBottom : const Radius.circular(18),
            ),
          ),
          // Plain text only; no linkification, attachment, or read-status claims.
          child: Text(body, style: TextStyle(color: textColor,
            fontSize: famEmojiMessageFontSize(emojiCount), height: emojiOnly ? 1.2 : 1.35,
            fontStyle: withdrawn ? FontStyle.italic : FontStyle.normal)),
        ),
      ),
    );
    return Column(children: [
      if (time != null && (olderTime == null || !sameDay(time, olderTime))) dateDivider(time),
      Padding(padding: EdgeInsets.only(top: previousGroup ? 2 : 8),
        child: LayoutBuilder(builder: (context, constraints) => Row(
          mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (!mine) SizedBox(width: 34, child: nextGroup ? null : Padding(
              padding: EdgeInsets.only(bottom: time == null ? 0 : 17),
              child: chatAvatar(peer!, radius: 15))),
            if (!mine) const SizedBox(width: 6),
            Flexible(child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: (constraints.maxWidth * .77).clamp(0.0,480.0).toDouble()),
              child: Column(mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  bubble,
                  if (!nextGroup && time != null) Padding(
                    padding: const EdgeInsets.only(top: 3, left: 4, right: 4),
                    child: Text(shortTime(time), style: TextStyle(fontSize: 10, height: 1.2, color: colors.onSurfaceVariant))),
                ]),
            )),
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
    return ColoredBox(color: colors.surface,
      child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
      child: Column(children: [
        Expanded(child: failed
          ? chatState(Icons.chat_bubble_outline, 'Percakapan tidak tersedia', 'Periksa koneksi dan izin akses.', retry: true)
          : messages.isEmpty && loading
            ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(), SizedBox(height: 12), Text('Memuat pesan…'),
              ]))
            : messages.isEmpty
              ? chatState(Icons.waving_hand_outlined, 'Mulai percakapan', 'Sapa alumni dengan ramah. Pesan hanya berupa teks.')
              : ListView.builder(controller: chatScroll, padding: const EdgeInsets.fromLTRB(12,8,12,14),
                itemCount: messages.length + 1,
                itemBuilder: (context,index) => index == 0
                  ? (more ? Center(child: TextButton(onPressed: loading ? null : () => refresh(older:true), child: const Text('Muat pesan sebelumnya'))) : conversationIntro())
                  : messageRow(messages.length - index))),
        if (!failed)
          DecoratedBox(decoration: BoxDecoration(color: colors.surface,
            border: Border(top: BorderSide(color: colors.outlineVariant))),
            child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12,10,12,9), child: Row(
              crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Semantics(label: 'Tulis pesan teks', child: TextField(key: const ValueKey('inbox-message-editor'), controller: editor, focusNode: editorFocus,
                  enabled: !sending, maxLength: 2000, minLines: 1, maxLines: 4,
                  decoration: InputDecoration(hintText: 'Tulis pesan…', counterText: '',
                    filled: true, fillColor: Theme.of(context).brightness == Brightness.light ? const Color(0xFFF0F2F4) : colors.surfaceContainerHighest,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide(color: colors.primary))),
                  onChanged: (_) => setState(() {})))),
                FamEmojiButton(
                  key: ValueKey('inbox-emoji-$generation'),
                  controller: editor, focusNode: editorFocus, maxLength: 2000,
                  enabled: !sending && !loading,
                  canInsert: () => current && peer != null && !sending && !loading && !failed,
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(width: 4),
                IconButton.filled(tooltip: 'Kirim pesan', onPressed: loading || sending || editor.text.trim().isEmpty ? null : sendMessage,
                  style: IconButton.styleFrom(minimumSize: const Size(44,44), backgroundColor: const Color(0xFF087A66), foregroundColor: Colors.white),
                  icon: Icon(sending ? Icons.hourglass_top_rounded : Icons.send_rounded, size: 21)),
              ],
            )))),
      ]))));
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
          chatAvatar(peer!, radius: 19), const SizedBox(width: 10),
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
