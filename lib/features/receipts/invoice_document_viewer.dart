import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/presentation/info_button.dart';
import 'invoice_document.dart';

class InvoiceDocumentViewer extends StatefulWidget {
  const InvoiceDocumentViewer({
    super.key,
    required this.documents,
    this.initialIndex = 0,
    this.saveFile = InvoiceDocuments.save,
    this.loadPage = InvoiceDocuments.load,
  });
  final List<InvoiceDocument> documents;
  final int initialIndex;
  final Future<bool> Function(File, int) saveFile;
  final Future<InvoiceDocumentPage> Function(File, int) loadPage;

  @override
  State<InvoiceDocumentViewer> createState() => _InvoiceDocumentViewerState();
}

class _InvoiceDocumentViewerState extends State<InvoiceDocumentViewer> {
  late int index = widget.initialIndex;
  bool saving = false;
  bool zoomed = false;
  double drag = 0;

  void select(int next) {
    if (next < 0 || next >= widget.documents.length) return;
    setState(() {
      index = next;
      zoomed = false;
    });
  }

  Future<void> save() async {
    if (saving) return;
    final selected = index;
    setState(() => saving = true);
    try {
      final file = await widget.documents[selected].resolve();
      final saved = await widget.saveFile(file, selected);
      if (saved && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Original document ${selected + 1} saved.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save this document. Check that it is available and retry.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Invoice document'),
        actions: [
          const InfoButton(
            title: 'Document viewer',
            message: 'Pinch or use + and − to zoom. Double-tap to zoom or fit. Drag to move around a zoomed page. Swipe or use the arrows to switch documents when fitted. Rotation changes only the view; Save downloads the original file.',
          ),
          IconButton(
            tooltip: 'Save original document',
            onPressed: saving || widget.documents.isEmpty ? null : save,
            icon: saving
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: widget.documents.isEmpty
          ? const Center(child: Text('No document attached.'))
          : Column(
              children: [
                Expanded(
                  child: GestureDetector(
                    onHorizontalDragStart: zoomed ? null : (_) => drag = 0,
                    onHorizontalDragUpdate: zoomed
                        ? null
                        : (details) => drag += details.delta.dx,
                    onHorizontalDragEnd: zoomed
                        ? null
                        : (details) {
                            if (drag.abs() > 60 ||
                                details.velocity.pixelsPerSecond.dx.abs() >
                                    400) {
                              select(index + (drag < 0 ? 1 : -1));
                            }
                          },
                    child: _DocumentPage(
                      key: ValueKey(index),
                      document: widget.documents[index],
                      loadPage: widget.loadPage,
                      onZoomChanged: (value) {
                        if (mounted && zoomed != value) {
                          setState(() => zoomed = value);
                        }
                      },
                    ),
                  ),
                ),
                if (widget.documents.length > 1)
                  SafeArea(
                    top: false,
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Previous document',
                          onPressed: index == 0
                              ? null
                              : () => select(index - 1),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Expanded(
                          child: Text(
                            'Document ${index + 1} of ${widget.documents.length}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next document',
                          onPressed: index == widget.documents.length - 1
                              ? null
                              : () => select(index + 1),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    ),
  );
}

class _DocumentPage extends StatefulWidget {
  const _DocumentPage({
    super.key,
    required this.document,
    required this.loadPage,
    required this.onZoomChanged,
  });
  final InvoiceDocument document;
  final Future<InvoiceDocumentPage> Function(File, int) loadPage;
  final ValueChanged<bool> onZoomChanged;
  @override
  State<_DocumentPage> createState() => _DocumentPageState();
}

class _DocumentPageState extends State<_DocumentPage> {
  final transform = TransformationController();
  late final file = widget.document.resolve();
  late Future<InvoiceDocumentPage> image = load();
  int page = 0, rotation = 0;
  Offset tap = Offset.zero;
  Size viewport = Size.zero;

  Future<InvoiceDocumentPage> load() async => widget.loadPage(await file, page);

  @override
  void initState() {
    super.initState();
    transform.addListener(changed);
  }

  void changed() =>
      widget.onZoomChanged(transform.value.getMaxScaleOnAxis() > 1.01);

  void reset() => transform.value = Matrix4.identity();

  void zoom(double value, [Offset? point]) {
    final next = value.clamp(1.0, 8.0);
    if (next == 1) {
      reset();
      return;
    }
    final anchor = point ?? viewport.center(Offset.zero);
    final scene = transform.toScene(anchor);
    transform.value = Matrix4.diagonal3Values(next, next, 1)
      ..setTranslationRaw(
        anchor.dx - scene.dx * next,
        anchor.dy - scene.dy * next,
        0,
      );
  }

  void selectPage(int next) {
    reset();
    setState(() {
      page = next;
      rotation = 0;
      image = load();
    });
  }

  @override
  void dispose() {
    transform.removeListener(changed);
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<InvoiceDocumentPage>(
    future: image,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError || !snapshot.hasData) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.broken_image_outlined, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'This document could not be opened. It may be missing, damaged or password-protected.',
                  textAlign: TextAlign.center,
                ),
                TextButton.icon(
                  onPressed: () => setState(() {
                    image = load();
                  }),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        );
      }
      final data = snapshot.requireData;
      return Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                viewport = constraints.biggest;
                return GestureDetector(
                  onDoubleTapDown: (details) => tap = details.localPosition,
                  onDoubleTap: () => zoom(
                    transform.value.getMaxScaleOnAxis() > 1.01 ? 1 : 2.5,
                    tap,
                  ),
                  child: InteractiveViewer(
                    transformationController: transform,
                    minScale: 1,
                    maxScale: 8,
                    child: SizedBox.expand(
                      child: RotatedBox(
                        quarterTurns: rotation,
                        child: Image(
                          image: data.image,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) =>
                              const Center(child: Text('Image unavailable')),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (data.pages > 1)
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous PDF page',
                        onPressed: page == 0
                            ? null
                            : () => selectPage(page - 1),
                        icon: const Icon(Icons.navigate_before),
                      ),
                      Expanded(
                        child: Text(
                          'Page ${page + 1} of ${data.pages}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next PDF page',
                        onPressed: page == data.pages - 1
                            ? null
                            : () => selectPage(page + 1),
                        icon: const Icon(Icons.navigate_next),
                      ),
                    ],
                  ),
                ValueListenableBuilder<Matrix4>(
                  valueListenable: transform,
                  builder: (context, matrix, _) {
                    final scale = matrix.getMaxScaleOnAxis();
                    return Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Zoom out',
                          onPressed: scale <= 1.01
                              ? null
                              : () => zoom(scale / 1.5),
                          icon: const Icon(Icons.remove),
                        ),
                        Text('${(scale * 100).round()}%'),
                        IconButton(
                          tooltip: 'Zoom in',
                          onPressed: scale >= 7.99
                              ? null
                              : () => zoom(scale * 1.5),
                          icon: const Icon(Icons.add),
                        ),
                        IconButton(
                          tooltip: 'Rotate clockwise',
                          onPressed: () {
                            reset();
                            setState(() => rotation = (rotation + 1) % 4);
                          },
                          icon: const Icon(Icons.rotate_right),
                        ),
                        IconButton(
                          tooltip: 'Fit to screen',
                          onPressed: reset,
                          icon: const Icon(Icons.fit_screen),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
