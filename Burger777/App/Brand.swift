import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers

@MainActor
final class Brand: ObservableObject {
    @Published private(set) var logo: UIImage?

    private static func location() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("restaurant.png")
    }

    init() {
        if let url = try? Self.location() { logo = UIImage(contentsOfFile: url.path) }
    }

    func replace(with data: Data) async throws {
        let png = try await Task.detached(priority: .userInitiated) {
            try Self.thumbnail(data)
        }.value
        guard let replacement = UIImage(data: png) else { throw CocoaError(.fileReadCorruptFile) }
        try png.write(to: Self.location(), options: [.atomic, .completeFileProtection])
        logo = replacement
    }

    func restore() throws {
        let url = try Self.location()
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        logo = nil
    }

    nonisolated private static func thumbnail(_ data: Data) throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 768
        ]
        let result = NSMutableData()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let output = CGImageDestinationCreateWithData(result as CFMutableData,
                                                             UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileReadCorruptFile) }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
        return result as Data
    }
}

enum Palette {
    static let background = Color(.sRGB, red: 0.125, green: 0.098, blue: 0.078, opacity: 1)
    static let panel = Color(red: 0.18, green: 0.145, blue: 0.123)
    static let amber = Color(red: 1.0, green: 0.702, blue: 0.235)
    static let cream = Color(red: 1, green: 0.959, blue: 0.875)
}

struct RestaurantMark: View {
    let logo: UIImage?
    let size: CGFloat

    // Some runner versions put app assets in a nested SwiftPM resource bundle.
    private static let markBundle: Bundle = {
        if UIImage(named: "Mark") != nil { return .main }
        let urls = Bundle.main.urls(forResourcesWithExtension: "bundle", subdirectory: nil) ?? []
        for url in urls {
            if let bundle = Bundle(url: url),
               UIImage(named: "Mark", in: bundle, compatibleWith: nil) != nil {
                return bundle
            }
        }
        return .main
    }()

    var body: some View {
        Group {
            if let logo {
                Image(uiImage: logo).resizable().scaledToFit()
            } else {
                Image("Mark", bundle: Self.markBundle).resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.21, style: .continuous))
        .accessibilityHidden(true)
    }
}
