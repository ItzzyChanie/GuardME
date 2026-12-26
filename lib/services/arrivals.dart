import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Manual, local check-ins. No location, route or contact information.
class ArrivalLog extends ChangeNotifier {
  ArrivalLog({
    this.storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  });

  static final shared = ArrivalLog()..load();
  static const key = 'manual_arrivals_v1';
  final FlutterSecureStorage storage;
  List<DateTime>? _entries;
  List<DateTime>? get entries => _entries;
  bool busy = false;
  String? error;

  Future<void> load() async {
    if (busy) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final raw = await storage.read(key: key);
      final values = raw == null ? const [] : jsonDecode(raw) as List;
      _entries = List.unmodifiable(
        values.map(
          (value) =>
              DateTime.fromMillisecondsSinceEpoch(value as int, isUtc: true),
        ),
      );
    } catch (_) {
      _entries = null;
      error = 'Could not load check-ins.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> checkIn() =>
      _save((items) => items.insert(0, DateTime.now().toUtc()));
  Future<void> remove(DateTime time) => _save((items) => items.remove(time));
  Future<void> clear() => _save((items) => items.clear());

  Future<void> _save(void Function(List<DateTime>) edit) async {
    if (busy || _entries == null) return;
    final next = _entries!.toList();
    edit(next);
    busy = true;
    error = null;
    notifyListeners();
    try {
      if (next.isEmpty) {
        await storage.delete(key: key);
      } else {
        await storage.write(
          key: key,
          value: jsonEncode([
            for (final time in next) time.millisecondsSinceEpoch,
          ]),
        );
      }
      _entries = List.unmodifiable(next);
    } catch (_) {
      error = 'Could not save changes. Try again.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
