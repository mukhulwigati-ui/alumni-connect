import 'package:flutter/material.dart';

/// Fetch the pinned post separately from the timeline. Only exclude it from
/// the paginated query when the server actually returned a visible row.
class FamPinnedProfile extends StatefulWidget {
  const FamPinnedProfile({super.key, required this.pinId, required this.readPin,
    required this.buildPinned, required this.buildActivity});
  final String? pinId;
  final Future<Map<String, dynamic>?> Function(String id) readPin;
  final Widget Function(Map<String, dynamic> row) buildPinned;
  final Widget Function(String? visiblePin) buildActivity;
  @override
  State<FamPinnedProfile> createState() => _FamPinnedProfileState();
}

class _FamPinnedProfileState extends State<FamPinnedProfile> {
  late Future<Map<String, dynamic>?> pin = _read();
  Future<Map<String, dynamic>?> _read() async {
    final id = widget.pinId;
    if (id == null) return null;
    try {
      final row = await widget.readPin(id);
      return row?['id'] == id ? row : null;
    } catch (_) {
      return null;
    }
  }

  @override
  void didUpdateWidget(covariant FamPinnedProfile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pinId != widget.pinId) pin = _read();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
    future: pin,
    builder: (context, snapshot) {
      if (widget.pinId != null && snapshot.connectionState != ConnectionState.done) {
        return const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator());
      }
      final row = snapshot.data;
      final visiblePin = row?['id'] == widget.pinId ? widget.pinId : null;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (visiblePin != null && row != null) ...[
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(children: [
              Icon(Icons.push_pin_outlined, size: 16, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 6), const Text('Disematkan'),
            ])),
          widget.buildPinned(row),
        ],
        KeyedSubtree(key: ValueKey(visiblePin), child: widget.buildActivity(visiblePin)),
      ]);
    },
  );
}
