import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Prüft XML-Grundgerüst: genau ein Wurzelelement, Tags sauber geschachtelt.
void expectWellFormedXml(String xml) {
  final doc = xml
      .replaceAll(RegExp(r'<\?.*?\?>', dotAll: true), '')
      .replaceAll(RegExp(r'<!DOCTYPE[^>]*>', dotAll: true), '')
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
  final stack = <String>[];
  var roots = 0;
  for (final match in RegExp(r'<(/?)([A-Za-z][\w:-]*)([^<>]*?)(/?)>').allMatches(doc)) {
    final closing = match.group(1) == '/';
    final name = match.group(2)!;
    final selfClosing = match.group(4) == '/';
    if (closing) {
      expect(stack, isNotEmpty, reason: 'schließendes </$name> ohne öffnendes Tag');
      expect(stack.removeLast(), name, reason: 'falsch geschlossenes Tag');
    } else if (selfClosing) {
      if (stack.isEmpty) roots++;
    } else {
      if (stack.isEmpty) roots++;
      stack.add(name);
    }
  }
  expect(stack, isEmpty, reason: 'nicht geschlossene Tags: $stack');
  expect(roots, 1, reason: 'XML braucht genau ein Wurzelelement');
}

void main() {
  test('iOS-App-Manifest: gültiges XML, UserDefaults mit CA92.1, kein Tracking', () async {
    final manifest = await File('ios/Runner/PrivacyInfo.xcprivacy').readAsString();

    expectWellFormedXml(manifest);
    expect(manifest, contains('<plist version="1.0">'));
    expect(manifest, contains('<key>NSPrivacyTracking</key>'));
    expect(manifest, matches(RegExp(r'<key>NSPrivacyTracking</key>\s*<false\s*/>')));
    expect(manifest, contains('<key>NSPrivacyAccessedAPITypes</key>'));
    expect(
      manifest,
      contains('<string>NSPrivacyAccessedAPICategoryUserDefaults</string>'),
    );
    expect(manifest, contains('<key>NSPrivacyAccessedAPITypeReasons</key>'));
    expect(manifest, matches(RegExp(r'<string>CA92\.1</string>')));
    // Keine Datenerhebung behaupten, solange das Manifest nur die API nennt.
    expect(manifest, isNot(contains('NSPrivacyCollectedDataTypes')));
  });

  test('iOS-Swift nutzt UserDefaults, also muss das Manifest es mit Grund nennen', () async {
    final swiftFiles = Directory('ios/Runner')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.swift'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final usingDefaults = [
      for (final file in swiftFiles)
        if (file.readAsStringSync().contains('UserDefaults')) file.path,
    ];
    expect(usingDefaults, isNotEmpty, reason: 'AppDelegate nutzt UserDefaults für den Push-Zustand');
    expect(usingDefaults, contains('ios/Runner/AppDelegate.swift'));

    final manifest = await File('ios/Runner/PrivacyInfo.xcprivacy').readAsString();
    expect(
      manifest,
      contains('<string>NSPrivacyAccessedAPICategoryUserDefaults</string>'),
      reason: 'UserDefaults in $usingDefaults braucht einen Required-Reason-Eintrag',
    );
    expect(manifest, contains('<string>CA92.1</string>'));
  });

  test('iOS-Manifest liegt in der Resources-Phase von Runner, nicht RunnerTests', () async {
    final project = await File('ios/Runner.xcodeproj/project.pbxproj').readAsString();
    final fileRef = RegExp(
      r'([0-9A-F]{24}) /\* PrivacyInfo\.xcprivacy \*/ = \{isa = PBXFileReference; '
      r'lastKnownFileType = text\.xml; path = PrivacyInfo\.xcprivacy; sourceTree = "<group>"; \};',
    ).firstMatch(project);
    expect(fileRef, isNotNull, reason: 'PBXFileReference mit text.xml fehlt');
    final refId = fileRef!.group(1)!;

    final buildFile = RegExp(
      r'([0-9A-F]{24}) /\* PrivacyInfo\.xcprivacy in Resources \*/ = \{isa = PBXBuildFile; '
      r'fileRef = ([0-9A-F]{24}) /\* PrivacyInfo\.xcprivacy \*/; \};',
    ).firstMatch(project);
    expect(buildFile, isNotNull, reason: 'PBXBuildFile in Resources fehlt');
    expect(buildFile!.group(2), refId);
    final buildId = buildFile.group(1)!;

    final group = RegExp(r'/\* Runner \*/ = \{\s*isa = PBXGroup;.*?\n\t\t\};', dotAll: true)
        .firstMatch(project)!
        .group(0)!;
    expect(group, contains('$refId /* PrivacyInfo.xcprivacy */,'));

    final runnerResources = RegExp(
      r'97C146EC1CF9000F007C117D /\* Resources \*/ = \{.*?\n\t\t\};',
      dotAll: true,
    ).firstMatch(project)!.group(0)!;
    expect(runnerResources, contains('$buildId /* PrivacyInfo.xcprivacy in Resources */,'));

    final runnerTestsResources = RegExp(
      r'331C807F294A63A400263BE5 /\* Resources \*/ = \{.*?\n\t\t\};',
      dotAll: true,
    ).firstMatch(project)!.group(0)!;
    expect(runnerTestsResources, isNot(contains('PrivacyInfo.xcprivacy')));
  });
}
