import 'package:flutter/material.dart';

class MembershipApplication extends StatefulWidget {
  const MembershipApplication({
    super.key,
    required this.available,
    required this.membership,
    required this.busy,
    required this.error,
    required this.onSubmit,
    required this.onRefresh,
  });

  final bool available;
  final Map<String, dynamic>? membership;
  final bool busy;
  final String error;
  final void Function(String name, int? year, String city, String profession) onSubmit;
  final VoidCallback onRefresh;

  @override
  State<MembershipApplication> createState() => _MembershipApplicationState();
}

class _MembershipApplicationState extends State<MembershipApplication> {
  static const green = Color(0xFF146049);
  static const muted = Color(0xFF53645D);
  static const border = Color(0xFFE6ECE8);
  static const controlRadius = BorderRadius.all(Radius.circular(8));
  static const controlShape = RoundedRectangleBorder(borderRadius: controlRadius);
  static const controlSide = BorderSide(color: Color(0xFFD9E3DD), width: 0.8);

  final form = GlobalKey<FormState>();
  String name = '';
  String year = '';
  String city = '';
  String profession = '';

  InputDecoration fieldLabel(String title) => InputDecoration(
    labelText: title,
    filled: true,
    fillColor: const Color(0xFFF5F8F6),
    border: const OutlineInputBorder(borderRadius: controlRadius, borderSide: controlSide),
    enabledBorder: const OutlineInputBorder(borderRadius: controlRadius, borderSide: controlSide),
    focusedBorder: const OutlineInputBorder(
      borderRadius: controlRadius,
      borderSide: BorderSide(color: Color(0xFF679080)),
    ),
  );

  void submit() {
    if (widget.busy || !form.currentState!.validate()) return;
    form.currentState!.save();
    widget.onSubmit(name, int.tryParse(year), city, profession);
  }

  Widget applicationForm() => Form(
    key: form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          enabled: !widget.busy,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          maxLength: 100,
          decoration: fieldLabel('Nama lengkap').copyWith(counterText: ''),
          validator: (value) => (value ?? '').trim().length < 2 ? 'Masukkan nama lengkap.' : null,
          onSaved: (value) => name = value!.trim(),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, constraints) {
          final yearField = TextFormField(
            enabled: !widget.busy,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            decoration: fieldLabel('Tahun kelulusan'),
            validator: (value) {
              final text = value?.trim() ?? '';
              final parsed = int.tryParse(text);
              if (text.isNotEmpty && (parsed == null || parsed < 1900 || parsed > 2100)) {
                return 'Masukkan tahun yang valid.';
              }
              return null;
            },
            onSaved: (value) => year = value!.trim(),
          );
          final cityField = TextFormField(
            enabled: !widget.busy,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: fieldLabel('Kota domisili'),
            onSaved: (value) => city = value!.trim(),
          );
          final width = constraints.maxWidth < 360 ? constraints.maxWidth : (constraints.maxWidth - 12) / 2;
          return Wrap(
            spacing: 12,
            runSpacing: 14,
            children: [
              SizedBox(width: width, child: yearField),
              SizedBox(width: width, child: cityField),
            ],
          );
        }),
        const SizedBox(height: 14),
        TextFormField(
          enabled: !widget.busy,
          textCapitalization: TextCapitalization.sentences,
          decoration: fieldLabel('Profesi'),
          textInputAction: TextInputAction.done,
          onSaved: (value) => profession = value!.trim(),
        ),
        const SizedBox(height: 10),
        const Text('Tahun kelulusan, kota, dan profesi opsional.', style: TextStyle(color: muted)),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: widget.busy ? null : submit,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: green, shape: controlShape),
          icon: const Icon(Icons.arrow_forward_rounded, size: 19),
          label: Text(widget.busy ? 'Mengirim pengajuan…' : 'Ajukan keanggotaan'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final member = widget.membership;
    final applying = widget.available && member == null;
    final status = member?['status'];
    final (icon, title, description) = switch ((widget.available, status)) {
      (false, _) => (Icons.info_outline, 'Pengajuan belum tersedia',
        'Hubungi pengelola FAM jika Anda membutuhkan bantuan.'),
      (true, null) => (Icons.person_add_alt_1_outlined, 'Pengajuan anggota',
        'Isi data alumni agar pengelola FAM dapat memverifikasi pengajuan Anda.'),
      (true, 'pending') => (Icons.schedule_rounded, 'Menunggu verifikasi',
        'Pengajuan Anda sudah dikirim. Pengelola FAM akan memeriksa data alumni Anda.'),
      (true, 'rejected') => (Icons.info_outline, 'Pengajuan belum disetujui',
        'Hubungi pengelola FAM untuk mengetahui langkah berikutnya.'),
      _ => (Icons.info_outline, 'Status pengajuan belum tersedia',
        'Periksa kembali status pengajuan atau hubungi pengelola FAM.'),
    };

    return Container(
      constraints: const BoxConstraints.expand(),
      color: const Color(0xFFF3F7F5),
      child: LayoutBuilder(builder: (context, constraints) {
        final inset = constraints.maxWidth >= 640 ? 48.0 : 20.0;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: inset),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Container(
                key: const ValueKey('membership-application-card'),
                width: double.infinity,
                padding: EdgeInsets.all(constraints.maxWidth >= 520 ? 28 : 20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                  boxShadow: const [BoxShadow(color: Color(0x0B12402B), blurRadius: 22, offset: Offset(0, 8))],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE6F2EB),
                          borderRadius: controlRadius,
                        ),
                        child: Icon(icon, color: green, size: 24),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800, color: const Color(0xFF172D23),
                    )),
                    const SizedBox(height: 8),
                    Text(description, style: const TextStyle(color: muted, height: 1.45)),
                    if (widget.error.isNotEmpty) Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(widget.error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (applying) applicationForm()
                    else ...[
                      if (member?['display_name'] case final String label when label.trim().isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F7F5),
                            borderRadius: controlRadius,
                          ),
                          child: Row(children: [
                            const Icon(Icons.person_outline, size: 20, color: green),
                            const SizedBox(width: 8),
                            Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
                          ]),
                        ),
                      OutlinedButton.icon(
                        onPressed: widget.busy ? null : widget.onRefresh,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          foregroundColor: green,
                          side: controlSide,
                          shape: controlShape,
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                        label: Text(widget.busy ? 'Memeriksa status…' : 'Periksa status'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
