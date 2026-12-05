import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/app_backup.dart';
import 'package:moneva/core/data/backup_files.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/core/presentation/app_theme.dart';
import 'package:moneva/screens/backup_restore_screen.dart';
import 'package:moneva/screens/csv_screen.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    if (!const bool.fromEnvironment('CAPTURE_UI')) return;
    for (final font in {
      'PaxFoxRoboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
    }.entries) {
      await (FontLoader(font.key)..addFont(rootBundle.load(font.value))).load();
    }
  });
  late Directory root, support, temporary;
  late LedgerStore store;
  late AppBackup service;

  setUp(() async {
    sqfliteFfiInit();
    root = await Directory.systemTemp.createTemp('paxfox-backup-ui-');
    support = await Directory(p.join(root.path, 'support')).create();
    temporary = await Directory(p.join(root.path, 'temp')).create();
    store = await LedgerStore.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    await store.completeSetup([
      Account(
        name: 'Cash',
        currency: Currency.eur,
        kind: AccountKind.cash,
        opening: 10000,
        asOf: DateTime(2020),
        includeOnAsOf: true,
      ),
    ]);
    service = AppBackup(
      store.db,
      supportDirectory: support,
      temporaryDirectory: temporary,
      databaseFactory: databaseFactoryFfi,
    );
  });
  tearDown(() async {
    await store.db.close();
    store.dispose();
    await root.delete(recursive: true);
  });

  Future<void> wait(WidgetTester tester, bool Function() condition) async {
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
      if (condition()) {
        await tester.pump(const Duration(milliseconds: 300));
        return;
      }
    }
    fail(
      'The backup operation did not finish: ${store.profileName}, revision ${store.restoreRevision.value}, ${tester.widgetList<Text>(find.byType(Text)).map((w) => w.data).join(' | ')}',
    );
  }

  Future<void> mount(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => screen),
              ),
              child: const Text('Open tools'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open tools'));
    await tester.pumpAndSettle();
  }

  Future<PickedBackupFile> picked(File file) async {
    final directory = await temporary.createTemp('picked-');
    return PickedBackupFile(
      directory,
      await file.copy(p.join(directory.path, 'selected.zip')),
    );
  }

  testWidgets('separate CSV section opens existing CSV tools', (tester) async {
    await mount(tester, BackupRestoreScreen(store: store, backup: service));
    expect(find.text('Backup & restore'), findsOneWidget);
    expect(find.text('Full app backup'), findsOneWidget);
    await tester.ensureVisible(find.text('Open CSV tools'));
    await tester.tap(find.text('Open CSV tools'));
    await tester.pumpAndSettle();
    expect(find.byType(CsvScreen), findsOneWidget);
    expect(find.text('Choose CSV'), findsOneWidget);
    expect(find.text('Export CSV'), findsOneWidget);
  });

  testWidgets(
    'save blocks repeat actions and back, cleans temporary archive on cancellation',
    (tester) async {
      var saves = 0;
      final saving = Completer<bool>();
      File? exported;
      await mount(
        tester,
        BackupRestoreScreen(
          store: store,
          backup: service,
          saveFile: (file) {
            saves++;
            exported = file;
            return saving.future;
          },
        ),
      );
      await tester.tap(find.text('Create full backup'));
      await wait(tester, () => saves == 1);
      expect(await tester.runAsync(() => exported!.exists()), isTrue);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Create full backup'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Open CSV tools'),
            )
            .onPressed,
        isNull,
      );
      final context = tester.element(find.byType(BackupRestoreScreen));
      await Navigator.of(context).maybePop();
      await tester.pump();
      expect(find.byType(BackupRestoreScreen), findsOneWidget);
      saving.complete(false);
      await wait(
        tester,
        () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
      );
      expect(saves, 1);
      expect(await tester.runAsync(() => exported!.exists()), isFalse);
      expect(find.textContaining('Full backup saved'), findsNothing);
    },
  );

  testWidgets(
    'restore checks archive and asks before replacing current data; cancellation writes nothing',
    (tester) async {
      final archive = await tester.runAsync(() async {
        await store.saveProfile(name: 'Backup name', email: '');
        final result = await service.create();
        await store.saveProfile(name: 'Current name', email: '');
        return result;
      });
      await mount(
        tester,
        BackupRestoreScreen(
          store: store,
          backup: service,
          pickFile: () => picked(archive!.file),
        ),
      );
      await tester.tap(find.text('Restore full backup'));
      await wait(
        tester,
        () => find.text('Replace all app data?').evaluate().isNotEmpty,
      );
      expect(store.profileName, 'Current name');
      expect(
        find.textContaining(
          '1 account, 0 transactions and 0 invoice documents.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await wait(
        tester,
        () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
      );
      expect(store.profileName, 'Current name');
      expect(store.restoreRevision.value, 0);
      await tester.runAsync(archive!.dispose);
    },
  );

  testWidgets('approved restore refreshes store and returns to root', (
    tester,
  ) async {
    final archive = await tester.runAsync(() async {
      await store.saveProfile(name: 'Backup name', email: '');
      final result = await service.create();
      await store.saveProfile(name: 'Current name', email: '');
      return result;
    });
    await mount(
      tester,
      BackupRestoreScreen(
        store: store,
        backup: service,
        pickFile: () => picked(archive!.file),
      ),
    );
    await tester.tap(find.text('Restore full backup'));
    await wait(
      tester,
      () => find.text('Replace & restore').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Replace & restore'));
    await wait(
      tester,
      () => find.byType(BackupRestoreScreen).evaluate().isEmpty,
    );
    expect(store.profileName, 'Backup name');
    expect(store.restoreRevision.value, 1);
    expect(find.text('Open tools'), findsOneWidget);
    expect(find.text('Full backup restored.'), findsOneWidget);
    await tester.runAsync(archive!.dispose);
  });

  testWidgets('invalid ZIP leaves current data intact and offers retry', (
    tester,
  ) async {
    final file = await tester.runAsync(
      () => File(p.join(root.path, 'bad.zip')).writeAsString('not a zip'),
    );
    await mount(
      tester,
      BackupRestoreScreen(
        store: store,
        backup: service,
        pickFile: () => picked(file!),
      ),
    );
    await tester.tap(find.text('Restore full backup'));
    await wait(
      tester,
      () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
    );
    expect(find.textContaining('The backup is incomplete.'), findsOneWidget);
    expect(store.accounts.single.name, 'Cash');
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Restore full backup'),
          )
          .onPressed,
      isNotNull,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('backup layout ${dark ? 'dark large text' : 'light'}', (
      tester,
    ) async {
      tester.view.physicalSize = Size(dark ? 320 : 430, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(dark ? 1.8 : 1)),
            child: RepaintBoundary(
              key: const ValueKey('preview'),
              child: BackupRestoreScreen(store: store, backup: service),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('CAPTURE_UI')) {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('preview')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final directory = await Directory('build/backup_restore_previews')
              .create(recursive: true);
          await File(
            p.join(directory.path, dark ? 'dark-large.png' : 'light.png'),
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
      await tester.ensureVisible(find.text('Open CSV tools'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
