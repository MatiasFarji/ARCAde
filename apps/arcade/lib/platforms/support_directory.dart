import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<Directory> arcadeSupportDirectory() => Platform.isLinux
    ? _linuxSupportDirectory()
    : getApplicationSupportDirectory();

Future<Directory> _linuxSupportDirectory() async {
  // The desktop ID is independent of the existing on-disk storage namespace.
  final environment = Platform.environment;
  final xdgData = environment['XDG_DATA_HOME'];
  final home = environment['HOME'];
  final data = xdgData != null && p.isAbsolute(xdgData)
      ? xdgData
      : home != null && p.isAbsolute(home)
      ? p.join(home, '.local', 'share')
      : (await getApplicationSupportDirectory()).parent.path;
  final stable = Directory(p.join(data, 'com.example.arcade'));
  if (await stable.exists()) return stable;
  final previous = Directory(p.join(data, 'arcade'));
  return await previous.exists() ? previous : stable.create(recursive: true);
}
