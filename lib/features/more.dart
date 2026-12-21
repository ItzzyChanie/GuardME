import 'guardian.dart';
import 'sos/sos_sheet.dart';
import '../services/automatic_location.dart';
import 'location_settings.dart';
import '../services/safety_location.dart';
import '../services/safety_services.dart';
import 'sms_setting.dart';
import 'package:flutter/material.dart';
import '../ui.dart';
import 'account_preview.dart';

class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    required this.settings,
    required this.locationStore,
    required this.automatic,
    required this.save,
    required this.select,
    required this.alternate,
    required this.changeHome,
  });
  final SafetySettings Function() settings;
  final LastKnownLocationStore locationStore;
  final AutomaticLocation automatic;
  final Future<void> Function(SafetySettings) save;
  final ValueChanged<int> select;
  final bool alternate;
  final VoidCallback changeHome;
  @override
  Widget build(BuildContext context) {
    void account(AccountScreen screen) =>
        openPage(context, AccountPreview(initial: screen));
    Widget entry(
      IconData icon,
      String label,
      VoidCallback tap, {
      Color color = muted,
      Widget? trailing,
      String? subtitle,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 5),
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
        panel([
          Row(
            children: [
              photo('profile', size: 76, radius: 38),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Jefferson Palceso', style: titleStyle),
                    const Text('Profile preview', style: bodyStyle),
                    const SizedBox(height: 6),
                    badge('Premium preview', color: green),
                  ],
                ),
              ),
            ],
          ),
        ], padding: 22),
        const SizedBox(height: 24),
        entry(Icons.menu_book, 'Safety Guides', () => select(3), color: blue),
        entry(
          Icons.person_outline,
          'Profile',
          () => account(AccountScreen.login),
          color: violet,
        ),
        entry(
          Icons.notifications_none,
          'Notifications',
          () => preview(context, 'Notifications'),
          color: green,
          trailing: badge('2', color: red),
        ),
        entry(
          Icons.dark_mode_outlined,
          'Dark Mode',
          () => preview(context, 'Dark mode'),
          trailing: const Switch(value: false, onChanged: null),
        ),
        entry(
          Icons.language,
          'Language',
          () => preview(context, 'Language selection'),
          subtitle: 'English (US)',
          trailing: const Icon(Icons.expand_more),
        ),
        entry(
          Icons.lock_outline,
          'Settings',
          () => openPage(
            context,
            SettingsPreview(
              select: select,
              settings: settings,
              save: save,
              locationStore: locationStore,
              automatic: automatic,
            ),
          ),
        ),
        const Divider(height: 24),
        entry(
          Icons.logout,
          'Logout',
          () => account(AccountScreen.login),
          color: red,
          trailing: const SizedBox.shrink(),
        ),
        const SizedBox(height: 16),
        const Center(
          child: Text(
            'GuardME v0.4.0\n© 2026 GuardME Safety Companion App',
            style: bodyStyle,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 28),
        const Text('Design previews', style: titleStyle),
        const SizedBox(height: 12),
        entry(
          Icons.view_carousel_outlined,
          'Onboarding',
          () => openPage(context, const OnboardingPreview()),
        ),
        entry(Icons.login, 'Login', () => account(AccountScreen.login)),
        entry(
          Icons.person_add_alt,
          'Registration',
          () => account(AccountScreen.registration),
        ),
        entry(
          Icons.login,
          'Login variant',
          () => account(AccountScreen.alternate),
        ),
        entry(
          Icons.home_outlined,
          alternate ? 'Original Home' : 'Alternate Home',
          changeHome,
        ),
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
                  'Anyone holding your locked phone could activate GuardME SOS and send an emergency SMS with your location after three seconds. Android may still require unlocking.',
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
        'Swipe down twice and edit Quick Settings. Drag GuardME SOS into the panel. Tap it to start SOS. You have three seconds to cancel.',
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Allow SOS from Lock Screen'),
        subtitle: Text(
          allowed == true
              ? 'Android may still require unlocking. If the countdown does not appear, turn this off to request unlock first.'
              : 'Unlock first. After authentication, look for the three-second countdown.',
        ),
        value: allowed ?? false,
        onChanged: busy || allowed == null ? null : change,
      ),
    ],
  );
}

class SettingsPreview extends StatelessWidget {
  const SettingsPreview({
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
    Widget group(String name, IconData icon) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 22, 6, 12),
      child: Row(
        children: [
          Icon(icon, color: blue),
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
            onPressed: () => preview(context, 'Help'),
            icon: const Icon(Icons.help_outline),
          ),
          photo('logo', size: 32),
          const SizedBox(width: 16),
        ],
      ),
      bottomNavigationBar: GuardNavigation(
        index: 4,
        compact: true,
        select: (i) {
          Navigator.pop(context);
          select(i);
        },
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
              settingSwitch(
                Icons.mic_none,
                'Voice Detection',
                'Unavailable',
                blue,
                false,
                null,
              ),
              const Divider(),
              const GuardianPanel(settings: true),
              const Divider(),
              const _TileSettings(),
            ]),
            group('CONFIGURATION', Icons.tune),
            panel([
              Row(
                children: [
                  const Expanded(
                    child: Text('Voice Keyword Sensitivity', style: labelStyle),
                  ),
                  badge('High'),
                ],
              ),
              const Slider(value: .8, onChanged: null),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [Text('Low'), Text('Balanced'), Text('High')],
              ),
              const SizedBox(height: 26),
              const Text('Motion Sensitivity', style: labelStyle),
              const SizedBox(height: 10),
              const MotionSensitivity(),
              const SizedBox(height: 24),
              panel(
                [
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('SOS Countdown Timer', style: labelStyle),
                    subtitle: Text('Cancel before sending'),
                    trailing: Text('3s'),
                  ),
                ],
                padding: 10,
                color: soft,
              ),
            ], padding: 20),
            group('NOTIFICATIONS & ALERTS', Icons.notifications_active),
            panel([
              SmsSetting(settings: settings, save: save),
              const Divider(),
              settingSwitch(
                Icons.campaign_outlined,
                'Audio Siren',
                'Unavailable',
                muted,
                false,
                null,
              ),
              const Divider(),
              settingSwitch(
                Icons.visibility_off_outlined,
                'Discreet Mode',
                'Unavailable',
                muted,
                false,
                null,
              ),
            ]),
            const SizedBox(height: 30),
            panel([
              const Text(
                'Need advanced protection?',
                style: labelStyle,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              const Text(
                'Preview of 24/7 emergency dispatch integration.',
                textAlign: TextAlign.center,
              ),
              TextButton(
                onPressed: () => preview(context, 'Premium'),
                child: const Text('Learn about GuardME Premium'),
              ),
            ], color: const Color(0xffeeefff)),
          ],
        ),
      ),
    );
  }
}
