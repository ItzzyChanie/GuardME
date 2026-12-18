import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../ui.dart';
import '../services/safety_location.dart' show profileD3;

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
    required this.alternate,
  });
  final VoidCallback activate, contacts, tips;
  final bool authorized, testMode, alternate;
  final ValueChanged<bool>? setMode;
  final int count;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panel(
          [
            section(
              'AI Guardian Status',
              action: badge('Inactive', color: muted),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in [
                  (Icons.shield_outlined, 'Background Protection'),
                  (Icons.mic_none, 'Voice Detection'),
                  (Icons.sensors, 'Motion Detection'),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: panel(
                        [
                          Icon(item.$1, color: blue),
                          const SizedBox(height: 4),
                          Text(
                            '${item.$2}\nOff',
                            textAlign: TextAlign.center,
                            style: bodyStyle,
                          ),
                        ],
                        padding: 7,
                        color: soft,
                        radius: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          padding: 22,
          radius: 24,
        ),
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
        section('Safety Analytics', action: badge('Preview')),
        const SizedBox(height: 16),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in [
                (Icons.report_outlined, red, '8', 'Danger Reported'),
                (Icons.check_circle_outline, green, '24', 'Safe Arrivals'),
                (Icons.send_outlined, violet, '3', 'Alerts Sent'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: panel([
                      Icon(item.$1, color: item.$2, size: 19),
                      const SizedBox(height: 5),
                      Text(
                        item.$3,
                        style: titleStyle,
                        textAlign: TextAlign.center,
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
            ],
          ),
        ),
        const SizedBox(height: 32),
        section(
          'Recent Alerts',
          action: TextButton(
            onPressed: () => preview(context, 'Alerts'),
            child: const Text('View All'),
          ),
        ),
        for (final alert in [
          (
            Icons.warning_amber,
            red,
            'Suspicious Activity Nearby',
            '2 hours ago • Broadway St.',
          ),
          (Icons.info_outline, blue, 'Safe Arrival: Mom', '4 hours ago • Home'),
        ])
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: panel([
              Row(
                children: [
                  tileIcon(alert.$1, color: alert.$2, radius: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(alert.$3, style: labelStyle),
                        Text('Sample · ${alert.$4}', style: bodyStyle),
                      ],
                    ),
                  ),
                ],
              ),
            ]),
          ),
        const SizedBox(height: 28),
        section('Nearby Emergency Establishments'),
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final place in [
                ('police', 'Downtown Police Station', '0.4'),
                ('hospital', 'St. Jude Medical Center', '1.2'),
              ])
                Container(
                  width: 280,
                  margin: const EdgeInsets.only(right: 16),
                  child: panel([
                    photo(place.$1, height: 100),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: Text(place.$2, style: labelStyle)),
                        badge('Sample', color: green),
                      ],
                    ),
                    Text('${place.$3} miles away', style: bodyStyle),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: () => preview(context, 'Navigation'),
                      icon: const Icon(Icons.navigation_outlined, size: 18),
                      label: const Text('Navigate'),
                    ),
                  ], padding: 12),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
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
              Text(
                alternate
                    ? 'Always share your live location with a trusted contact when walking alone at night.'
                    : 'If you feel followed, head towards a well-lit public place.',
                style: titleStyle.copyWith(color: Colors.white),
              ),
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
