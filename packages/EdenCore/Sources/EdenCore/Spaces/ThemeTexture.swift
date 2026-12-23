import SwiftUI

extension Grain {
    /// The same tile on both platforms, including the dial's sample.
    @MainActor public static func image(_ texture: SpaceGradient.Texture?) -> Image? {
        tiles[texture ?? .grain]
    }

    @MainActor private static let tiles: [SpaceGradient.Texture: Image] = {
        var images: [SpaceGradient.Texture: Image] = [:]
        for texture in SpaceGradient.Texture.allCases {
            guard let provider = CGDataProvider(data: Data(pixels(texture: texture)) as CFData),
                  let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            else { continue }
            images[texture] = Image(decorative: image, scale: 2).resizable(resizingMode: .tile)
        }
        return images
    }()
}
