package de.alhayali.moneva;

import android.app.Activity;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.pdf.PdfRenderer;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

/** Render only the requested page, on a serial worker and within a pixel cap. */
final class InvoiceDocumentRenderer {
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private final MethodChannel channel;
    private volatile boolean closed;

    InvoiceDocumentRenderer(Activity activity, BinaryMessenger messenger) {
        channel = new MethodChannel(messenger, "paxfox/invoice_documents");
        channel.setMethodCallHandler((call, result) -> {
            if (!"renderPdf".equals(call.method)) { result.notImplemented(); return; }
            final String path = call.argument("path");
            final Integer requested = call.argument("page");
            worker.execute(() -> {
                try {
                    File file = new File(path == null ? "" : path).getCanonicalFile();
                    String support = activity.getFilesDir().getCanonicalPath() + File.separator;
                    String cache = activity.getCacheDir().getCanonicalPath() + File.separator;
                    if ((!file.getPath().startsWith(support) && !file.getPath().startsWith(cache)) ||
                            !file.isFile() || file.length() > 25L * 1024 * 1024 || requested == null || requested < 0) {
                        throw new IllegalArgumentException("Invalid document");
                    }
                    final Map<String, Object> response = new HashMap<>();
                    try (ParcelFileDescriptor descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
                         PdfRenderer renderer = new PdfRenderer(descriptor)) {
                        if (requested >= renderer.getPageCount()) throw new IllegalArgumentException("Invalid page");
                        response.put("pages", renderer.getPageCount());
                        try (PdfRenderer.Page page = renderer.openPage(requested)) {
                            double scale = Math.min(4096.0 / Math.max(page.getWidth(), page.getHeight()),
                                    Math.sqrt(4000000.0 / ((double) page.getWidth() * page.getHeight())));
                            Bitmap bitmap = Bitmap.createBitmap(Math.max(1, (int) (page.getWidth() * scale)),
                                    Math.max(1, (int) (page.getHeight() * scale)), Bitmap.Config.ARGB_8888);
                            try {
                                bitmap.eraseColor(Color.WHITE);
                                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
                                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                                bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes);
                                response.put("bytes", bytes.toByteArray());
                            } finally { bitmap.recycle(); }
                        }
                    }
                    main.post(() -> { if (!closed) result.success(response); });
                } catch (Exception | OutOfMemoryError error) {
                    main.post(() -> { if (!closed) result.error("pdf_render", "This PDF could not be opened.", null); });
                }
            });
        });
    }

    void close() {
        closed = true;
        channel.setMethodCallHandler(null);
        worker.shutdown();
    }
}
