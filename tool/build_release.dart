// Build release tanpa kredensial demo di dalam bundle.
//
// `.env` di-bundle sebagai asset (lihat pubspec.yaml), jadi semua isinya ikut
// masuk ke APK/AAB/IPA (termasuk patch Shorebird) dan bisa dibaca siapa pun
// yang membongkar file tersebut. Script ini menghapus sementara baris
// USERNAME_DEFAULT / PASSWORD_DEFAULT (termasuk yang di-comment) dari `.env`,
// menjalankan `flutter build` atau `shorebird <release|patch>`, lalu
// mengembalikan `.env` seperti semula, juga ketika build gagal.
//
// Jalankan:
//   dart run tool/build_release.dart appbundle --release
//   dart run tool/build_release.dart apk --release --target-platform=android-arm64
//   dart run tool/build_release.dart --shorebird release android
//   dart run tool/build_release.dart --shorebird patch android

// ignore_for_file: avoid_print

import 'dart:io';

const _strippedKeys = ['USERNAME_DEFAULT', 'PASSWORD_DEFAULT'];
const _shorebirdFlag = '--shorebird';
const _shorebirdPlaceholder = '[your-shorebird-app-id]';

class BuildCommand {
  const BuildCommand({
    required this.executable,
    required this.arguments,
    required this.isShorebird,
  });

  final String executable;
  final List<String> arguments;
  final bool isShorebird;
}

/// Parses CLI args into the underlying `flutter build` or `shorebird` command.
/// Returns `null` when arguments are missing or invalid.
BuildCommand? parseBuildCommand(List<String> args) {
  if (args.isEmpty) return null;
  if (args.first == _shorebirdFlag) {
    final shorebirdArgs = args.sublist(1);
    if (shorebirdArgs.isEmpty) return null;
    return BuildCommand(
      executable: 'shorebird',
      arguments: shorebirdArgs,
      isShorebird: true,
    );
  }
  return BuildCommand(
    executable: 'flutter',
    arguments: ['build', ...args],
    isShorebird: false,
  );
}

/// Validates Shorebird configuration in [projectDir] before invoking the CLI.
/// Returns an error message when invalid, or `null` when ready.
String? validateShorebirdConfig(Directory projectDir) {
  final shorebirdFile = File('${projectDir.path}/shorebird.yaml');
  if (!shorebirdFile.existsSync()) {
    return 'File shorebird.yaml tidak ditemukan. '
        'Jalankan `shorebird init` atau salin shorebird.yaml.example ke shorebird.yaml lalu isi app_id.';
  }

  final shorebirdContent = shorebirdFile.readAsStringSync();
  final appIdMatch = RegExp(
    r'^\s*app_id\s*:\s*([^\r\n#]+)',
    multiLine: true,
  ).firstMatch(shorebirdContent);
  final rawAppId = appIdMatch
      ?.group(1)
      ?.trim()
      .replaceAll('"', '')
      .replaceAll("'", '');
  if (rawAppId == null ||
      rawAppId.isEmpty ||
      rawAppId.contains(_shorebirdPlaceholder)) {
    return 'app_id pada shorebird.yaml belum dikonfigurasi dengan benar. '
        'Jalankan `shorebird init` atau isi app_id dari Shorebird Console.';
  }

  final pubspecFile = File('${projectDir.path}/pubspec.yaml');
  if (pubspecFile.existsSync()) {
    final pubspecContent = pubspecFile.readAsStringSync();
    final hasShorebirdAsset = RegExp(
      r'^\s*-\s*shorebird\.yaml\b',
      multiLine: true,
    ).hasMatch(pubspecContent);
    if (!hasShorebirdAsset) {
      return 'Asset `- shorebird.yaml` belum terdaftar di pubspec.yaml. '
          'Uncomment baris `- shorebird.yaml` di bagian flutter.assets atau jalankan `shorebird init`.';
    }
  }

  return null;
}

({String content, int removedCount}) stripDemoCredentials(String envContent) {
  final keyPattern = RegExp(r'^\s*#?\s*(' + _strippedKeys.join('|') + r')\s*=');
  final lines = envContent.split('\n');
  final kept = lines.where((line) => !keyPattern.hasMatch(line)).toList();
  return (content: kept.join('\n'), removedCount: lines.length - kept.length);
}

Future<void> main(List<String> args) async {
  final command = parseBuildCommand(args);
  if (command == null) {
    print('Usage:');
    print(
      '  dart run tool/build_release.dart <apk|appbundle|ipa> [flutter build args]',
    );
    print(
      '  dart run tool/build_release.dart --shorebird <release|patch> <android|ios> [shorebird args]',
    );
    exit(64);
  }

  final projectDir = File(Platform.script.toFilePath()).parent.parent;
  final envFile = File('${projectDir.path}/.env');
  final backupFile = File('${projectDir.path}/.env.build-backup');

  if (command.isShorebird) {
    final shorebirdError = validateShorebirdConfig(projectDir);
    if (shorebirdError != null) {
      print('❌ $shorebirdError');
      exit(1);
    }
  }

  if (backupFile.existsSync()) {
    print(
      '❌ ${backupFile.path} masih ada dari build sebelumnya yang terputus.',
    );
    print(
      '   Periksa isinya, kembalikan ke .env bila perlu, lalu hapus file tersebut.',
    );
    exit(1);
  }
  if (!envFile.existsSync()) {
    print('❌ File .env tidak ditemukan!');
    exit(1);
  }

  final original = envFile.readAsStringSync();
  final stripped = stripDemoCredentials(original);

  envFile.copySync(backupFile.path);
  var exitCode = 1;
  try {
    envFile.writeAsStringSync(stripped.content);
    print(
      '🔒 ${stripped.removedCount} baris kredensial demo dihapus sementara dari .env',
    );

    final process = await Process.start(
      command.executable,
      command.arguments,
      workingDirectory: projectDir.path,
      runInShell: true,
      mode: ProcessStartMode.inheritStdio,
    );
    exitCode = await process.exitCode;
  } finally {
    envFile.writeAsStringSync(original);
    backupFile.deleteSync();
    print('↩️  .env dikembalikan seperti semula');
  }
  exit(exitCode);
}
