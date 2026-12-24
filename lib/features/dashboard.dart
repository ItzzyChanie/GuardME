import 'dart:async';
import 'guardian.dart';
import '../services/history.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../ui.dart';
import '../services/safety_location.dart' show profileD3;

part 'history_view.dart';

class Dashboard extends StatelessWidget {
  const Dashboard({
    super.key,
    required this.activate,
    required this.authorized,
    required this.testMode,
    required this.setMode,
    required this.contacts,
    required this.count,
    required this.tips,
  });
  final VoidCallback activate, contacts, tips;
  final bool authorized, testMode;
  final ValueChanged<bool>? setMode;
  final int count;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panel([const GuardianPanel()], padding: 22, radius: 24),
        const SizedBox(height: 40),
        Center(
          child: Container(
            width: 192,
            height: 192,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: red.withValues(alpha: .15),
                  blurRadius: 32,
                  spreadRadius: 5,
                ),
              ],
            ),
            child: FilledButton(
              onPressed: activate,
              style: FilledButton.styleFrom(
                backgroundColor: red,
                shape: const CircleBorder(),
                padding: EdgeInsets.zero,
              ),
              child: const Text(
                'SOS',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            testMode
                ? 'SOS simulation · Uses location if allowed. No SMS sent.'
                : authorized && count == 0
                ? 'Select a trusted contact to receive SOS messages.'
                : authorized
                ? kDebugMode
                      ? profileD3
                            ? 'SOS sends real Profile D3 test SMS. 3-second countdown. Simulated timeout, real saved coordinates only.'
                            : 'SOS sends real Profile D test SMS after 3 seconds. Includes coordinates if available.'
                      : 'SOS sends real SMS after 3 seconds with location if available.'
                : 'Automatic Emergency SMS is disabled.',
            style: labelStyle,
            textAlign: TextAlign.center,
          ),
        ),
        TextButton(
          onPressed: contacts,
          child: Text(
            count == 0
                ? 'No SOS contacts selected. Tap to set up.'
                : '$count trusted ${count == 1 ? "contact" : "contacts"} selected.',
          ),
        ),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: History.instance,
          builder: (context, _) {
            final history = History.instance;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                section('Safety Analytics', action: badge('Limited')),
                const SizedBox(height: 16),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in [
                        (
                          Icons.check_circle_outline,
                          green,
                          '—',
                          'Safe Arrivals',
                          'Safe arrivals are not tracked yet.',
                        ),
                        (
                          Icons.send_outlined,
                          violet,
                          history.available ? history.sent.toString() : '—',
                          'Alerts Sent',
                          'Production alerts with at least one successful SMS send. Delivery is tracked separately.',
                        ),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Tooltip(
                              message: item.$5,
                              child: panel([
                                Icon(item.$1, color: item.$2, size: 19),
                                const SizedBox(height: 5),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    item.$3,
                                    style: titleStyle,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                Text(
                                  item.$4,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    height: 1.5,
                                    color: muted,
                                  ),
                                ),
                              ], padding: 12),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                section(
                  'Recent Alerts',
                  action: TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const EmergencyHistoryPage(),
                      ),
                    ),
                    child: const Text('View All'),
                  ),
                ),
                if (!history.available || history.events.isEmpty)
                  _empty(history)
                else
                  for (final event in history.events.take(2))
                    _alert(context, event),
              ],
            );
          },
        ),
        const SizedBox(height: 28),
        InkWell(
          onTap: tips,
          child: panel(
            [
              const Row(
                children: [
                  Icon(Icons.lightbulb_outline, color: Colors.white),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'SAFETY TIP OF THE DAY',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const DailyTip(),
            ],
            color: violet,
            padding: 20,
          ),
        ),
        const SizedBox(height: 20),
        SwitchListTile(
          value: testMode,
          onChanged: setMode,
          title: const Text('Test mode'),
          subtitle: const Text(
            kDebugMode
                ? profileD3
                      ? 'D3 only. Off allows one real saved-location test after a simulated timeout.'
                      : 'Off enables one Profile D attempt. Test mode returns after submission. Live alerts are at least 30 seconds apart.'
                : 'Simulate SOS and contact calls. Live alerts are at least 30 seconds apart.',
          ),
          secondary: const Icon(Icons.science_outlined),
        ),
      ],
    ),
  );
}

const dailyTips = [
  'Check that your trusted contacts still use the numbers you saved.',
  'Agree on a check-in time with someone you trust before a long trip.',
  'Carry a paper copy of important numbers in case your phone runs out of power.',
  'Choose a meeting place in case your group gets separated.',
  'Charge your phone before leaving for an unfamiliar destination.',
  'Review the route and its last turn before you leave.',
  'Keep your home address out of public travel posts.',
  'Tell a trusted contact if your travel plans change.',
  'Check the last departure time before planning your ride home.',
  'Save your destination address somewhere you can open offline.',
  'Review which contacts you have selected for SOS.',
  'Pick a backup way home in case your usual ride is unavailable.',
  'Check the weather before heading out for the day.',
  'Write down the name of your stop before boarding a new route.',
  'Pack a charging cable for longer trips.',
  'Agree on a backup meeting spot if your first choice is closed.',
  'Share your itinerary privately with someone you trust.',
  'Check the opening hours of places you plan to visit.',
  'Keep your travel documents somewhere you can reach easily.',
  'Check your mobile signal before relying on online directions.',
  'Review your location permissions before a trip.',
  'Choose a clear landmark when arranging a pickup.',
  'Keep a copy of your booking details available offline.',
  'Let your travel companion know how to reach your trusted contact.',
  'Check for service changes before taking public transport.',
  'Compare the map pin with the address before starting a route.',
  'Make a plan for staying in touch if mobile data is unavailable.',
  'Check your power bank before packing it.',
  'Plan where to meet if your group takes different routes.',
  'Review your emergency contact list after changing phones.',
  'Let someone you trust know when you reach your destination.',
];

String tipForDate(DateTime local) {
  // Count calendar dates, independent of midnight offsets or daylight saving.
  final date = DateTime.utc(local.year, local.month, local.day);
  return dailyTips[date.difference(DateTime.utc(2026)).inDays %
      dailyTips.length];
}

class DailyTip extends StatefulWidget {
  const DailyTip({super.key, this.clock = DateTime.now});
  final DateTime Function() clock;
  @override
  State<DailyTip> createState() => _DailyTipState();
}

class _DailyTipState extends State<DailyTip> with WidgetsBindingObserver {
  Timer? timer;
  late String tip;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    schedule();
  }

  void schedule() {
    timer?.cancel();
    final now = widget.clock();
    tip = tipForDate(now);
    final next = DateTime(now.year, now.month, now.day + 1);
    timer = Timer(next.difference(now), () => setState(schedule));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(schedule);
    } else if (state == AppLifecycleState.paused) {
      timer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Text(tip, style: titleStyle.copyWith(color: Colors.white));
}
