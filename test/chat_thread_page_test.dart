import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wachbuch_mobile/screens/chat_thread_page.dart';
import 'package:wachbuch_mobile/state/chat_history_store.dart';
import 'package:wachbuch_mobile/state/chat_room.dart';
import 'package:wachbuch_mobile/state/crypto_session.dart';

import 'chat_plus_server.dart';
import 'test_localization.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ChatPlusServer server;
  Completer<void>? blockedWrite;
  const prefsChannel = MethodChannel('plugins.flutter.io/shared_preferences');

  setUp(() async {
    ChatHistoryStore.root = Directory.systemTemp.createTempSync('chat-page-test');
    FlutterSecureStorage.setMockInitialValues({});
    blockedWrite = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(prefsChannel, (call) async {
      if (call.method == 'getAll' || call.method == 'getAllWithParameters') {
        return <String, Object>{};
      }
      if (call.method == 'setString') {
        final block = blockedWrite;
        if (block != null) await block.future;
        return true;
      }
      return true;
    });
    server = ChatPlusServer();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(prefsChannel, null);
    ChatHistoryStore.clearAll();
  });

  testWidgets('Schlüsselentscheidung nach dem Verlassen: kein setState',
      (tester) async {
    await SharedPreferences.getInstance();
    server.receive('Hallo');
    final api = server.api();
    await api.me();
    final session = CryptoSession()..unlockWith(ownPrivateJwk);
    await tester.pumpWidget(localizedApp(
      home: ChatThreadPage(
        api: api,
        session: session,
        room: const ChatRoom.station(),
        title: 'Wache',
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Hallo'), findsOneWidget);

    server.keys[2] = maraJwk;
    server.receive('Neu');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    final decide = find.text('Ohne Vergleich verwenden');
    expect(decide, findsOneWidget);
    await tester.ensureVisible(decide);
    await tester.pumpAndSettle();

    final block = blockedWrite = Completer<void>();
    await tester.tap(decide);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    block.complete();
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
  });
}
