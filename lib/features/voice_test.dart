import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Only an explicit switch gesture can create an initial listening session.
class VoiceTest extends ChangeNotifier {
  VoiceTest() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'voiceCandidate' &&
          listening &&
          call.arguments is int) {
        await onCandidate?.call(call.arguments as int);
      }
      if (call.method == 'state') _receive(call.arguments as String);
    });
  }

  static const _channel = MethodChannel('guardme/voiceTest');
  Future<void> Function(int)? onCandidate;

  Future<bool> verify(String method, Object id) async {
    if (!permitted) return false;
    try {
      return await _channel.invokeMethod<bool>(method, id) == true;
    } on Exception {
      return false;
    }
  }

  Future<void> outcome(String state, int? ms) async {
    try {
      await _channel.invokeMethod<void>('voiceOutcome', {
        'state': state,
        'ms': ms,
      });
    } on Exception {
      // Observation cannot affect the emergency workflow.
    }
  }

  bool? _mode;
  bool get testing => _mode == true;
  String _state = 'unavailable';
  int _revision = 0;

  bool get listening => permitted && _state == 'listening';
  bool get on => listening || (permitted && _state == 'starting');
  bool get permitted => testing || (_mode == false && kReleaseMode);
  bool get interrupted => _state == 'paused' || _state == 'inactive';
  String get label => switch (_state) {
    'listening' when testing => 'Listening · Test',
    'listening' when permitted => 'Listening',
    'starting' when permitted => 'Starting',
    'permission' => 'Permission required',
    'setup' => 'Setup required',
    'sos' => 'SOS in progress',
    'paused' => 'Paused',
    'unavailable' => 'Unavailable',
    _ => 'Inactive',
  };

  void _receive(String value) {
    _revision++;
    _state = value;
    notifyListeners();
  }

  Future<void> _send(String method, [Object? value]) async {
    final token = ++_revision;
    try {
      final response = await _channel.invokeMethod<String>(method, value);
      if (token == _revision) _receive(response ?? 'unavailable');
    } on Exception {
      if (token == _revision) _receive('unavailable');
    }
  }

  Future<void> policy(bool enabled) {
    if (_mode != enabled) _state = 'inactive';
    _mode = enabled;
    notifyListeners();
    return _send('policy', enabled);
  }

  Future<void> toggle(bool enabled) => enabled && !permitted
      ? Future<void>.value()
      : _send(enabled ? 'start' : 'stop', testing);

  Future<void> suspend() => _send('suspendForSheet');
  Future<void> closed(int? id) => _send('sheetClosed', id);
  Future<void> pause() => _send('pause');
  Future<void> refresh() => _send('state');
}

final voiceTest = VoiceTest();
