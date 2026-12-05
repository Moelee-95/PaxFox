import 'dart:io';

/// Checked local APKs by default; --store requires the private upload key.
Future<void> main(List<String> arguments) async {
  if (arguments.any((value) => value != '--store')) {
    stderr.writeln('Usage: dart run tool/build_release.dart [--store]');
    exitCode = 64;
    return;
  }
  final root = File.fromUri(Platform.script).parent.parent;
  final store = arguments.contains('--store');
  if (store && !File('${root.path}/android/key.properties').existsSync()) {
    stderr.writeln(
      'Store builds require android/key.properties. See docs/RELEASING.md.',
    );
    exitCode = 1;
    return;
  }
  final steps = [
    ['pub', 'get'],
    ['analyze'],
    ['test', '--concurrency=2'],
    if (store)
      ['build', 'appbundle', '--release']
    else
      ['build', 'apk', '--release', '--split-per-abi'],
  ];
  for (final arguments in steps) {
    final process = await Process.start(
      'flutter',
      arguments,
      workingDirectory: root.path,
      runInShell: Platform.isWindows,
      mode: ProcessStartMode.inheritStdio,
    );
    final code = await process.exitCode;
    if (code != 0) {
      exitCode = code;
      return;
    }
  }
}
