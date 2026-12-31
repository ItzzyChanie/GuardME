import 'package:flutter/foundation.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../voice_test.dart';
import '../../services/safety_location.dart';
import '../../services/safety_services.dart';
import '../../services/sos_coordinator.dart';

const tileChannel = MethodChannel('guardme/tile');
Future<void> closeTile() => tileChannel.invokeMethod<void>('close');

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
    this.countdownSeconds = 3,
    this.voiceId,
    this.fallId,
    this.trigger = SosTrigger.manual,
  });

  final List<TrustedContact> contacts;
  final int? voiceId, fallId;
  final SosTrigger trigger;
  final Future<void> Function()? restoreMode;
  final bool testMode, authorized;
  final int countdownSeconds;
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
  bool get _guardedShake => widget.trigger == SosTrigger.shake && kReleaseMode;
  Animation<double>? _entrance;
  bool starting = false;
  bool get shortcut => isSosShortcut(widget.trigger);
  bool get _guardedSheet =>
      widget.fallId != null ||
      widget.voiceId != null ||
      _guardedShake ||
      (kReleaseMode && widget.trigger == SosTrigger.manual);
  Timer? _exit;

  Future<void> _beginTile() async {
    if (!mounted || starting) return;
    final binding = WidgetsBinding.instance;
    if (binding.lifecycleState != AppLifecycleState.resumed) return;
    starting = true;
    try {
      await binding.waitUntilFirstFrameRasterized;
      if (!mounted || _exit != null) return;
      final ready = await tileChannel.invokeMethod<bool>('begin', sos.duration);
      if (!mounted || _exit != null) return;
      if (ready == true &&
          binding.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        sos.start();
        return;
      }
    } on PlatformException {
      // Fail closed if the host cannot verify presentation.
    }
    if (mounted) _close();
  }

  void _tileStatus() {
    if (sos.active ||
        sos.state == SosState.ready ||
        sos.state == SosState.submitting ||
        sos.state == SosState.awaiting) {
      return;
    }
    _exit ??= Timer(const Duration(seconds: 3), closeTile);
  }

  void _fallPolicy() {
    if (interruptedFall.value == widget.fallId && mounted) {
      sos.cancel();
      if (sos.state == SosState.idle) _close();
    }
  }

  void _policy() {
    if (!voiceTest.permitted ||
        widget.testMode != voiceTest.testing ||
        voiceTest.interrupted) {
      sos.cancel();
    }
  }

  void _track() {
    if (widget.voiceId != null) {
      unawaited(voiceTest.outcome(sos.state.name, sos.countdownMs));
      return;
    }
    if (!_guardedShake) return;
    unawaited(
      shakeChannel.invokeMethod<void>('outcome', {
        'state': sos.state.name,
        'ms': sos.countdownMs,
      }),
    );
    if (sos.state == SosState.cancelled) {
      unawaited(shakeChannel.invokeMethod<void>('finish', true));
    }
  }

  void _entered(AnimationStatus status) {
    if (status != AnimationStatus.completed || starting || !mounted) return;
    starting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final ready = widget.fallId != null
          ? widget.trigger == SosTrigger.impact &&
                await fallRequest('visible', {
                  'test': widget.testMode,
                  'id': widget.fallId,
                  'seconds': sos.duration,
                }) &&
                interruptedFall.value != widget.fallId
          : widget.voiceId != null
          ? widget.trigger == SosTrigger.voice &&
                widget.testMode == voiceTest.testing &&
                await voiceTest.verify('voiceVisible', {
                  'id': widget.voiceId!,
                  'seconds': sos.duration,
                  'test': widget.testMode,
                }) &&
                widget.testMode == voiceTest.testing &&
                voiceTest.permitted &&
                !voiceTest.interrupted
          : await shakeChannel.invokeMethod<bool>(
              _guardedShake ? 'begin' : 'beginManual',
              sos.duration,
            );
      if (!mounted) return;
      if (ready != true ||
          ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        _close();
        return;
      }
      sos.start();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    sos = SosCoordinator(
      trigger: widget.trigger,
      voiceId: widget.voiceId,
      fallId: widget.fallId,
      restoreMode: widget.restoreMode,
      contacts: widget.contacts,
      testMode: widget.testMode,
      authorized: widget.authorized,
      countdownSeconds: widget.countdownSeconds,
      readSettings: widget.readSettings,
      location: widget.location,
    );
    if (shortcut) {
      sos.addListener(_tileStatus);
      WidgetsBinding.instance.addPostFrameCallback((_) => _beginTile());
    } else if (_guardedSheet) {
      if (widget.fallId != null) interruptedFall.addListener(_fallPolicy);
      if (widget.voiceId != null) voiceTest.addListener(_policy);
      sos.addListener(_track);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _entrance = ModalRoute.of(context)?.animation;
        _entrance?.addStatusListener(_entered);
        _entered(_entrance?.status ?? AnimationStatus.completed);
      });
    } else if (widget.trigger == SosTrigger.manual) {
      sos.start();
    } else {
      // A detector rehearsal must have a visible, cancellable sheet first.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ModalRoute.of(context)?.isCurrent == true &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed &&
            widget.testMode) {
          sos.start();
        }
      });
    }
    unawaited(HapticFeedback.mediumImpact().catchError((Object _) {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (shortcut) {
      if (state == AppLifecycleState.resumed) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _beginTile());
        WidgetsBinding.instance.scheduleFrame();
      } else if (sos.state != SosState.idle ||
          state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        _close();
      }
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      sos.cancel();
    }
  }

  void _close() {
    if (shortcut) {
      if (_closing) return;
      _closing = true;
      final cancelling =
          sos.state == SosState.idle ||
          sos.active ||
          sos.state == SosState.ready;
      sos.cancel();
      _exit?.cancel();
      _exit = Timer(
        Duration.zero,
        () => tileChannel.invokeMethod<void>('close', cancelling),
      );
      return;
    }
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
    _exit?.cancel();
    sos.removeListener(_tileStatus);
    _entrance?.removeStatusListener(_entered);
    if (widget.fallId != null) interruptedFall.removeListener(_fallPolicy);
    if (widget.voiceId != null) voiceTest.removeListener(_policy);
    sos.removeListener(_track);
    WidgetsBinding.instance.removeObserver(this);
    sos.dispose();
    super.dispose();
  }

  bool _closing = false;

  Widget _restricted(ThemeData theme) {
    final pending =
        sos.state == SosState.idle || sos.active || sos.state == SosState.ready;
    final status = switch (sos.state) {
      SosState.idle || SosState.countdown => '${sos.remaining}',
      SosState.preparing || SosState.ready => 'Preparing SOS',
      SosState.submitting => 'Sending SOS',
      SosState.awaiting =>
        sos.sms.outcomes.any((r) => r.waiting)
            ? 'Waiting for send confirmation'
            : 'Checking delivery',
      SosState.sent => 'SMS sent. Delivery unconfirmed.',
      SosState.delivered => 'Delivery confirmed',
      SosState.deliveryFailed => 'Delivery failed',
      SosState.partial => 'Partial transmission',
      SosState.unknown => 'Send unconfirmed. Check Recent Alerts.',
      SosState.failed when sos.sms.outcomes.any((r) => r.modemError) =>
        'Modem error. SMS failed.',
      SosState.simulated => 'Test complete. No SMS sent.',
      SosState.cancelled => 'Cancelled',
      SosState.disabled when widget.trigger == SosTrigger.homeScreenWidget =>
        'Automatic Emergency SMS is off.',
      SosState.noContacts when widget.trigger == SosTrigger.homeScreenWidget =>
        'Select a trusted contact in GuardME.',
      SosState.failed when widget.trigger == SosTrigger.homeScreenWidget =>
        smsReasons[sos.sms.outcomes.firstOrNull?.issue] ??
            'Check SMS settings in GuardME.',
      _ => 'SOS unavailable. Unlock and check GuardME.',
    };
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      Text(
                        widget.testMode
                            ? 'GuardME SOS · Test Mode'
                            : 'GuardME SOS',
                        style: theme.textTheme.titleLarge,
                      ),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          status,
                          style:
                              (sos.state == SosState.idle ||
                                  sos.state == SosState.countdown)
                              ? theme.textTheme.displayLarge?.copyWith(
                                  color: theme.colorScheme.error,
                                )
                              : theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 60,
                child: FilledButton.tonal(
                  onPressed: _close,
                  child: Text(pending ? 'Cancel SOS' : 'Close SOS'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !shortcut,
    onPopInvokedWithResult: (popped, _) {
      if (shortcut) return _close();
      if (popped) sos.cancel();
    },
    child: ListenableBuilder(
      listenable: sos,
      builder: (context, _) {
        final theme = Theme.of(context);
        if (shortcut) return _restricted(theme);
        final pending = _guardedSheet && sos.state == SosState.idle;
        final countdown = sos.state == SosState.countdown || pending;
        final issue = sos.fix?.issue;
        final alert = sos.payload;
        final canCancel = pending || sos.active || sos.state == SosState.ready;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                fit: canCancel ? FlexFit.tight : FlexFit.loose,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        sos.disabledShake
                            ? 'SHAKE SOS · SMS OFF'
                            : _guardedShake && !widget.testMode
                            ? 'REAL SMS · SHAKE SOS'
                            : widget.trigger == SosTrigger.voice &&
                                  !widget.testMode
                            ? widget.authorized
                                  ? 'REAL SMS · VOICE SOS'
                                  : 'VOICE SOS · SMS OFF'
                            : widget.trigger == SosTrigger.impact &&
                                  !widget.testMode
                            ? widget.authorized
                                  ? 'REAL SMS \u00b7 HARD FALL SOS'
                                  : 'HARD FALL SOS \u00b7 SMS OFF'
                            : widget.trigger != SosTrigger.manual
                            ? 'SIMULATION · NO SMS'
                            : widget.testMode
                            ? 'TEST MODE · SIMULATION'
                            : widget.authorized
                            ? 'REAL SMS · MANUAL SOS'
                            : 'MANUAL SOS',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        !sos.active && !pending
                            ? 'Emergency options'
                            : switch (widget.trigger) {
                                SosTrigger.manual => 'Preparing SOS',
                                SosTrigger.shake => 'Shake detected',
                                SosTrigger.quickSettings ||
                                SosTrigger.homeScreenWidget => 'GuardME SOS',
                                SosTrigger.voice =>
                                  'Triggered by Voice Detection',
                                SosTrigger.impact =>
                                  'Triggered by Hard Fall Detection',
                              },
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 16),
                      if (canCancel) ...[
                        Text(
                          widget.trigger == SosTrigger.impact
                              ? widget.testMode
                                    ? 'Potential fall. Test Mode only. No SMS will be sent.'
                                    : 'Potential hard fall. Cancel to stop emergency SMS.'
                              : sos.disabledShake
                              ? 'Automatic Emergency SMS is off.'
                              : widget.contacts.isEmpty
                              ? 'No emergency contacts selected.'
                              : kDebugMode &&
                                    widget.authorized &&
                                    !widget.testMode
                              ? profileD3 && !widget.testMode
                                    ? 'D3 simulated timeout. Checking encrypted saved fix.'
                                    : 'Checking location and Profile D recipient.'
                              : 'Checking location and emergency contacts…',
                        ),
                        const SizedBox(height: 12),
                      ] else ...[
                        Semantics(
                          liveRegion: true,
                          child: Text(switch (sos.state) {
                            SosState.cancelled => 'SOS cancelled. No SMS sent.',
                            SosState.failed
                                when sos.sms.outcomes.any(
                                  (r) => r.modemError,
                                ) =>
                              'SMS failed. Android reported a modem error.',
                            SosState.failed
                                when sos.sms.outcomes.isNotEmpty &&
                                    sos.sms.outcomes.every(
                                      (r) => r.detail == signalGuidance,
                                    ) =>
                              signalGuidance,
                            SosState.failed
                                when sos.sms.outcomes.isNotEmpty &&
                                    sos.sms.outcomes.every(
                                      (r) => r.detail == loadGuidance,
                                    ) =>
                              loadGuidance,
                            SosState.failed => 'SMS blocked or failed.',
                            SosState.singleRequired =>
                              'Profile D requires exactly one selected contact. No SMS sent.',
                            SosState.disabled =>
                              'Automatic Emergency SMS is off. No SMS sent.',
                            SosState.submitting => 'Submitting SMS…',
                            SosState.awaiting =>
                              sos.sms.outcomes.any((row) => row.waiting)
                                  ? 'Waiting for Android to confirm sending.'
                                  : 'Checking delivery reports.',
                            SosState.sent =>
                              'SMS sent. Delivery not confirmed for all contacts.',
                            SosState.delivered =>
                              'Delivery confirmed for all contacts.',
                            SosState.deliveryFailed =>
                              'SMS sent. Delivery failed for ${sos.sms.outcomes.where((r) => r.deliveryFailed).length} of ${sos.sms.outcomes.length} contacts.',
                            SosState.partial =>
                              'Partial transmission. Check each contact.',
                            SosState.unknown => loadGuidance,
                            SosState.noContacts =>
                              'No eligible emergency contacts. No SMS sent.',
                            SosState.simulated =>
                              'Test completed. No SMS sent.',
                            _ => 'Checking alert…',
                          }, style: theme.textTheme.titleMedium),
                        ),
                        if (sos.sms.outcomes.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Confirmed sends: ${sos.sms.outcomes.where((r) => r.sent).length} of ${alert?.recipients.length}. Confirmed deliveries: ${sos.sms.outcomes.where((r) => r.delivered).length}.',
                          ),
                          for (final row in sos.sms.outcomes)
                            ListTile(
                              title: Text(row.contact.name),
                              subtitle: Text(
                                sos.state == SosState.unknown && row.unknown
                                    ? 'Send unconfirmed. Check Recent Alerts before retrying.'
                                    : sos.state == SosState.failed &&
                                          (row.detail == signalGuidance ||
                                              row.detail == loadGuidance) &&
                                          sos.sms.outcomes.every(
                                            (r) => r.detail == row.detail,
                                          )
                                    ? 'SMS failed.'
                                    : row.detail,
                              ),
                            ),
                          if (sos.sms.outcomes.any(
                            (row) => row.reference != null,
                          ))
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
                              'Submitted messages cannot be recalled. Closing stops further submissions. Late results appear in Recent Alerts.',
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
                        if (sos.state != SosState.noContacts &&
                            alert != null) ...[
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
                        TextButton(
                          onPressed: _close,
                          child: const Text('Close SOS'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (canCancel)
                Visibility.maintain(
                  visible: countdown,
                  child: Semantics(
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
                ),
              if (canCancel)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 56),
                    ),
                    onPressed: _close,
                    child: const Text('Cancel SOS'),
                  ),
                ),
              // Balance the flexible header so the countdown and cancellation
              // target stay centered together, including during preparation.
              if (canCancel) const Spacer(),
            ],
          ),
        );
      },
    ),
  );
}
