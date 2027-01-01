import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/agent_paste_protocol.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/screens/agent_bridge_screen.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/storage/text_file_picker.dart';
import 'package:ironiq_gym_app/theme/ironiq_theme.dart';
import 'package:ironiq_gym_app/widgets/store_scope.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<GymStore> createSeededStore() async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2026, 12, 24, 9, 0));
    return store;
  }

  tearDown(() {
    TextFilePicker.debugPickJsonOverride = null;
    TextFilePicker.debugSaveJsonOverride = null;
  });

  testWidgets(
      'Agent Bridge imports >128 KiB JSON file, executes it, and saves both App State and Output JSON at 360x800 Light & Dark',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // Build a >150 KiB valid JSON query payload (exceeds the old 128 KiB cap).
    final padding = ' ' * 160000;
    final largeQueryJson = '$padding{"command": "get_state", "args": {}}';
    expect(largeQueryJson.length, greaterThan(131072));
    expect(largeQueryJson.length, lessThan(AgentPasteProtocol.maxInputLength));

    TextFilePicker.debugPickJsonOverride = ({
      int maxBytes = TextFilePicker.defaultMaxBytes,
    }) async {
      expect(maxBytes, AgentPasteProtocol.maxInputLength);
      return PickedTextFile(
        fileName: 'gemini_large_query.json',
        content: largeQueryJson,
      );
    };

    String? lastSavedName;
    String? lastSavedContent;
    TextFilePicker.debugSaveJsonOverride = ({
      required String suggestedFileName,
      required String content,
    }) async {
      lastSavedName = suggestedFileName;
      lastSavedContent = content;
      return suggestedFileName;
    };

    final store = await createSeededStore();
    await store.setThemeMode(AppThemeMode.light);

    await tester.pumpWidget(
      IronIQApp(
        store: store,
        showSplash: false,
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Settings -> Open Agent Bridge
    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();
    final bridgeCard = find.byKey(const Key('settings-agent-bridge-card'));
    await tester.scrollUntilVisible(
      bridgeCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(bridgeCard);
    await tester.pumpAndSettle();
    expect(find.byType(AgentBridgeScreen), findsOneWidget);
    expect(GymStoreScope.of(tester.element(find.byType(AgentBridgeScreen))), store);

    // 1. Save App State as .json
    final saveStateBtn = find.byKey(const Key('agent-save-state-btn'));
    expect(saveStateBtn, findsOneWidget);
    await tester.tap(saveStateBtn);
    await tester.pumpAndSettle();

    expect(lastSavedName, matches(RegExp(r'^idgaf-state-\d{4}-\d{2}-\d{2}\.json$')));
    expect(lastSavedContent, isNotNull);
    final decodedState = jsonDecode(lastSavedContent!) as Map<String, dynamic>;
    expect(decodedState['routines'], isA<List<dynamic>>());
    final stateSizeLabel = TextFilePicker.formatByteLimit(
      TextFilePicker.utf8ByteLength(lastSavedContent!),
    );
    expect(
      find.text('Saved app state to $lastSavedName ($stateSizeLabel)'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 2. Import large >150 KiB JSON file without clogging TextField
    ScaffoldMessenger.of(
      tester.element(find.byType(AgentBridgeScreen)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    final importBtn = find.byKey(const Key('agent-import-json-btn'));
    await tester.scrollUntilVisible(
      importBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(importBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agent-imported-file-banner')), findsOneWidget);
    expect(find.text('gemini_large_query.json'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const Key('agent-paste-input')),
    );
    expect(field.controller?.text, isEmpty);
    expect(tester.takeException(), isNull);

    // 3. Run imported JSON file -> produces Agent Output
    ScaffoldMessenger.of(
      tester.element(find.byType(AgentBridgeScreen)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    final runBtn = find.byKey(const Key('agent-run-btn'));
    await tester.scrollUntilVisible(
      runBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(runBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agent-paste-error')), findsNothing);
    expect(find.byKey(const Key('agent-output-box')), findsOneWidget);

    // 4. Save Agent Output as .json
    lastSavedName = null;
    lastSavedContent = null;
    final saveOutputBtn = find.byKey(const Key('agent-save-output-btn'));
    await tester.scrollUntilVisible(
      saveOutputBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(saveOutputBtn);
    await tester.pumpAndSettle();

    expect(lastSavedName, matches(RegExp(r'^idgaf-output-\d{4}-\d{2}-\d{2}\.json$')));
    expect(lastSavedContent, isNotNull);
    final decodedOutput = jsonDecode(lastSavedContent!) as Map<String, dynamic>;
    expect(decodedOutput['ok'], isTrue);
    final outSizeLabel = TextFilePicker.formatByteLimit(
      TextFilePicker.utf8ByteLength(lastSavedContent!),
    );
    expect(
      find.text('Saved output to $lastSavedName ($outSizeLabel)'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 5. Switch to Dark mode at 360x800 -> zero layout overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Agent Bridge handles empty imported file, save error, >64 KB preview guard with complete save, and 2.0x text scale at 360x800 & 390x844 Light & Dark',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    // Seed enough body measurements so get_full_snapshot output exceeds 64 KB.
    for (var i = 0; i < 650; i++) {
      await store.agentController.executeCommand(
        'log_body_measurement',
        {
          'weightKg': 75.0 + (i % 20) * 0.1,
          'notes': 'Measurement snapshot padding entry #$i for >64KB test payload verification.',
        },
      );
    }

    // 1. Empty imported file surfaces clear error banner.
    TextFilePicker.debugPickJsonOverride = ({
      int maxBytes = TextFilePicker.defaultMaxBytes,
    }) async {
      return const PickedTextFile(fileName: 'empty.json', content: '   ');
    };

    // 2. Save error surfaces TextFilePickerException message in SnackBar.
    TextFilePicker.debugSaveJsonOverride = ({
      required String suggestedFileName,
      required String content,
    }) async {
      throw const TextFilePickerException(
        'EMPTY_WRITE',
        'Storage provider wrote 0 bytes.',
      );
    };

    await tester.pumpWidget(
      IronIQApp(
        store: store,
        showSplash: false,
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to AgentBridgeScreen via Settings.
    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();
    final bridgeCard = find.byKey(const Key('settings-agent-bridge-card'));
    await tester.scrollUntilVisible(
      bridgeCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(bridgeCard);
    await tester.pumpAndSettle();

    // Trigger Save failure -> SnackBar shows exception message.
    await tester.tap(find.byKey(const Key('agent-save-state-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Storage provider wrote 0 bytes.'), findsOneWidget);

    ScaffoldMessenger.of(
      tester.element(find.byType(AgentBridgeScreen)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    // Trigger empty import -> inline error banner.
    final importBtn = find.byKey(const Key('agent-import-json-btn'));
    await tester.scrollUntilVisible(
      importBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(importBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('agent-paste-error')), findsOneWidget);
    expect(find.text('Selected JSON file is empty.'), findsOneWidget);

    // Run get_full_snapshot (>64 KB output) -> verify preview truncation notice
    // AND verify Save .json writes the COMPLETE un-truncated JSON!
    String? savedFullOutput;
    TextFilePicker.debugSaveJsonOverride = ({
      required String suggestedFileName,
      required String content,
    }) async {
      savedFullOutput = content;
      return suggestedFileName;
    };

    await tester.enterText(
      find.byKey(const Key('agent-paste-input')),
      '{"command": "get_full_snapshot", "args": {}}',
    );
    await tester.pumpAndSettle();

    final runBtn = find.byKey(const Key('agent-run-btn'));
    await tester.scrollUntilVisible(
      runBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(runBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agent-output-box')), findsOneWidget);
    expect(find.textContaining('Showing first 64 KB of'), findsOneWidget);

    final saveOutputBtn = find.byKey(const Key('agent-save-output-btn'));
    await tester.scrollUntilVisible(
      saveOutputBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(saveOutputBtn);
    await tester.pumpAndSettle();

    expect(savedFullOutput, isNotNull);
    expect(savedFullOutput!.length, greaterThan(65536));
    final decodedLarge = jsonDecode(savedFullOutput!) as Map<String, dynamic>;
    expect(decodedLarge['ok'], isTrue);
    expect(tester.takeException(), isNull);

    // Verify 2.0x text scale on AgentBridgeScreen with active imported-file banner
    // and Agent Output box at 360x800 & 390x844 in Light & Dark using real IronIQTheme.
    TextFilePicker.debugPickJsonOverride = ({
      int maxBytes = TextFilePicker.defaultMaxBytes,
    }) async {
      return const PickedTextFile(
        fileName: 'snapshot_query.json',
        content: '{"command": "get_state", "args": {}}',
      );
    };
    for (final size in const [Size(360, 800), Size(390, 844)]) {
      tester.view.physicalSize = size;
      for (final mode in const [AppThemeMode.light, AppThemeMode.dark]) {
        await store.setThemeMode(mode);
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(2.0),
            ),
            child: GymStoreScope(
              store: store,
              child: MaterialApp(
                themeMode:
                    mode == AppThemeMode.dark ? ThemeMode.dark : ThemeMode.light,
                theme: IronIQTheme.lightTheme(),
                darkTheme: IronIQTheme.darkTheme(),
                home: const AgentBridgeScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final imp = find.byKey(const Key('agent-import-json-btn'));
        await tester.scrollUntilVisible(
          imp,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(imp);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('agent-imported-file-banner')), findsOneWidget);

        ScaffoldMessenger.of(
          tester.element(find.byType(AgentBridgeScreen)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        final run = find.byKey(const Key('agent-run-btn'));
        await tester.scrollUntilVisible(
          run,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(run);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('agent-output-box')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  test('AgentPasteProtocol supports >25 ops (40-op batch) up to 100 ops',
      () async {
    final store = await createSeededStore();
    final ops = List<Map<String, dynamic>>.generate(
      40,
      (i) => {
        'command': 'log_body_measurement',
        'args': {'weightKg': 75.0 + (i * 0.1)},
      },
    );
    final result = await AgentPasteProtocol.executePastedInput(
      store.agentController,
      jsonEncode({'ops': ops}),
    );
    expect(result.ok, isTrue);
    expect(result.queuedMutationCount, 40);
  });
}
