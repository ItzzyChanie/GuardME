import 'guardian.dart';
import 'sos/sos_sheet.dart';
import '../services/automatic_location.dart';
import 'location_settings.dart';
import '../services/safety_location.dart';
import '../services/safety_services.dart';
import 'sms_setting.dart';
import 'package:flutter/material.dart';
import '../ui.dart';
import 'profile.dart';
import 'dashboard.dart';
import '../services/history.dart';
import '../services/sos_coordinator.dart';
import 'package:flutter/services.dart';

class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    required this.settings,
    required this.locationStore,
    required this.automatic,
    required this.save,
    required this.select,
  });
  final SafetySettings Function() settings;
  final LastKnownLocationStore locationStore;
  final AutomaticLocation automatic;
  final Future<void> Function(SafetySettings) save;
  final ValueChanged<int> select;
  @override
  Widget build(BuildContext context) {
    Widget entry(
      IconData icon,
      String label,
      VoidCallback tap, {
      Color color = muted,
      Widget? trailing,
      String? subtitle,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: panel(
        [
          ListTile(
            minTileHeight: 70,
            leading: tileIcon(icon, color: color, radius: 30),
            title: Text(label, style: labelStyle),
            subtitle: subtitle == null ? null : Text(subtitle),
            trailing: trailing ?? const Icon(Icons.chevron_right),
            onTap: tap,
          ),
        ],
        padding: 0,
        radius: 14,
      ),
    );
    return ListView(
      padding: gutter,
      children: [
        ValueListenableBuilder(
          valueListenable: profile,
          builder: (_, value, _) => panel([
            ListTile(
              contentPadding: const EdgeInsets.all(12),
              leading: avatar(value['image'], radius: 26),
              title: Text(value['name'] ?? 'Your profile', style: titleStyle),
              subtitle: const Text('Edit details and photo'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPage(context, const ProfilePage()),
            ),
          ], padding: 0),
        ),
        const SizedBox(height: 20),
        entry(Icons.menu_book, 'Safety Guides', () => select(3), color: blue),
        entry(
          Icons.lock_outline,
          'Settings',
          () => openPage(
            context,
            SettingsPage(
              settings: settings,
              save: save,
              locationStore: locationStore,
              automatic: automatic,
            ),
          ),
        ),
        entry(
          Icons.notifications_none,
          'Notifications',
          () => openPage(
            context,
            Notifications(settings: settings(), select: select),
          ),
          color: green,
        ),
        panel([
          ValueListenableBuilder(
            valueListenable: dark,
            builder: (_, value, _) => SwitchListTile(
              secondary: const Icon(Icons.dark_mode_outlined),
              title: const Text('Dark Mode'),
              value: value,
              onChanged: (v) => preference(context, 'dark', dark, v),
            ),
          ),
          const Divider(),
          ValueListenableBuilder(
            valueListenable: filipino,
            builder: (_, value, _) => ListTile(
              leading: const Icon(Icons.language),
              title: const Text('Guide language'),
              subtitle: Text(value ? 'Filipino' : 'English'),
              trailing: const Icon(Icons.expand_more),
              onTap: () async {
                final choice = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => SimpleDialog(
                    title: const Text('Guide language'),
                    children: [
                      for (final v in [false, true])
                        ListTile(
                          title: Text(v ? 'Filipino' : 'English'),
                          selected: value == v,
                          onTap: () => Navigator.pop(ctx, v),
                        ),
                    ],
                  ),
                );
                if (choice != null && context.mounted) {
                  await preference(context, 'filipino', filipino, choice);
                }
              },
            ),
          ),
        ], padding: 4),
      ],
    );
  }
}

class _TileSettings extends StatefulWidget {
  const _TileSettings();
  @override
  State<_TileSettings> createState() => _TileSettingsState();
}

class _TileSettingsState extends State<_TileSettings> {
  bool? allowed;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await tileChannel.invokeMethod<bool>('allowed');
      if (mounted) setState(() => allowed = value);
    } on Exception {
      // Unsupported platform. Leave the switch disabled.
    }
  }

  Future<void> change(bool value) async {
    if (value &&
        await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Allow SOS from Lock Screen?'),
                content: const Text(
                  'Anyone holding your locked phone could activate GuardME SOS and send an emergency SMS with your location after your chosen countdown. Android may still require unlocking.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Allow'),
                  ),
                ],
              ),
            ) !=
            true) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      if (await tileChannel.invokeMethod<bool>('allow', value) != true) {
        throw Exception();
      }
      if (mounted) setState(() => allowed = value);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save lock screen preference.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Text(
        'Swipe down twice and edit Quick Settings. Drag GuardME SOS into the panel. Tap it to start SOS. Cancel before the timer ends.',
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: tileIcon(Icons.lock_outline, color: blue),
        title: const Text('Allow SOS from Lock Screen', style: labelStyle),
        subtitle: const Text(
          'Activate emergency SOS without unlocking your phone on supported devices.',
          style: bodyStyle,
        ),
        value: allowed ?? false,
        onChanged: busy || allowed == null ? null : change,
      ),
      _help(context, lock: true),
    ],
  );
}

Widget _help(BuildContext context, {required bool lock}) => Align(
  alignment: Alignment.centerLeft,
  child: Padding(
    padding: const EdgeInsets.only(left: 44),
    child: TextButton(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          icon: Icon(
            lock ? Icons.lock_outline : Icons.widgets_outlined,
            color: lock ? blue : violet,
          ),
          title: Text(
            lock ? 'Lock-Screen SOS' : 'Home-Screen SOS Widget',
            style: titleStyle,
          ),
          content: Text(
            lock
                ? '''GuardME allows you to activate emergency SOS through the Quick Settings tile while your phone is securely locked.

How it works:

1. Wake your phone without unlocking it.
2. Open the Quick Settings panel.
3. Tap the GuardME SOS tile.
4. The emergency countdown appears without authentication on supported devices when this setting is enabled.
5. Cancel the countdown if you do not need assistance. Otherwise, GuardME sends the emergency SMS to your selected trusted contacts if emergency messaging is authorized.

Important information:

• Your existing PIN, password or fingerprint security remains intact.
• Your phone remains securely locked.
• Anyone holding your locked phone may activate SOS when this setting is enabled.
• Some devices may still require authentication.
• Emergency SMS requires prior authorization and available cellular SMS service.
• Disabling this setting requires authentication before the SOS confirmation workflow.'''
                : '''The GuardME SOS widget provides quick emergency access without manually opening the application.

How it works:

1. Tap Add SOS Widget.
2. Follow the launcher confirmation or manual placement instructions.
3. Place the GuardME SOS widget on your home screen.
4. Tap the widget to open the SOS countdown.
5. Cancel the countdown or allow authorized emergency messaging to proceed.

Important information:

• The widget works independently of Motion Detection and Background Protection.
• It does not require continuous accelerometer monitoring.
• GuardME can be launched directly from the widget under supported Android conditions.
• Internet access is not required for cellular SMS transmission.
• Widget availability and placement depend on the device's launcher.
• Emergency SMS still requires authorization, eligible selected contacts and available cellular SMS service.''',
            style: bodyStyle,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
      child: const Text('See how it works'),
    ),
  ),
);

class SosWidgetSettings extends StatelessWidget {
  const SosWidgetSettings({super.key});

  Future<void> _add(BuildContext context) async {
    try {
      if (await tileChannel.invokeMethod<bool>('pinWidget') == true) return;
    } catch (_) {
      // Launchers without a pin request handler still support manual placement.
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Add GuardME SOS manually'),
        content: const Text(
          '1. Go to your home screen.\n\n'
          '2. Touch and hold an empty space, then choose Widgets.\n\n'
          '3. Find GuardME SOS and drag it into place.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: tileIcon(Icons.widgets_outlined, color: violet),
        title: const Text('Home-Screen SOS Widget', style: labelStyle),
        subtitle: const Text(
          "Access emergency SOS directly from your phone's home screen.",
          style: bodyStyle,
        ),
      ),
      _help(context, lock: false),
      OutlinedButton.icon(
        icon: const Icon(Icons.widgets_outlined),
        label: const Text('Add SOS Widget'),
        onPressed: () => _add(context),
      ),
    ],
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    required this.locationStore,
    required this.automatic,
    required this.save,
  });
  final SafetySettings Function() settings;
  final LastKnownLocationStore locationStore;
  final AutomaticLocation automatic;
  final Future<void> Function(SafetySettings) save;
  @override
  Widget build(BuildContext context) {
    Widget group(String name, IconData icon) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 22, 6, 12),
      child: Row(
        children: [
          Icon(icon, color: accent(context, blue)),
          const SizedBox(width: 8),
          Expanded(child: Text(name, style: labelStyle)),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings', style: titleStyle),
        actions: [
          IconButton(
            tooltip: 'SOS help',
            onPressed: () => showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                scrollable: true,
                title: const Text('Set up SOS'),
                content: const Text(
                  'Select trusted contacts, then authorize Automatic Emergency SMS. Practice on Home with Test mode on. Turn it off only when ready for real messages. Tap Cancel SOS during the countdown to stop an alert. SMS requires cellular service. Location is optional.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
            icon: const Icon(Icons.help_outline),
          ),

          const SizedBox(width: 16),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            group('LOCATION PRIVACY', Icons.location_on_outlined),
            panel([
              LocationSettingsPanel(
                settings: settings,
                save: save,
                store: locationStore,
                automatic: automatic,
              ),
            ]),
            group('SAFETY FEATURES', Icons.security),
            panel([
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.mic_none),
                title: Text('Voice detection'),
                subtitle: Text('Unavailable. GuardME is not listening.'),
              ),
              const Divider(),
              const GuardianPanel(settings: true),
              const Divider(),
              const _TileSettings(),
              const Divider(),
              const SosWidgetSettings(),
            ]),
            group('CONFIGURATION', Icons.tune),
            panel([
              const Text('Motion Sensitivity', style: labelStyle),
              const SizedBox(height: 10),
              const MotionSensitivity(),
              const Text(
                'Low needs a stronger shake. High detects lighter shakes and may trigger more often. Practice in Test mode with Motion Detection on.',
                style: bodyStyle,
              ),
              const SizedBox(height: 24),
              _CountdownSetting(settings: settings, save: save),
            ], padding: 20),
            group('NOTIFICATIONS & ALERTS', Icons.notifications_active),
            panel([SmsSetting(settings: settings, save: save)]),
          ],
        ),
      ),
    );
  }
}

class Notifications extends StatelessWidget {
  const Notifications({
    super.key,
    required this.settings,
    required this.select,
  });
  final SafetySettings settings;
  final ValueChanged<int> select;
  Future<List<String>> checks() async {
    final warnings = <String>[];
    if (settings.smsAuthorized) {
      final sms = await smsStatus();
      for (final key in ['permission', 'service']) {
        if (smsReasons.containsKey(sms[key])) {
          warnings.add(smsReasons[sms[key]]!);
        }
      }
    }
    try {
      final motion = await const MethodChannel('guardme/motion')
          .invokeMapMethod<String, dynamic>('state')
          .timeout(const Duration(seconds: 3));
      if (motion?['available'] != true) {
        warnings.add('Motion sensor unavailable.');
      } else if (motion?['motion'] != true) {
        warnings.add('Shake detection is off.');
      } else if (motion?['active'] != true) {
        warnings.add('Waiting for motion sensor.');
      }
      if (motion?['background'] == true && motion?['service'] != true) {
        warnings.add('Background monitoring inactive.');
      }
    } catch (_) {
      warnings.add('Could not check motion sensor.');
    }
    return warnings;
  }

  @override
  Widget build(BuildContext context) {
    final history = History.instance;
    Widget link(String label, IconData icon, int tab) => ListTile(
      leading: Icon(icon),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        Navigator.pop(context);
        select(tab);
      },
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: SafeArea(
        child: ListView(
          padding: gutter,
          children: [
            const Text('Safety checks', style: titleStyle),
            const SizedBox(height: 12),
            panel([
              if (settings.recipients.isEmpty)
                link(
                  settings.contacts.isEmpty
                      ? 'Add a trusted contact'
                      : 'Select an eligible SOS contact',
                  Icons.people_outline,
                  2,
                ),
              if (settings.testMode)
                link(
                  'Test mode is on. Calls and SOS are simulated.',
                  Icons.science_outlined,
                  0,
                ),
              if (!settings.smsAuthorized)
                link(
                  'Automatic Emergency SMS is off. Review Settings.',
                  Icons.sms_outlined,
                  4,
                ),
              FutureBuilder(
                future: checks(),
                builder: (_, snapshot) => snapshot.hasError
                    ? const Text('Checks unavailable')
                    : !snapshot.hasData
                    ? const Text('Checking device settings...')
                    : Column(
                        children: [
                          for (final warning in snapshot.data!)
                            link(warning, Icons.info_outline, 4),
                        ],
                      ),
              ),
            ], padding: 4),
            const SizedBox(height: 24),
            ListenableBuilder(
              listenable: history,
              builder: (_, _) => ListTile(
                title: const Text('Emergency history'),
                subtitle: Text(
                  !history.available
                      ? 'History unavailable'
                      : history.events.isEmpty
                      ? 'No alerts yet'
                      : history.events
                            .take(3)
                            .map(
                              (e) =>
                                  '${e.test ? "Test · " : ""}${e.method} · ${e.status} · ${e.created.toString().split(".").first}',
                            )
                            .join('\n'),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openPage(context, const EmergencyHistoryPage()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountdownSetting extends StatefulWidget {
  const _CountdownSetting({required this.settings, required this.save});
  final SafetySettings Function() settings;
  final Future<void> Function(SafetySettings) save;
  @override
  State<_CountdownSetting> createState() => _CountdownSettingState();
}

class _CountdownSettingState extends State<_CountdownSetting> {
  bool saving = false;
  Future<void> choose() async {
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('SOS countdown'),
        children: [
          for (final seconds in SafetySettings.durations)
            ListTile(
              title: Text('$seconds seconds'),
              trailing: widget.settings().countdownSeconds == seconds
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(ctx, seconds),
            ),
        ],
      ),
    );
    if (!mounted ||
        value == null ||
        value == widget.settings().countdownSeconds) {
      return;
    }
    setState(() => saving = true);
    try {
      await widget.save(widget.settings().configure(countdownSeconds: value));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not confirm countdown. Reopen Settings and check.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text('SOS Countdown Timer', style: labelStyle),
    subtitle: Text(
      '${widget.settings().countdownSeconds} seconds to cancel. After SMS submission, wait 30 seconds before another SOS.',
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: saving ? null : choose,
  );
}
