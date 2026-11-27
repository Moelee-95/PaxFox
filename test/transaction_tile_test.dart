import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/domain/category.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/core/presentation/app_theme.dart';
import 'package:moneva/core/presentation/transaction_tile.dart';
import 'package:moneva/core/presentation/transaction_list.dart';

void main() {
  final previewKey = GlobalKey();
  setUpAll(() async {
    if (!const bool.fromEnvironment('CAPTURE_UI')) return;
    for (final entry in {
      'PaxFoxRoboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'C:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }.entries) {
      final bytes = await File(entry.value).readAsBytes();
      await (FontLoader(
        entry.key,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('CAPTURE_UI')) return;
    await tester.runAsync(() async {
      final boundary =
          previewKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/test-previews').create(recursive: true);
      await File('build/test-previews/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  LedgerEntry entry(
    EntryType type, {
    Currency currency = Currency.eur,
    int amount = 1250,
  }) => LedgerEntry(
    type: type,
    amount: amount,
    currency: currency,
    date: DateTime(2026, 10, 31),
    description: 'Weekly shopping',
    category: 'Groceries',
    createdAt: DateTime.utc(2026, 10, 31, 9, 30),
  );

  testWidgets(
    'invoice outline shares one heading, keeps item actions and respects visible results',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      LedgerEntry item(int id, String title) => LedgerEntry(
        id: id,
        type: EntryType.expense,
        amount: 1250,
        currency: Currency.eur,
        date: DateTime(2026, 11, 8),
        description: title,
        category: 'Groceries',
        createdAt: DateTime.utc(2026, 11, 8, 10, 30),
      );
      final items = [
        item(1, 'Milk and bread'),
        item(2, 'Coffee with friends'),
        item(3, 'Fresh vegetables'),
      ];
      int? tapped, held, edited;
      Widget app(List<LedgerEntry> visible) => RepaintBoundary(
        key: previewKey,
        child: MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            appBar: AppBar(title: const Text('Expenses')),
            body: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: SliverTransactionList(
                    entries: visible,
                    onEditInvoice: (group) => edited = group.id,
                    invoiceGroups: const {
                      1: (id: 7, label: 'Invoice #7 - ALDI SUD'),
                      3: (id: 7, label: 'Invoice #7 - ALDI SUD'),
                    },
                    emptyMessage: 'Empty',
                    tileBuilder: (e) => TransactionTile(
                      entry: e,
                      compact: true,
                      onTap: () => tapped = e.id,
                      onLongPress: () => held = e.id,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(items));
      await tester.pumpAndSettle();
      expect(find.text('Invoice #7 - ALDI SUD'), findsOneWidget);
      expect(find.text('2 items'), findsOneWidget);
      await tester.longPress(find.byKey(const ValueKey('invoice-header-7')));
      await tester.pumpAndSettle();
      expect(edited, 7);
      expect(find.byTooltip('Edit invoice name'), findsNothing);
      expect(find.text('Milk and bread'), findsOneWidget);
      expect(find.text('Total ${Currency.eur.display(2500)}'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Fresh vegetables')).dy,
        lessThan(tester.getTopLeft(find.text('Coffee with friends')).dy),
      );
      await tester.tap(find.text('Fresh vegetables'));
      await tester.longPress(find.text('Milk and bread'));
      expect(tapped, 3);
      expect(held, 1);
      await capture(tester, 'invoice-outline-light');
      await tester.tap(find.byKey(const ValueKey('invoice-header-7')));
      await tester.pumpAndSettle();
      expect(find.text('Milk and bread'), findsNothing);
      expect(find.text('Fresh vegetables'), findsNothing);
      expect(find.text('Coffee with friends'), findsOneWidget);
      expect(find.text('Total ${Currency.eur.display(2500)}'), findsOneWidget);
      edited = null;
      await tester.longPress(find.byKey(const ValueKey('invoice-header-7')));
      await tester.pumpAndSettle();
      expect(edited, 7);
      expect(find.text('Milk and bread'), findsNothing);
      await capture(tester, 'invoice-outline-collapsed-light');
      await tester.tap(find.byKey(const ValueKey('invoice-header-7')));
      await tester.pumpAndSettle();
      expect(find.text('Fresh vegetables'), findsOneWidget);
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      await tester.pumpAndSettle();
      await capture(tester, 'invoice-outline-dark');
      tester.view.physicalSize = const Size(320, 740);
      tester.binding.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(
        tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
      );
      await tester.pumpAndSettle();
      await capture(tester, 'invoice-outline-large-text');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(app([items.last]));
      await tester.pumpAndSettle();
      expect(find.text('1 item'), findsOneWidget);
      expect(find.text('Total ${Currency.eur.display(1250)}'), findsOneWidget);
      expect(find.text('Milk and bread'), findsNothing);
      expect(find.text('Invoice #7 - ALDI SUD'), findsOneWidget);
    },
  );

  testWidgets(
    'invoice totals subtract refunds, separate currencies and refresh while collapsed',
    (tester) async {
      LedgerEntry item(int id, EntryType type, int amount, Currency currency) =>
          LedgerEntry(
            id: id,
            type: type,
            amount: amount,
            currency: currency,
            date: DateTime(2026, 11, 10),
            description: 'Item $id',
            category: 'Groceries',
          );
      final entries = [
        item(1, EntryType.expense, 1000, Currency.eur),
        item(2, EntryType.refund, 250, Currency.eur),
        item(3, EntryType.income, 500, Currency.usd),
      ];
      Widget app(List<LedgerEntry> visible) => MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverTransactionList(
                entries: visible,
                invoiceGroups: const {
                  1: (id: 4, label: 'Invoice #4 - Shop'),
                  2: (id: 4, label: 'Invoice #4 - Shop'),
                  3: (id: 4, label: 'Invoice #4 - Shop'),
                },
                emptyMessage: 'Empty',
                tileBuilder: (e) => Text(e.description),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(app(entries));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Total ${Currency.eur.display(750)} / ${Currency.usd.display(500)}',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('invoice-header-4')));
      await tester.pumpAndSettle();
      expect(find.text('Item 1'), findsNothing);
      await tester.pumpWidget(app([entries[2]]));
      await tester.pumpAndSettle();
      expect(find.text('Total ${Currency.usd.display(500)}'), findsOneWidget);
      expect(find.text('1 item'), findsOneWidget);
      expect(find.text('Item 3'), findsNothing);
      await tester.pumpWidget(app([]));
      await tester.pumpAndSettle();
      expect(find.text('Empty'), findsOneWidget);
      await tester.pumpWidget(app(entries));
      await tester.pumpAndSettle();
      expect(find.text('Item 1'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('invoice-header-4')));
      await tester.pumpAndSettle();
      expect(find.text('Item 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('large invoice groups retain lazy item building', (tester) async {
    var built = 0;
    final entries = [
      for (var id = 0; id < 1000; id++)
        LedgerEntry(
          id: id,
          type: EntryType.expense,
          amount: 100,
          currency: Currency.eur,
          date: DateTime(2026, 11, 8),
          description: 'Item $id',
          category: 'Groceries',
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverTransactionList(
                entries: entries,
                invoiceGroups: {
                  for (var id = 0; id < 1000; id++)
                    id: (id: 1, label: 'Invoice #1 - Shop'),
                },
                emptyMessage: 'Empty',
                tileBuilder: (e) {
                  built++;
                  return SizedBox(height: 70, child: Text(e.description));
                },
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(built, lessThan(30));
    expect(find.text('Invoice #1 - Shop'), findsOneWidget);
    expect(find.text('Total ${Currency.eur.display(100000)}'), findsOneWidget);
    built = 0;
    await tester.tap(find.byKey(const ValueKey('invoice-header-1')));
    await tester.pumpAndSettle();
    expect(built, 0);
    expect(find.text('Item 0'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('invoice-header-1')));
    await tester.pumpAndSettle();
    expect(built, lessThan(30));
    expect(find.text('Item 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'category badge keeps its color while prices show direction; actions stay connected',
    (tester) async {
      var taps = 0;
      var holds = 0;
      for (final type in EntryType.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: TransactionTile(
                entry: entry(type),
                categoryIcon: CategoryIcon.groceries,
                categoryColor: const Color(0xffef9167),
                selected: true,
                selectionMode: true,
                onTap: () => taps++,
                onLongPress: () => holds++,
              ),
            ),
          ),
        );
        final badge = tester.widget<DecoratedBox>(
          find.byKey(const ValueKey('transaction-category-badge')),
        );
        if (type != EntryType.transfer) {
          expect(
            (badge.decoration as BoxDecoration).color,
            const Color(0xffef9167),
          );
        }
        final price = tester.widget<Text>(
          find.byKey(const ValueKey('transaction-price')),
        );
        expect(price.data, switch (type) {
          EntryType.expense => '-€12.50',
          EntryType.income || EntryType.refund => '+€12.50',
          EntryType.transfer => '€12.50',
        });
        expect(price.style!.color, switch (type) {
          EntryType.expense => Colors.red.shade700,
          EntryType.income || EntryType.refund => Colors.green.shade700,
          EntryType.transfer => Colors.blue.shade700,
        });
        expect(find.text('Groceries'), findsNothing);
        expect(find.text('Transfer'), findsNothing);
        expect(find.text('Weekly shopping'), findsOneWidget);
        final title = tester.widget<Text>(find.text('Weekly shopping'));
        expect(title.style!.fontWeight, FontWeight.w700);
        expect(title.style!.fontSize, 16);
        expect(find.byTooltip('Added on'), findsOneWidget);
        expect(find.byIcon(Icons.history_outlined), findsOneWidget);
        expect(find.text('2026-10-31'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('transaction-created-info')),
          findsNothing,
        );
        expect(tester.getSize(find.byType(Card)).height, lessThanOrEqualTo(80));
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected == true,
          ),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        await tester.tap(find.text('Weekly shopping'));
        await tester.longPress(find.text('Weekly shopping'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(taps, 4);
      expect(holds, 4);
    },
  );

  testWidgets(
    'phone row previews in light and dark; large IQD values and long descriptions wrap',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Widget app({bool large = false}) => RepaintBoundary(
        key: previewKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          home: Scaffold(
            appBar: AppBar(title: const Text('Transaction row preview')),
            body: ListView(
              children: [
                for (final type in EntryType.values)
                  TransactionTile(
                    entry: large
                        ? LedgerEntry(
                            type: type,
                            amount: 9000000000000000,
                            currency: Currency.iqd,
                            date: DateTime(2026, 10, 31),
                            description: 'A longer description that stays visible on small phones',
                            category:
                                'Household shopping and family essentials',
                          )
                        : entry(type),
                    categoryIcon: type == EntryType.income
                        ? CategoryIcon.salary
                        : CategoryIcon.groceries,
                    categoryColor: type == EntryType.income
                        ? const Color(0xff39bbcc)
                        : const Color(0xffef9167),
                    onTap: () {},
                    onLongPress: () {},
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await capture(tester, 'transaction-rows-light');
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      await tester.pumpAndSettle();
      await capture(tester, 'transaction-rows-dark');
      tester.view.physicalSize = const Size(320, 740);
      tester.binding.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(
        tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
      );
      await tester.pumpWidget(app(large: true));
      await tester.pumpAndSettle();
      await capture(tester, 'transaction-rows-large-text');
      expect(tester.takeException(), isNull);
      expect(find.text('-IQD 9,000,000,000,000.000'), findsOneWidget);
    },
  );
}
