import 'package:flutter/material.dart';

import 'ui.dart';
import 'features/dashboard.dart';
import 'features/map_preview.dart';
import 'features/guides.dart';
import 'features/more.dart';
import 'features/contacts/contacts_page.dart';
import 'features/sos/sos_sheet.dart';
import 'services/safety_services.dart';

void main() => runApp(const MainApp());

class MainApp extends StatelessWidget {
  const MainApp({super.key, this.storage = const SafetyStorage()});

  final SafetyStorage storage;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.fromSeed(seedColor: const Color(0xff004ac6))
        .copyWith(
          primary: const Color(0xff004ac6),
          secondaryContainer: const Color(0xffeaddff),
          onSecondaryContainer: const Color(0xff431497),
          surface: const Color(0xfff7f9fb),
          error: const Color(0xffba1a1a),
        );
    return MaterialApp(
      title: 'GuardME',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: colors,
        fontFamily: 'Plus Jakarta Sans',
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Colors.white,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: _SafetyHome(storage: storage),
    );
  }
}

class _SafetyHome extends StatefulWidget {
  const _SafetyHome({required this.storage});

  final SafetyStorage storage;

  @override
  State<_SafetyHome> createState() => _SafetyHomeState();
}

class _SafetyHomeState extends State<_SafetyHome> {
  SafetySettings? _settings;
  bool _loadFailed = false;
  bool _saving = false;
  bool _sosOpen = false;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final settings = await widget.storage.read();
      if (mounted) setState(() => _settings = settings);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _save(SafetySettings settings) async {
    if (_saving) throw const _SaveInProgress();
    setState(() => _saving = true);
    try {
      await widget.storage.write(settings);
      if (mounted) setState(() => _settings = settings);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setTestMode(bool enabled) async {
    final settings = _settings!;
    try {
      await _save(
        SafetySettings(contacts: settings.contacts, testMode: enabled),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not change mode. Try again.')),
      );
    }
  }

  bool _alternate = false;
  void _select(int tab) => setState(() => _tab = tab);
  void _manageContacts() => _select(2);

  Future<void> _showSos(SafetySettings settings) async {
    if (_sosOpen) return;
    _sosOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        enableDrag: false,
        isScrollControlled: true,
        builder: (_) => FractionallySizedBox(
          heightFactor: 0.82,
          child: SosSheet(
            contacts: settings.recipients,
            readSettings: widget.storage.read,
            testMode: settings.testMode,
            manageContacts: _manageContacts,
          ),
        ),
      );
    } finally {
      _sosOpen = false;
    }
  }

  Widget _page(SafetySettings settings) => switch (_tab) {
    0 => Dashboard(
      activate: () => _showSos(settings),
      testMode: settings.testMode,
      setMode: _saving ? null : _setTestMode,
      contacts: _manageContacts,
      count: settings.recipients.length,
      tips: () => _select(3),
      alternate: _alternate,
    ),
    1 => const MapPreview(),
    2 => ContactsPage(settings: settings, save: _save),
    3 => Guides(contacts: _manageContacts),
    _ => MorePage(
      select: _select,
      alternate: _alternate,
      changeHome: () => setState(() {
        _alternate = !_alternate;
        _tab = 0;
      }),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        title: Row(
          children: [
            photo('logo', size: _tab == 4 ? 32 : 40, radius: 24),
            const SizedBox(width: 12),
            const Flexible(
              child: Text(
                'GuardME',
                style: TextStyle(
                  color: blue,
                  fontWeight: FontWeight.w800,
                  fontSize: 24,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (_tab == 0)
            IconButton(
              tooltip: 'Notifications',
              onPressed: () => preview(context, 'Notifications'),
              icon: const Icon(Icons.notifications_none, color: blue),
            ),
          IconButton(
            tooltip: 'Profile',
            onPressed: () => _select(4),
            icon: photo('profile', size: 38, radius: 22),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: settings == null ? _loading() : _page(settings),
      ),
      bottomNavigationBar: settings == null
          ? null
          : GuardNavigation(index: _tab, select: _select),
    );
  }

  Widget _loading() {
    if (!_loadFailed) return const Center(child: CircularProgressIndicator());
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Could not open local safety settings.'),
          TextButton(
            onPressed: () {
              setState(() => _loadFailed = false);
              _load();
            },
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}

class _SaveInProgress implements Exception {
  const _SaveInProgress();
}
