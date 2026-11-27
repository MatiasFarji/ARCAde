import 'dart:collection';
import 'dart:developer' as developer;

final class Diagnostics {
  final _entries = Queue<String>();
  bool _enabled = false;

  bool get enabled => _enabled;
  String get text => _entries.join('\n');

  void enable() {
    _enabled = true;
    record('Registro de diagnóstico activado.');
  }

  void disable() {
    _enabled = false;
    _entries.clear();
  }

  void record(String message, {bool localOnly = false}) {
    if (!_enabled) return;
    final time = DateTime.now();
    if (_entries.length == 400) _entries.removeFirst();
    _entries.add('${time.toIso8601String()} $message');
    if (!localOnly) developer.log(message, time: time, name: 'ARCAde');
  }
}
