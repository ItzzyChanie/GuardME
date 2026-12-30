import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('guardme/enrollment');
final voiceStatus = ValueNotifier<String>('Unavailable');

void _status(Map<dynamic, dynamic> data) {
  voiceStatus.value = switch (data['state']) {
    'guided' => 'Personal · Off',
    'saved' => 'Saved · Off',
    'verify' => 'Verify · Off',
    'repair' => 'Setup required',
    'empty' => 'Not set up',
    _ => 'Unavailable',
  };
}

Future<void> refreshVoice() async {
  try {
    _status(await _channel.invokeMapMethod('status') ?? {});
  } on PlatformException {
    voiceStatus.value = 'Unavailable';
  } on MissingPluginException {
    voiceStatus.value = 'Unavailable';
  }
}

Future<void> showEnrollment(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _Enrollment(),
  );
  await refreshVoice();
}

class _Enrollment extends StatefulWidget {
  const _Enrollment();
  @override
  State<_Enrollment> createState() => _EnrollmentState();
}

class _EnrollmentState extends State<_Enrollment> {
  Map<String, String> choices = {};
  Map<String, String> options = {};
  List<String> stored = [];
  List<String> ready = [];
  String? selected;
  String? saved;
  String state = '';
  String message = '';
  int count = 0;
  bool busy = true;
  bool recording = false;
  bool replacing = false;
  bool guided = false;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (mounted && recording) {
        setState(
          () => message = call.method == 'processing'
              ? 'Processing…'
              : 'Listening…',
        );
      }
    });
    load();
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    invoke('exit');
    super.dispose();
  }

  Future<dynamic> invoke(String method, [String? id]) async {
    try {
      return await _channel.invokeMethod<dynamic>(method, id);
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> load() async {
    final data = await invoke('open');
    if (!mounted) return;
    if (data is! Map) {
      setState(() => message = 'Voice setup unavailable.');
      return;
    }
    _status(data);
    setState(() {
      choices = Map<String, String>.from(data['choices'] as Map);
      ready = List<String>.from(data['ready'] as List);
      options = Map<String, String>.from(data['options'] as Map? ?? {});
      stored = List<String>.from(data['stored'] as List? ?? []);
      saved = data['label'] as String?;
      state = data['state'] as String;
      selected =
          choices.keys.where((id) => choices[id] == saved).firstOrNull ??
          (ready.contains('tulong') ? 'tulong' : ready.firstOrNull) ??
          choices.keys.firstOrNull;
      count = 0;
      guided = false;
      replacing = false;
      busy = false;
    });
  }

  Future<bool> confirm(String title, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> change(String? next, {bool restart = false}) async {
    if (busy || (!restart && next == selected) || next == null) return;
    if (count > 0 && !await confirm('Discard these recordings?', 'Discard')) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    final result = await invoke('reset');
    if (!mounted) return;
    setState(() {
      busy = false;
      if (result == false) {
        message = 'Please try again.';
      } else {
        count = 0;
        guided = false;
        selected = next;
        message = '';
      }
    });
  }

  Future<void> removeWord(String id) async {
    if (busy ||
        !await confirm('Remove the ${options[id]} test reference?', 'Remove') ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    final ok = await invoke('removeExclusion', id);
    if (!mounted) return;
    message = ok == true
        ? 'Test reference removed.'
        : 'Could not remove reference.';
    await load();
  }

  Future<void> record([String? word]) async {
    if (busy || !ready.contains(selected)) return;
    setState(() {
      busy = recording = true;
      message = 'Wait for Listening…';
    });
    var code = await invoke(
      word == null ? 'record' : 'exclude',
      word ?? selected,
    );
    if (mounted && word != null && code == 'stored') {
      recording = false;
      message = '${options[word]} saved for rejection only.';
      await load();
      return;
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (code == 'confirm') {
      setState(() {
        recording = false;
        message = '';
      });
      final yes = await confirm(
        'Did you say “${choices[selected]}”?',
        'Yes, use recording',
      );
      if (!mounted) return;
      code = await invoke(yes ? 'confirm' : 'reject', selected);
      if (!mounted) return;
      guided = code == '1';
    }
    setState(() {
      busy = recording = false;
      if (code == '${count + 1}') {
        count++;
        message = count == 3
            ? 'Ready to save.'
            : 'Recording $count of 3 accepted.';
        return;
      }
      message = switch (code) {
        'discarded' => 'Recording discarded.',
        'inconsistent' => 'Recordings sound different. Try again.',
        'mismatch' => 'Say the selected phrase.',
        'granted' => 'Microphone allowed. Tap Record.',
        'denied' => 'Allow microphone access to record.',
        'timeout' => 'No speech heard. Try again.',
        'interrupted' => 'Recording interrupted.',
        'busy' => 'Microphone unavailable. Try again.',
        'cutoff' => 'No pause detected. Try a quieter spot.',
        'clipped' => 'Sound too loud. Move the phone back.',
        'quality' => 'Recording unclear. Try again.',
        'unavailable' => 'Phrase verification unavailable.',
        _ => 'Couldn’t verify. Please try again.',
      };
    });
    if (count == 3 && guided) await write(false);
  }

  Future<void> write(bool delete) async {
    if (busy) return;
    if (delete && !await confirm('Delete saved voice data?', 'Delete')) return;
    if (!mounted) return;
    setState(() {
      busy = true;
      message = delete ? 'Deleting?' : 'Saving?';
    });
    final done = await invoke(delete ? 'delete' : 'save');
    if (!mounted) return;
    if (done == true) {
      message = delete ? 'Voice data deleted.' : '';
      await load();
    } else {
      setState(() {
        busy = false;
        message = 'Couldn’t update voice data. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = state == 'empty' || replacing;
    final canRecord = ready.contains(selected);
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && recording) invoke("cancel");
      },
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Voice Enrollment',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (saved != null) ...[
                Text('$saved · 3 recordings saved'),
                Text(
                  state == 'guided'
                      ? 'Personal setup saved. Monitoring is off.'
                      : state == 'saved'
                      ? 'Enrollment saved. Monitoring is off.'
                      : 'Verification required. Monitoring is off.',
                ),
              ],
              if (state == 'repair')
                const Text(
                  'Setup required. Delete unreadable voice data to start again.',
                ),
              if (setup) ...[
                const Text('Emergency phrase'),
                DropdownButton<String>(
                  value: selected,
                  isExpanded: true,
                  itemHeight: null,
                  items: [
                    for (final entry in choices.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: busy ? null : change,
                ),
                const SizedBox(height: 16),
                Text('$count of 3 recordings'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: LinearProgressIndicator(
                            value: i < count ? 1 : 0,
                            borderRadius: BorderRadius.circular(6),
                            minHeight: 6,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!canRecord)
                  const Text(
                    'Phrase verification unavailable. Recording is off.',
                  )
                else if (count < 3)
                  Text(
                    'Say “${choices[selected]}”. The microphone records one attempt on this phone.',
                  ),
              ],
              if (!setup && options.isNotEmpty)
                ExpansionTile(
                  title: const Text('Test similar words'),
                  children: [
                    const Text(
                      'Optional test. Say the word once after Listening. Its encrypted pattern stays on this phone to reject matches.',
                    ),
                    for (final entry in options.entries)
                      if (stored.contains(entry.key))
                        TextButton(
                          onPressed: busy ? null : () => removeWord(entry.key),
                          child: Text('Remove ${entry.value} reference'),
                        )
                      else
                        OutlinedButton(
                          onPressed: busy ? null : () => record(entry.key),
                          child: Text('Record ${entry.value}'),
                        ),
                  ],
                ),
              if (message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Semantics(liveRegion: true, child: Text(message)),
                ),
              const SizedBox(height: 12),
              if (setup && count < 3)
                FilledButton(
                  onPressed: !busy && canRecord ? record : null,
                  child: const Text('Record'),
                ),
              if (setup && count == 3)
                FilledButton(
                  onPressed: busy ? null : () => write(false),
                  child: const Text('Save enrollment'),
                ),
              if (setup && count > 0 && !busy)
                TextButton(
                  onPressed: () => change(selected, restart: true),
                  child: const Text('Start over'),
                ),
              if (recording)
                TextButton(
                  onPressed: () => invoke('cancel'),
                  child: const Text('Cancel recording'),
                ),
              if (!setup && saved != null)
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => setState(() => replacing = true),
                  child: const Text('Record again'),
                ),
              if (!setup && (saved != null || state == 'repair'))
                TextButton(
                  onPressed: busy ? null : () => write(true),
                  child: const Text('Delete voice data'),
                ),
              TextButton(
                onPressed: busy && count == 3
                    ? null
                    : () => Navigator.pop(context),
                child: Text(setup && count < 3 ? 'Cancel' : 'Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
