import 'package:flutter/material.dart';
import '../ui.dart';

class MapPreview extends StatelessWidget {
  const MapPreview({super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Stack(
          children: [
            Positioned.fill(child: photo('map', radius: 0)),
            Positioned.fill(
              child: ColoredBox(color: Colors.white.withValues(alpha: .32)),
            ),
            const Positioned.fill(child: CustomPaint(painter: _RouteLine())),
            const Positioned.fill(
              child: Align(
                alignment: Alignment(-.1, -.36),
                child: CircleAvatar(radius: 18, backgroundColor: blue),
              ),
            ),
            for (final marker in [
              (Alignment(.22, -.1), Icons.local_hospital, blue),
              (Alignment(-.55, .25), Icons.warning, red),
              (Alignment(.55, .05), Icons.report, red),
            ])
              Positioned.fill(
                child: Align(
                  alignment: marker.$1,
                  child: CircleAvatar(
                    radius: 18,
                    backgroundColor: marker.$3,
                    child: Icon(marker.$2, color: Colors.white, size: 18),
                  ),
                ),
              ),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    panel(
                      [
                        ListTile(
                          leading: const Icon(Icons.search),
                          title: const Text(
                            'Search destination…',
                            style: bodyStyle,
                          ),
                          trailing: const Icon(Icons.mic_none),
                          onTap: () => preview(context, 'Destination search'),
                        ),
                      ],
                      padding: 2,
                      radius: 14,
                    ),
                    const SizedBox(height: 195),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        FilledButton.icon(
                          onPressed: () =>
                              openPage(context, const ReportPreview()),
                          style: FilledButton.styleFrom(backgroundColor: red),
                          icon: const Icon(Icons.warning_amber),
                          label: const Text('Report Danger'),
                        ),
                        const SizedBox(height: 30),
                        panel([
                          const Text(
                            'CURRENT AREA SAFETY · SAMPLE MAP',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          section(
                            'Safe Environment',
                            action: badge('8.4', color: green),
                          ),
                          const SizedBox(height: 12),
                          const LinearProgressIndicator(
                            value: .84,
                            color: green,
                          ),
                          const Divider(height: 32),
                          Row(
                            children: [
                              tileIcon(Icons.local_police_outlined),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'NEAREST SAFETY\n450m • QC Police',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                              Flexible(
                                child: FilledButton(
                                  onPressed: () =>
                                      preview(context, 'Safe routes'),
                                  child: const Text(
                                    'Go to Safe Point',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ], padding: 16),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RouteLine extends CustomPainter {
  const _RouteLine();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(.36 * w, .7 * h)
      ..cubicTo(.46 * w, .57 * h, .6 * w, .55 * h, .6 * w, .45 * h);
    final paint = Paint()
      ..color = green
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    for (final metric in path.computeMetrics()) {
      for (double start = 0; start < metric.length; start += 16) {
        canvas.drawPath(metric.extractPath(start, start + 7), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_RouteLine oldDelegate) => false;
}

class ReportPreview extends StatefulWidget {
  const ReportPreview({super.key});
  @override
  State<ReportPreview> createState() => _ReportPreviewState();
}

class _ReportPreviewState extends State<ReportPreview> {
  String category = 'Harassment';
  double severity = 1;
  bool anonymous = false;
  bool evidence = true;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'Report Danger',
        style: TextStyle(color: blue, fontWeight: FontWeight.bold),
      ),
      actions: [
        photo('profile', size: 38, radius: 30),
        const SizedBox(width: 16),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
        children: [
          panel([
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning, color: red),
                SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Safety First\nIf you are in immediate danger, please contact emergency services directly before filing this report.',
                    style: TextStyle(color: Color(0xff820f12)),
                  ),
                ),
              ],
            ),
          ], color: const Color(0xffffdad6)),
          const SizedBox(height: 24),
          panel([
            const Text('Location of Incident', style: labelStyle),
            const SizedBox(height: 8),
            Stack(
              alignment: Alignment.center,
              children: [
                photo('incident', height: 160),
                const Icon(Icons.location_pin, color: red, size: 42),
                Positioned(
                  right: 10,
                  bottom: 8,
                  child: FilledButton.tonalIcon(
                    onPressed: () => preview(context, 'Recenter'),
                    icon: const Icon(Icons.my_location),
                    label: const Text('Recenter'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            panel(
              [
                const Text(
                  'Rizal Avenue, Santa Cruz, Manila, Philippines',
                  style: bodyStyle,
                ),
              ],
              padding: 12,
              color: soft,
            ),
          ]),
          const SizedBox(height: 24),
          const Text('Type of Danger', style: labelStyle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final name in [
                'Suspicious Activity',
                'Harassment',
                'Poor Lighting',
                'Theft/Robbery',
                'Vandalism',
                'Other',
              ])
                ChoiceChip(
                  label: Text(name),
                  showCheckmark: false,
                  selected: category == name,
                  selectedColor: blue,
                  labelStyle: TextStyle(
                    color: category == name ? Colors.white : ink,
                  ),
                  shape: const StadiumBorder(),
                  onSelected: (_) => setState(() => category = name),
                ),
            ],
          ),
          const SizedBox(height: 20),
          panel([
            Row(
              children: [
                const Expanded(
                  child: Text('Severity Level', style: labelStyle),
                ),
                badge(
                  ['LOW', 'MEDIUM', 'HIGH'][severity.round()],
                  color: violet,
                ),
              ],
            ),
            Slider(
              value: severity,
              max: 2,
              divisions: 2,
              activeColor: red,
              onChanged: (v) => setState(() => severity = v),
            ),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [Text('Low'), Text('Medium'), Text('High')],
            ),
          ], padding: 20),
          const SizedBox(height: 24),
          const Text('Detailed Description', style: labelStyle),
          const SizedBox(height: 12),
          panel([
            const TextField(
              maxLines: 4,
              decoration: InputDecoration.collapsed(
                hintText: 'Describe what you see…',
              ),
            ),
          ]),
          const SizedBox(height: 24),
          const Text('Visual Evidence (Optional)', style: labelStyle),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 160,
                  child: OutlinedButton(
                    onPressed: () => preview(context, 'Photo capture'),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo_outlined),
                        Text('Take Photo'),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              if (evidence)
                Expanded(
                  child: Stack(
                    children: [
                      photo('evidence', height: 160),
                      Positioned(
                        right: 0,
                        child: IconButton.filled(
                          onPressed: () => setState(() => evidence = false),
                          icon: const Icon(Icons.close),
                          style: IconButton.styleFrom(backgroundColor: red),
                        ),
                      ),
                    ],
                  ),
                )
              else
                const Spacer(),
            ],
          ),
          const SizedBox(height: 16),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(
              'Report anonymously to the GuardME community.',
              style: bodyStyle,
            ),
            value: anonymous,
            onChanged: (v) => setState(() => anonymous = v!),
          ),
          FilledButton.icon(
            onPressed: () => preview(context, 'Report submission'),
            label: const Text('Submit Report'),
            icon: const Icon(Icons.send_outlined),
          ),
          const Text(
            'Preview only · Reports stay on this screen.',
            textAlign: TextAlign.center,
            style: bodyStyle,
          ),
        ],
      ),
    ),
  );
}
