import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';

import 'link_free_sms.dart';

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
  const SafetySettings({
    this.contacts = const [],
    this.testMode = true,
    this.smsAuthorized = false,
    this.saveLocation = false,
    this.autoRefresh = false,
    this.retentionMinutes = 30,
    this.countdownSeconds = 3,
  });

  final bool smsAuthorized, saveLocation, autoRefresh;
  final int retentionMinutes, countdownSeconds;
  static const durations = [3, 5, 10];
  SafetySettings configure({
    bool? testMode,
    bool? smsAuthorized,
    bool? saveLocation,
    bool? autoRefresh,
    int? retentionMinutes,
    int? countdownSeconds,
  }) => SafetySettings(
    countdownSeconds: countdownSeconds ?? this.countdownSeconds,
    contacts: contacts,
    testMode: testMode ?? this.testMode,
    smsAuthorized: smsAuthorized ?? this.smsAuthorized,
    saveLocation: saveLocation ?? this.saveLocation,
    autoRefresh:
        (saveLocation ?? this.saveLocation) &&
        (autoRefresh ?? this.autoRefresh),
    retentionMinutes: retentionMinutes ?? this.retentionMinutes,
  );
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
      smsAuthorized: smsAuthorized,
      saveLocation: saveLocation,
      autoRefresh: autoRefresh,
      countdownSeconds: countdownSeconds,
      retentionMinutes: retentionMinutes,
    );
  }

  SafetySettings remove(String id) => SafetySettings(
    contacts: List.unmodifiable(contacts.where((c) => c.id != id)),
    testMode: testMode,
    smsAuthorized: smsAuthorized,
    saveLocation: saveLocation,
    autoRefresh: autoRefresh,
    countdownSeconds: countdownSeconds,
    retentionMinutes: retentionMinutes,
  );
}

class SafetyStorage {
  const SafetyStorage();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static const _consent = kDebugMode
      ? 'testSmsConsentV1'
      : 'directSmsConsentV1';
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
      countdownSeconds:
          SafetySettings.durations.contains(json['countdownSeconds'])
          ? json['countdownSeconds'] as int
          : 3,
      saveLocation: json['saveLocation'] == true,
      autoRefresh: json['saveLocation'] == true && json['autoRefresh'] == true,
      retentionMinutes: const [5, 10, 15, 30].contains(json['retentionMinutes'])
          ? json['retentionMinutes'] as int
          : 30,
      smsAuthorized: json[_consent] == true,
      testMode: json['testMode'] as bool,
    );
    // Only migrate after the entire original payload has decoded successfully.
    if (records.any((record) => record['id'] == null)) await write(settings);
    return settings;
  }

  static const locationKey = 'last_known_location_v1';
  Future<String?> readFix() => _storage.read(key: locationKey);
  Future<void> writeFix(String value) =>
      _storage.write(key: locationKey, value: value);
  Future<void> deleteFix() => _storage.delete(key: locationKey);

  Future<void> write(SafetySettings settings) async {
    if (!settings.saveLocation && await readFix() != null) {
      await deleteFix();
    }
    final previous = await _storage.read(key: _key);
    await _storage.write(
      key: _key,
      value: jsonEncode({
        if (previous != null) ...(jsonDecode(previous) as Map<String, dynamic>),
        'contacts': settings.contacts
            .map((contact) => contact.toJson())
            .toList(),
        'saveLocation': settings.saveLocation,
        'autoRefresh': settings.saveLocation && settings.autoRefresh,
        'retentionMinutes': settings.retentionMinutes,
        'countdownSeconds': settings.countdownSeconds,
        _consent: settings.smsAuthorized,
        'testMode': settings.testMode,
      }),
    );
  }
}

enum Handoff { simulated, completed, opened, unavailable }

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

enum SosTrigger {
  manual,
  shake,
  voice,
  impact,
  quickSettings,
  homeScreenWidget,
}

String emergencyMessage(
  DateTime time,
  Position? position, {
  SosTrigger trigger = SosTrigger.manual,
  Duration? cachedAge,
  bool approximate = false,
}) => linkFreeMessage(
  time,
  position,
  test: false,
  cachedAge: cachedAge,
  approximate: approximate,
);
