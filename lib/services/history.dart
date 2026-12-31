import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class EmergencyEvent {
  EmergencyEvent(String json) : data = jsonDecode(json);
  final Map<String, dynamic> data;
  String get id => data['id'];
  bool get test => data['test'];
  bool get active => data['active'];
  DateTime get created => DateTime.fromMillisecondsSinceEpoch(data['created']);
  String get method => methods[data['method']] ?? 'Unknown';
  static const methods = {
    'manual': 'Manual',
    'voice': 'Voice Detection',
    'shake': 'Shake',
    'impact': 'Hard Fall Detection',
    'fallDrill': 'Hard Fall integration test',
    'quickSettings': 'Quick Settings',
    'homeScreenWidget': 'Home-screen widget',
  };
  late final recipients = [
    for (final (index, issue) in (data['issues'] as List).indexed)
      RecipientStatus(issue, data['receipts']['$index'] ?? const {}),
  ];
  int get sent => recipients.where((r) => r.sent).length;
  int get delivered => recipients.where((r) => r.delivered).length;
  bool get counted => !test && sent > 0;
  String get status {
    if (recipients.isEmpty) {
      return switch (data['state']) {
        'cancelled' => 'Cancelled',
        'simulated' => 'Simulation complete',
        'noContacts' => 'No eligible contacts',
        'disabled' => 'Messaging disabled',
        'singleRequired' => 'One contact required',
        'failed' => 'Failed',
        _ =>
          active
              ? data['state'] == 'countdown'
                    ? 'Countdown'
                    : 'Preparing'
              : 'Interrupted',
      };
    }
    if (active && data['state'] == 'submitting') return 'Submitting';
    if (delivered == recipients.length) return 'Delivered';
    if (delivered > 0) return 'Partially delivered';
    if (sent > 0 && sent < recipients.length) return 'Partially sent';
    if (recipients.any((r) => r.deliveryFailed)) return 'Delivery failed';
    if (sent > 0) {
      return active ? 'Sent · Delivery pending' : 'Sent · Delivery unknown';
    }
    if (recipients.any((r) => r.uncertain)) {
      return active ? 'Pending' : 'Outcome unknown';
    }
    return 'Failed';
  }
}

class RecipientStatus {
  RecipientStatus(this.issue, this.receipt);
  final String issue;
  final Map receipt;
  bool get sent => receipt['sent'] == -1;
  bool get uncertain =>
      receipt['sent'] == null && const ['unknown', 'submitted'].contains(issue);
  bool get delivered => sent && receipt['delivery'] == 0;
  bool get deliveryFailed =>
      (receipt['delivery'] as int? ?? -1) >= 64 && receipt['delivery'] <= 127;
  String describe(bool active) {
    if (sent) {
      return delivered
          ? 'Sent · Delivered'
          : deliveryFailed
          ? 'Sent · Delivery failed'
          : active
          ? 'Sent · Delivery pending'
          : 'Sent · Delivery unknown';
    }
    if (receipt['sent'] == 16) return 'Send failed: modem error (Android 16)';
    if (receipt['sent'] != null) {
      return 'Send failed (Android ${receipt["sent"]})';
    }
    if (uncertain) return active ? 'Submission pending' : 'Submission unknown';
    return 'Not submitted · $issue';
  }
}

class History extends ChangeNotifier {
  static const channel = MethodChannel('guardme/history');
  static final instance = History()..load();
  static Future<void> record(String json) async {
    try {
      await channel.invokeMethod<void>('record', json);
    } catch (_) {
      /* History must never prevent emergency dispatch. */
    }
  }

  final _events = <String, EmergencyEvent>{};
  final _ordered = SplayTreeSet<EmergencyEvent>((a, b) {
    final order = (b.data['created'] as int).compareTo(a.data['created']);
    return order == 0 ? a.id.compareTo(b.id) : order;
  });
  Iterable<EmergencyEvent> get events => _ordered;
  EmergencyEvent? find(String id) => _events[id];
  int get sent => _confirmed.length;
  final _confirmed = <String>{};
  bool available = false;
  bool loading = true;

  void _remove(String id) {
    final old = _events.remove(id);
    if (old == null) return;
    _confirmed.remove(id);
    _ordered.remove(old);
  }

  void _clear() {
    _events.clear();
    _ordered.clear();
    _confirmed.clear();
  }

  void _put(String json) {
    final event = EmergencyEvent(json);
    _remove(event.id);
    _events[event.id] = event;
    if (event.counted) _confirmed.add(event.id);
    _ordered.add(event);
  }

  void _apply(MethodCall call) {
    switch (call.method) {
      case 'changed':
        _put(call.arguments);
      case 'deleted':
        if (call.arguments == null) {
          _clear();
        } else {
          _remove(call.arguments);
        }
      case 'unavailable':
        available = false;
    }
  }

  int _generation = 0;
  Future<void> load() async {
    final generation = ++_generation;
    final queued = <MethodCall>[];
    loading = true;
    channel.setMethodCallHandler((call) async {
      // A native callback can arrive while the initial snapshot is in flight.
      if (loading) queued.add(call);
      _apply(call);
      notifyListeners();
    });
    try {
      final rows = await channel.invokeListMethod<String>('load');
      if (generation != _generation) return;
      _clear();
      for (final json in rows!) {
        _put(json);
      }
      available = true;
      for (final call in queued) {
        _apply(call);
      }
    } catch (_) {
      if (generation != _generation) return;
      available = false;
    }
    queued.clear();
    loading = false;
    notifyListeners();
  }

  Future<void> delete(String? id) => channel.invokeMethod<void>('delete', id);
}
