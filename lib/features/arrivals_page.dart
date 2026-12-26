import 'package:flutter/material.dart';

import '../services/arrivals.dart';
import '../ui.dart';

class ArrivalsPage extends StatelessWidget {
  const ArrivalsPage({super.key, required this.log});
  final ArrivalLog log;

  Future<void> _checkIn(BuildContext context) async {
    if (log.busy || log.entries == null) return;
    await log.checkIn();
    if (!context.mounted ||
        log.error != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Check-in saved on this phone.')),
      );
  }

  Future<void> _delete(BuildContext context, [DateTime? time]) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          time == null ? 'Clear all check-ins?' : 'Delete this check-in?',
        ),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: TextButton.styleFrom(foregroundColor: accent(context, red)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      if (time == null) {
        await log.clear();
      } else {
        await log.remove(time);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Safe Arrivals', style: titleStyle)),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: log,
        builder: (context, _) {
          final entries = log.entries;
          return ListView.builder(
            padding: gutter,
            itemCount: 1 + (entries?.length ?? 0),
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    panel([
                      Row(
                        spacing: 12,
                        children: [
                          tileIcon(Icons.check_circle_outline, color: green),
                          const Expanded(
                            child: Text('Arrived safely?', style: titleStyle),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Only the date and time are saved on this phone. No messages are sent.',
                        style: bodyStyle,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: log.busy
                            ? null
                            : entries == null
                            ? log.load
                            : () => _checkIn(context),
                        icon: Icon(
                          entries == null ? Icons.refresh : Icons.check,
                        ),
                        label: Text(
                          entries == null ? 'Retry' : 'I arrived safely',
                        ),
                      ),
                      if (log.busy) const LinearProgressIndicator(),
                      if (log.error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            log.error!,
                            style: TextStyle(color: accent(context, red)),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 24),
                    section(
                      'Check-in history',
                      action: entries != null && entries.isNotEmpty
                          ? TextButton(
                              onPressed: log.busy
                                  ? null
                                  : () => _delete(context),
                              child: const Text('Clear all'),
                            )
                          : null,
                    ),
                    if (entries != null && entries.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text('No check-ins yet.', style: bodyStyle),
                      ),
                  ],
                );
              }
              final time = entries![index - 1];
              final local = time.toLocal();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: panel([
                  Row(
                    spacing: 12,
                    children: [
                      Icon(Icons.check_circle, color: accent(context, green)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              MaterialLocalizations.of(
                                context,
                              ).formatShortDate(local),
                              style: labelStyle,
                            ),
                            Text(
                              TimeOfDay.fromDateTime(local).format(context),
                              style: bodyStyle,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete check-in',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: log.busy
                            ? null
                            : () => _delete(context, time),
                      ),
                    ],
                  ),
                ], padding: 12),
              );
            },
          );
        },
      ),
    ),
  );
}
