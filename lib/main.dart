import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'services/sos_coordinator.dart';
import 'services/safety_location.dart';
import 'services/automatic_location.dart';
import 'dart:async';

import 'ui.dart';
import 'features/dashboard.dart';
import 'features/map_preview.dart';
import 'features/guides.dart';
import 'features/more.dart';
import 'features/contacts/contacts_page.dart';
import 'features/sos/sos_sheet.dart';
import 'services/safety_services.dart';

void main() => runApp(const MainApp());

// Separate engine with no dashboard, settings, or deep-link routes.
@pragma('vm:entry-point')
Future<void> tileMain() => _shortcutMain(SosTrigger.quickSettings);

@pragma('vm:entry-point')
Future<void> widgetMain() => _shortcutMain(SosTrigger.homeScreenWidget);

Future<void> _shortcutMain(SosTrigger trigger) async {
  WidgetsFlutterBinding.ensureInitialized();
  const storage = SafetyStorage();
  Widget body;
  try {
    final settings = await storage.read().timeout(const Duration(seconds: 5));
    body = SosSheet(
      trigger: trigger,
      contacts: settings.recipients,
      testMode: settings.testMode,
      authorized: settings.smsAuthorized,
      readSettings: storage.read,
      manageContacts: () {},
      location: SafetyLocation(store: LastKnownLocationStore(storage: storage)),
    );
  } catch (_) {
    body = const Center(
      child: Text('SOS unavailable. Unlock and open GuardME.'),
    );
    Timer(const Duration(seconds: 3), closeTile);
  }
  runApp(
    MaterialApp(debugShowCheckedModeBanner: false, home: Scaffold(body: body)),
  );
}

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
        appBarTheme: const AppBarTheme(scrolledUnderElevation: 0),
        dialogTheme: const DialogThemeData(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(22)),
          ),
          actionsPadding: EdgeInsets.fromLTRB(16, 6, 16, 16),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          clipBehavior: Clip.antiAlias,
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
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
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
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

class _SafetyHomeState extends State<_SafetyHome> with WidgetsBindingObserver {
  late final locationStore = LastKnownLocationStore(storage: widget.storage);
  late final automatic = AutomaticLocation(locationStore);
  void _syncRefresh() {
    final settings = _settings;
    if (_sosOpen ||
        settings == null ||
        !settings.saveLocation ||
        !settings.autoRefresh) {
      automatic.disable();
    } else if (WidgetsBinding.instance.lifecycleState ==
        AppLifecycleState.resumed) {
      unawaited(automatic.enable());
    }
  }

  SafetySettings? _settings;
  bool _loadFailed = false;
  bool _saving = false;
  bool _sosOpen = false;
  int _tab = 0;
  final _mapSession = MapSession();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (kReleaseMode) {
      shakeChannel.setMethodCallHandler((call) async {
        if (call.method != 'shake') return;
        final settings = _settings;
        if (!mounted ||
            settings == null ||
            !canArm(settings) ||
            _sosOpen ||
            _saving ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          await shakeChannel.invokeMethod('finish', true);
          return;
        }
        await _showSos(settings, trigger: SosTrigger.shake);
      });
    }
    _load();
  }

  bool canArm(SafetySettings settings) =>
      !settings.testMode &&
      settings.smsAuthorized &&
      settings.recipients.isNotEmpty;

  Future<void> _syncShake(SafetySettings settings) async {
    if (!kReleaseMode || !mounted) return;
    await shakeChannel.invokeMethod('policy', {
      'armed': canArm(settings),
      'supervised': supervised,
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncRefresh();
      unawaited(_cleanup());
    }
  }

  Future<void> _cleanup() async {
    try {
      await locationStore.inspect();
    } catch (_) {
      /* Retry on the next foreground access. */
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (kReleaseMode) shakeChannel.setMethodCallHandler(null);
    automatic.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final settings = await widget.storage.read();
      if (mounted) setState(() => _settings = settings);
      await _syncShake(settings);
      if (mounted) _syncRefresh();
      unawaited(_cleanup());
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _save(SafetySettings settings) async {
    if (_saving) throw const _SaveInProgress();
    setState(() => _saving = true);
    try {
      await widget.storage.write(settings);
      final saved = await widget.storage.read();
      if (mounted) setState(() => _settings = saved);
      await _syncShake(saved);
      if (mounted) _syncRefresh();
      if (saved.smsAuthorized != settings.smsAuthorized ||
          saved.testMode != settings.testMode) {
        throw StateError('Could not confirm saved safety preferences');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setTestMode(bool enabled) async {
    final settings = _settings!;
    try {
      if (kDebugMode &&
          !enabled &&
          await smsChannel.invokeMethod<bool>('testMode', {'enabled': false}) !=
              true) {
        throw StateError('Could not arm diagnostic SMS');
      }
      await _save(settings.configure(testMode: enabled));
      if (kDebugMode && enabled) {
        // Simulation is already enforced by the saved setting.
        try {
          await smsChannel.invokeMethod<bool>('testMode', {'enabled': true});
        } on Exception {
          return;
        }
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not change mode. Try again.')),
      );
    }
  }

  void _select(int tab) => setState(() => _tab = tab);
  void _manageContacts() => _select(2);

  Future<void> _showSos(
    SafetySettings settings, {
    SosTrigger trigger = SosTrigger.manual,
  }) async {
    if (_sosOpen || _saving || settings != _settings) return;
    _sosOpen = true;
    _syncRefresh();
    var reserved = false;
    try {
      if (kReleaseMode && trigger == SosTrigger.manual) {
        reserved =
            await shakeChannel.invokeMethod<bool>('reserveManual') == true;
        if (!reserved ||
            !mounted ||
            settings != _settings ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }
      }
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        enableDrag: false,
        isScrollControlled: true,
        builder: (_) => FractionallySizedBox(
          heightFactor: 0.82,
          child: SosSheet(
            trigger: trigger,
            location: SafetyLocation(
              store: locationStore,
              provider: profileD3 && !settings.testMode
                  ? const SavedOnlyProvider()
                  : const LocationProvider(),
            ),
            restoreMode: () => _setTestMode(true),
            contacts: settings.recipients,
            readSettings: widget.storage.read,
            authorized: settings.smsAuthorized,
            testMode: settings.testMode,
            manageContacts: _manageContacts,
          ),
        ),
      );
    } finally {
      if (reserved) await shakeChannel.invokeMethod<void>('endManual');
      _sosOpen = false;
      if (trigger == SosTrigger.shake) {
        await shakeChannel.invokeMethod('finish', false);
      }
      if (mounted) _syncRefresh();
    }
  }

  Widget _page(SafetySettings settings) => switch (_tab) {
    0 => Dashboard(
      authorized: settings.smsAuthorized,
      activate: () => _showSos(settings),
      testMode: settings.testMode,
      setMode: _saving ? null : _setTestMode,
      contacts: _manageContacts,
      count: settings.recipients.length,
      tips: () => _select(3),
    ),
    1 => MapPreview(session: _mapSession),
    2 => ContactsPage(settings: settings, save: _save),
    3 => Guides(contacts: _manageContacts),
    _ => MorePage(
      settings: () => _settings!,
      locationStore: locationStore,
      automatic: automatic,
      save: _save,
      select: _select,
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
