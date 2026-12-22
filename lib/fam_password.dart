import 'package:flutter/material.dart';

/// Password changes are separate from ordinary profile edits. The caller must
/// perform the authenticated Supabase update, not store a password in a profile.
class FamPasswordDialog extends StatefulWidget {
  const FamPasswordDialog({super.key, required this.changePassword, this.firstActivation = false});
  final bool firstActivation;
  final Future<void> Function(String password) changePassword;

  @override
  State<FamPasswordDialog> createState() => _FamPasswordDialogState();
}

class _FamPasswordDialogState extends State<FamPasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _saving = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() { _saving = true; _error = null; });
    try {
      await widget.changePassword(_password.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) setState(() {
        _saving = false;
        _error = 'Password belum berhasil diubah. Periksa koneksi atau masuk kembali melalui email, lalu coba lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.firstActivation ? 'Buat Password' : 'Ubah Password'),
    content: SizedBox(width: 400, child: Form(
      key: _form,
      child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.firstActivation
              ? 'Akun alumni berhasil diaktifkan. Buat password pribadi minimal 10 karakter untuk masuk berikutnya.'
              : 'Gunakan minimal 10 karakter dengan kombinasi yang sulit ditebak.'),
          const SizedBox(height: 16),
          TextFormField(
            controller: _password,
            enabled: !_saving,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: 'Password baru',
              suffixIcon: IconButton(
                tooltip: _show ? 'Sembunyikan password' : 'Lihat password',
                onPressed: _saving ? null : () => setState(() => _show = !_show),
                icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              ),
            ),
            validator: (value) => (value ?? '').length < 10 ? 'Minimal 10 karakter.' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _confirmation,
            enabled: !_saving,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Ulangi password baru'),
            validator: (value) => value != _password.text ? 'Password tidak sama.' : null,
            onFieldSubmitted: (_) => _submit(),
          ),
          if (_error != null) Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
          if (_saving) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
        ],
      )),
    )),
    actions: [
      TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(false), child: const Text('Batal')),
      FilledButton(onPressed: _saving ? null : _submit, child: const Text('Simpan password')),
    ],
  );
}
