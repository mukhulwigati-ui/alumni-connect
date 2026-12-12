import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const alumniGenderLabels = {
  'male': 'Laki-laki',
  'female': 'Perempuan',
  'other': 'Lainnya',
};

String? normalizeWhatsApp(String input) {
  final value = input.trim();
  if (value.isEmpty || !RegExp(r'^\+?[0-9() -]+$').hasMatch(value)) return null;
  final digits = value.replaceAll(RegExp(r'[() -]'), '');
  final String number;
  if (digits.startsWith('+')) {
    number = digits;
  } else if (digits.startsWith('0')) {
    number = '+62${digits.substring(1)}';
  } else if (digits.startsWith('62')) {
    number = '+$digits';
  } else {
    return null;
  }
  return RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(number) ? number : null;
}

Uri? whatsAppUri(String? number) {
  if (number == null || !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(number)) return null;
  return Uri.https('wa.me', '/${number.substring(1)}');
}

class AlumniProfileDetails extends StatelessWidget {
  const AlumniProfileDetails({super.key, required this.profile});
  final Map<String, dynamic> profile;

  Future<void> openWhatsApp(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Show the same feedback if the platform has no handler or launch fails.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp tidak dapat dibuka.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final gender = alumniGenderLabels[profile['gender']];
    final number = profile['whatsapp_number'] as String?;
    final whatsapp = whatsAppUri(number);
    return Column(children: [
      ListTile(leading: const Icon(Icons.school_outlined), title: Text('Angkatan: ${profile['graduation_year'] ?? "-"}')),
      ListTile(leading: const Icon(Icons.location_on_outlined), title: Text(profile['city']?.toString() ?? '-')),
      ListTile(leading: const Icon(Icons.work_outline), title: Text(profile['profession']?.toString() ?? '-')),
      if (gender != null)
        ListTile(leading: const Icon(Icons.person_outline), title: const Text('Jenis kelamin'), subtitle: Text(gender)),
      if (whatsapp != null)
        ListTile(
          leading: const FaIcon(FontAwesomeIcons.whatsapp),
          title: const Text('WhatsApp'),
          subtitle: Text(number!),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => openWhatsApp(context, whatsapp),
        ),
    ]);
  }
}

class AlumniProfilePage extends StatefulWidget {
  const AlumniProfilePage({
    super.key,
    required this.readProfile,
    required this.avatarBuilder,
  });

  final Future<Map<String, dynamic>?> Function() readProfile;
  final Widget Function(String label) avatarBuilder;

  @override
  State<AlumniProfilePage> createState() => _AlumniProfilePageState();
}

class _AlumniProfilePageState extends State<AlumniProfilePage> {
  late Future<Map<String, dynamic>?> profile = widget.readProfile();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Profil alumni')),
    body: FutureBuilder<Map<String, dynamic>?>(
      future: profile,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: TextButton.icon(
            onPressed: () => setState(() => profile = widget.readProfile()),
            icon: const Icon(Icons.refresh),
            label: const Text('Profil gagal dimuat. Coba lagi'),
          ));
        }
        final row = snapshot.data;
        if (row == null) return const Center(child: Text('Profil tidak tersedia.'));
        final label = row['display_name'] as String;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Column(children: [
                    const SizedBox(height: 24),
                    widget.avatarBuilder(label),
                    ListTile(
                      title: Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                      subtitle: const Text('Anggota FAM', textAlign: TextAlign.center),
                    ),
                    const Divider(height: 1),
                    AlumniProfileDetails(profile: row),
                  ]),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
