import '../ui.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/safety_location.dart';
import '../services/automatic_location.dart';
import '../services/safety_services.dart';
import '../services/sos_coordinator.dart';

class LocationSettingsPanel extends StatefulWidget {
  const LocationSettingsPanel({
    super.key,
    required this.settings,
    required this.save,
    required this.store,
    required this.automatic,
  });
  final SafetySettings Function() settings;
  final Future<void> Function(SafetySettings) save;
  final LastKnownLocationStore store;
  final AutomaticLocation automatic;
  @override
  State<LocationSettingsPanel> createState() => _LocationSettingsPanelState();
}

class _LocationSettingsPanelState extends State<LocationSettingsPanel>
    with WidgetsBindingObserver {
  bool busy = false;
  int session = 0;
  SafetyLocation? request;
  Timer? expiry;
  String summary = 'Checking encrypted storage…', notice = '';
  final measurements = <String>[];
  String? preview;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.automatic.addListener(_onRefresh);
    inspect();
  }

  void _onRefresh() {
    if (!mounted) return;
    setState(() {});
    if (!busy) unawaited(inspect());
  }

  void stop() {
    session++;
    request?.cancel();
    request = null;
    preview = null;
    expiry?.cancel();
  }

  @override
  void dispose() {
    widget.automatic.removeListener(_onRefresh);
    stop();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      inspect();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      stop();
      if (mounted) {
        setState(() {
          busy = false;
          measurements.clear();
        });
      }
    }
  }

  Future<void> inspect() async {
    final token = session;
    try {
      final saved = await widget.store.inspect();
      if (!mounted || session != token) return;
      expiry?.cancel();
      var message = 'No location saved.';
      if (saved != null) {
        final age = saved.ageAt(await widget.store.clock());
        if (!mounted || session != token) return;
        if (age != null) {
          final time = saved.position.timestamp
              .toLocal()
              .toIso8601String()
              .substring(11, 16);
          message =
              'Saved at $time · ${age <= const Duration(minutes: 5) ? "Encrypted" : "Too old for SOS"}';
          final left =
              Duration(minutes: widget.settings().retentionMinutes) - age;
          expiry = Timer(
            left.isNegative
                ? Duration.zero
                : left + const Duration(milliseconds: 50),
            inspect,
          );
        }
      }
      setState(() => summary = message);
    } catch (_) {
      if (mounted && token == session) {
        setState(() => summary = 'Could not verify saved location.');
      }
    }
  }

  Future<void> run(Future<void> Function(int) action) async {
    if (busy) return;
    final token = ++session;
    setState(() {
      busy = true;
      notice = '';
      preview = null;
      measurements.clear();
    });
    try {
      await action(token);
    } catch (_) {
      if (mounted && token == session) {
        notice = 'Action failed. Check location access and storage.';
      }
    } finally {
      if (mounted && token == session) {
        await inspect();
        if (mounted && token == session) setState(() => busy = false);
      }
    }
  }

  Future<void> configure(bool enabled) async {
    if (enabled) {
      final consent = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save one location?'),
          scrollable: true,
          content: const Text(
            'GuardME keeps one encrypted fix on this phone after a refresh or SOS. A newer eligible fix replaces it. Only fixes up to 5 minutes old can be used for SOS. Automatic refresh is a separate choice. Turning saving off stops refresh and deletes the saved fix.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enable saving'),
            ),
          ],
        ),
      );
      if (consent != true || !mounted) return;
    }
    await run((_) async {
      if (!enabled) {
        widget.automatic.disable();
        await widget.store.delete();
      }
      await widget.save(widget.settings().configure(saveLocation: enabled));
    });
  }

  Future<void> configureRefresh(bool enabled) async {
    if (enabled) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Refresh location automatically?'),
          scrollable: true,
          content: const Text(
            'GuardME checks your location even when the screen is locked, with a visible notification. It saves only the latest eligible fix. Checks target 1 minute while moving and 3 minutes when stationary. This uses battery. Removing GuardME from recent apps stops checks until you reopen it. Refresh never sends SMS.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enable refresh'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      try {
        if (!await widget.automatic.requestAccess()) {
          if (mounted) {
            setState(
              () => notice =
                  'Allow location and notifications in Android Settings to enable refresh.',
            );
          }
          return;
        }
      } catch (_) {
        if (mounted) {
          setState(
            () => notice = 'Could not verify location and notification access.',
          );
        }
        return;
      }
    }
    if (!mounted || !widget.settings().saveLocation) return;
    await run(
      (_) => widget.save(widget.settings().configure(autoRefresh: enabled)),
    );
  }

  Future<void> measure(int token, List<int> windows) async {
    for (final seconds in windows) {
      if (!mounted || token != session) return;
      setState(() => notice = 'Looking for a fix · up to $seconds s');
      final location = SafetyLocation(
        store: widget.store,
        budget: Duration(seconds: seconds),
      );
      request = location;
      final timer = Stopwatch()..start();
      final raw = await location.get();
      timer.stop();
      if (!mounted || token != session) return;
      final fix = await location.authorized(raw);
      if (!mounted || token != session) return;
      if (widget.settings().saveLocation) await location.retain(fix);
      if (!mounted || token != session) return;
      request = null;
      notice = fix.position == null
          ? fix.detail
          : fix.cached
          ? 'Using a saved location.'
          : 'Location refreshed.';
      setState(
        () => measurements.add(
          '${seconds}s window · ${timer.elapsedMilliseconds} ms · ${fix.source} · ${fix.detail}',
        ),
      );
    }
  }

  Future<void> rehearse(int token) async {
    if (!widget.settings().testMode) return;
    D3Preview.pending = null;
    const provider = SavedOnlyProvider();
    final activation = DateTime.now();
    final location = SafetyLocation(provider: provider, store: widget.store);
    request = location;
    setState(() => notice = 'Simulating a 6-second location timeout…');
    try {
      final fix = await location.authorized(await location.get());
      if (!mounted || session != token || !widget.settings().testMode) return;
      final payload = SosPayload(
        id: 'local-rehearsal',
        trigger: SosTrigger.manual,
        created: activation,
        location: fix,
        recipients: widget.settings().recipients,
      );
      final result = await const SimulationDispatcher().dispatch(payload);
      if (!mounted || session != token) return;
      notice =
          'Saved-only rehearsal · ${fix.source} · ${fix.detail} No SMS sent.';
      if (result == Handoff.simulated) preview = payload.message;
      if (profileD3 &&
          preview != null &&
          fix.source == 'GuardME' &&
          fix.cached &&
          payload.recipients.length == 1) {
        final probe = await probeProfiles(preview: payload.message);
        final status = await smsStatus();
        if (!mounted || session != token || !widget.settings().testMode) return;
        if (probe.length == 5 &&
            probe[1].startsWith('7-bit / 1 /') &&
            widget.settings().smsAuthorized &&
            status['permission'] == 'granted' &&
            status['service'] == 'ready' &&
            status['sub'] == 1 &&
            status['waitMs'] == 0) {
          D3Preview.pending = D3Preview(payload.recipients.single, fix);
          notice += ' D3 simulated timeout. SIM 1 ready. Android ${probe[1]}.';
        } else {
          notice += ' D3 preflight failed.';
        }
      }
    } finally {
      location.cancel();
      if (session == token) request = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        settingSwitch(
          Icons.location_on_outlined,
          'Save Last Known Location',
          settings.saveLocation ? summary : 'One encrypted location',
          blue,
          settings.saveLocation,
          busy ? null : configure,
        ),
        if (settings.saveLocation) ...[
          const Divider(),
          settingSwitch(
            Icons.autorenew,
            'Automatic location refresh',
            settings.autoRefresh ? widget.automatic.status : 'Even when locked',
            green,
            settings.autoRefresh,
            busy ? null : configureRefresh,
          ),
          const Divider(),
          Row(
            children: [
              tileIcon(Icons.history, color: violet),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: settings.retentionMinutes,
                    isExpanded: true,
                    items: [
                      for (final m in [5, 10, 15, 30])
                        DropdownMenuItem(
                          value: m,
                          child: Text('Keep for $m minutes'),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (m) => run(
                            (_) => widget.save(
                                widget.settings().configure(retentionMinutes: m),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ],
        Wrap(
          alignment: WrapAlignment.spaceEvenly,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.refresh),
              onPressed: busy ? null : () => run((t) => measure(t, [6])),
              label: const Text('Refresh', semanticsLabel: 'Refresh Location'),
            ),
            if (settings.saveLocation)
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                onPressed: busy
                    ? null
                    : () => run((_) => widget.store.delete()),
                label: const Text(
                  'Delete',
                  semanticsLabel: 'Delete Saved Location',
                ),
              ),
          ],
        ),
        if (kDebugMode &&
            settings.testMode &&
            (showEngineeringChecks || profileD3)) ...[
          OutlinedButton(
            onPressed: busy
                ? null
                : () => run((t) => measure(t, [6, 10, 15, 30])),
            child: const Text('Test 6, 10, 15, 30 s windows'),
          ),
          if (settings.saveLocation)
            OutlinedButton(
              onPressed: busy ? null : () => run(rehearse),
              child: const Text('Simulate saved fallback'),
            ),
        ],
        if (request != null && busy)
          TextButton(
            onPressed: () {
              stop();
              setState(() {
                busy = false;
                notice = 'Location check cancelled.';
              });
              inspect();
            },
            child: const Text('Cancel check'),
          ),
        if (notice.isNotEmpty) Text(notice),
        if (showEngineeringChecks || profileD3)
          for (final m in measurements) Text(m),
        if (preview != null)
          ExpansionTile(
            title: const Text('Simulated SOS preview'),
            children: [Text(preview!)],
          ),
      ],
    );
  }
}
