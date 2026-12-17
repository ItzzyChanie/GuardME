import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../../services/safety_services.dart';

class SosSheet extends StatefulWidget {
  const SosSheet({
    super.key,
    required this.contacts,
    required this.testMode,
    required this.manageContacts,
    this.location = const SafetyLocation(),
  });

  final List<TrustedContact> contacts;
  final bool testMode;
  final VoidCallback manageContacts;
  final SafetyLocation location;

  @override
  State<SosSheet> createState() => _SosSheetState();
}

class _SosSheetState extends State<SosSheet> with WidgetsBindingObserver {
  late final SafetyCommunication _communication = SafetyCommunication(
    testMode: widget.testMode,
  );
  final _startedAt = DateTime.now();
  Timer? _timer;
  int _remaining = 3;
  bool _lookingUp = false;
  bool _opening = false;
  String? _status;
  String _locationStatus = 'You can prepare a message without location.';
  Position? _position;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(HapticFeedback.mediumImpact());
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _remaining--);
      if (_remaining != 0) return;
      timer.cancel();
      unawaited(HapticFeedback.selectionClick());
      if (!widget.testMode && widget.contacts.isNotEmpty) {
        unawaited(_locate(requestPermission: false));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_remaining > 0 && state == AppLifecycleState.paused) _cancel();
  }

  void _cancel() {
    _timer?.cancel();
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }

  Future<void> _locate({required bool requestPermission}) async {
    if (_lookingUp || widget.testMode) return;
    setState(() => _lookingUp = true);
    final result = await widget.location.get(
      requestPermission: requestPermission,
    );
    if (!mounted) return;
    setState(() {
      _lookingUp = false;
      _position = result.position;
      _locationStatus = result.status;
    });
  }

  Future<void> _open({String? phone, required bool sms}) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _status = null;
    });
    final result = widget.testMode
        ? Handoff.simulated
        : sms
        ? await _communication.sms(
            phone!,
            emergencyMessage(_startedAt, _position),
          )
        : await _communication.dial(phone);
    if (!mounted) return;
    setState(() {
      _opening = false;
      _status = switch (result) {
        Handoff.simulated =>
          sms
              ? 'Test complete. Simulated message preparation.'
              : 'Test complete. Simulated dialer handoff.',
        Handoff.opened =>
          sms
              ? 'Messages opened. Review the draft and tap Send there.'
              : 'Dialer opened. Place the call there.',
        Handoff.unavailable =>
          sms
              ? 'Could not open Messages. Try the dialer below.'
              : 'Could not open the dialer.',
      };
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final countdown = _remaining > 0;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.testMode)
              Text(
                'TEST MODE',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            Text(
              countdown ? 'Preparing SOS' : 'Emergency options',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            if (countdown) ...[
              Semantics(
                liveRegion: true,
                label: 'Opening emergency options in $_remaining seconds',
                child: ExcludeSemantics(
                  child: Text(
                    '$_remaining',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.displayLarge?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: _cancel,
                child: const Text('Cancel SOS'),
              ),
            ] else ...[
              if (widget.testMode)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Practice with a simulated recipient and dialer.',
                  ),
                )
              else if (widget.contacts.isNotEmpty) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _lookingUp ? 'Looking up location…' : _locationStatus,
                  ),
                ),
                if (!_lookingUp && _position == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _locate(requestPermission: true),
                      icon: const Icon(Icons.my_location),
                      label: const Text('Add location'),
                    ),
                  ),
              ],
              if (widget.testMode)
                FilledButton.icon(
                  onPressed: _opening ? null : () => _open(sms: true),
                  icon: const Icon(Icons.sms_outlined),
                  label: const Text('Simulate opening Messages'),
                )
              else if (widget.contacts.isEmpty) ...[
                const Text(
                  'Select at least one trusted contact to prepare an SMS.',
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.manageContacts();
                  },
                  child: const Text('Manage trusted contacts'),
                ),
              ] else
                for (final contact in widget.contacts)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: FilledButton.icon(
                      onPressed: _opening
                          ? null
                          : () => _open(phone: contact.phone, sms: true),
                      icon: const Icon(Icons.sms_outlined),
                      label: Text('Text ${contact.name}'),
                    ),
                  ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _opening ? null : () => _open(sms: false),
                icon: const Icon(Icons.phone_outlined),
                label: Text(
                  widget.testMode
                      ? 'Simulate opening dialer'
                      : 'Open phone dialer',
                ),
              ),
              if (!widget.testMode)
                for (final contact in widget.contacts)
                  TextButton(
                    onPressed: _opening
                        ? null
                        : () => _open(phone: contact.phone, sms: false),
                    child: Text('Dial ${contact.name}'),
                  ),
              if (_status != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(liveRegion: true, child: Text(_status!)),
                ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _opening ? null : _cancel,
                child: const Text('Close SOS'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
