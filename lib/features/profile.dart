import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../ui.dart';

const localStore = FlutterSecureStorage(
  aOptions: AndroidOptions(resetOnError: false),
);
final profile = ValueNotifier<Map<String, String>>({});
final dark = ValueNotifier(false);
final filipino = ValueNotifier(false);
bool loaded = false;
Future<void> loadPersonal() async {
  try {
    final raw = await localStore.read(key: 'profile_v1');
    profile.value = raw == null
        ? {}
        : Map<String, String>.from(jsonDecode(raw));
    loaded = true;
    dark.value = await localStore.read(key: 'dark') == 'true';
    filipino.value = await localStore.read(key: 'filipino') == 'true';
  } catch (_) {
    /* Personal settings must never block SOS. */
  }
}

Future<void> preference(
  BuildContext context,
  String key,
  ValueNotifier<bool> state,
  bool value,
) async {
  try {
    await localStore.write(key: key, value: '$value');
    state.value = value;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save preference.')),
      );
    }
  }
}

Widget avatar(String? data, {double radius = 20}) => CircleAvatar(
  radius: radius,
  backgroundColor: soft,
  child: data == null
      ? Icon(Icons.person_outline, color: blue, size: radius * 1.2)
      : ClipOval(
          child: Image.memory(
            base64Decode(data),
            width: radius * 2,
            height: radius * 2,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
          ),
        ),
);

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(text: profile.value['name']);
  final email = TextEditingController(text: profile.value['email']);
  String? image = profile.value['image'];
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    email.dispose();
    super.dispose();
  }

  Future<void> pick(String method) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final bytes = await const MethodChannel(
        'guardme/photo',
      ).invokeMethod<Uint8List>(method);
      if (bytes != null) image = base64Encode(bytes);
    } catch (_) {
      error = 'Could not open this photo. Check access or try another source.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    final value = <String, String>{
      if (name.text.trim().isNotEmpty) 'name': name.text.trim(),
      if (email.text.trim().isNotEmpty) 'email': email.text.trim(),
      'image': ?image,
    };
    try {
      if (value.isEmpty) {
        await localStore.delete(key: 'profile_v1');
      } else {
        await localStore.write(key: 'profile_v1', value: jsonEncode(value));
      }
      profile.value = value;
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not save profile. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: SafeArea(
        child: !loaded
            ? Center(
                child: TextButton(
                  onPressed: () async {
                    await loadPersonal();
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text('Profile unavailable. Retry and reopen.'),
                ),
              )
            : Form(
                key: form,
                child: ListView(
                  padding: gutter,
                  children: [
                    Center(child: avatar(image, radius: 54)),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        for (final item in [
                          ('Camera', Icons.photo_camera_outlined),
                          ('Gallery', Icons.photo_library_outlined),
                        ])
                          TextButton.icon(
                            onPressed: busy
                                ? null
                                : () => pick(item.$1.toLowerCase()),
                            icon: Icon(item.$2),
                            label: Text(item.$1),
                          ),
                        if (image != null)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() => image = null),
                            child: const Text('Remove photo'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: name,
                      enabled: !busy,
                      maxLength: 70,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                      ),
                      validator: (s) => s!.isNotEmpty && s.trim().isEmpty
                          ? 'Enter a name or clear the field'
                          : null,
                    ),
                    TextFormField(
                      controller: email,
                      enabled: !busy,
                      maxLength: 254,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                      validator: (s) =>
                          s!.trim().isNotEmpty &&
                              !RegExp(
                                r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                              ).hasMatch(s.trim())
                          ? 'Enter a valid email'
                          : null,
                    ),
                    const Text(
                      'Optional, stored only on this phone. Clear fields and save to remove them. Profile details are never added to SOS messages.',
                      style: bodyStyle,
                    ),
                    const SizedBox(height: 16),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    FilledButton(
                      onPressed: busy ? null : save,
                      child: const Text('Save profile'),
                    ),
                    if (profile.value.isNotEmpty)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () {
                                name.clear();
                                email.clear();
                                setState(() => image = null);
                              },
                        child: const Text('Clear all fields and photo'),
                      ),
                  ],
                ),
              ),
      ),
    ),
  );
}
