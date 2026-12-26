import '../ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import '../services/safety_services.dart';
import '../services/sos_coordinator.dart';

class SmsSetting extends StatefulWidget {
  const SmsSetting({super.key, required this.settings, required this.save});
  final SafetySettings Function() settings;
  final Future<void> Function(SafetySettings) save;
  @override
  State<SmsSetting> createState() => _SmsSettingState();
}

class _SmsSettingState extends State<SmsSetting> with WidgetsBindingObserver {
  bool get enabled => widget.settings().smsAuthorized;
  late final probe = probeProfiles();
  bool busy = false;
  Map<String, dynamic> status = {};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) refresh();
  }

  Future<void> refresh({bool request = false}) async {
    final value = await smsStatus(request: request);
    if (mounted) setState(() => status = value);
  }

  String? outcome;
  bool get eligible =>
      enabled &&
      !widget.settings().testMode &&
      widget.settings().recipients.isNotEmpty &&
      status['permission'] == 'granted';

  Future<void> testSms() async {
    if (busy || !eligible) return;
    setState(() {
      busy = true;
      outcome = null;
    });
    try {
      final person = await showDialog<TrustedContact>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Choose one trusted contact'),
          children: [
            for (final c in widget.settings().recipients)
              SimpleDialogOption(
                onPressed: () {
                  if (ModalRoute.of(ctx)?.isCurrent == true) {
                    Navigator.pop(ctx, c);
                  }
                },
                child: Text('${c.name} - ${c.phone}'),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
      if (!mounted || person == null) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Real test SMS?'),
          scrollable: true,
          content: Text(
            'Open a draft for ${person.name} (${person.phone}) without location. This is not a simulation. Choose SMS and your SOS SIM in Messages. Tapping Send may use your balance or SMS allowance.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                if (ModalRoute.of(ctx)?.isCurrent == true) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Open Messages'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await refresh();
      if (!mounted) return;
      final phone = TrustedContact.normalizePhone(person.phone);
      if (!eligible ||
          phone == null ||
          !widget.settings().recipients.any(
            (c) => c.id == person.id && c.phone == person.phone,
          )) {
        outcome =
            'Check permission, Test Mode and contact selection. No draft opened.';
        return;
      }
      final result =
          await SafetyCommunication(testMode: widget.settings().testMode).sms(
            phone,
            '[GuardME Test] No emergency. Please reply to confirm you received this SMS.',
          );
      outcome = result == Handoff.opened
          ? 'Messages opened. Submission and delivery unknown. Check Messages before trying again.'
          : 'Could not open Messages. Check drafts before trying again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> toggle(bool value) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (value) {
        final consent = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Authorize real SMS?'),
            scrollable: true,
            content: const Text(
              'With Test Mode off, manual SOS, the home-screen widget, the Quick Settings tile and enabled hard-shake alerts can send real SMS to each selected trusted contact after your selected countdown, including location when available. Tap Cancel SOS to stop. Background shake alerts require opening the notification first. GuardME uses the default SMS SIM. Charges may apply. Submitted SMS cannot be recalled.${kDebugMode ? ' This build sends test messages only. Use consenting recipients only.' : ''}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Authorize'),
              ),
            ],
          ),
        );
        if (consent != true || !mounted) return;
      }
      await widget.save(widget.settings().configure(smsAuthorized: value));
      if (!mounted) return;
      if (value) await refresh(request: true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save SMS preference. Check settings.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      settingSwitch(
        Icons.sms_outlined,
        'Automatic Emergency SMS',
        !enabled
            ? 'Off'
            : widget.settings().testMode
            ? 'Test Mode · No SMS'
            : widget.settings().recipients.isEmpty
            ? 'Select a trusted contact'
            : status['permission'] != 'granted'
            ? smsReasons[status['permission']] ?? 'Check permission'
            : status['service'] != 'ready'
            ? smsReasons[status['service']] ?? 'Check SMS service'
            : 'SOS · Cancel during countdown',
        blue,
        enabled,
        busy ? null : toggle,
      ),
      TextButton(
        onPressed: busy || !eligible ? null : testSms,
        child: const Text('Send Test SMS'),
      ),
      if (widget.settings().testMode)
        const Text('Test Mode · Real test SMS disabled.')
      else if (!eligible)
        const Text(
          'Requires SMS authorization, permission and a selected valid contact.',
        ),
      if (outcome != null) Text(outcome!),
      if (status['service'] == 'ready')
        Text('${smsSimLabel(status)} · Coverage unknown'),
      if (kDebugMode && showEngineeringChecks)
        FutureBuilder<List<String>>(
          future: probe,
          builder: (_, snapshot) {
            final rows = snapshot.data;
            return Text(
              rows?.length == 5
                  ? 'Offline SMS checks passed · encoding / parts\nA ${rows![0]} · D ${rows[1]} \nD without fix ${rows[2]}\nProduction SOS ${rows[3]} · Unicode ${rows[4]}\nLive profile D only. Coordinates if available, no links.'
                  : snapshot.connectionState == ConnectionState.done
                  ? 'Offline SMS checks unavailable'
                  : 'Checking SMS profiles offline…',
            );
          },
        ),
      if (enabled && status['permission'] != 'granted')
        TextButton(
          onPressed: busy
              ? null
              : () async {
                  if (status['permission'] == 'restricted') {
                    await Geolocator.openAppSettings();
                  } else {
                    await refresh(request: true);
                  }
                },
          child: const Text('Check SMS permission'),
        ),
    ],
  );
}
