part of 'dashboard.dart';

Widget _empty(History h) => _card((
  Icons.info_outline,
  blue,
  h.loading
      ? 'Loading history…'
      : h.available
      ? 'No emergency alerts yet'
      : 'History unavailable',
  h.available
      ? 'New SOS events will appear here.'
      : 'Waiting for local history.',
));

Widget _alert(BuildContext context, EmergencyEvent e) {
  final warning = !e.test && e.status != 'Cancelled';
  return GestureDetector(
    onTap: () => _details(context, e.id),
    child: _card((
      warning ? Icons.warning_amber : Icons.info_outline,
      warning ? red : blue,
      '${e.test ? "Test · " : ""}${e.method} SOS',
      '${e.status} · ${e.created.toString().split(".").first}',
    )),
  );
}

Widget _card((IconData, Color, String, String) alert) => Padding(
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
              Text(alert.$4, style: bodyStyle),
            ],
          ),
        ),
      ],
    ),
  ]),
);

Future<void> _delete(BuildContext context, String? id) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(id == null ? 'Clear history?' : 'Delete this event?'),
      content: const Text(
        'This permanently removes the selected emergency history. Contacts and settings will stay unchanged.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete', style: TextStyle(color: red)),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await History.instance.delete(id);
    if (id != null && context.mounted) Navigator.pop(context);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete history.')),
      );
    }
  }
}

void _details(BuildContext context, String id) {
  final history = History.instance;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => ListenableBuilder(
      listenable: history,
      builder: (context, _) {
        final e = history.find(id);
        if (e == null) return const SizedBox.shrink();
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          children: [
            Text('${e.method} SOS', style: titleStyle),
            const SizedBox(height: 4),
            Text(e.created.toString().split('.').first, style: bodyStyle),
            const SizedBox(height: 16),
            Text(e.test ? 'Test Mode' : 'Production', style: labelStyle),
            const SizedBox(height: 4),
            Text(e.status, style: titleStyle),
            const SizedBox(height: 12),
            Text(
              'Countdown · ${e.data["countdownComplete"]
                  ? "Completed"
                  : e.status == "Countdown"
                  ? "Active"
                  : "Incomplete"}',
            ),
            const SizedBox(height: 6),
            Text('Location · ${e.data["location"]}'),
            const Divider(height: 28),
            Text(
              'SMS · ${e.sent} sent · ${e.delivered} confirmed delivered',
              style: labelStyle,
            ),
            const SizedBox(height: 6),
            if (e.recipients.isEmpty) const Text('No recorded submission'),
            for (final (index, row) in e.recipients.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Recipient ${index + 1} · ${row.describe(e.active)}',
                  style: bodyStyle,
                ),
              ),
            TextButton.icon(
              onPressed: () => _delete(ctx, id),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete event'),
            ),
          ],
        );
      },
    ),
  );
}

class EmergencyHistoryPage extends StatefulWidget {
  const EmergencyHistoryPage({super.key});
  @override
  State<EmergencyHistoryPage> createState() => _EmergencyHistoryPageState();
}

class _EmergencyHistoryPageState extends State<EmergencyHistoryPage> {
  String? method;
  DateTime? day;
  @override
  Widget build(BuildContext context) {
    final history = History.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Emergency history'),
        actions: [
          IconButton(
            tooltip: 'Clear history',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(context, null),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: history,
          builder: (context, _) {
            final events = history.events
                .where(
                  (e) =>
                      (method == null || method == e.method) &&
                      (day == null || DateUtils.isSameDay(day, e.created)),
                )
                .toList();
            return ListView.builder(
              padding: gutter,
              itemCount:
                  1 +
                  (events.isEmpty || !history.available ? 1 : events.length),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      PopupMenuButton<String>(
                        onSelected: (v) =>
                            setState(() => method = v.isEmpty ? null : v),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: '',
                            child: Text('All methods'),
                          ),
                          for (final m in EmergencyEvent.methods.values)
                            PopupMenuItem(value: m, child: Text(m)),
                        ],
                        child: Chip(
                          avatar: const Icon(Icons.filter_list),
                          label: Text(method ?? 'All methods'),
                        ),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.calendar_today_outlined),
                        label: Text(
                          day == null
                              ? 'Any date'
                              : day.toString().split(' ').first,
                        ),
                        onPressed: () async {
                          final date = await showDatePicker(
                            context: context,
                            initialDate: day ?? DateTime.now(),
                            firstDate: DateTime(1970),
                            lastDate: DateTime.now(),
                          );
                          if (mounted && date != null) {
                            setState(() => day = date);
                          }
                        },
                      ),
                      if (day != null)
                        IconButton(
                          tooltip: 'Clear date',
                          onPressed: () => setState(() => day = null),
                          icon: const Icon(Icons.close),
                        ),
                    ],
                  );
                }
                if (!history.available || history.events.isEmpty) {
                  return _empty(history);
                }
                if (events.isEmpty) return const Text('No matching alerts.');
                return _alert(context, events[i - 1]);
              },
            );
          },
        ),
      ),
    );
  }
}
