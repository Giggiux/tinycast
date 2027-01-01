import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
nonisolated enum ClipboardTextHelper {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count == 3 else { exit(2) }
        do {
            if args[1] == "thumbnail", let edge = Int(args[2]), [256, 1080].contains(edge) {
                guard let data = try FileHandle.standardInput.readToEnd(),
                    let copy = thumbnail(data, edge: edge) else { exit(1) }
                try FileHandle.standardOutput.write(contentsOf: copy)
                return
            }
            let text: String
            if args[1] == "image-stdin" {
                guard let data = try FileHandle.standardInput.readToEnd() else { exit(1) }
                text = try await ClipboardTextExtractor.extract(imageData: data)
            } else {
                guard ["image", "pdf"].contains(args[1]) else { exit(2) }
                text = try await ClipboardTextExtractor.extract(
                    at: URL(fileURLWithPath: args[2]), isPDF: args[1] == "pdf")
            }
            try FileHandle.standardOutput.write(contentsOf: Data(text.utf8))
        } catch {
            exit(1)
        }
    }

    private static func thumbnail(_ input: Data, edge: Int) -> Data? {
        guard let image = CGImageSourceCreateWithData(input as CFData, nil),
            let decoded = CGImageSourceCreateThumbnailAtIndex(
                image, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: edge
                ] as CFDictionary)
        else { return nil }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, decoded, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
