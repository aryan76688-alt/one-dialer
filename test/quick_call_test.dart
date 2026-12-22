import 'package:dialer/core/prefs/dialer_prefs.dart';
import 'package:dialer/core/telecom/call_info.dart';
import 'package:dialer/core/telecom/telecom_bridge.dart';
import 'package:dialer/features/keypad/keypad_screen.dart';
import 'package:dialer/features/recents/call_log.dart';
import 'package:dialer/features/recents/call_log_repository.dart';
import 'package:dialer/l10n/app_localizations.dart';
import 'package:dialer/widgets/call_glyph.dart';
import 'package:dialer/widgets/place_call.dart';
import 'package:dialer/widgets/swipe_action.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() => SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty());

  test('swipe to call is on by default, row call button is off, and a tap can be set to call', () async {
    final prefs = DialerPrefs.instance;
    addTearDown(() {
      prefs.recentTap.value = 'details';
      prefs.swipeToCall.value = true;
    });
    await prefs.loadChoices();
    expect((prefs.rowCallButton.value, prefs.swipeToCall.value), (false, true));

    await SharedPreferencesAsync().setString('recent_tap', 'call');
    await prefs.setSwipeToCall(false);
    prefs.swipeToCall.value = true;
    await prefs.loadChoices();
    expect((prefs.recentTap.value, prefs.swipeToCall.value), ('call', false));
  });

  test('the swipe and call button styles default to samsung and tint and ignore unknown ones', () async {
    final prefs = DialerPrefs.instance;
    addTearDown(() {
      prefs.swipeStyle.value = 'samsung';
      prefs.callButtonStyle.value = 'tint';
    });
    await prefs.loadChoices();
    expect((prefs.swipeStyle.value, prefs.callButtonStyle.value), ('samsung', 'tint'));

    // A style from an earlier test build (Colour wash) falls back to Samsung.
    await SharedPreferencesAsync().setString('swipe_style', 'wash');
    await prefs.setCallButtonStyle('lit');
    prefs.callButtonStyle.value = 'tint';
    await prefs.loadChoices();
    expect((prefs.swipeStyle.value, prefs.callButtonStyle.value), ('samsung', 'lit'));

    // An older install's persisted `pill` migrates once to `samsung`, then explicit choices stick.
    await SharedPreferencesAsync().setString('swipe_style', 'pill');
    await prefs.loadChoices();
    expect(prefs.swipeStyle.value, 'samsung');

    await prefs.setSwipeStyle('pill');
    prefs.swipeStyle.value = 'samsung';
    await prefs.loadChoices();
    expect(prefs.swipeStyle.value, 'pill');
  });

  testWidgets('cancelled tiny swipe and small jitter leave no peeking edge highlight', (tester) async {
    for (final style in const ['samsung', 'pill']) {
      DialerPrefs.instance.swipeStyle.value = style;
      addTearDown(() => DialerPrefs.instance.swipeStyle.value = 'samsung');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SwipeAction(
                onCall: () {},
                onMessage: () {},
                child: const SizedBox(height: 60, width: 320, child: Text('row')),
              ),
            ),
          ),
        ),
      );
      final g = await tester.startGesture(tester.getCenter(find.text('row')));
      await g.moveBy(const Offset(10, 0));
      await tester.pump();
      await g.cancel();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('glass')), findsNothing);
      expect(find.text('Call'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final style in DialerPrefs.swipeStyles) {
    testWidgets('a $style swipe past a third of the row calls (right) or messages (left); a short one does nothing', (
      tester,
    ) async {
      DialerPrefs.instance.swipeStyle.value = style;
      addTearDown(() => DialerPrefs.instance.swipeStyle.value = 'samsung');
      final done = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SwipeAction(
              onCall: () => done.add('call'),
              onMessage: () => done.add('message'),
              child: const SizedBox(height: 60, width: double.infinity, child: Text('row')),
            ),
          ),
        ),
      );
      final width = tester.getSize(find.byType(SwipeAction)).width;
      await tester.drag(find.text('row'), Offset(width * 0.2, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.text('row'), Offset(width * 0.5, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.text('row'), Offset(-width * 0.5, 0));
      await tester.pumpAndSettle();
      expect(done, ['call', 'message']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('samsung swipe style shows Call / Message and triggers onCall / onMessage past threshold', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    DialerPrefs.instance.swipeStyle.value = 'samsung';
    addTearDown(() => DialerPrefs.instance.swipeStyle.value = 'samsung');
    try {
    final done = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SwipeAction(
            onCall: () => done.add('call'),
            onMessage: () => done.add('message'),
            child: const SizedBox(height: 60, width: double.infinity, child: Text('row')),
          ),
        ),
      ),
    );
    final width = tester.getSize(find.byType(SwipeAction)).width;

    final right = await tester.startGesture(tester.getCenter(find.text('row')));
    await right.moveBy(const Offset(25, 0));
    await right.moveBy(Offset(width * 0.5, 0));
    await tester.pump();
    expect(find.text('Call'), findsOneWidget);
    expect(find.bySemanticsLabel('Call'), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (w) => (w is CallGlyph && w.icon == Icons.call_rounded) || (w is Icon && w.icon == Icons.call_rounded),
      ),
      findsWidgets,
    );
    await right.up();
    await tester.pumpAndSettle();
    expect(done, ['call']);

    final left = await tester.startGesture(tester.getCenter(find.text('row')));
    await left.moveBy(const Offset(-25, 0));
    await left.moveBy(Offset(-width * 0.5, 0));
    await tester.pump();
    expect(find.text('Message'), findsOneWidget);
    expect(find.bySemanticsLabel('Message'), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (w) => (w is CallGlyph && w.icon == Icons.chat_rounded) || (w is Icon && w.icon == Icons.chat_rounded),
      ),
      findsWidgets,
    );
    await left.up();
    await tester.pumpAndSettle();
    expect(done, ['call', 'message']);
    expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  group('recent SIM', () {
    final repo = CallLogRepository.instance;
    final native = <MethodCall>[];
    String? defaultSim;
    CallLogEntry call(int id, String number, String? sim) =>
        CallLogEntry(id: id, number: number, type: CallType.outgoing, date: DateTime(2026, 11, 22), simId: sim);

    setUp(() {
      native.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.syedarhamraza.dialer/telecom'),
        (c) async {
          native.add(c);
          if (c.method == 'getSims') {
            return [
              {'id': 'sim1', 'label': 'Personal', 'isDefault': defaultSim == 'sim1'},
              {'id': 'sim2', 'label': 'Work', 'isDefault': defaultSim == 'sim2'},
            ];
          }
          return null;
        },
      );
    });
    tearDown(() {
      repo.calls.value = const [];
      DialerPrefs.instance.simChoice.value = 'phone';
      DialerPrefs.instance.swipeSim.value = 'calls';
      defaultSim = null;
    });

    test('is the SIM the number last used, else none', () {
      repo.calls.value = [
        call(3, '0300 7654321', 'sim1'),
        call(2, '+92 300 1234567', 'sim2'),
        call(1, '03001234567', 'sim1'),
      ];
      expect(repo.recentSim('03001234567'), 'sim2');
      expect(repo.recentSim('0311 0000000'), isNull); // never called: asks, not another number's SIM
      repo.calls.value = [call(1, '03001234567', null)];
      expect(repo.recentSim('03001234567'), isNull);
    });

    testWidgets("swipe to call on Use the recent SIM uses it without the SIM menu, and so do calls", (tester) async {
      repo.calls.value = [call(1, '03001234567', 'sim2')];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: Text('page')),
        ),
      );
      final context = tester.element(find.text('page'));
      Object? simOf(Iterable<MethodCall> calls) => calls.lastWhere((c) => c.method == 'placeCall').arguments['simId'];

      await tester.runAsync(() => placeCall(context, '03001234567', rule: 'recent'));
      expect(simOf(native), 'sim2');

      native.clear();
      DialerPrefs.instance.simChoice.value = 'recent';
      await tester.runAsync(() => placeCall(context, '03001234567'));
      expect(simOf(native), 'sim2');
      expect(find.text('Personal'), findsNothing); // no SIM menu
    });

    testWidgets('a SIM no longer in the phone is never used', (tester) async {
      repo.calls.value = [call(1, '03001234567', 'gone')];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: Text('page')),
        ),
      );
      final context = tester.element(find.text('page'));
      // Falls through to the SIM menu (two SIMs, no default); nothing is placed until a pick.
      unawaited(placeCall(context, '03001234567', rule: 'recent'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Personal'), findsOneWidget);
      expect(native.where((c) => c.method == 'placeCall'), isEmpty);
    });

    testWidgets('a swipe on Same as keypad and contacts asks when calls ask', (tester) async {
      DialerPrefs.instance.simChoice.value = 'menu';
      repo.calls.value = [call(1, '03001234567', 'sim1')];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: Text('page')),
        ),
      );
      final context = tester.element(find.text('page'));
      unawaited(placeCall(context, '03001234567', rule: DialerPrefs.instance.swipeSim.value));
      await tester.pumpAndSettle();
      expect(find.textContaining('Personal'), findsOneWidget);
      expect(native.where((c) => c.method == 'placeCall'), isEmpty);
    });

    testWidgets('Same as phone follows the default SIM; Ask every time and Always SIM override it', (tester) async {
      defaultSim = 'sim1';
      repo.calls.value = [call(1, '03001234567', 'sim2')];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: Text('page')),
        ),
      );
      final context = tester.element(find.text('page'));
      Iterable<MethodCall> placed() => native.where((c) => c.method == 'placeCall');

      // Same as phone: Telecom's default, no menu; a swipe that follows calls too.
      await tester.runAsync(() => placeCall(context, '03001234567'));
      await tester.runAsync(() => placeCall(context, '03001234567', rule: 'calls'));
      expect(placed().map((c) => c.arguments['simId']), [null, null]);

      native.clear();
      DialerPrefs.instance.simChoice.value = 'sim:sim2';
      await tester.runAsync(() => placeCall(context, '03001234567'));
      expect(placed().single.arguments['simId'], 'sim2');

      // Ask every time asks even with a default; a swipe set to the recent SIM takes it instead.
      native.clear();
      DialerPrefs.instance.simChoice.value = 'menu';
      await tester.runAsync(() => placeCall(context, '03001234567', rule: 'recent'));
      expect(placed().single.arguments['simId'], 'sim2');
      native.clear();
      // The SIM list kept from the calls above was read in real time; read it again in fake time.
      TelecomBridge.instance.getSims().ignore();
      await tester.pump();
      unawaited(placeCall(context, '03001234567'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Personal'), findsOneWidget);
      expect(placed(), isEmpty);
    });
  });

  test('the old "Choose SIM and call" tap becomes Call on Ask every time', () async {
    await SharedPreferencesAsync().setString('recent_tap', 'sim');
    final prefs = DialerPrefs.instance;
    await prefs.loadChoices();
    expect((prefs.recentTap.value, prefs.tapSim.value), ('call', 'menu'));
    prefs.recentTap.value = 'details';
    prefs.tapSim.value = 'calls';
  });

  test('the SIM rule survives a restart', () async {
    final prefs = DialerPrefs.instance;
    for (final rule in ['recent', 'menu', 'sim:a|1', 'phone']) {
      await prefs.setSimChoice(rule);
      prefs.simChoice.value = 'x';
      await prefs.loadChoices();
      expect(prefs.simChoice.value, rule);
    }
  });

  test("an old Ask every time (no keypad buttons) keeps its look after the update", () async {
    final prefs = DialerPrefs.instance;
    final store = SharedPreferencesAsync();
    await store.remove('sim_call');
    await store.remove('keypad_sim_buttons');
    await store.setString('sim_choice', 'menu');
    prefs.simChoice.value = 'phone'; // the default, which the old choice leaves alone
    await prefs.loadChoices();
    expect(prefs.simChoice.value, 'phone');
    expect(prefs.keypadSimButtons.value, isFalse);
    prefs.keypadSimButtons.value = null;
  });

  test("the keypad's two Call buttons follow their own switch, whatever SIM cards says", () {
    final prefs = DialerPrefs.instance;
    addTearDown(() {
      prefs.keypadSimButtons.value = null;
      prefs.simChoice.value = 'phone';
    });
    SimCard sim(String id, {bool isDefault = false}) =>
        SimCard(id: id, label: id, color: const Color(0xFF000000), isDefault: isDefault);
    final asking = [sim('a'), sim('b')];
    final withDefault = [sim('a', isDefault: true), sim('b')];
    // Not chosen yet: only where calls ask, as before.
    expect(keypadTwoCallButtons(asking), isTrue);
    expect(keypadTwoCallButtons(withDefault), isFalse);
    // Chosen: on or off whatever the SIM rule; never with one SIM.
    prefs.keypadSimButtons.value = true;
    prefs.simChoice.value = 'recent';
    expect(keypadTwoCallButtons(withDefault), isTrue);
    expect(keypadTwoCallButtons([sim('a')]), isFalse);
    prefs.keypadSimButtons.value = false;
    prefs.simChoice.value = 'menu';
    expect(keypadTwoCallButtons(asking), isFalse);
  });

  test('a saved Pill or Glass call button, both removed, falls back to Soft tint', () async {
    final prefs = DialerPrefs.instance;
    for (final gone in ['pill', 'glass']) {
      await prefs.setCallButtonStyle(gone); // as an earlier beta saved it
      await prefs.loadChoices();
      expect(prefs.callButtonStyle.value, 'tint');
    }
  });

  test('blurBackground, blurStrength, keypadSpacing and swipe action map persist across reload', () async {
    final prefs = DialerPrefs.instance;
    addTearDown(() async {
      await prefs.setBlurBackground(true);
      await prefs.setBlurStrength('medium');
      await prefs.setKeypadSpacing('compact');
      await prefs.setSwipeRightAction('call');
      await prefs.setSwipeLeftAction('message');
    });
    await prefs.setBlurBackground(false);
    await prefs.setBlurStrength('strong');
    await prefs.setKeypadSpacing('spacious');
    await prefs.setSwipeRightAction('whatsappCall');
    await prefs.setSwipeLeftAction('whatsappMessage');

    prefs.blurBackground.value = true;
    prefs.blurStrength.value = 'medium';
    prefs.keypadSpacing.value = 'compact';
    prefs.swipeRightAction.value = 'call';
    prefs.swipeLeftAction.value = 'message';

    await prefs.loadAppearance();
    await prefs.loadChoices();

    expect(prefs.blurBackground.value, isFalse);
    expect(prefs.blurStrength.value, 'strong');
    expect(prefs.keypadSpacing.value, 'spacious');
    expect(prefs.swipeRightAction.value, 'whatsappCall');
    expect(prefs.swipeLeftAction.value, 'whatsappMessage');
  });

  testWidgets('swipe action map routes right/left swipes to configured WhatsApp callbacks', (tester) async {
    final prefs = DialerPrefs.instance;
    prefs.swipeRightAction.value = 'whatsappCall';
    prefs.swipeLeftAction.value = 'whatsappMessage';
    addTearDown(() {
      prefs.swipeRightAction.value = 'call';
      prefs.swipeLeftAction.value = 'message';
    });
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SwipeAction(
            onCall: () => events.add('call'),
            onMessage: () => events.add('sms'),
            onWhatsAppCall: () => events.add('wa_call'),
            onWhatsAppMessage: () => events.add('wa_msg'),
            child: const SizedBox(height: 60, width: double.infinity, child: Text('row')),
          ),
        ),
      ),
    );
    final width = tester.getSize(find.byType(SwipeAction)).width;
    await tester.drag(find.text('row'), Offset(width * 0.5, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.text('row'), Offset(-width * 0.5, 0));
    await tester.pumpAndSettle();
    expect(events, ['wa_call', 'wa_msg']);
  });
}
