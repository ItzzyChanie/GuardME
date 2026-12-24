import 'dart:async';
import 'package:flutter/material.dart';
import '../services/facilities.dart';
import '../services/route_model.dart';
import '../ui.dart';
import 'nearby.dart';

/// The parent reserves space for search, attribution and the app tabs.
/// The unused area of the stack remains interactive for map gestures.
class EnvironmentSheet extends StatefulWidget {
  const EnvironmentSheet({
    super.key,
    required this.initialHeight,
    required this.builder,
  });
  final double initialHeight;
  final Widget Function(VoidCallback toggle, VoidCallback expand) builder;

  @override
  State<EnvironmentSheet> createState() => _EnvironmentSheetState();
}

class _EnvironmentSheetState extends State<EnvironmentSheet> {
  final extent = DraggableScrollableController();

  @override
  void dispose() {
    extent.dispose();
    super.dispose();
  }

  void move(double size) {
    if (!extent.isAttached) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      extent.jumpTo(size);
    } else {
      extent.animateTo(
        size,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Leave 8 px beneath the meter, within the 10 px gap before travel modes.
      final textHeight = MediaQuery.textScalerOf(context).scale(14);
      final compactHeight =
          98 +
          (textHeight - 14).clamp(0, 24) * 2 +
          (box.maxWidth < 320 ? 18 : 0);
      final min = (compactHeight / box.maxHeight).clamp(.08, .55);
      final initial = (widget.initialHeight / box.maxHeight).clamp(
        min + .05,
        .95,
      );
      void toggle() {
        if (!extent.isAttached) return;
        move(
          extent.size > initial + .02
              ? min
              : extent.size < initial - .02
              ? initial
              : 1,
        );
      }

      return DraggableScrollableSheet(
        controller: extent,
        minChildSize: min,
        initialChildSize: initial,
        snap: true,
        snapSizes: [initial],
        shouldCloseOnMinExtent: false,
        builder: (context, scroll) => Material(
          key: const ValueKey('environment-panel'),
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          elevation: 7,
          shadowColor: const Color(0x55243255),
          child: Column(
            children: [
              GestureDetector(
                key: const ValueKey('environment-handle'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (scroll.hasClients && scroll.offset > 0) scroll.jumpTo(0);
                  toggle();
                },
                onVerticalDragUpdate: (event) {
                  if (!extent.isAttached) return;
                  if (scroll.hasClients && scroll.offset > 0) scroll.jumpTo(0);
                  extent.jumpTo(
                    (extent.size - event.delta.dy / box.maxHeight).clamp(
                      min,
                      1,
                    ),
                  );
                },
                onVerticalDragEnd: (event) {
                  if (!extent.isAttached) return;
                  final size = extent.size;
                  final speed = event.primaryVelocity ?? 0;
                  if (speed.abs() > 350) {
                    move(speed < 0 ? 1 : min);
                  } else {
                    move(
                      size < (min + initial) / 2
                          ? min
                          : size > (1 + initial) / 2
                          ? 1
                          : initial,
                    );
                  }
                },
                child: SizedBox(
                  height: 24,
                  width: double.infinity,
                  child: Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xffbdc6d6),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  physics: const ClampingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                  child: widget.builder(toggle, () => move(1)),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Never treat an old page or public-place result as available assistance.
class AssistanceShortcut extends StatefulWidget {
  const AssistanceShortcut({
    super.key,
    required this.sample,
    required this.browse,
    required this.open,
  });
  final PlaceSample? sample;
  final VoidCallback browse;
  final void Function(PlaceSample, Facility) open;
  @override
  State<AssistanceShortcut> createState() => _AssistanceShortcutState();
}

class _AssistanceShortcutState extends State<AssistanceShortcut> {
  Timer? expiry;
  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void didUpdateWidget(AssistanceShortcut oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sample != oldWidget.sample) schedule();
  }

  void schedule() {
    expiry?.cancel();
    final page = widget.sample;
    final now = DateTime.now();
    if (page == null || page.stale(now)) return;
    expiry = Timer(page.acquired.add(PlaceSample.lifetime).difference(now), () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.sample;
    if (page == null ||
        page.group != PlaceGroup.assistance ||
        page.stale(DateTime.now()) ||
        page.items.isEmpty) {
      return OutlinedButton.icon(
        onPressed: widget.browse,
        icon: const Icon(Icons.local_hospital_outlined),
        label: const Text('Nearby facilities'),
      );
    }
    double distance(Facility f) => meters(page.center, f.point);
    final nearest = page.items.reduce(
      (a, b) => distance(a) <= distance(b) ? a : b,
    );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: tileIcon(placeIcon(nearest.kind)),
      title: Text(
        nearest.label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: labelStyle,
      ),
      subtitle: Text(
        '${distance(nearest).round()} m straight-line from search center',
        style: bodyStyle,
      ),
      trailing: const Icon(Icons.chevron_right, color: blue),
      onTap: () {
        if (page.stale(DateTime.now())) {
          widget.browse();
        } else {
          widget.open(page, nearest);
        }
      },
    );
  }
}
