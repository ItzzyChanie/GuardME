import 'dart:async';
import 'guardian.dart';
import 'arrivals_page.dart';
import '../services/arrivals.dart';
import '../services/history.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../ui.dart';
import '../services/safety_location.dart' show profileD3;

part 'history_view.dart';

Widget _metric(
  BuildContext context,
  IconData icon,
  Color color,
  String value,
  String label,
) => panel([
  Icon(icon, color: accent(context, color), size: 19),
  const SizedBox(height: 5),
  FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(value, style: titleStyle, textAlign: TextAlign.center),
  ),
  Text(
    label,
    textAlign: TextAlign.center,
    style: TextStyle(fontSize: 13, height: 1.5, color: accent(context, muted)),
  ),
], padding: 12);

class Dashboard extends StatelessWidget {
  const Dashboard({
    super.key,
    required this.activate,
    required this.authorized,
    required this.testMode,
    required this.setMode,
    required this.contacts,
    required this.count,
    this.countdownSeconds = 3,
    required this.tips,
  });
  final VoidCallback activate, contacts, tips;
  final bool authorized, testMode;
  final ValueChanged<bool>? setMode;
  final int count, countdownSeconds;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panel([const GuardianPanel()], padding: 14, radius: 22),
        const SizedBox(height: 24),
        Center(child: _SosButton(activate)),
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
                            ? 'SOS sends real Profile D3 test SMS. $countdownSeconds-second countdown. Simulated timeout, real saved coordinates only.'
                            : 'SOS sends real Profile D test SMS after $countdownSeconds seconds. Includes coordinates if available.'
                      : 'SOS sends real SMS after $countdownSeconds seconds with location if available.'
                : 'Automatic Emergency SMS is disabled.',
            style: labelStyle,
            textAlign: TextAlign.center,
          ),
        ),
        Text(
          'Offline SOS uses standard SMS (requires ≥ ₱1.00 load or text promo).',
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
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
          listenable: Listenable.merge([History.instance, ArrivalLog.shared]),
          builder: (context, _) {
            final history = History.instance;
            final arrivals = ArrivalLog.shared;
            void showArrivals() =>
                openPage(context, ArrivalsPage(log: arrivals));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                section(
                  'Safety Analytics',
                  action: TextButton.icon(
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Check in'),
                    onPressed: showArrivals,
                  ),
                ),
                const SizedBox(height: 16),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Semantics(
                          button: true,
                          child: InkWell(
                            onTap: showArrivals,
                            borderRadius: BorderRadius.circular(20),
                            child: _metric(
                              context,
                              Icons.check_circle_outline,
                              green,
                              arrivals.entries?.length.toString() ?? '\u2014',
                              'Safe Arrivals',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Tooltip(
                          message:
                              'One per saved real alert with a confirmed SMS send. Deleting history changes this count.',
                          child: _metric(
                            context,
                            Icons.send_outlined,
                            violet,
                            history.available
                                ? history.sent.toString()
                                : '\u2014',
                            'Alerts Sent',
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
  'When thunder starts, get indoors. Wait 30 minutes after the last thunder before going out.',
  'Identify a sturdy table where you could shelter during an earthquake.',
  'At the beach, check where the nearest uphill evacuation route begins.',
  'Agree on a place outside your home to meet after a fire.',
  'Confusion after exposure to extreme heat is an emergency. Call 911 and start cooling.',
  'Wash animal bites with soap and running water for at least 15 minutes and seek urgent medical care.',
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

class _SosButton extends StatefulWidget {
  const _SosButton(this.activate);
  final VoidCallback activate;
  @override
  State<_SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<_SosButton> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final size = (MediaQuery.sizeOf(context).height * .32).clamp(214.0, 270.0);
    return Listener(
      onPointerDown: (_) => setState(() => pressed = true),
      onPointerUp: (_) => setState(() => pressed = false),
      onPointerCancel: (_) => setState(() => pressed = false),
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xff920b1a),
            border: Border.all(color: const Color(0xffffd5d5), width: 5),
            boxShadow: const [
              BoxShadow(
                color: Color(0x44ba1a1a),
                offset: Offset(0, 10),
                blurRadius: 18,
              ),
            ],
          ),
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 85),
            padding: EdgeInsets.fromLTRB(
              7,
              pressed ? 12 : 6,
              7,
              pressed ? 9 : 15,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xffff7777), width: 2),
                gradient: const RadialGradient(
                  center: Alignment(-.3, -.64),
                  radius: .92,
                  colors: [
                    Color(0xffff5555),
                    Color(0xffdc1825),
                    Color(0xffb6081c),
                  ],
                  stops: [0, .58, 1],
                ),
              ),
              child: FilledButton(
                onPressed: widget.activate,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: Colors.white,
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(18),
                ),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'SOS',
                    style: TextStyle(
                      fontSize: 48,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w800,
                      shadows: [
                        Shadow(
                          color: Color(0x77000000),
                          offset: Offset(0, 3),
                          blurRadius: 3,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
