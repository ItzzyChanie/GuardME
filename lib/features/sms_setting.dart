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
  late bool enabled = widget.settings().smsAuthorized;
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
              'With Test Mode off, manual SOS can automatically send real SMS to each selected trusted contact after 3 seconds, including location when available. Android permission and cellular service are required. GuardME uses the default SMS SIM. Charges may apply for each recipient and each multipart segment. Submitted SMS cannot be recalled.${kDebugMode ? ' This build sends test messages only. Use consenting recipients only.' : ''}',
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
      setState(() => enabled = value);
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
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Automatic Emergency SMS'),
        value: enabled,
        onChanged: busy ? null : toggle,
        subtitle: Text(
          '${enabled ? "Authorized" : "Off"} · ${widget.settings().testMode ? "Test Mode overrides SMS" : "Test Mode off"}\n${smsReasons[status["permission"]] ?? "Permission unknown"}\n${smsReasons[status["service"]] ?? "SMS availability unknown"}',
        ),
      ),
      if (kDebugMode)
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
