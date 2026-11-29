import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

const defaultClientTimeZone = 'America/Argentina/Buenos_Aires';

final _locations = (() {
  data.initializeTimeZones();
  return tz.timeZoneDatabase.locations;
})();

bool isClientTimeZone(String name) => _locations.containsKey(name);

DateTime clientLocalTime(DateTime instant, String? zone) => tz.TZDateTime.from(
  instant,
  _locations[zone] ?? _locations[defaultClientTimeZone]!,
);
