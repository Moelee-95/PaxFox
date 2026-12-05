import Flutter
import ImageIO
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let invoiceImageQueue = DispatchQueue(
    label: "paxfox.invoice-image-preparation",
    qos: .userInitiated
  )
  private var invoiceImageChannel: FlutterMethodChannel?
  private var backupFileExporter: BackupFileExporter?
  private var documentChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "InvoiceImagePreparation"
    ) else { return }
    let channel = FlutterMethodChannel(
      name: "paxfox/invoice_images",
      binaryMessenger: registrar.messenger()
    )
    let queue = invoiceImageQueue
    channel.setMethodCallHandler { call, result in
      guard call.method == "prepare" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
        let path = arguments["path"] as? String,
        !path.isEmpty
      else {
        result(FlutterError(
          code: "image_preparation",
          message: "Cannot read this invoice image.",
          details: nil
        ))
        return
      }
      // Serial native decoding bounds peak memory when several pages arrive.
      // Never run image decoding or JPEG encoding on Flutter's platform thread.
      queue.async {
        let response: Any = autoreleasepool {
          do {
            return FlutterStandardTypedData(bytes: try prepareInvoiceImage(at: path))
          } catch let error as InvoiceImagePreparationError {
            return FlutterError(
              code: "image_preparation",
              message: error.message,
              details: nil
            )
          } catch {
            return FlutterError(
              code: "image_preparation",
              message: "Cannot read this invoice image.",
              details: nil
            )
          }
        }
        DispatchQueue.main.async { result(response) }
      }
    }
    invoiceImageChannel = channel
    backupFileExporter = BackupFileExporter(messenger: registrar.messenger())
    let documents = FlutterMethodChannel(name: "paxfox/invoice_documents", binaryMessenger: registrar.messenger())
    documents.setMethodCallHandler { call, result in
      guard call.method == "renderPdf" else { result(FlutterMethodNotImplemented); return }
      guard let arguments = call.arguments as? [String: Any],
        let path = arguments["path"] as? String, let page = arguments["page"] as? Int else {
        result(FlutterError(code: "pdf_render", message: "Cannot read this PDF.", details: nil)); return
      }
      queue.async {
        let response: Any = autoreleasepool {
          do { return try renderInvoicePdf(path: path, index: page) }
          catch { return FlutterError(code: "pdf_render", message: "This PDF could not be opened.", details: nil) }
        }
        DispatchQueue.main.async { result(response) }
      }
    }
    documentChannel = documents
  }
}

/// UIDocumentPicker exports the file URL directly, without copying a large ZIP
/// through Flutter's method channel or materializing the archive as Data.
private final class BackupFileExporter: NSObject, UIDocumentPickerDelegate {
  private let channel: FlutterMethodChannel
  private var pending: FlutterResult?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "paxfox/backup_files", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      guard call.method == "save" || call.method == "saveDocument" else { result(FlutterMethodNotImplemented); return }
      guard self.pending == nil else {
        result(FlutterError(code: "backup_busy", message: "A backup save is already open.", details: nil))
        return
      }
      guard let arguments = call.arguments as? [String: Any],
        let path = arguments["path"] as? String else {
        result(FlutterError(code: "backup_save", message: "Cannot read the backup file.", details: nil))
        return
      }
      let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
      let roots = [URL(fileURLWithPath: NSTemporaryDirectory())] +
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
      guard roots.contains(where: { file.path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }),
        FileManager.default.fileExists(atPath: file.path) else {
        result(FlutterError(code: "backup_save", message: "Cannot read the backup file.", details: nil))
        return
      }
      var presenter = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }?.rootViewController
      while let presented = presenter?.presentedViewController { presenter = presented }
      guard let presenter = presenter else {
        result(FlutterError(code: "backup_save", message: "Cannot open the backup save dialog.", details: nil))
        return
      }
      let picker: UIDocumentPickerViewController
      if #available(iOS 14.0, *) {
        picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
      } else {
        picker = UIDocumentPickerViewController(url: file, in: .exportToService)
      }
      picker.delegate = self
      self.pending = result
      presenter.present(picker, animated: true)
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let result = pending
    pending = nil
    result?(!urls.isEmpty)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let result = pending
    pending = nil
    result?(false)
  }
}

private func renderInvoicePdf(path: String, index: Int) throws -> [String: Any] {
  let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
  let roots = [URL(fileURLWithPath: NSTemporaryDirectory())] +
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask) +
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
  guard index >= 0, roots.contains(where: { url.path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }),
    let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber,
    size.int64Value <= 25 * 1024 * 1024,
    let document = CGPDFDocument(url as CFURL), !document.isEncrypted,
    index < document.numberOfPages, let page = document.page(at: index + 1) else {
    throw InvoiceImagePreparationError.unsupported
  }
  let box = page.getBoxRect(.cropBox)
  guard box.width > 0, box.height > 0 else { throw InvoiceImagePreparationError.unsupported }
  let rotated = abs(page.rotationAngle) % 180 == 90
  let pageWidth = rotated ? box.height : box.width
  let pageHeight = rotated ? box.width : box.height
  let scale = min(4096 / max(pageWidth, pageHeight), sqrt(4_000_000 / (pageWidth * pageHeight)))
  let width = max(1, Int(pageWidth * scale)), height = max(1, Int(pageHeight * scale))
  guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    throw InvoiceImagePreparationError.unsupported
  }
  context.setFillColor(UIColor.white.cgColor)
  context.fill(CGRect(x: 0, y: 0, width: width, height: height))
  context.concatenate(page.getDrawingTransform(.cropBox,
    rect: CGRect(x: 0, y: 0, width: width, height: height), rotate: 0, preserveAspectRatio: true))
  context.drawPDFPage(page)
  guard let image = context.makeImage(), let bytes = UIImage(cgImage: image).pngData() else {
    throw InvoiceImagePreparationError.unsupported
  }
  return ["pages": document.numberOfPages, "bytes": FlutterStandardTypedData(bytes: bytes)]
}

private enum InvoiceImagePreparationError: Error {
  case tooLarge
  case unsupported

  var message: String {
    switch self {
    case .tooLarge:
      return "An image is too large (25 MB limit)."
    case .unsupported:
      return "Unsupported invoice image."
    }
  }
}

private func prepareInvoiceImage(at path: String) throws -> Data {
  let maximumSourceBytes = 25 * 1024 * 1024
  let targetBytes = 1024 * 1024
  let maximumPixels = 4_000_000.0
  let url = URL(fileURLWithPath: path)
  let attributes = try FileManager.default.attributesOfItem(atPath: path)
  guard let sourceSize = attributes[.size] as? NSNumber else {
    throw InvoiceImagePreparationError.unsupported
  }
  guard sourceSize.int64Value <= Int64(maximumSourceBytes) else {
    throw InvoiceImagePreparationError.tooLarge
  }
  let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
  guard bytes.count <= maximumSourceBytes else {
    throw InvoiceImagePreparationError.tooLarge
  }
  guard !bytes.isEmpty,
    let source = CGImageSourceCreateWithData(
      bytes as CFData,
      [kCGImageSourceShouldCache: false] as CFDictionary
    ),
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
      as? [CFString: Any],
    let pixelWidth = properties[kCGImagePropertyPixelWidth] as? NSNumber,
    let pixelHeight = properties[kCGImagePropertyPixelHeight] as? NSNumber
  else {
    throw InvoiceImagePreparationError.unsupported
  }
  let width = pixelWidth.doubleValue
  let height = pixelHeight.doubleValue
  guard width.isFinite, height.isFinite, width > 0, height > 0 else {
    throw InvoiceImagePreparationError.unsupported
  }
  let shortEdge = min(width, height)
  let longEdge = max(width, height)
  let pixelCount = width * height
  let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
  let isJpeg = CGImageSourceGetType(source).map { $0 as String } == UTType.jpeg.identifier
  // Inspect metadata before requesting any pixels: compatible small JPEGs need
  // neither a decode nor another lossy encode, and remain byte-identical.
  if isJpeg && orientation == 1 && bytes.count <= targetBytes
    && shortEdge <= 2000 && longEdge <= 6000 && pixelCount <= maximumPixels {
    return bytes
  }

  let scale = min(
    1.0,
    min(2000.0 / shortEdge, min(6000.0 / longEdge, sqrt(maximumPixels / pixelCount)))
  )
  var maximumDimension = max(1, Int(floor(longEdge * scale)))
  // Account for ImageIO rounding the other edge up to a whole pixel.
  while maximumDimension > 1
    && Double(maximumDimension) * ceil(Double(maximumDimension) * shortEdge / longEdge)
      > maximumPixels {
    maximumDimension -= 1
  }
  let thumbnailOptions: [CFString: Any] = [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: maximumDimension,
    kCGImageSourceShouldCacheImmediately: true,
  ]
  // ImageIO performs decoder-level downsampling and applies EXIF orientation;
  // a full camera-sized bitmap and a PNG round trip are never requested.
  guard let image = CGImageSourceCreateThumbnailAtIndex(
    source, 0, thumbnailOptions as CFDictionary
  ) else {
    throw InvoiceImagePreparationError.unsupported
  }
  let output = NSMutableData()
  guard let destination = CGImageDestinationCreateWithData(
    output as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
  ) else {
    throw InvoiceImagePreparationError.unsupported
  }
  // ImageIO's documented default composites alpha onto white for JPEG. Keep
  // that default rather than allocating another bitmap for opaque camera photos.
  CGImageDestinationAddImage(
    destination,
    image,
    [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary
  )
  guard CGImageDestinationFinalize(destination) else {
    throw InvoiceImagePreparationError.unsupported
  }
  return output as Data
}
