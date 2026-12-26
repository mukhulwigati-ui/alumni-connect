import 'package:flutter/material.dart';

/// Inserts a whole Unicode emoji, never splitting an existing grapheme cluster.
/// A missing cursor appends; a selected range is replaced. Flutter's editor
/// indexes UTF-16 offsets, while TextField counts grapheme clusters and the
/// server counts Unicode code points. Preserve all existing limits.
TextEditingValue? insertFamEmoji(
  TextEditingValue value,
  String emoji, {
  required int maxLength,
  bool limitCodeUnits = false,
}) {
  final text = value.text;
  final selection = value.selection;
  final boundaries = <int>[0];
  for (final cluster in text.characters) {
    boundaries.add(boundaries.last + cluster.length);
  }
  final valid = selection.isValid &&
      selection.start <= text.length && selection.end <= text.length;
  final start = valid
      ? (selection.isCollapsed
          ? boundaries.firstWhere((offset) => offset >= selection.start)
          : boundaries.lastWhere((offset) => offset <= selection.start))
      : text.length;
  final end = valid
      ? boundaries.firstWhere((offset) => offset >= selection.end)
      : text.length;
  final next = text.replaceRange(start, end, emoji);
  if (next.characters.length > maxLength || next.runes.length > maxLength ||
      (limitCodeUnits && next.length > maxLength)) {
    return null;
  }
  return TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: start + emoji.length),
  );
}

/// Shared, text-only composer control. No attachment, reaction, network request,
/// automatic send, or package download is involved.
class FamEmojiButton extends StatefulWidget {
  const FamEmojiButton({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.maxLength,
    required this.enabled,
    required this.onChanged,
    this.canInsert,
    this.limitCodeUnits = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int maxLength;
  final bool enabled;
  final VoidCallback onChanged;
  final bool Function()? canInsert;
  final bool limitCodeUnits;

  @override
  State<FamEmojiButton> createState() => _FamEmojiButtonState();
}

class _FamEmojiButtonState extends State<FamEmojiButton> {
  bool get available => widget.enabled && (widget.canInsert?.call() ?? true);

  Future<void> pick() async {
    if (!available) return;
    final controller = widget.controller;
    final original = controller.value;
    final hadFocus = widget.focusNode.hasFocus;
    final emoji = await showDialog<String>(
      context: context,
      useRootNavigator: false,
      builder: (_) => const _FamEmojiDialog(),
    );
    if (!mounted || !available || controller != widget.controller ||
        controller.text != original.text ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (emoji == null) {
      if (hadFocus) widget.focusNode.requestFocus();
      return;
    }
    final next = insertFamEmoji(original, emoji, maxLength: widget.maxLength,
      limitCodeUnits: widget.limitCodeUnits);
    if (next == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Maksimal ${widget.maxLength} karakter. Kurangi teks terlebih dahulu.'),
      ));
      if (hadFocus) widget.focusNode.requestFocus();
      return;
    }
    controller.value = next;
    widget.onChanged();
    widget.focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: IconButton(
      tooltip: 'Tambah emoji',
      icon: const Icon(Icons.emoji_emotions_outlined, size: 21),
      onPressed: available ? pick : null,
    ),
  );
}

class _FamEmojiDialog extends StatelessWidget {
  const _FamEmojiDialog();

  static const emojis = <(String, String)>[
    ('😊', 'Senyum'), ('😀', 'Gembira'), ('😂', 'Tertawa'),
    ('🤣', 'Tertawa terbahak'), ('😍', 'Jatuh hati'), ('🥰', 'Sayang'),
    ('😉', 'Kedip'), ('😎', 'Keren'), ('🤔', 'Berpikir'),
    ('😅', 'Senyum malu'), ('😢', 'Sedih'), ('😭', 'Menangis'),
    ('😮', 'Terkejut'), ('😴', 'Mengantuk'), ('😇', 'Malaikat'),
    ('🤲', 'Berdoa'), ('🙏', 'Terima kasih'), ('👍', 'Jempol'),
    ('👏', 'Tepuk tangan'), ('👋', 'Melambaikan tangan'), ('🤝', 'Berjabat tangan'),
    ('💪', 'Semangat'), ('❤️', 'Hati'), ('💚', 'Hati hijau'),
    ('🎉', 'Perayaan'), ('✨', 'Kilau'), ('🔥', 'Api'),
    ('🌹', 'Mawar'), ('💐', 'Buket bunga'), ('☕', 'Kopi'),
    ('🤗', 'Peluk'), ('🫶', 'Tangan berbentuk hati'), ('✅', 'Centang'),
    ('💯', 'Seratus'), ('⭐', 'Bintang'), ('🌙', 'Bulan'),
  ];

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: const Text('Pilih emoji'),
    contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    content: SizedBox(
      width: 320,
      child: SingleChildScrollView(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 2,
          runSpacing: 2,
          children: [
            for (final (emoji, label) in emojis)
              Tooltip(
                message: label,
                excludeFromSemantics: true,
                child: Semantics(
                  label: 'Emoji $label',
                  button: true,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: TextButton(
                      style: TextButton.styleFrom(padding: const EdgeInsets.all(4)),
                      onPressed: () => Navigator.pop(context, emoji),
                      child: ExcludeSemantics(child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(emoji, style: const TextStyle(fontSize: 26)),
                      )),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
    ],
  );
}
