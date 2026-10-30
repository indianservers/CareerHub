part of '../../main.dart';

const calendarTypes = <String, String>{
  'company_visit': 'Company visit',
  'pre_placement_talk': 'Pre-placement talk',
  'application_deadline': 'Application deadline',
  'online_assessment': 'Online assessment',
  'aptitude_test': 'Aptitude test',
  'group_discussion': 'Group discussion',
  'technical_interview': 'Technical interview',
  'hr_interview': 'HR interview',
  'offer_announcement': 'Offer announcement',
  'offer_deadline': 'Offer deadline',
  'joining_date': 'Joining date',
  'joining_deadline': 'Joining deadline',
};

bool calendarOverlaps(
  DateTime start,
  DateTime end,
  DateTime from,
  DateTime to,
) => start.isBefore(to) && end.isAfter(from);

DateTime calendarDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

String calendarBookingUrl(Uri base, String path) => Uri(
  scheme: base.scheme,
  host: base.host,
  port: base.hasPort ? base.port : null,
  path: base.path,
  fragment: path,
).toString();

// Wall-clock values are UTC-constructed solely for layout arithmetic. Instants
// crossing the API boundary are converted explicitly using the selected zone.
bool _calendarZonesReady = false;
Map<String, String>? _calendarZoneOptions;
Map<String, String> calendarTimezones() {
  if (_calendarZoneOptions != null) return _calendarZoneOptions!;
  if (!_calendarZonesReady) {
    tzdata.initializeTimeZones();
    _calendarZonesReady = true;
  }
  return _calendarZoneOptions = {
    'Asia/Kolkata': 'India · Asia/Kolkata',
    'UTC': 'UTC',
    for (final name in tz.timeZoneDatabase.locations.keys)
      name: name.replaceAll('_', ' '),
  };
}

DateTime calendarWall(DateTime instant, String zone) {
  calendarTimezones();
  final value = tz.TZDateTime.from(
    instant.toUtc(),
    zone == 'UTC' ? tz.UTC : tz.getLocation(zone),
  );
  return DateTime.utc(
    value.year,
    value.month,
    value.day,
    value.hour,
    value.minute,
    value.second,
    value.millisecond,
    value.microsecond,
  );
}

DateTime calendarInstant(DateTime wall, String zone) {
  calendarTimezones();
  return tz.TZDateTime(
    zone == 'UTC' ? tz.UTC : tz.getLocation(zone),
    wall.year,
    wall.month,
    wall.day,
    wall.hour,
    wall.minute,
    wall.second,
    wall.millisecond,
    wall.microsecond,
  ).toUtc();
}

bool calendarValidWall(DateTime wall, String zone) =>
    calendarWall(calendarInstant(wall, zone), zone) ==
    DateTime.utc(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
      wall.second,
      wall.millisecond,
      wall.microsecond,
    );

String calendarClock(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
String calendarDateLabel(DateTime value) {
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
  return '${value.day} ${months[value.month - 1]} ${value.year}';
}

Color calendarColor(String type) => switch (type) {
  'technical_interview' || 'hr_interview' => const Color(0xFF385EC1),
  'application_deadline' ||
  'joining_deadline' ||
  'joining_date' ||
  'offer_deadline' => const Color(0xFFA34E18),
  'pre_placement_talk' || 'company_visit' => const Color(0xFF08766E),
  'blackout' => const Color(0xFF6B6574),
  _ => const Color(0xFF7152A0),
};

/// Assign columns to interval clusters, including transitive overlaps.
/// Every card in a cluster uses the maximum concurrent column count.
List<({Map<String, dynamic> event, int column, int columns})> calendarColumns(
  List<Map<String, dynamic>> source,
) {
  final sorted = [...source]
    ..sort(
      (a, b) =>
          DateTime.parse(a['starts_at'])
              .compareTo(DateTime.parse(b['starts_at'])),
    );
  final result = <({Map<String, dynamic> event, int column, int columns})>[];
  var cluster = <({Map<String, dynamic> event, int column})>[];
  var ends = <DateTime>[];
  DateTime? clusterEnd;
  void flush() {
    for (final row in cluster) {
      result.add((event: row.event, column: row.column, columns: ends.length));
    }
    cluster = [];
    ends = [];
  }

  for (final event in sorted) {
    final start = DateTime.parse(event['starts_at']);
    final end = DateTime.parse(event['ends_at']);
    if (clusterEnd != null && !start.isBefore(clusterEnd)) flush();
    var column = ends.indexWhere((value) => !value.isAfter(start));
    if (column < 0) {
      column = ends.length;
      ends.add(end);
    } else {
      ends[column] = end;
    }
    cluster.add((event: event, column: column));
    if (clusterEnd == null || end.isAfter(clusterEnd) || cluster.length == 1) {
      clusterEnd = end;
    }
  }
  flush();
  return result;
}
