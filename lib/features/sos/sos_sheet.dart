import 'package:flutter/foundation.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../../services/safety_location.dart';
import '../../services/safety_services.dart';
import '../../services/sos_coordinator.dart';

class SosSheet extends StatefulWidget {
  const SosSheet({
    super.key,
    required this.contacts,
    required this.testMode,
    required this.manageContacts,
    required this.readSettings,
    this.location,
    this.restoreMode,
    this.authorized = false,
  });

  final List<TrustedContact> contacts;
  final Future<void> Function()? restoreMode;
  final bool testMode, authorized;
  final VoidCallback manageContacts;
  final Future<SafetySettings> Function() readSettings;
  final SafetyLocation? location;

  @override
  State<SosSheet> createState() => _SosSheetState();
}

class _SosSheetState extends State<SosSheet> with WidgetsBindingObserver {
  late final SosCoordinator sos;
  bool _requested = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    sos = SosCoordinator(
      restoreMode: widget.restoreMode,
      contacts: widget.contacts,
      testMode: widget.testMode,
      authorized: widget.authorized,
      readSettings: widget.readSettings,
      location: widget.location,
    )..start();
    unawaited(HapticFeedback.mediumImpact().catchError((Object _) {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      sos.cancel();
    }
  }

  void _close() {
    sos.cancel();
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }

  Future<void> _configure(LocationIssue issue) async {
    String message;
    try {
      if (issue == LocationIssue.permission && !_requested) {
        setState(() => _requested = true);
        final permission = await Geolocator.requestPermission();
        message =
            permission == LocationPermission.whileInUse ||
                permission == LocationPermission.always
            ? 'Permission granted. Start a new SOS to include location.'
            : 'Permission denied. You can change it in app settings.';
      } else {
        final opened = issue == LocationIssue.disabled
            ? await Geolocator.openLocationSettings()
            : await Geolocator.openAppSettings();
        message = opened
            ? 'Start a new SOS after changing settings.'
            : 'Could not open settings.';
      }
    } catch (_) {
      message = 'Check location access in device settings.';
    }
    if (mounted) setState(() => _notice = message);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    sos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (popped, _) {
      if (popped) sos.cancel();
    },
    child: ListenableBuilder(
      listenable: sos,
      builder: (context, _) {
        final theme = Theme.of(context);
        final countdown = sos.state == SosState.countdown;
        final issue = sos.fix?.issue;
        final alert = sos.payload;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.testMode
                      ? 'TEST MODE · SIMULATION'
                      : widget.authorized
                      ? 'REAL SMS · MANUAL SOS'
                      : 'MANUAL SOS',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                Text(
                  sos.active ? 'Preparing SOS' : 'Emergency options',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                if (countdown)
                  Semantics(
                    liveRegion: true,
                    label: 'Preparing alert in ${sos.remaining} seconds',
                    child: ExcludeSemantics(
                      child: Text(
                        '${sos.remaining}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.displayLarge?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                if (sos.active || sos.state == SosState.ready) ...[
                  const SizedBox(height: 16),
                  FilledButton.tonal(
                    onPressed: _close,
                    child: const Text('Cancel SOS'),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.contacts.isEmpty
                        ? 'No emergency contacts selected.'
                        : kDebugMode && widget.authorized && !widget.testMode
                        ? profileD3 && !widget.testMode
                              ? 'D3 simulated timeout. Checking encrypted saved fix.'
                              : 'Checking location and Profile D recipient.'
                        : 'Checking location and emergency contacts…',
                  ),
                ] else ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(switch (sos.state) {
                      SosState.cancelled => 'SOS cancelled. No SMS sent.',
                      SosState.failed => 'SMS blocked or failed.',
                      SosState.singleRequired =>
                        'Profile D requires exactly one selected contact. No SMS sent.',
                      SosState.disabled =>
                        'Automatic Emergency SMS is disabled.',
                      SosState.submitting => 'Submitting SMS…',
                      SosState.awaiting =>
                        'Waiting for transmission or delivery confirmation…',
                      SosState.sent =>
                        'SMS sent. Delivery not confirmed for all contacts.',
                      SosState.delivered =>
                        'Delivery confirmed for all contacts.',
                      SosState.deliveryFailed =>
                        'SMS sent. Delivery failed for ${sos.sms.outcomes.where((r) => r.deliveryFailed).length} of ${sos.sms.outcomes.length} contacts.',
                      SosState.partial =>
                        'Partial transmission. Check each contact.',
                      SosState.unknown =>
                        'Unknown transmission result. No automatic retry.',
                      SosState.noContacts =>
                        'No eligible emergency contacts. No SMS sent.',
                      SosState.simulated => 'Test completed. No SMS sent.',
                      _ => 'Checking alert…',
                    }, style: theme.textTheme.titleMedium),
                  ),
                  if (sos.sms.outcomes.isNotEmpty) ...[
                    Text(
                      'SMS sent to ${sos.sms.outcomes.where((r) => r.sent).length} of ${alert?.recipients.length} contacts. Delivery confirmed for ${sos.sms.outcomes.where((r) => r.delivered).length}.',
                    ),
                    for (final row in sos.sms.outcomes)
                      ListTile(
                        title: Text(row.contact.name),
                        subtitle: Text(row.detail),
                      ),
                    if (sos.sms.outcomes.any((row) => row.reference != null))
                      ExpansionTile(
                        title: const Text('SMS diagnostics'),
                        children: [
                          Text(
                            'Countdown ${sos.countdownMs} ms · Location lookup ${sos.locationMs} ms\n'
                            'Activation to submission ${sos.submissionMs} ms\n'
                            'Workflow total ${sos.totalMs == null ? "pending" : "${sos.totalMs} ms"}',
                          ),
                          for (final (i, row) in sos.sms.outcomes.indexed)
                            Text(
                              'Recipient ${i + 1} · Submission ${row.submissionMs ?? "unavailable"} ms\n${row.reference == null ? row.detail : row.diagnostics}',
                            ),
                        ],
                      ),
                    if (sos.sms.submitted)
                      const Text(
                        'Submitted messages cannot be recalled. Closing stops further submissions and status updates.',
                      ),
                  ],
                  if (sos.state == SosState.noContacts)
                    TextButton(
                      onPressed: () {
                        _close();
                        widget.manageContacts();
                      },
                      child: const Text('Manage trusted contacts'),
                    ),
                  if (sos.state != SosState.noContacts && alert != null) ...[
                    const SizedBox(height: 12),
                    Text('Eligible contacts: ${alert.recipients.length}'),
                    if (profileD3 && !widget.testMode)
                      Text(
                        'D3 simulated timeout. Source: ${(sos.sms.preparedFix ?? alert.location).source}',
                      ),
                    Text((sos.sms.preparedFix ?? alert.location).detail),
                    if (issue == LocationIssue.permission ||
                        issue == LocationIssue.blocked ||
                        issue == LocationIssue.disabled)
                      TextButton.icon(
                        onPressed: () => _configure(issue!),
                        icon: const Icon(Icons.my_location),
                        label: Text(
                          issue == LocationIssue.permission && !_requested
                              ? 'Allow location for next SOS'
                              : 'Open location settings',
                        ),
                      ),
                    if (_notice != null) Text(_notice!),
                    ExpansionTile(
                      title: Text(
                        sos.state == SosState.simulated
                            ? 'Preview simulated message'
                            : kDebugMode
                            ? profileD3
                                  ? 'Profile D3 message'
                                  : 'Profile D message'
                            : 'Emergency message',
                      ),
                      children: [
                        Text(
                          sos.state == SosState.simulated
                              ? alert.message
                              : kDebugMode
                              ? sos.sms.testBody ??
                                    'No Profile D message prepared.'
                              : sos.sms.preparedBody ?? alert.message,
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextButton(onPressed: _close, child: const Text('Close SOS')),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}
