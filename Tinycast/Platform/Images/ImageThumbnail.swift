import AppKit
import ClipboardPrivacy
import ImageIO
import Synchronization

enum ImageThumbnail {
    private static let cache = ThumbnailCache(
        rowBytes: 8 * 1024 * 1024, previewBytes: 8 * 1024 * 1024)

    /// Frees the preview bitmaps on dismiss; row thumbnails stay warm for a re-open.
    static func purgePreviews() {
        cache.purgePreviews()
    }

    /// Cache-only, never touching disk, so a warm thumbnail renders on the same frame.
    static func cached(_ url: URL, maxPixel: CGFloat) -> NSImage? {
        cache.cached(url, maxPixel: maxPixel)
    }

    /// A freshly-decoded, thereafter-immutable `NSImage` is safe to move across the actor boundary.
    private struct Decoded: @unchecked Sendable { let image: NSImage? }

    /// Returns the decode directly, so an eviction mid-decode can't strand a placeholder.
    static func loadAsync(
        _ url: URL, maxPixel: CGFloat, copyingWith helper: URL? = nil, cipher: ClipboardImages? = nil
    ) async -> NSImage? {
        if let cached = cached(url, maxPixel: maxPixel) { return cached }
        var decodable = url
        if let helper, let cipher, let copy = ImageDerivative.covering(url, maxPixel: Int(maxPixel.rounded(.up))),
            await makeCopy(copy, of: url, helper: helper, cipher: cipher)
        {
            decodable = copy.url
        }
        // A tile scrolled away mid-copy must not fall back to the full-size decode it was avoiding.
        guard !Task.isCancelled else { return nil }
        return await Task.detached(priority: .userInitiated) { [decodable] in
            if let image = decode(decodable, cachingAs: url, maxPixel: maxPixel, cipher: cipher) {
                return Decoded(image: image)
            }
            guard decodable != url else { return Decoded(image: nil) }
            // An unreadable copy is dropped so the next draw remakes it; the original shows now.
            ImageDerivative.queue.async { try? FileManager.default.removeItem(at: decodable) }
            return Decoded(image: decode(url, cachingAs: url, maxPixel: maxPixel, cipher: cipher))
        }.value.image
    }

    private static func decode(_ file: URL, cachingAs url: URL, maxPixel: CGFloat, cipher: ClipboardImages?) -> NSImage? {
        guard let cgImage = downsample(file, maxPixel: maxPixel, cipher: cipher, thumbnail: file != url) else { return nil }
        let image = NSImage(
            cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        cache.store(
            image, for: url, maxPixel: maxPixel, cost: cgImage.bytesPerRow * cgImage.height)
        return image
    }

    private static func downsample(
        _ url: URL, maxPixel: CGFloat, cipher: ClipboardImages?, thumbnail: Bool
    ) -> CGImage? {
        let source: CGImageSource?
        if let cipher {
            guard let data = try? cipher.read(url, thumbnail: thumbnail) else { return nil }
            source = CGImageSourceCreateWithData(data as CFData, nil)
        } else {
            source = CGImageSourceCreateWithURL(url as CFURL, nil)
        }
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Waits on `ImageDerivative.queue`, off the cooperative pool, so a blob's delete waits it out.
    static func makeCopy(
        _ copy: ImageDerivative, of url: URL, helper: URL,
        timeout: DispatchTimeInterval = .seconds(10), cipher: ClipboardImages?
    ) async -> Bool {
        guard let cipher else { return false }
        if exists(copy) { return true }
        let process = Process()
        process.executableURL = helper
        process.arguments = ["thumbnail", String(copy.edge)]
        process.standardError = FileHandle.nullDevice
        let cancelled = Cancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                ImageDerivative.queue.async {
                    let made = run(
                        process, making: copy, of: url, timeout: timeout, cancelled: cancelled, cipher: cipher)
                    continuation.resume(returning: made)
                }
            }
        } onCancel: {
            cancelled.flag.withLock { $0 = true }
            terminate(process)
        }
    }

    private static func run(
        _ process: Process, making copy: ImageDerivative, of url: URL,
        timeout: DispatchTimeInterval, cancelled: Cancellation, cipher: ClipboardImages
    ) -> Bool {
        if exists(copy) { return true }
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        guard !cancelled.flag.withLock({ $0 }),
            let bytes = try? cipher.read(url),
            let size = pixelSize(of: bytes),
            Int(max(size.width, size.height)) > copy.edge,
            let exit = try? process.runObservingExit()
        else { return false }
        // A cancel between the check and the launch found nothing running to terminate.
        if cancelled.flag.withLock({ $0 }) { terminate(process) }
        let deadline = DispatchWorkItem { terminate(process) }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: deadline)
        let data: Data?
        do {
            try input.sendInput(bytes)
            data = try output.fileHandleForReading.readToEnd()
        } catch {
            terminate(process)
            data = nil
        }
        exit.wait()
        deadline.cancel()
        guard process.terminationStatus == 0, let data, !data.isEmpty,
            !cancelled.flag.withLock({ $0 }) else { return false }
        do {
            var folder = copy.url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            try cipher.write(data, to: copy.url, thumbnail: true)
            return true
        } catch { return false }
    }

    private final class Cancellation: Sendable {
        let flag = Mutex(false)
    }

    /// `terminate()` traps on a process that never launched, so the state has to be asked first.
    private static func terminate(_ process: Process) {
        if process.isRunning { process.terminate() }
    }

    private static func exists(_ copy: ImageDerivative) -> Bool {
        FileManager.default.fileExists(atPath: copy.url.path)
    }

    /// Pixel dimensions read from image metadata — no full decode.
    static func pixelSize(of url: URL) -> CGSize? {
        pixelSize(CGImageSourceCreateWithURL(url as CFURL, nil))
    }

    static func pixelSize(of bytes: Data) -> CGSize? {
        pixelSize(CGImageSourceCreateWithData(bytes as CFData, nil))
    }

    private static func pixelSize(_ source: CGImageSource?) -> CGSize? {
        guard let source,
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = props[kCGImagePropertyPixelWidth] as? Int,
            let height = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return CGSize(width: width, height: height)
    }
}
