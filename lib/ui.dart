import 'package:flutter/material.dart';

const blue = Color(0xff004ac5);
const violet = Color(0xff8747f6);
const green = Color(0xff006229);
const red = Color(0xffba1a1a);
const ink = Color(0xff191c1e);
const muted = Color(0xff434655);
const soft = Color(0xfff2f4f6);
const heading = TextStyle(
  fontSize: 28,
  fontWeight: FontWeight.w700,
  height: 1.28,
);
const titleStyle = TextStyle(
  fontSize: 20,
  fontWeight: FontWeight.w600,
  height: 1.4,
);
const bodyStyle = TextStyle(fontSize: 14, height: 1.45);
const labelStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
const gutter = EdgeInsets.fromLTRB(16, 24, 16, 32);

Widget panel(
  List<Widget> children, {
  double padding = 16,
  Color color = Colors.white,
  double radius = 20,
}) => Builder(
  builder: (context) {
    final night = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: night && color == Colors.white
            ? const Color(0xff1d2535)
            : night && color == soft
            ? const Color(0xff30394a)
            : color,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0b2563eb),
            offset: Offset(0, 4),
            blurRadius: 12,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  },
);

Color accent(BuildContext context, Color color) {
  if (Theme.of(context).brightness != Brightness.dark) return color;
  return Color.lerp(color, Colors.white, .58)!;
}

Widget badge(String text, {Color color = blue, Color? background}) => Builder(
  builder: (context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: background ?? color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(40),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: accent(context, color),
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    ),
  ),
);

Widget tileIcon(IconData icon, {Color color = blue, double radius = 14}) =>
    Builder(
      builder: (context) => Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(icon, color: accent(context, color)),
      ),
    );

Widget section(String text, {Widget? action}) => LayoutBuilder(
  builder: (context, box) {
    final title = Text(text, style: titleStyle);
    if (box.maxWidth < MediaQuery.textScalerOf(context).scale(265)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [title, ?action],
      );
    }
    return Row(
      spacing: 10,
      children: [
        Expanded(child: title),
        ?action,
      ],
    );
  },
);

Widget searchBox(
  String hint,
  ValueChanged<String> onChanged, {
  Widget? trailing,
}) => Builder(
  builder: (context) => TextField(
    onChanged: onChanged,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(Icons.search),
      suffixIcon: trailing,
      filled: true,
      fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
  ),
);

Future<void> openPage(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

class GuardNavigation extends StatelessWidget {
  const GuardNavigation({super.key, required this.index, required this.select});
  final int index;
  final ValueChanged<int> select;
  static const items = [
    ('Home', Icons.home_outlined, Icons.home),
    ('Map', Icons.map_outlined, Icons.map),
    ('Contacts', Icons.people_outline, Icons.people),
    ('Tips', Icons.lightbulb_outline, Icons.lightbulb),
    ('More', Icons.more_horiz, Icons.more_horiz),
  ];
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).cardTheme.color,
    elevation: 8,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: Row(
          children: [
            for (final (i, item) in items.indexed)
              Expanded(
                child: Semantics(
                  selected: index == i,
                  button: true,
                  child: InkWell(
                    onTap: () => select(i),
                    borderRadius: BorderRadius.circular(28),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOut,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(
                        vertical: 7,
                        horizontal: 3,
                      ),
                      decoration: BoxDecoration(
                        color: index == i ? blue : null,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            index == i ? item.$3 : item.$2,
                            color: index == i
                                ? Colors.white
                                : Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                            size: 23,
                          ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              item.$1,
                              maxLines: 1,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: index == i
                                    ? Colors.white
                                    : Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Widget settingSwitch(
  IconData icon,
  String name,
  String detail,
  Color color,
  bool value,
  ValueChanged<bool>? onChanged,
) => SwitchListTile(
  contentPadding: EdgeInsets.zero,
  secondary: tileIcon(icon, color: color),
  title: Text(name, style: labelStyle),
  subtitle: Text(detail, style: bodyStyle),
  value: value,
  onChanged: onChanged,
);

const showEngineeringChecks = bool.fromEnvironment('GUARDME_DIAGNOSTICS');
