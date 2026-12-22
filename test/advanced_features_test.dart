import 'package:dialer/app/floating_call_bubble.dart';
import 'package:dialer/app/post_call_pill.dart';
import 'package:dialer/core/calling/dialing_rules.dart';
import 'package:dialer/core/contacts/contacts_repository.dart';
import 'package:dialer/core/export/dialer_export.dart';
import 'package:dialer/core/prefs/dialer_prefs.dart';
import 'package:dialer/core/telecom/call_info.dart';
import 'package:dialer/features/blocking/blocking_repository.dart';
import 'package:dialer/features/blocking/blocking_screen.dart';
import 'package:dialer/features/keypad/t9.dart';
import 'package:dialer/features/recents/call_log.dart';
import 'package:dialer/features/recents/recents_analytics.dart';
import 'package:dialer/features/settings/dialing_settings_screen.dart';
import 'package:dialer/l10n/app_localizations.dart';
import 'package:dialer/theme/one_ui_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  });

  group('Per-SIM Dialing Rules', () {
    test('matches prefixes, wildcards, favorites and ignores disabled rules', () {
      final rules = [
        const SimDialingRule(id: '1', pattern: '+9179*', simId: 'sim-work'),
        const SimDialingRule(id: '2', pattern: '0300', simId: 'sim-2'),
        const SimDialingRule(id: '3', pattern: 'favorites', simId: 'sim-fav', isFavoriteGroup: true),
        const SimDialingRule(id: '4', pattern: '0311', simId: 'sim-off', enabled: false),
      ];
      final compiled = CompiledDialingRules.compile(rules);

      expect(compiled.resolve('+91 79 123456'), 'sim-work');
      expect(compiled.resolve('03001234567'), 'sim-2');
      expect(compiled.resolve('03211234567', isFavorite: true), 'sim-fav');
      expect(compiled.resolve('03111234567'), isNull);
    });

    test('DialerPrefs persists dialingRules, autoRedial, dynamicAccent and zeroJankMode', () async {
      final prefs = DialerPrefs.instance;
      addTearDown(() async {
        await prefs.setDialingRules(const []);
        await prefs.setAutoRedial(false);
        await prefs.setAutoRedialAttempts(3);
        await prefs.setDynamicAccent(false);
        await prefs.setZeroJankMode(false);
      });

      await prefs.setDialingRules([const SimDialingRule(id: 'r1', pattern: '+92', simId: 's1')]);
      await prefs.setAutoRedial(true);
      await prefs.setAutoRedialAttempts(5);
      await prefs.setDynamicAccent(true);
      await prefs.setZeroJankMode(true);

      prefs.dialingRules.value = const [];
      prefs.autoRedial.value = false;
      prefs.autoRedialAttempts.value = 3;
      prefs.dynamicAccent.value = false;
      prefs.zeroJankMode.value = false;

      await prefs.loadChoices();
      await prefs.loadAppearance();

      expect(prefs.dialingRules.value.length, 1);
      expect(prefs.dialingRules.value.first.simId, 's1');
      expect(prefs.autoRedial.value, isTrue);
      expect(prefs.autoRedialAttempts.value, 5);
      expect(prefs.dynamicAccent.value, isTrue);
      expect(prefs.zeroJankMode.value, isTrue);
    });
  });

  group('Fuzzy T9 & Extra/Note Search', () {
    test('finds company/nickname/notes and 1-edit-distance typos after exact matches', () {
      const entries = [
        T9Entry(id: '1', name: 'Amina', numbers: ['03001234567'], extraTerms: ['Acme', 'amina@work']),
        T9Entry(id: '2', name: 'Bilal', numbers: ['03219876543']),
      ];

      // Exact prefix match still wins.
      expect(t9Search('264', entries).map((m) => m.entry.id), ['1']);
      // Extra company token "Acme" -> 2263
      expect(t9Search('2263', entries).map((m) => m.entry.id), ['1']);
      // Call note search "invoice" -> 4686423
      final withNote = t9Search(
        '4686423',
        entries,
        noteTerms: (e) => e.id == '2' ? const ['Send invoice tomorrow'] : const [],
      );
      expect(withNote.map((m) => m.entry.id), ['2']);
      // 1-edit typo on "Bilal" (24525) -> "24925"
      expect(t9Search('24925', entries).map((m) => m.entry.id), ['2']);
    });
  });

  group('Recents Analytics & Exports', () {
    test('filters by SIM, date range, note presence and summarizes talk time', () {
      final now = DateTime(2026, 12, 16, 12, 0);
      final calls = [
        CallLogEntry(
          id: 1,
          number: '03001234567',
          name: 'Amina',
          type: CallType.outgoing,
          date: now.subtract(const Duration(hours: 2)),
          duration: const Duration(seconds: 90),
          simId: 'sim1',
        ),
        CallLogEntry(
          id: 2,
          number: '03211234567',
          name: 'Bilal',
          type: CallType.incoming,
          date: now.subtract(const Duration(days: 4)),
          duration: const Duration(seconds: 30),
          simId: 'sim2',
        ),
        CallLogEntry(
          id: 3,
          number: '03451234567',
          type: CallType.missed,
          date: now.subtract(const Duration(days: 20)),
          simId: 'sim1',
        ),
      ];

      final todaySim1 = RecentsAnalytics.filterCalls(
        calls,
        criteria: const RecentsFilterCriteria(simId: 'sim1', dateRange: CallDateRangeFilter.today),
        hideBlocked: true,
        isBlocked: (_) => false,
        hasNote: (_) => false,
        now: now,
      );
      expect(todaySim1.map((c) => c.id), [1]);

      final notedOnly = RecentsAnalytics.filterCalls(
        calls,
        criteria: const RecentsFilterCriteria(hasNoteOnly: true),
        hideBlocked: true,
        isBlocked: (_) => false,
        hasNote: (c) => c.id == 2,
        now: now,
      );
      expect(notedOnly.map((c) => c.id), [2]);

      final summary = RecentsAnalytics.summarize(
        calls,
        labelOf: (c) => c.name ?? c.number,
        keyOf: (c) => c.number,
      );
      expect(summary.totalCalls, 3);
      expect(summary.totalDuration, const Duration(seconds: 120));
      expect(summary.outgoingDuration, const Duration(seconds: 90));
      expect(summary.incomingDuration, const Duration(seconds: 30));
      expect(summary.missedCount, 1);
      expect(summary.perSimDurations['sim1'], const Duration(seconds: 90));
      expect(summary.topContacts.first.label, 'Amina');
    });

    test('exports calls to CSV/JSON and contact to vCard 3.0', () {
      final calls = [
        CallLogEntry(
          id: 10,
          number: '03001234567',
          name: 'Amina, QA',
          type: CallType.outgoing,
          date: DateTime.utc(2026, 12, 16, 10, 0),
          duration: const Duration(seconds: 45),
          simId: 'sim1',
        ),
      ];
      final csv = DialerExport.callsToCsv(calls, noteFor: (_) => 'Call "back"');
      expect(csv, contains('"Amina, QA"'));
      expect(csv, contains('"Call ""back"""'));

      final json = DialerExport.callsToJson(calls, noteFor: (_) => 'Follow up');
      expect(json, contains('"note": "Follow up"'));

      const contact = DialerContact(
        id: '1',
        name: 'Amina',
        numbers: ['03001234567'],
        labels: ['mobile'],
      );
      final vcf = DialerExport.contactToVCard(contact, emails: const ['a@example.com'], note: 'VIP');
      expect(vcf, contains('BEGIN:VCARD'));
      expect(vcf, contains('TEL;TYPE=MOBILE:03001234567'));
      expect(vcf, contains('EMAIL:a@example.com'));
      expect(vcf, contains('NOTE:VIP'));
    });
  });

  group('Conference & Pocket Lock Serialization', () {
    test('CallSnapshot parses conferenceChildren and pocketLocked', () {
      final snap = CallSnapshot.fromMap({
        'pocketLocked': true,
        'calls': [
          {
            'id': 'call-0',
            'state': 'active',
            'isConference': true,
            'conferenceChildren': [
              {
                'id': 'call-1',
                'name': 'Amina',
                'number': '03001234567',
                'state': 'active',
                'canDisconnect': true,
                'canSeparate': false,
              },
            ],
          },
        ],
      });
      expect(snap.pocketLocked, isTrue);
      expect(snap.calls.single.conferenceChildren.length, 1);
      final child = snap.calls.single.conferenceChildren.single;
      expect(child.id, 'call-1');
      expect(child.displayName, 'Amina');
      expect(child.canSeparate, isFalse);
      expect(child.canDisconnect, isTrue);
    });
  });

  group('New Widgets & Settings UI', () {
    testWidgets('FloatingCallBubble shows call name and sends mute/hangUp commands', (tester) async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.syedarhamraza.dialer/telecom'),
        (call) async {
          calls.add(call);
          return null;
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: OneUITheme.darkTheme,
          home: Scaffold(
            body: Stack(
              children: [
                FloatingCallBubble(
                  call: const CallInfo(id: 'call-9', state: CallState.active, name: 'Test Caller'),
                  muted: false,
                  bottomClearance: 80,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Test Caller'), findsOneWidget);
      await tester.tap(find.byTooltip('Mute'));
      await tester.tap(find.byTooltip('End'));
      await tester.pump();
      expect(calls.any((c) => c.method == 'setMuted'), isTrue);
      expect(calls.any((c) => c.method == 'hangUp'), isTrue);
    });

    testWidgets('PostCallActionPill renders Save/Note/Remind/Block and dismisses on close', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: OneUITheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: PostCallActionPill(
                number: '03001234567',
                displayName: '03001234567',
                isSavedContact: false,
                endedAt: DateTime(2026, 12, 16, 12),
                onDismiss: () => dismissed = true,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Note'), findsOneWidget);
      expect(find.text('Remind'), findsOneWidget);
      expect(find.text('Block'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
    });

    testWidgets('BlockCallsScreen and DialingRulesScreen render new controls', (tester) async {
      BlockingRepository.instance.rules.value = (blockHidden: false, blockNonContacts: false);
      BlockingRepository.instance.smartRules.value = (
        burstAllow: true,
        quietEnabled: true,
        quietStartMinutes: 23 * 60,
        quietEndMinutes: 7 * 60,
        quietAllowVips: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: OneUITheme.darkTheme,
          home: const BlockCallsScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Allow repeated unknown callers'), findsOneWidget);
      expect(find.text('Quiet hours schedule'), findsOneWidget);
      expect(find.text('23:00 – 07:00'), findsOneWidget);

      DialerPrefs.instance.dialingRules.value = const [
        SimDialingRule(id: '1', pattern: '+9179*', simId: 'a'),
      ];
      addTearDown(() => DialerPrefs.instance.dialingRules.value = const []);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: OneUITheme.darkTheme,
          home: const DialingRulesScreen(sims: [SimCard(id: 'a', label: 'SIM 1', color: Color(0xFF24B232))]),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('+9179*'), findsOneWidget);
      expect(find.text('SIM 1'), findsOneWidget);
    });
  });
}
