import 'package:native_toolchain_c/native_toolchain_c.dart';
import 'package:logging/logging.dart';
import 'package:hooks/hooks.dart';
import 'package:code_assets/code_assets.dart';

/// Build script for compiling native C++ code for arduino_link.
///
/// This script:
/// - Compiles C++ sources with consistent naming across architectures
/// - Applies visibility attributes on POSIX platforms
/// - Ensures no architecture suffixes to prevent lipo merge errors on Apple
void main(List<String> args) async {
  await build(args, (input, output) async {
    // Use a constant library name without architecture suffixes
    const libraryName = 'just_arduino_link';

    final targetOS = input.config.code.targetOS;
    final isApple = targetOS == OS.iOS || targetOS == OS.macOS;
    final isWindows = targetOS == OS.windows;
    final isAndroid = targetOS == OS.android;

    // Configure C++ compiler flags
    final cppFlags = <String>['-std=c++17', '-fPIC'];

    // POSIX visibility settings to prevent symbol stripping
    if (!isWindows) {
      cppFlags.addAll(['-fvisibility=hidden', '-fvisibility-inlines-hidden']);
    }

    // Apple-specific: Avoid architecture suffix in output name
    if (isApple) {
      cppFlags.add('-DTARGET_OS_APPLE=1');
    }

    // Android-specific flags
    if (isAndroid) {
      cppFlags.add('-DTARGET_OS_ANDROID=1');
    }

    // Windows-specific flags
    if (isWindows) {
      cppFlags.add('-DTARGET_OS_WINDOWS=1');
      cppFlags.add('-DBUILDING_DLL=1');
    }

    // Linux-specific flags
    final isLinux = targetOS == OS.linux;
    if (isLinux) {
      cppFlags.add('-DTARGET_OS_LINUX=1');
    }

    // Determine sources based on platform
    final sources = <String>['src/just_arduino_link.cpp', 'src/cobs.cpp'];

    // Add platform-specific sources
    if (isAndroid) {
      sources.add('src/android_usb.cpp');
    }

    final cbuilder = CBuilder.library(
      name: libraryName,
      assetName: '${libraryName}_bindings_generated.dart',
      sources: sources,
      flags: cppFlags,
      language: Language.cpp,
    );

    await cbuilder.run(
      input: input,
      output: output,
      logger: Logger('')
        ..level = Level.ALL
        ..onRecord.listen((record) => print(record.message)),
    );
  });
}
