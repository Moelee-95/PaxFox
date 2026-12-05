package de.alhayali.moneva;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.DocumentsContract;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

/** Stream a private temporary ZIP to the user's document provider. */
final class BackupFileExporter {
    private static final int REQUEST_SAVE = 45021;
    private final Activity activity;
    private final MethodChannel channel;
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private MethodChannel.Result pending;
    private File source;
    private boolean closed;

    BackupFileExporter(Activity activity, BinaryMessenger messenger) {
        this.activity = activity;
        channel = new MethodChannel(messenger, "paxfox/backup_files");
        channel.setMethodCallHandler((call, result) -> {
            boolean document = "saveDocument".equals(call.method);
            if (!"save".equals(call.method) && !document) {
                result.notImplemented();
                return;
            }
            if (pending != null) {
                result.error("backup_busy", "A backup save is already open.", null);
                return;
            }
            try {
                String path = call.argument("path");
                String name = call.argument("name");
                File file = new File(path == null ? "" : path).getCanonicalFile();
                String root = activity.getCacheDir().getCanonicalPath() + File.separator;
                if (!file.isFile() || !file.getPath().startsWith(root) ||
                        name == null || !(document
                        ? name.matches("paxfox_invoice_[0-9]+_document_[0-9]+\\.(jpg|jpeg|png|webp|pdf)")
                        : name.matches("paxfox_backup_[0-9]+\\.zip"))) {
                    throw new IOException("Invalid backup file");
                }
                pending = result;
                source = file;
                Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(!document ? "application/zip" : name.endsWith(".pdf")
                                ? "application/pdf" : name.endsWith(".png") ? "image/png"
                                : name.endsWith(".webp") ? "image/webp" : "image/jpeg")
                        .putExtra(Intent.EXTRA_TITLE, name);
                activity.startActivityForResult(intent, REQUEST_SAVE);
            } catch (Exception error) {
                pending = null;
                source = null;
                result.error("backup_save", "Could not open the backup save dialog.", null);
            }
        });
    }

    boolean onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_SAVE) return false;
        final MethodChannel.Result result = pending;
        final File inputFile = source;
        if (result == null) return true;
        Uri destination = data == null ? null : data.getData();
        if (resultCode != Activity.RESULT_OK || destination == null) {
            pending = null;
            source = null;
            result.success(false);
            return true;
        }
        worker.execute(() -> {
            boolean saved = false;
            try (FileInputStream input = new FileInputStream(inputFile);
                 OutputStream output = activity.getContentResolver().openOutputStream(destination, "wt")) {
                if (output == null) throw new IOException("Destination unavailable");
                byte[] buffer = new byte[64 * 1024];
                for (int count; (count = input.read(buffer)) != -1;) output.write(buffer, 0, count);
                output.flush();
                saved = true;
            } catch (Exception error) {
                saved = false;
                try { DocumentsContract.deleteDocument(activity.getContentResolver(), destination); }
                catch (Exception ignored) { /* Provider may not support deleting a partial file. */ }
            }
            final boolean complete = saved;
            main.post(() -> {
                pending = null;
                source = null;
                if (closed) return;
                if (complete) result.success(true);
                else result.error("backup_save", "Could not save the full backup. Please retry.", null);
            });
        });
        return true;
    }

    void close() {
        closed = true;
        channel.setMethodCallHandler(null);
        if (pending != null) pending.error("backup_closed", "The backup save was interrupted.", null);
        pending = null;
        worker.shutdown();
    }
}
