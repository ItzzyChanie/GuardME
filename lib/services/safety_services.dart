import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';

class TrustedContact {
  TrustedContact({
    String? id,
    required this.name,
    required this.phone,
    this.selected = true,
  }) : id = id ?? _newId();

  static String _newId() {
    final random = Random.secure();
    return base64UrlEncode(List.generate(16, (_) => random.nextInt(256)));
  }

  factory TrustedContact.fromJson(Map<String, dynamic> json) {
    final phone = json['phone'] as String;
    return TrustedContact(
      id: json['id'] as String?,
      name: json['name'] as String,
      phone: normalizePhone(phone) ?? phone,
      selected: json.containsKey('selected') ? json['selected'] as bool : true,
    );
  }

  final String id;
  final String name;
  final String phone;
  final bool selected;

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'selected': selected,
  };

  bool get valid =>
      name.trim().isNotEmpty &&
      name.characters.length <= 70 &&
      normalizePhone(phone) != null;

  static String? normalizePhone(String input) {
    if (input.length > 48) return null;
    final number = input.replaceAll(RegExp(r'[\s().-]'), '');
    final mobile = RegExp(r'^(?:0|\+?63)(9\d{9})$').firstMatch(number);
    if (mobile != null) return '+63${mobile[1]}';
    // Keep country-coded PH landlines. Local entries must match the mobile rule.
    if (number.startsWith('+63') || number.startsWith('63')) {
      return RegExp(r'^\+?63[1-8]\d{8}$').hasMatch(number)
          ? (number.startsWith('+') ? number : '+$number')
          : null;
    }
    return RegExp(r'^\+[1-9]\d{5,14}$').hasMatch(number) ? number : null;
  }
}

class DuplicatePhone implements Exception {
  const DuplicatePhone();
}

class SafetySettings {
  const SafetySettings({this.contacts = const [], this.testMode = true});

  final List<TrustedContact> contacts;
  final bool testMode;

  bool duplicate(TrustedContact candidate) => contacts.any(
    (other) =>
        other.id != candidate.id &&
        TrustedContact.normalizePhone(other.phone) ==
            TrustedContact.normalizePhone(candidate.phone),
  );

  List<TrustedContact> get recipients => List.unmodifiable(
    contacts.where((c) => c.selected && c.valid && !duplicate(c)),
  );

  SafetySettings upsert(TrustedContact contact) {
    if (!contact.valid || contact.id.trim().isEmpty) {
      throw const FormatException();
    }
    if (duplicate(contact)) throw const DuplicatePhone();
    final updated = [...contacts];
    final index = updated.indexWhere((c) => c.id == contact.id);
    if (index < 0) {
      updated.add(contact);
    } else {
      updated[index] = contact;
    }
    return SafetySettings(
      contacts: List.unmodifiable(updated),
      testMode: testMode,
    );
  }

  SafetySettings remove(String id) => SafetySettings(
    contacts: List.unmodifiable(contacts.where((c) => c.id != id)),
    testMode: testMode,
  );
}

class SafetyStorage {
  const SafetyStorage();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static const _key = 'safety_settings_v1';

  Future<SafetySettings> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return const SafetySettings();
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final records = (json['contacts'] as List).cast<Map<String, dynamic>>();
    final contacts = records.map(TrustedContact.fromJson).toList();
    final ids = <String>{};
    for (final contact in contacts) {
      if (contact.id.trim().isEmpty || !ids.add(contact.id)) {
        throw const FormatException('Invalid contact identity');
      }
    }
    final settings = SafetySettings(
      contacts: List.unmodifiable(contacts),
      testMode: json['testMode'] as bool,
    );
    // Only migrate after the entire original payload has decoded successfully.
    if (records.any((record) => record['id'] == null)) await write(settings);
    return settings;
  }

  Future<void> write(SafetySettings settings) => _storage.write(
    key: _key,
    value: jsonEncode({
      'contacts': settings.contacts.map((contact) => contact.toJson()).toList(),
      'testMode': settings.testMode,
    }),
  );
}

typedef LocationResult = ({String status, Position? position});

class SafetyLocation {
  const SafetyLocation();

  Future<LocationResult> get({required bool requestPermission}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return (status: 'Location is turned off.', position: null);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return (
          status: 'Allow location in Android app settings to include it.',
          position: null,
        );
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return (status: 'Location permission is optional.', position: null);
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
      if (!position.latitude.isFinite ||
          !position.longitude.isFinite ||
          !position.accuracy.isFinite ||
          position.accuracy <= 0 ||
          position.accuracy > 1000 ||
          DateTime.now().difference(position.timestamp) >
              const Duration(minutes: 2)) {
        return (
          status: 'A recent, usable location was unavailable.',
          position: null,
        );
      }
      return (
        status: 'Location ready (±${position.accuracy.round()} m).',
        position: position,
      );
    } on TimeoutException {
      return (status: 'Location lookup timed out.', position: null);
    } on Exception {
      return (status: 'Location is unavailable.', position: null);
    }
  }
}

enum Handoff { simulated, opened, unavailable }

class SafetyCommunication {
  const SafetyCommunication({required this.testMode});

  static const _channel = MethodChannel('guardme/communication');

  final bool testMode;

  Future<Handoff> sms(String phone, String body) =>
      _open('sms', {'phone': phone, 'body': body});

  Future<Handoff> dial([String? phone]) => _open('dial', {'phone': phone});

  Future<Handoff> _open(String method, Map<String, String?> arguments) async {
    if (testMode) return Handoff.simulated;
    try {
      final opened = await _channel.invokeMethod<bool>(method, arguments);
      return opened == true ? Handoff.opened : Handoff.unavailable;
    } on Exception {
      return Handoff.unavailable;
    }
  }
}

String emergencyMessage(DateTime time, Position? position) {
  final location = position == null
      ? 'Location unavailable.'
      : 'Location (±${position.accuracy.round()} m): '
            'https://maps.google.com/?q=${position.latitude.toStringAsFixed(5)},'
            '${position.longitude.toStringAsFixed(5)}';
  return 'EMERGENCY SOS: I may be in danger and need assistance. '
      'Please contact me immediately. ${time.toUtc().toIso8601String()} '
      '$location Sent via GuardME.';
}
