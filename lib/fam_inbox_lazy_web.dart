import 'package:flutter/material.dart';
import 'fam_inbox.dart' deferred as inbox;
import 'fam_inbox_peer.dart';
export 'fam_inbox_peer.dart';

/// This is only an entry widget for the existing Inbox. Authorization stays
/// with the caller's session/member checks and participant-scoped callbacks.
class FamInboxPage extends StatefulWidget {
  const FamInboxPage({super.key, required this.viewer, required this.isCurrent,
    required this.readThreads, required this.readMessages, required this.send,
    required this.markRead, required this.report, required this.block,
    required this.startConversation, required this.onUnreadChanged, this.managePreferences,
    this.initialPeer, this.readAvatarUrls, this.deleteMessage, this.readRemoved, this.beforeModuleLoad});
  // Optional deterministic delay/failure for synthetic widget tests only.
  final Future<void> Function()? beforeModuleLoad;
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
  final Future<Map<String,String>> Function(List<String> peerIds)? readAvatarUrls;

  @override
  State<FamInboxPage> createState() => _FamInboxPageState();
}

class _FamInboxPageState extends State<FamInboxPage> {
  late Future<bool> module;
  @override
  void initState() {
    super.initState();
    module = load();
  }

  Future<bool> load() async {
    // Convert load errors into UI state immediately. The retry can resolve
    // before FutureBuilder subscribes on its next frame; never leave an
    // unhandled deferred-load exception in that window.
    try {
      return await loadCurrent().timeout(const Duration(seconds: 15),
        onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  Future<bool> loadCurrent() async {
    if (!mounted || !widget.isCurrent()) return false;
    await widget.beforeModuleLoad?.call();
    if (!mounted || !widget.isCurrent()) return false;
    await inbox.loadLibrary();
    return mounted && widget.isCurrent();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: module,
    builder: (context, snapshot) {
      if (!widget.isCurrent()) {
        return Scaffold(appBar: AppBar(title: const Text('Inbox')),
          body: const Center(child: Text('Halaman tidak tersedia.')));
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return Scaffold(appBar: AppBar(title: const Text('Inbox')),
          body: const Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError || snapshot.data != true) {
        return Scaffold(appBar: AppBar(title: const Text('Inbox')),
          body: Center(child: Padding(padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Inbox belum dapat dimuat. Pastikan internet tersambung. Jika tetap gagal, simpan draf dan muat ulang FAMEDIA secara manual.',
                textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: () {
                if (widget.isCurrent()) {
                  setState(() { module = load(); });
                }
              }, child: const Text('Coba lagi')),
            ]),
          )));
      }
      // Re-check on every rebuild, including after the module's asynchronous
      // load. The original RPC callbacks also check the session before/after
      // reading and writing; no private data is fetched by the lazy loader.
      if (!widget.isCurrent()) return const SizedBox.shrink();
      return inbox.FamInboxPage(
        viewer: widget.viewer, isCurrent: widget.isCurrent,
        readThreads: widget.readThreads, readMessages: widget.readMessages,
        send: widget.send, markRead: widget.markRead, report: widget.report,
        block: widget.block, startConversation: widget.startConversation,
        onUnreadChanged: widget.onUnreadChanged, managePreferences: widget.managePreferences,
        initialPeer: widget.initialPeer, readAvatarUrls: widget.readAvatarUrls,
        deleteMessage: widget.deleteMessage, readRemoved: widget.readRemoved,
      );
    },
  );
}
