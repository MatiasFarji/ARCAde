import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import '../apps/arcade/lib/release_manifest.dart';

String path(String root, String relative) =>
    root +
    Platform.pathSeparator +
    relative.replaceAll('/', Platform.pathSeparator);

String androidTarget(String arch) => switch (arch) {
  'arm64' => 'android-arm64',
  'arm' => 'android-arm',
  'x64' => 'android-x64',
  _ => throw FormatException(
    'Arquitectura Android inválida: $arch. Usá arm64, arm o x64.',
  ),
};

Future<void> main(List<String> args) async {
  try {
    if (args.length != 2) {
      throw const FormatException(
        'Pasá una arquitectura: arm64, x64, arm (Android) o universal (macOS).',
      );
    }
    await build(args[0], switch (args[1].toLowerCase()) {
      'aarch64' || 'arm64-v8a' => 'arm64',
      'x86_64' || 'amd64' => 'x64',
      'armv7' || 'armeabi-v7a' => 'arm',
      final arch => arch,
    });
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } on ProcessException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  } on FileSystemException catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}

Future<void> build(String entry, String arch) async {
  final compilers = File.fromUri(Platform.script).parent;
  final repo = compilers.parent.path;
  final app = path(repo, 'apps/arcade');
  final target = entry.split('/')[1];
  final hostArch = Abi.current().toString().split('_').last;
  if (entry.startsWith('Windows/') != Platform.isWindows) {
    throw const FormatException(
      'Usá el script correspondiente al sistema anfitrión.',
    );
  }
  switch (target) {
    case 'Android':
      androidTarget(arch);
    case 'Linux':
      if (!{'arm64', 'x64'}.contains(arch)) {
        throw const FormatException('Usá x64 o arm64 para el destino Linux.');
      }
    case 'Windows':
      if (!Platform.isWindows) {
        throw const FormatException(
          'Para compilar ARCAde para Windows, ejecutá compilers/Windows/Windows/build.ps1 en un equipo Windows con Flutter y Visual Studio.',
        );
      }
      if (!{'arm64', 'x64'}.contains(arch)) {
        throw const FormatException('Usá x64 o arm64 para el destino Windows.');
      }
      if (hostArch != arch) {
        throw FormatException(
          'Para compilar Windows $arch, ejecutá Flutter en Windows con arquitectura $arch. La arquitectura actual de Dart es $hostArch.',
        );
      }
    case 'macOS':
      if (!Platform.isMacOS) {
        throw const FormatException(
          'Para compilar ARCAde para macOS, ejecutá compilers/Unix/macOS/build.sh en un Mac con Flutter y Xcode.',
        );
      }
      if (!{'arm64', 'x64', 'universal'}.contains(arch)) {
        throw const FormatException(
          'Usá arm64, x64 o universal para el destino macOS.',
        );
      }
    default:
      throw FormatException('Destino desconocido: $target.');
  }

  final lock = File(path(compilers.path, '.build.lock'))
      .openSync(mode: FileMode.append);
  try {
    await lock.lock(FileLock.blockingExclusive);
    await compile(compilers, app, entry, target, arch, hostArch);
  } finally {
    await lock.close();
  }
}

Future<void> compile(
  Directory compilers,
  String app,
  String entry,
  String target,
  String arch,
  String hostArch,
) async {
  final repo = compilers.parent.path;
  final version = ReleaseVersion.fromPubspec(
    File(path(app, 'pubspec.yaml')).readAsStringSync(),
  );
  if (version == null) {
    throw const FormatException(
      'Indicá la versión como mayor.menor.parche en apps/arcade/pubspec.yaml '
      '(hasta tres dígitos por componente).',
    );
  }
  final releaseVersion = version.toString();
  final flutter =
      Platform.environment['ARCADE_FLUTTER'] ??
      (Platform.isWindows ? 'flutter.bat' : 'flutter');
  final windowsTools = target == 'Windows'
      ? await windowsInstallerTools(app, arch)
      : null;
  final requireAndroidSigning =
      Platform.environment['ARCADE_REQUIRE_SIGNING'] == '1';
  final output = Directory(path(repo, 'dist/$target'))
    ..createSync(recursive: true);
  final linuxDistro = target == 'Linux'
      ? '-${entry.split('/').last.toLowerCase()}'
      : '';
  final name =
      'ARCAde-$releaseVersion-${target.toLowerCase()}$linuxDistro-$arch';
  final staging = output.createTempSync('.build-');
  try {
    final distro = entry.split('/').last;
    final extension = switch (target) {
      'Android' => 'apk',
      'macOS' => 'dmg',
      'Windows' => 'exe',
      'Linux' => distro == 'Debian' ? 'deb' : 'tar.gz',
      _ => 'zip',
    };
    if (target == 'Linux' &&
        (!Platform.isLinux ||
            hostArch != arch ||
            !matchesLinuxDistribution(distro))) {
      final artifact = await compileLinuxContainer(
        compilers,
        distro,
        arch,
        releaseVersion,
        extension,
        staging,
      );
      final destination = path(output.path, '$name.$extension');
      await artifact.rename(destination);
      stdout.writeln('Compilado: $destination');
      return;
    }
    final environment = <String, String>{};
    final flags = <String>[];
    final subcommand = switch (target) {
      'Android' => 'apk',
      'Windows' => 'windows',
      'Linux' => 'linux',
      _ => 'macos',
    };
    if (target == 'Android') {
      environment.addAll(
        await androidSigning(
          compilers,
          entry,
          requireExisting: requireAndroidSigning,
        ),
      );
      flags.add('--target-platform=${androidTarget(arch)}');
    } else if (target == 'Linux') {
      flags.add('--target-platform=linux-$arch');
    } else if (target == 'macOS') {
      environment['FLUTTER_XCODE_ARCHS'] = switch (arch) {
        'universal' => 'arm64 x86_64',
        'x64' => 'x86_64',
        _ => 'arm64',
      };
      environment['FLUTTER_XCODE_ONLY_ACTIVE_ARCH'] = 'NO';
    }
    if (target == 'Android' || target == 'macOS') {
      flags.add('--build-number=${version.buildNumber}');
    }
    await run(
      flutter,
      ['build', subcommand, '--release', ...flags],
      workingDirectory: app,
      environment: environment,
      shell: Platform.isWindows,
    );

    final artifact = path(staging.path, '$name.$extension');
    switch (target) {
      case 'Android':
        await File(path(app, 'build/app/outputs/flutter-apk/app-release.apk'))
            .copy(artifact);
      case 'Linux':
        final bundle = path(app, 'build/linux/$arch/release/bundle');
        final oauth = File(
          path(bundle, 'data/flutter_assets/config/google-oauth-desktop.json'),
        );
        if (!oauth.existsSync() || oauth.lengthSync() == 0) {
          throw const FormatException(
            'El bundle de Linux quedó sin el asset OAuth de Google.',
          );
        }
        if (distro == 'Debian') {
          await run('sh', [
            path(compilers.path, 'package-debian.sh'),
            bundle,
            artifact,
            releaseVersion,
            arch,
          ]);
        } else {
          await run('tar', ['-czf', artifact, '-C', bundle, '.']);
        }
      case 'Windows':
        final bundle = path(app, 'build/windows/$arch/runner/Release');
        for (final entry in [
          'arcade.exe',
          'flutter_windows.dll',
          'data/icudtl.dat',
          'data/app.so',
          'data/flutter_assets/config/google-oauth-desktop.json',
        ]) {
          final file = File(path(bundle, entry));
          if (!file.existsSync() || file.lengthSync() == 0) {
            throw FormatException(
              'El build de Windows quedó incompleto: falta $entry.',
            );
          }
        }
        await run(windowsTools!.compiler, [
          '-o${staging.path}',
          '-f$name',
          '-dBuildVersion=$releaseVersion',
          '-dBundleDir=$bundle',
          '-dRuntimeDir=${windowsTools.runtime}',
          '-dAppIcon=${path(app, 'windows/runner/resources/app_icon.ico')}',
          '-dAllowedArchitecture=${arch == 'arm64' ? 'arm64' : 'x64compatible'}',
          path(compilers.path, 'Windows/arcade.iss'),
        ]);
      case 'macOS':
        final bundle = path(
          app,
          'build/macos/Build/Products/Release/ARCAde.app',
        );
        final requested = environment['FLUTTER_XCODE_ARCHS']!
            .split(' ')
            .toSet();
        for (final executable in [
          'Contents/MacOS/ARCAde',
          'Contents/Helpers/Desinstalar ARCAde.app/Contents/MacOS/uninstall',
          'Contents/Helpers/Actualizar ARCAde.app/Contents/MacOS/update',
        ]) {
          final slices = await Process.run('lipo', [
            '-archs',
            path(bundle, executable),
          ]);
          final actual = slices.stdout
              .toString()
              .trim()
              .split(RegExp(r'\s+'))
              .toSet();
          if (slices.exitCode != 0 ||
              actual.length != requested.length ||
              !actual.containsAll(requested)) {
            throw FormatException(
              'No se pudieron verificar las arquitecturas solicitadas para '
              '$executable (${requested.join(', ')}).',
            );
          }
        }
        final imageContents = Directory(path(staging.path, 'image'))
          ..createSync();
        final stagedApp = path(imageContents.path, 'ARCAde.app');
        await run('ditto', [bundle, stagedApp]);
        await Link(path(imageContents.path, 'Applications'))
            .create('/Applications');
        await run('hdiutil', [
          'create',
          '-volname',
          'ARCAde',
          '-srcfolder',
          imageContents.path,
          '-format',
          'UDZO',
          artifact,
        ]);
        await run('hdiutil', ['verify', artifact]);
    }
    final destination = path(output.path, '$name.$extension');
    await File(artifact).rename(destination);
    stdout.writeln('Compilado: $destination');
  } finally {
    staging.deleteSync(recursive: true);
  }
}

Future<({String compiler, String runtime})> windowsInstallerTools(
  String app,
  String arch,
) async {
  if (!File(path(app, 'config/google-oauth-desktop.json')).existsSync()) {
    throw const FormatException(
      'Falta apps/arcade/config/google-oauth-desktop.json para conectar Google Drive.',
    );
  }
  final env = Platform.environment;
  final programFiles = env['ProgramFiles(x86)'] ?? env['ProgramFiles'];
  final compiler = [
    if (env['ARCADE_ISCC'] case final override?) override,
    for (final root in [
      if (programFiles != null) programFiles,
      if (env['LOCALAPPDATA'] case final local?) path(local, 'Programs'),
    ])
      path(root, 'Inno Setup 6/ISCC.exe'),
  ].where((candidate) => File(candidate).existsSync()).firstOrNull;
  if (compiler == null) {
    throw const FormatException(
      'Instalá Inno Setup 6 o indicá la ruta a ISCC.exe en ARCADE_ISCC.',
    );
  }

  final vswhere = programFiles == null
      ? null
      : path(programFiles, 'Microsoft Visual Studio/Installer/vswhere.exe');
  if (vswhere != null && File(vswhere).existsSync()) {
    final result = await Process.run(vswhere, [
      '-latest',
      '-products',
      '*',
      '-requires',
      arch == 'arm64'
          ? 'Microsoft.VisualStudio.Component.VC.Tools.ARM64'
          : 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
      '-find',
      'VC\\Redist\\MSVC\\**\\$arch\\Microsoft.VC*.CRT\\msvcp140.dll',
    ]);
    if (result.exitCode == 0) {
      for (final match in const LineSplitter().convert(
        result.stdout.toString(),
      )) {
        final file = File(match.trim());
        if (file.existsSync() &&
            File(path(file.parent.path, 'vcruntime140.dll')).existsSync()) {
          return (compiler: compiler, runtime: file.parent.path);
        }
      }
    }
  }
  throw FormatException(
    'No encontré el runtime redistribuible de Visual C++ para $arch. '
    'Revisá Desktop development with C++ en Visual Studio Installer.',
  );
}

bool matchesLinuxDistribution(String requested) {
  final release = File('/etc/os-release');
  final match = release.existsSync()
      ? RegExp(
          r'^ID=["\x27]?([^"\x27\r\n]+)',
          multiLine: true,
        ).firstMatch(release.readAsStringSync())
      : null;
  final distro = match?.group(1)?.trim();
  final supported = switch (requested) {
    'Arch' => const {'arch', 'archarm'},
    _ => {requested.toLowerCase()},
  };
  return supported.contains(distro);
}

Future<File> compileLinuxContainer(
  Directory compilers,
  String distro,
  String arch,
  String version,
  String extension,
  Directory staging,
) async {
  final platform = arch == 'x64' ? 'linux/amd64' : 'linux/arm64';
  final base = switch (distro) {
    'Debian' => 'docker.io/library/debian:bookworm',
    'CentOS' => 'quay.io/centos/centos:stream9',
    'Arch' =>
      arch == 'arm64' ? 'arch-arm64' : 'docker.io/library/archlinux:base',
    _ => throw FormatException('Distribución Linux desconocida: $distro.'),
  };
  final docker = Platform.environment['ARCADE_DOCKER'] ?? 'docker';
  stdout.writeln('Compilando $distro $arch mediante Docker ($platform).');
  await run(docker, [
    'buildx',
    'build',
    '--platform',
    platform,
    '--file',
    path(compilers.path, 'Linux.Dockerfile'),
    '--build-arg',
    'ARCADE_LINUX_BASE=$base',
    '--build-arg',
    'ARCADE_LINUX_DISTRO=$distro',
    '--build-arg',
    'ARCADE_LINUX_ARCH=$arch',
    '--build-arg',
    'ARCADE_APP_VERSION=$version',
    if (Platform.environment['ARCADE_FLUTTER_VERSION'] case final version?) ...[
      '--build-arg',
      'ARCADE_FLUTTER_VERSION=$version',
    ],
    '--output',
    'type=local,dest=${staging.path}',
    compilers.parent.path,
  ]);
  return File(path(staging.path, 'bundle.$extension'));
}

typedef SigningFiles = ({File keystore, File password});

Future<Map<String, String>> androidSigning(
  Directory compilers,
  String entry, {
  required bool requireExisting,
}) async {
  final other = entry.startsWith('Windows') ? 'Unix' : 'Windows';
  final primary = Directory(path(compilers.path, '$entry/dev_keys'));
  final alternate = Directory(path(compilers.path, '$other/Android/dev_keys'));
  SigningFiles files(Directory directory) => (
    keystore: File(path(directory.path, 'arcade.p12')),
    password: File(path(directory.path, 'password.txt')),
  );
  final local = files(primary);
  final shared = files(alternate);
  bool hasPair(SigningFiles pair) {
    final key = pair.keystore.existsSync();
    final password = pair.password.existsSync();
    if (key != password) {
      throw FormatException(
        'Firma incompleta en ${pair.keystore.parent.path}. Restaurá los dos archivos de la firma original.',
      );
    }
    return key;
  }

  final hasLocal = hasPair(local);
  final hasShared = hasPair(shared);
  if (hasLocal &&
      hasShared &&
      (base64Encode(local.keystore.readAsBytesSync()) !=
              base64Encode(shared.keystore.readAsBytesSync()) ||
          local.password.readAsStringSync().trim() !=
              shared.password.readAsStringSync().trim())) {
    throw const FormatException(
      'Los dos directorios dev_keys contienen firmas diferentes. Conservá el par original de distribución en uno solo.',
    );
  }
  if (!hasLocal && !hasShared) {
    if (requireExisting) {
      throw const FormatException(
        'Prepará la clave de distribución de Android antes de compilar una release.',
      );
    }
    await generateSigning(primary, local);
  }
  final selected = hasShared && !hasLocal ? shared : local;
  final password = selected.password.readAsStringSync().trim();
  if (password.isEmpty) {
    throw const FormatException(
      'El archivo password.txt de la firma Android está vacío.',
    );
  }
  return {
    'ARCADE_ANDROID_KEYSTORE': selected.keystore.path,
    'ARCADE_ANDROID_STORE_PASSWORD': password,
  };
}

Future<void> generateSigning(
  Directory destination,
  SigningFiles finalFiles,
) async {
  final random = Random.secure();
  final password = base64UrlEncode(
    List.generate(32, (_) => random.nextInt(256)),
  );
  final temp = destination.parent.createTempSync('.dev_keys-');
  try {
    if (!Platform.isWindows) await run('chmod', ['700', temp.path]);
    final temporaryKey = path(temp.path, 'arcade.p12');
    final javaHome = Platform.environment['JAVA_HOME'];
    final keytoolName = Platform.isWindows ? 'keytool.exe' : 'keytool';
    final keytool = javaHome == null || javaHome.isEmpty
        ? keytoolName
        : path(javaHome, 'bin/$keytoolName');
    await run(
      keytool,
      [
        '-genkeypair',
        '-alias',
        'arcade',
        '-keyalg',
        'RSA',
        '-keysize',
        '4096',
        '-validity',
        '10000',
        '-dname',
        'CN=ARCAde',
        '-storetype',
        'PKCS12',
        '-keystore',
        temporaryKey,
        '-storepass:env',
        'ARCADE_ANDROID_STORE_PASSWORD',
        '-noprompt',
      ],
      environment: {'ARCADE_ANDROID_STORE_PASSWORD': password},
    );
    final temporaryPassword = File(path(temp.path, 'password.txt'))
      ..writeAsStringSync('$password\n', flush: true);
    if (!destination.existsSync()) {
      temp.renameSync(destination.path);
    } else {
      if (!Platform.isWindows) await run('chmod', ['700', destination.path]);
      temporaryPassword.renameSync(finalFiles.password.path);
      File(temporaryKey).renameSync(finalFiles.keystore.path);
    }
    stdout.writeln(
      'Firma Android creada en ${destination.path}. Guardá un respaldo privado de los dos archivos.',
    );
  } finally {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  }
}

Future<void> run(
  String executable,
  List<String> args, {
  String? workingDirectory,
  Map<String, String>? environment,
  bool shell = false,
}) async {
  final process = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
    environment: environment,
    runInShell: shell,
    mode: ProcessStartMode.inheritStdio,
  );
  final result = await process.exitCode;
  if (result != 0) {
    throw ProcessException(
      executable,
      args,
      'El comando terminó con código $result.',
      result,
    );
  }
}
