import 'package:flutter/material.dart';

/// Unicode 16.0 emoji properties (compact adjacent ranges), derived from
/// https://www.unicode.org/Public/16.0.0/ucd/emoji/emoji-data.txt.
/// © Unicode, Inc.; https://www.unicode.org/license.txt.
/// Flutter's existing grapheme iterator supplies the cluster boundaries.
/// Return zero for ordinary text, including mixed text/emoji messages.
int famEmojiOnlyCount(String text) {
  var count = 0;
  for (final cluster in text.characters) {
    if (cluster.trim().isEmpty) continue;
    if (!_isEmojiCluster(cluster.runes.toList())) return 0;
    count++;
  }
  return count;
}

/// Modest sizing for long emoji messages and accessible narrow layout.
double famEmojiMessageFontSize(int count) => switch (count) {
  <= 0 => 14,
  1 => 44,
  2 => 36,
  3 => 32,
  <= 6 => 26,
  <= 20 => 20,
  _ => 18,
};

bool _inEmojiRanges(int value, List<int> ranges) {
  var low = 0;
  var high = ranges.length ~/ 2 - 1;
  while (low <= high) {
    final mid = (low + high) ~/ 2;
    if (value < ranges[mid * 2]) {
      high = mid - 1;
    } else if (value > ranges[mid * 2 + 1]) {
      low = mid + 1;
    } else {
      return true;
    }
  }
  return false;
}

bool _regional(int cp) => cp >= 0x1F1E6 && cp <= 0x1F1FF;
bool _modifier(int cp) => cp >= 0x1F3FB && cp <= 0x1F3FF;
bool _keycapBase(int cp) => cp == 0x23 || cp == 0x2A || (cp >= 0x30 && cp <= 0x39);

bool _isEmojiCluster(List<int> cps) {
  if (cps.isEmpty) return false;
  // Keycaps require the combining enclosure; bare digits, # and * are text.
  if (_keycapBase(cps.first)) {
    return (cps.length == 2 || (cps.length == 3 && cps[1] == 0xFE0F)) &&
      cps.last == 0x20E3;
  }
  // Flags are pairs of regional indicators, not a lone indicator.
  if (_regional(cps.first)) return cps.length == 2 && _regional(cps[1]);
  // Subdivision flag tag sequences, terminated by CANCEL TAG.
  if (cps.first == 0x1F3F4 && cps.length > 2 && cps.last == 0xE007F) {
    return cps.skip(1).take(cps.length - 2).every((cp) => cp >= 0xE0061 && cp <= 0xE007A);
  }
  final joined = cps.contains(0x200D);
  var i = 0;
  while (i < cps.length) {
    final base = cps[i++];
    if (_keycapBase(base) || _regional(base) || _modifier(base) ||
        !_inEmojiRanges(base, _emojiRanges)) return false;
    final variation = i < cps.length && cps[i] == 0xFE0F;
    if (variation) i++;
    // A text-presentation symbol needs VS16, unless inside a joined emoji.
    if (!variation && !joined && !_inEmojiRanges(base, _emojiPresentationRanges)) return false;
    if (i < cps.length && _modifier(cps[i])) {
      if (!_inEmojiRanges(base, _emojiModifierBaseRanges)) return false;
      i++;
    }
    if (i == cps.length) return true;
    if (cps[i++] != 0x200D || i == cps.length) return false;
  }
  return false;
}

const _emojiRanges = <int>[
  0x23, 0x23, 0x2A, 0x2A, 0x30, 0x39, 0xA9, 0xA9,
  0xAE, 0xAE, 0x203C, 0x203C, 0x2049, 0x2049, 0x2122, 0x2122,
  0x2139, 0x2139, 0x2194, 0x2199, 0x21A9, 0x21AA, 0x231A, 0x231B,
  0x2328, 0x2328, 0x23CF, 0x23CF, 0x23E9, 0x23F3, 0x23F8, 0x23FA,
  0x24C2, 0x24C2, 0x25AA, 0x25AB, 0x25B6, 0x25B6, 0x25C0, 0x25C0,
  0x25FB, 0x25FE, 0x2600, 0x2604, 0x260E, 0x260E, 0x2611, 0x2611,
  0x2614, 0x2615, 0x2618, 0x2618, 0x261D, 0x261D, 0x2620, 0x2620,
  0x2622, 0x2623, 0x2626, 0x2626, 0x262A, 0x262A, 0x262E, 0x262F,
  0x2638, 0x263A, 0x2640, 0x2640, 0x2642, 0x2642, 0x2648, 0x2653,
  0x265F, 0x2660, 0x2663, 0x2663, 0x2665, 0x2666, 0x2668, 0x2668,
  0x267B, 0x267B, 0x267E, 0x267F, 0x2692, 0x2697, 0x2699, 0x2699,
  0x269B, 0x269C, 0x26A0, 0x26A1, 0x26A7, 0x26A7, 0x26AA, 0x26AB,
  0x26B0, 0x26B1, 0x26BD, 0x26BE, 0x26C4, 0x26C5, 0x26C8, 0x26C8,
  0x26CE, 0x26CF, 0x26D1, 0x26D1, 0x26D3, 0x26D4, 0x26E9, 0x26EA,
  0x26F0, 0x26F5, 0x26F7, 0x26FA, 0x26FD, 0x26FD, 0x2702, 0x2702,
  0x2705, 0x2705, 0x2708, 0x270D, 0x270F, 0x270F, 0x2712, 0x2712,
  0x2714, 0x2714, 0x2716, 0x2716, 0x271D, 0x271D, 0x2721, 0x2721,
  0x2728, 0x2728, 0x2733, 0x2734, 0x2744, 0x2744, 0x2747, 0x2747,
  0x274C, 0x274C, 0x274E, 0x274E, 0x2753, 0x2755, 0x2757, 0x2757,
  0x2763, 0x2764, 0x2795, 0x2797, 0x27A1, 0x27A1, 0x27B0, 0x27B0,
  0x27BF, 0x27BF, 0x2934, 0x2935, 0x2B05, 0x2B07, 0x2B1B, 0x2B1C,
  0x2B50, 0x2B50, 0x2B55, 0x2B55, 0x3030, 0x3030, 0x303D, 0x303D,
  0x3297, 0x3297, 0x3299, 0x3299, 0x1F004, 0x1F004, 0x1F0CF, 0x1F0CF,
  0x1F170, 0x1F171, 0x1F17E, 0x1F17F, 0x1F18E, 0x1F18E, 0x1F191, 0x1F19A,
  0x1F1E6, 0x1F1FF, 0x1F201, 0x1F202, 0x1F21A, 0x1F21A, 0x1F22F, 0x1F22F,
  0x1F232, 0x1F23A, 0x1F250, 0x1F251, 0x1F300, 0x1F321, 0x1F324, 0x1F393,
  0x1F396, 0x1F397, 0x1F399, 0x1F39B, 0x1F39E, 0x1F3F0, 0x1F3F3, 0x1F3F5,
  0x1F3F7, 0x1F4FD, 0x1F4FF, 0x1F53D, 0x1F549, 0x1F54E, 0x1F550, 0x1F567,
  0x1F56F, 0x1F570, 0x1F573, 0x1F57A, 0x1F587, 0x1F587, 0x1F58A, 0x1F58D,
  0x1F590, 0x1F590, 0x1F595, 0x1F596, 0x1F5A4, 0x1F5A5, 0x1F5A8, 0x1F5A8,
  0x1F5B1, 0x1F5B2, 0x1F5BC, 0x1F5BC, 0x1F5C2, 0x1F5C4, 0x1F5D1, 0x1F5D3,
  0x1F5DC, 0x1F5DE, 0x1F5E1, 0x1F5E1, 0x1F5E3, 0x1F5E3, 0x1F5E8, 0x1F5E8,
  0x1F5EF, 0x1F5EF, 0x1F5F3, 0x1F5F3, 0x1F5FA, 0x1F64F, 0x1F680, 0x1F6C5,
  0x1F6CB, 0x1F6D2, 0x1F6D5, 0x1F6D7, 0x1F6DC, 0x1F6E5, 0x1F6E9, 0x1F6E9,
  0x1F6EB, 0x1F6EC, 0x1F6F0, 0x1F6F0, 0x1F6F3, 0x1F6FC, 0x1F7E0, 0x1F7EB,
  0x1F7F0, 0x1F7F0, 0x1F90C, 0x1F93A, 0x1F93C, 0x1F945, 0x1F947, 0x1F9FF,
  0x1FA70, 0x1FA7C, 0x1FA80, 0x1FA89, 0x1FA8F, 0x1FAC6, 0x1FACE, 0x1FADC,
  0x1FADF, 0x1FAE9, 0x1FAF0, 0x1FAF8,
];

const _emojiPresentationRanges = <int>[
  0x231A, 0x231B, 0x23E9, 0x23EC, 0x23F0, 0x23F0, 0x23F3, 0x23F3,
  0x25FD, 0x25FE, 0x2614, 0x2615, 0x2648, 0x2653, 0x267F, 0x267F,
  0x2693, 0x2693, 0x26A1, 0x26A1, 0x26AA, 0x26AB, 0x26BD, 0x26BE,
  0x26C4, 0x26C5, 0x26CE, 0x26CE, 0x26D4, 0x26D4, 0x26EA, 0x26EA,
  0x26F2, 0x26F3, 0x26F5, 0x26F5, 0x26FA, 0x26FA, 0x26FD, 0x26FD,
  0x2705, 0x2705, 0x270A, 0x270B, 0x2728, 0x2728, 0x274C, 0x274C,
  0x274E, 0x274E, 0x2753, 0x2755, 0x2757, 0x2757, 0x2795, 0x2797,
  0x27B0, 0x27B0, 0x27BF, 0x27BF, 0x2B1B, 0x2B1C, 0x2B50, 0x2B50,
  0x2B55, 0x2B55, 0x1F004, 0x1F004, 0x1F0CF, 0x1F0CF, 0x1F18E, 0x1F18E,
  0x1F191, 0x1F19A, 0x1F1E6, 0x1F1FF, 0x1F201, 0x1F201, 0x1F21A, 0x1F21A,
  0x1F22F, 0x1F22F, 0x1F232, 0x1F236, 0x1F238, 0x1F23A, 0x1F250, 0x1F251,
  0x1F300, 0x1F320, 0x1F32D, 0x1F335, 0x1F337, 0x1F37C, 0x1F37E, 0x1F393,
  0x1F3A0, 0x1F3CA, 0x1F3CF, 0x1F3D3, 0x1F3E0, 0x1F3F0, 0x1F3F4, 0x1F3F4,
  0x1F3F8, 0x1F43E, 0x1F440, 0x1F440, 0x1F442, 0x1F4FC, 0x1F4FF, 0x1F53D,
  0x1F54B, 0x1F54E, 0x1F550, 0x1F567, 0x1F57A, 0x1F57A, 0x1F595, 0x1F596,
  0x1F5A4, 0x1F5A4, 0x1F5FB, 0x1F64F, 0x1F680, 0x1F6C5, 0x1F6CC, 0x1F6CC,
  0x1F6D0, 0x1F6D2, 0x1F6D5, 0x1F6D7, 0x1F6DC, 0x1F6DF, 0x1F6EB, 0x1F6EC,
  0x1F6F4, 0x1F6FC, 0x1F7E0, 0x1F7EB, 0x1F7F0, 0x1F7F0, 0x1F90C, 0x1F93A,
  0x1F93C, 0x1F945, 0x1F947, 0x1F9FF, 0x1FA70, 0x1FA7C, 0x1FA80, 0x1FA89,
  0x1FA8F, 0x1FAC6, 0x1FACE, 0x1FADC, 0x1FADF, 0x1FAE9, 0x1FAF0, 0x1FAF8,
];

const _emojiModifierBaseRanges = <int>[
  0x261D, 0x261D, 0x26F9, 0x26F9, 0x270A, 0x270D, 0x1F385, 0x1F385,
  0x1F3C2, 0x1F3C4, 0x1F3C7, 0x1F3C7, 0x1F3CA, 0x1F3CC, 0x1F442, 0x1F443,
  0x1F446, 0x1F450, 0x1F466, 0x1F478, 0x1F47C, 0x1F47C, 0x1F481, 0x1F483,
  0x1F485, 0x1F487, 0x1F48F, 0x1F48F, 0x1F491, 0x1F491, 0x1F4AA, 0x1F4AA,
  0x1F574, 0x1F575, 0x1F57A, 0x1F57A, 0x1F590, 0x1F590, 0x1F595, 0x1F596,
  0x1F645, 0x1F647, 0x1F64B, 0x1F64F, 0x1F6A3, 0x1F6A3, 0x1F6B4, 0x1F6B6,
  0x1F6C0, 0x1F6C0, 0x1F6CC, 0x1F6CC, 0x1F90C, 0x1F90C, 0x1F90F, 0x1F90F,
  0x1F918, 0x1F91F, 0x1F926, 0x1F926, 0x1F930, 0x1F939, 0x1F93C, 0x1F93E,
  0x1F977, 0x1F977, 0x1F9B5, 0x1F9B6, 0x1F9B8, 0x1F9B9, 0x1F9BB, 0x1F9BB,
  0x1F9CD, 0x1F9CF, 0x1F9D1, 0x1F9DD, 0x1FAC3, 0x1FAC5, 0x1FAF0, 0x1FAF8,
];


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
