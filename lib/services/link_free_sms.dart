import 'package:geolocator/geolocator.dart';

const emergencyOpening =
    'GUARDME SOS! I might in danger right now. Need help. Contact me now.';
const testHeader = 'GUARDME TEST - NO EMERGENCY.';

String smsTimestamp(DateTime activation, {bool compact = false}) {
  final local = activation.toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final offset = local.timeZoneOffset;
  final minutes = offset.inMinutes.abs();
  String two(int n) => n.toString().padLeft(2, '0');
  final zone = offset == const Duration(hours: 8)
      ? 'PHT'
      : 'UTC${offset.isNegative ? "-" : "+"}${two(minutes ~/ 60)}:${two(minutes % 60)}';
  final gap = compact ? '' : ' ';
  return '${local.day}$gap${months[local.month - 1]} ${two(local.hour)}:${two(local.minute)} $zone.';
}

String coordinates(Position p) {
  if (!p.latitude.isFinite ||
      !p.longitude.isFinite ||
      p.latitude.abs() > 90 ||
      p.longitude.abs() > 180) {
    throw const FormatException('Invalid GPS coordinate');
  }
  return 'GPS: Latitude: ${p.latitude.toStringAsFixed(6)}, Longitude: ${p.longitude.toStringAsFixed(6)}';
}

// Only basic GSM characters. Android also checks the actual segment count.
String linkFreeMessage(
  DateTime activation,
  Position? position, {
  required bool test,
  Duration? cachedAge,
  bool approximate = false,
}) {
  final opening = test ? testHeader : emergencyOpening;
  final stamp = smsTimestamp(activation);
  if (position == null) return '$opening\nGPS: Location unavailable.\n$stamp';
  final gps = coordinates(position);
  if (position.isMocked ||
      !position.accuracy.isFinite ||
      position.accuracy <= 0 ||
      cachedAge?.isNegative == true) {
    throw const FormatException('Unusable fix');
  }
  final error = '${position.accuracy.ceil()}m';
  final broad = approximate || position.accuracy >= 100;
  final label = broad ? 'Approx.' : 'Fresh';
  final warning = broad ? ' Approx.' : '';
  final status = cachedAge == null
      ? '$label fix: $error accuracy.'
      : 'Last known: ${cachedAge.inSeconds}s ago.$warning Accuracy: $error.';
  final short = cachedAge == null
      ? '$label $error.'
      : 'Last known ${cachedAge.inSeconds}s ago.$warning $error.';
  final prefix = '$opening\n$gps\n';
  final variants = [
    '$prefix$status\n$stamp',
    '$prefix${status.replaceFirst("Accuracy: ", "Acc: ").replaceFirst(" fix: ", ": ")} $stamp',
    '$prefix$short $stamp',
    '$prefix$short ${smsTimestamp(activation, compact: true)}',
    '$prefix$short ${RegExp(r"\d\d:\d\d").firstMatch(stamp)![0]}',
    '$prefix$short',
  ];
  return variants.firstWhere(
    (s) => s.length <= 160,
    orElse: () => '$opening\nGPS: Location unavailable.\n$stamp',
  );
}
