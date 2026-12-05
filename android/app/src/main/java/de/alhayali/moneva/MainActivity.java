package de.alhayali.moneva;

import android.content.Intent;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;

public class MainActivity extends FlutterActivity {
    private InvoiceImageEncoder invoiceImageEncoder;
    private BackupFileExporter backupFileExporter;
    private InvoiceDocumentRenderer invoiceDocumentRenderer;

    @Override
    public void configureFlutterEngine(FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        invoiceImageEncoder = new InvoiceImageEncoder(
                flutterEngine.getDartExecutor().getBinaryMessenger());
        backupFileExporter = new BackupFileExporter(this,
                flutterEngine.getDartExecutor().getBinaryMessenger());
        invoiceDocumentRenderer = new InvoiceDocumentRenderer(this,
                flutterEngine.getDartExecutor().getBinaryMessenger());
    }

    @Override
    public void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (backupFileExporter != null && backupFileExporter.onActivityResult(requestCode, resultCode, data)) return;
        super.onActivityResult(requestCode, resultCode, data);
    }

    @Override
    public void cleanUpFlutterEngine(FlutterEngine flutterEngine) {
        if (invoiceDocumentRenderer != null) {
            invoiceDocumentRenderer.close();
            invoiceDocumentRenderer = null;
        }
        if (backupFileExporter != null) {
            backupFileExporter.close();
            backupFileExporter = null;
        }
        if (invoiceImageEncoder != null) {
            invoiceImageEncoder.close();
            invoiceImageEncoder = null;
        }
        super.cleanUpFlutterEngine(flutterEngine);
    }
}
