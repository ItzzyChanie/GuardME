import 'package:flutter/material.dart';
import '../ui.dart';

class Guides extends StatefulWidget {
  const Guides({super.key, required this.contacts});
  final VoidCallback contacts;
  @override
  State<Guides> createState() => _GuidesState();
}

class _GuidesState extends State<Guides> {
  String query = '';
  static const featured = [
    (
      'Emergency',
      'Typhoon Readiness',
      'Essential steps to take before, during, and after a storm in PH.',
      Icons.cyclone,
      blue,
    ),
    (
      'Safe Commute',
      'Jeepney & MRT Safety',
      'How to stay secure during your daily Metro Manila commute.',
      Icons.directions_bus,
      green,
    ),
  ];
  static const groups = {
    'Personal Safety': [
      (
        Icons.visibility,
        'Stay aware of surroundings',
        'Avoid using phones in crowded streets.',
      ),
      (
        Icons.location_on,
        'Share Live Location',
        'Keep trusted contacts updated on your trip.',
      ),
    ],
    'Digital Security': [
      (
        Icons.shield_outlined,
        'Avoid GCash Scams',
        'Never share your MPIN or OTP with anyone.',
      ),
      (
        Icons.password,
        'Secure Social Media',
        'Enable 2FA on Facebook and TikTok accounts.',
      ),
    ],
    'Travel Safety': [
      (
        Icons.travel_explore,
        'Solo Traveler Tips',
        'Navigating unfamiliar provinces safely.',
      ),
    ],
  };
  bool matches(String value) => value.toLowerCase().contains(query);
  @override
  Widget build(BuildContext context) => ListView(
    padding: gutter,
    children: [
      const Text('Safety Guides', style: heading),
      const SizedBox(height: 8),
      const Text(
        'Actionable advice to keep you and your loved ones safe in the Philippines.',
        style: bodyStyle,
      ),
      const SizedBox(height: 24),
      searchBox(
        'Search safety tips…',
        (v) => setState(() => query = v.trim().toLowerCase()),
      ),
      for (final item in featured)
        if (matches('${item.$1} ${item.$2} ${item.$3}'))
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: panel([
              Align(
                alignment: Alignment.centerLeft,
                child: badge(item.$1, color: item.$5 == blue ? red : green),
              ),
              const SizedBox(height: 16),
              Text(item.$2, style: titleStyle),
              const SizedBox(height: 6),
              Text(item.$3, style: bodyStyle),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Icon(item.$4, size: 46, color: item.$5.withValues(alpha: .2)),
                  FilledButton(
                    onPressed: () => preview(context, item.$2),
                    style: FilledButton.styleFrom(backgroundColor: item.$5),
                    child: const Text('Read Guide'),
                  ),
                ],
              ),
            ], padding: 22),
          ),
      for (final group in groups.entries)
        if (group.value.any(
          (item) => matches('${group.key} ${item.$2} ${item.$3}'),
        )) ...[
          const SizedBox(height: 28),
          Row(
            spacing: 8,
            children: [
              Expanded(child: Text(group.key.toUpperCase(), style: labelStyle)),
              TextButton(
                onPressed: () => preview(context, group.key),
                child: const Text('View All'),
              ),
            ],
          ),
          for (final item in group.value)
            if (matches('${group.key} ${item.$2} ${item.$3}'))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 8,
                ),
                leading: tileIcon(
                  item.$1,
                  color: group.key == 'Travel Safety'
                      ? green
                      : group.key == 'Digital Security'
                      ? violet
                      : blue,
                ),
                title: Text(item.$2, style: labelStyle),
                subtitle: Text(item.$3, style: bodyStyle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => preview(context, item.$2),
              ),
        ],
      const SizedBox(height: 24),
      panel([
        Row(
          children: [
            const Icon(Icons.contact_emergency_outlined, color: Colors.white),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Local Emergency\nHotlines: 911, PNP, BFP',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            FilledButton.tonal(
              onPressed: widget.contacts,
              child: const Text('Call Now'),
            ),
          ],
        ),
      ], color: blue),
    ],
  );
}
