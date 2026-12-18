import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutternaut/src/bridge/handlers/health_handler.dart';

// The package version IS the bridge protocol version (from 1.12.0). An app
// that updates the package then sees its pubspec.lock change, and a build
// shows which bridge it carries. These three must move together: the
// `version:` of pubspec.yaml, `HealthHandler.protocolVersion` (what
// `GET /health` answers and the engine gates features on), and the first
// section of CHANGELOG.md.
//
// `flutter test` runs with the package root as the working directory.

String _read(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    fail('$path not found in ${Directory.current.path}: run the tests from '
        'the package root (packages/flutternaut)');
  }
  return file.readAsStringSync();
}

void main() {
  test('pubspec.yaml version is the bridge protocol version', () {
    final match = RegExp(r'^version:\s*(\S+)\s*$', multiLine: true)
        .firstMatch(_read('pubspec.yaml'));
    expect(match, isNotNull, reason: 'pubspec.yaml has no "version:" line');
    expect(
      match!.group(1),
      HealthHandler.protocolVersion,
      reason: 'bump pubspec.yaml "version" and HealthHandler.protocolVersion '
          'together: an app tells which bridge it has by the package version',
    );
  });

  test('the protocol version is a plain MAJOR.MINOR.PATCH', () {
    expect(
      HealthHandler.protocolVersion,
      matches(RegExp(r'^\d+\.\d+\.\d+$')),
      reason: 'a pre-release or build suffix cannot be a package version '
          'the engine compares',
    );
  });

  test('CHANGELOG.md opens with a section for the protocol version', () {
    final heading = RegExp(r'^## (\S+)', multiLine: true)
        .firstMatch(_read('CHANGELOG.md'));
    expect(heading, isNotNull, reason: 'CHANGELOG.md has no "## " section');
    expect(
      heading!.group(1),
      HealthHandler.protocolVersion,
      reason: 'every protocol change gets a CHANGELOG section named after '
          'it, above the older ones',
    );
  });
}
