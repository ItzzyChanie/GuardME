import 'voice_enrollment.dart';
import 'voice_test.dart';
import '../ui.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

class MotionSensitivity extends StatefulWidget {
  const MotionSensitivity({super.key});
  @override
  State<MotionSensitivity> createState() => _MotionSensitivityState();
}

class _MotionSensitivityState extends State<MotionSensitivity> {
  String? selected;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    sync();
  }

  Future<void> sync([String? choice]) async {
    final token = ++revision;
    try {
      final state = await _GuardianPanelState.channel
          .invokeMapMethod<String, dynamic>(
            choice == null ? 'state' : 'sensitivity',
            choice,
          );
      if (mounted && token == revision) {
        setState(() => selected = state?['sensitivity'] as String?);
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update sensitivity.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    children: [
      for (final label in ['Low', 'Medium', 'High'])
        ChoiceChip(
          label: Text(label),
          showCheckmark: false,
          selected: label == selected,
          onSelected: selected == null ? null : (_) => sync(label),
        ),
    ],
  );
}

class GuardianPanel extends StatefulWidget {
  const GuardianPanel({super.key, this.settings = false});
  final bool settings;

  @override
  State<GuardianPanel> createState() => _GuardianPanelState();
}

class _GuardianPanelState extends State<GuardianPanel>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('guardme/motion');
  Map<String, dynamic> data = {};
  Timer? timer;
  int request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshVoice();
    voiceStatus.addListener(refreshStatus);
    voiceTest.addListener(refreshStatus);
    voiceTest.refresh();
    update();
  }

  void refreshStatus() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    timer?.cancel();
    if (state == AppLifecycleState.resumed) {
      update();
      refreshVoice();
      voiceTest.refresh();
    }
  }

  Future<void> update([String method = 'state', bool? enabled]) async {
    final token = ++request;
    timer?.cancel();
    try {
      if (method == 'background' && enabled == true) {
        final allowed = await channel.invokeMethod<bool>(
          'notificationPermission',
        );
        if (!mounted) return;
        if (allowed != true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Allow notifications for Motion monitoring and Shake SOS alerts in Android settings.',
              ),
            ),
          );
          return update();
        }
      }
      final result = await channel.invokeMapMethod<String, dynamic>(
        method,
        enabled,
      );
      if (!mounted || result == null) return;
      if (token != request) {
        if (method != 'state') update();
        return;
      }
      setState(() => data = result);
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        timer = Timer(const Duration(seconds: 1), update);
      }
    } on MissingPluginException {
      // Preview builds without Android sensor support.
    } on PlatformException {
      if (mounted) setState(() => data = {});
    }
  }

  @override
  void dispose() {
    voiceStatus.removeListener(refreshStatus);
    voiceTest.removeListener(refreshStatus);
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = data['active'] == true;
    final running =
        data['service'] == true && active && data['notifications'] != false;
    final motion = data['motion'] == true;
    final background = data['background'] == true;

    final available = data['available'] == true;
    final paused = motion && !active;
    final interrupted =
        active && ((data['gaps'] ?? 0) > 0 || (data['stalls'] ?? 0) > 0);
    final setup = switch (voiceStatus.value) {
      'Setup required' || 'Not set up' => true,
      _ => false,
    };
    final voiceLabel = setup ? 'Setup required' : voiceTest.label;
    if (widget.settings) {
      return Column(
        children: [
          settingSwitch(
            Icons.mic_none,
            'Voice Detection',
            voiceStatus.value == 'Unavailable' && !voiceTest.permitted
                ? 'Unavailable. GuardME is not listening.'
                : !voiceTest.permitted
                ? 'Enable Test Mode to listen.'
                : voiceTest.testing
                ? '$voiceLabel. Test SOS only. No SMS.'
                : '$voiceLabel. May miss commands or trigger accidental emergency SMS. Keep GuardME open.',
            blue,
            voiceTest.on,
            voiceTest.permitted && !setup ? voiceTest.toggle : null,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => showEnrollment(context),
              icon: const Icon(Icons.chevron_right),
              label: const Text('Voice Enrollment'),
            ),
          ),
          const Divider(),
          settingSwitch(
            Icons.vibration,
            'Motion Detection',
            !available
                ? 'Unavailable'
                : paused
                ? 'Waiting for sensor'
                : kReleaseMode
                ? 'Hard shake starts the SOS timer'
                : 'Monitor only · No auto SOS',
            violet,
            motion,
            data.isEmpty || (!available && !motion)
                ? null
                : (v) => update('motion', v),
          ),
          const Divider(),
          settingSwitch(
            Icons.verified_user,
            'Background Protection',
            data['notifications'] == false
                ? 'Allow notifications in Settings'
                : running
                ? 'Monitoring in background'
                : background && motion
                ? (data['reason'] ==
                          'Allow notifications for background monitoring'
                      ? 'Allow notifications in Settings'
                      : 'Service inactive')
                : background
                ? 'Waiting for motion'
                : 'Monitor when minimized',
            green,
            background,
            data.isEmpty ? null : (v) => update('background', v),
          ),
          ExpansionTile(
            title: const Text('Background monitoring and privacy'),
            children: [
              const Text(
                'Motion monitoring needs notifications for Motion monitoring and Shake SOS alerts. Open the shake notification to start the countdown. Android may stop background services. On Vivo, locked and unplugged standby may interrupt detection. Check auto-start and battery restrictions and allow background activity if appropriate. Reopen after reboot or force-stop. Continuous protection cannot be guaranteed. Authorized SOS may share location with selected contacts by SMS.',
                style: bodyStyle,
              ),
              TextButton(
                onPressed: () async {
                  var opened = false;
                  try {
                    opened =
                        await channel.invokeMethod<bool>('batterySettings') ==
                        true;
                  } on PlatformException {
                    opened = false;
                  } on MissingPluginException {
                    opened = false;
                  }
                  if (mounted && !opened) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Open Settings → Apps → GuardME on Android.',
                        ),
                      ),
                    );
                  }
                },
                child: const Text('Open Android app settings'),
              ),
            ],
          ),
        ],
      );
    }
    final items = [
      (
        Icons.shield_outlined,
        'Background Protection',
        running ? 'On' : 'Off',
        running,
      ),
      (Icons.mic_none, 'Voice Detection', voiceLabel, voiceTest.listening),
      (
        Icons.sensors,
        'Motion Detection',
        !available
            ? 'Unavailable'
            : active
            ? 'On'
            : paused
            ? 'Waiting'
            : 'Off',
        active,
      ),
    ];
    final status = voiceTest.listening
        ? (voiceTest.testing ? 'Testing voice' : 'Listening')
        : !available
        ? 'Unavailable'
        : active
        ? 'Monitoring'
        : paused
        ? 'Waiting'
        : 'Inactive';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              flex: 2,
              child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text('AI Guardian Status', style: titleStyle),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FittedBox(
                alignment: Alignment.centerRight,
                fit: BoxFit.scaleDown,
                child: badge(status, color: active ? green : muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final textScale = MediaQuery.textScalerOf(context).scale(13) / 13;
            final compact = constraints.maxWidth >= 270 * textScale;
            final columns = compact
                ? 3
                : constraints.maxWidth >= 190 * textScale
                ? 2
                : 1;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final item in items)
                  SizedBox(
                    width:
                        (constraints.maxWidth - gap * (columns - 1)) / columns,
                    child: panel(
                      [
                        Icon(item.$1, color: accent(context, blue)),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            columns == 1
                                ? item.$2
                                : item.$2.replaceFirst(' ', '\n'),
                            semanticsLabel: item.$2.replaceFirst('\n', ' '),
                            textAlign: TextAlign.center,
                            style: labelStyle.copyWith(fontSize: 13),
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.$3,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: accent(context, item.$4 ? green : muted),
                            ),
                          ),
                        ),
                      ],
                      padding: compact ? 5 : 8,
                      color: soft,
                      radius: 12,
                    ),
                  ),
              ],
            );
          },
        ),
        if (interrupted || (motion && background && !running))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              background && !running
                  ? 'Background monitoring inactive'
                  : 'Sensor delay detected this session',
              style: bodyStyle,
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}
