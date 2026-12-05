import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:moneva/core/presentation/app_theme.dart';
import 'package:moneva/features/receipts/invoice_document.dart';
import 'package:moneva/features/receipts/invoice_document_viewer.dart';
import 'package:moneva/features/receipts/invoice_image_preview.dart';

void main() {
  late Directory directory;
  late File photo, pdf;
  late Uint8List png;
  setUpAll(() async {
    if (!const bool.fromEnvironment('CAPTURE_UI')) return;
    for (final font in {
      'PaxFoxRoboto': 'assets/fonts/Roboto-Regular.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
    }.entries) {
      await (FontLoader(font.key)..addFont(rootBundle.load(font.value))).load();
    }
  });
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('paxfox-viewer-');
    final image = img.Image(width: 720, height: 1200);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    img.drawString(
      image,
      'PAXFOX MARKET',
      font: img.arial48,
      x: 48,
      y: 70,
      color: img.ColorRgb8(25, 25, 25),
    );
    for (var i = 0; i < 10; i++) {
      img.drawString(
        image,
        'Item ${i + 1}                 2.50',
        font: img.arial24,
        x: 48,
        y: 220 + i * 64,
        color: img.ColorRgb8(25, 25, 25),
      );
    }
    img.drawString(
      image,
      'TOTAL       25.00',
      font: img.arial48,
      x: 48,
      y: 1000,
      color: img.ColorRgb8(25, 25, 25),
    );
    png = Uint8List.fromList(img.encodePng(image));
    photo = await File('${directory.path}/invoice.png').writeAsBytes(png);
    pdf = await File('${directory.path}/invoice.pdf')
        .writeAsString('%PDF-test');
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });

  Future<InvoiceDocumentPage> load(File file, int page) async =>
      (image: MemoryImage(png), pages: file.path.endsWith('.pdf') ? 3 : 1);
  Future<void> mount(WidgetTester tester, Widget viewer) async {
    await tester.pumpWidget(MaterialApp(home: viewer));
    await tester.pumpAndSettle();
  }

  double scale(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!
      .value
      .getMaxScaleOnAxis();

  testWidgets(
    'zoom, double tap, rotation, fit and document navigation preserve originals',
    (tester) async {
      await mount(
        tester,
        InvoiceDocumentViewer(
          documents: [
            InvoiceDocument.local(photo),
            InvoiceDocument.local(photo),
          ],
          loadPage: load,
        ),
      );
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(scale(tester), closeTo(1.5, .01));
      await tester.drag(find.byType(InteractiveViewer), const Offset(-160, 0));
      await tester.pumpAndSettle();
      expect(find.text('Document 1 of 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Fit to screen'));
      await tester.pump();
      expect(scale(tester), 1);
      final center = tester.getCenter(find.byType(InteractiveViewer));
      final first = await tester.startGesture(
        center - const Offset(40, 0),
        pointer: 1,
      );
      final second = await tester.startGesture(
        center + const Offset(40, 0),
        pointer: 2,
      );
      await first.moveTo(center - const Offset(90, 0));
      await second.moveTo(center + const Offset(90, 0));
      await tester.pump();
      expect(scale(tester), greaterThan(1));
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fit to screen'));
      await tester.pump();
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 300));
      expect(scale(tester), closeTo(2.5, .01));
      await tester.tap(find.byTooltip('Rotate clockwise'));
      await tester.pump();
      expect(
        tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns,
        1,
      );
      expect(scale(tester), 1);
      await tester.drag(find.byType(InteractiveViewer), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(find.text('Document 2 of 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous document'));
      await tester.pumpAndSettle();
      expect(find.text('Document 1 of 2'), findsOneWidget);
      expect(await tester.runAsync(() => photo.readAsBytes()), png);
    },
  );

  testWidgets('PDF navigation loads only requested pages and resets zoom', (
    tester,
  ) async {
    final pages = <int>[];
    await mount(
      tester,
      InvoiceDocumentViewer(
        documents: [InvoiceDocument.local(pdf)],
        loadPage: (file, page) {
          pages.add(page);
          return load(file, page);
        },
      ),
    );
    expect(find.text('Page 1 of 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    await tester.tap(find.byTooltip('Next PDF page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 3'), findsOneWidget);
    expect(scale(tester), 1);
    expect(pages, [0, 1]);
    await tester.tap(find.byTooltip('Previous PDF page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 1 of 3'), findsOneWidget);
  });

  testWidgets(
    'save captures original, blocks repeat taps/back and treats cancellation as no save',
    (tester) async {
      final pending = Completer<bool>();
      var calls = 0;
      await mount(
        tester,
        InvoiceDocumentViewer(
          documents: [InvoiceDocument.local(photo)],
          loadPage: load,
          saveFile: (file, index) {
            expect(file.path, photo.path);
            expect(index, 0);
            calls++;
            return pending.future;
          },
        ),
      );
      await tester.tap(find.byTooltip('Save original document'));
      await tester.pump();
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('Save original document'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      final context = tester.element(find.byType(InvoiceDocumentViewer));
      expect(await Navigator.of(context).maybePop(), isTrue);
      await tester.pump();
      expect(find.byType(InvoiceDocumentViewer), findsOneWidget);
      pending.complete(false);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.textContaining('saved.'), findsNothing);
      expect(await tester.runAsync(() => photo.readAsBytes()), png);
    },
  );

  testWidgets(
    'missing/unreadable document offers retry and export failure is recoverable',
    (tester) async {
      var attempts = 0;
      await mount(
        tester,
        InvoiceDocumentViewer(
          documents: [InvoiceDocument.local(photo)],
          loadPage: (file, page) {
            attempts++;
            if (attempts == 1) return Future.error(const FormatException());
            return load(file, page);
          },
          saveFile: (_, _) =>
              Future.error(const FileSystemException('missing')),
        ),
      );
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byTooltip('Save original document'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Could not save this document'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('Save original document'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  test(
    'PDF adapter passes page index and accepts native image response',
    () async {
      const channel = MethodChannel('paxfox/invoice_documents');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'renderPdf');
            expect(call.arguments['page'], 2);
            return {'pages': 3, 'bytes': png};
          });
      try {
        final result = await InvoiceDocuments.load(pdf, 2);
        expect(result.pages, 3);
        expect(result.image, isA<MemoryImage>());
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      }
    },
  );

  test(
    'image adapter bounds decoded pixels and preserves aspect ratio',
    () async {
      final result = await InvoiceDocuments.load(photo, 0);
      final provider = result.image as ResizeImage;
      expect(provider.width, 720);
      expect(provider.height, 1200);
      expect(result.pages, 1);
    },
  );

  testWidgets('tapping an attachment opens the viewer at its gallery index', (
    tester,
  ) async {
    const channel = MethodChannel('paxfox/invoice_documents');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) async => {'bytes': png, 'pages': 3},
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await mount(
      tester,
      Scaffold(
        body: InvoiceImagePreview(
          file: pdf,
          documents: [InvoiceDocument.local(pdf), InvoiceDocument.local(pdf)],
          initialIndex: 1,
        ),
      ),
    );
    await tester.tap(find.text('Open & zoom'));
    await tester.pump();
    for (
      var i = 0;
      i < 40 && find.byType(InteractiveViewer).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(find.byType(InvoiceDocumentViewer), findsOneWidget);
    expect(find.text('Document 2 of 2'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  for (final dark in [false, true]) {
    testWidgets('viewer layout ${dark ? 'dark large' : 'light'}', (
      tester,
    ) async {
      tester.view.physicalSize = Size(dark ? 320 : 430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(dark ? 1.8 : 1)),
            child: RepaintBoundary(
              key: key,
              child: InvoiceDocumentViewer(
                documents: [
                  InvoiceDocument.local(photo),
                  InvoiceDocument.local(pdf),
                ],
                loadPage: load,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('CAPTURE_UI')) {
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 25));
        }
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final output = await Directory('build/document_viewer_previews')
              .create(recursive: true);
          await File('${output.path}/${dark ? 'dark-large' : 'light'}.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
    });
  }
}
