// iPad only, see PlayerCard.swift
#if canImport(UIKit)
import ImageIO
import SwiftUI
import LyrenneCore

/// A picked picture, and turning it into a cover YouTube takes
struct CoverPicture: Identifiable {
    let id = UUID()
    let image: UIImage

    /// The picture, upright and shrunk while decoding, so a huge photo never lands in memory whole
    static func read(_ data: Data) async -> UIImage? {
        await Task.detached {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 2048,
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }.value
    }

    /// The square as a JPEG of at most 1080 px and 2 MB, YouTube's limit
    static func encode(_ image: UIImage, _ crop: CoverCrop) -> Data? {
        let square = crop.square(image.size)
        let edge = min(max(square.width.rounded(), 512), 1080)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true // a JPEG has no transparency
        let k = edge / square.width
        let cover = UIGraphicsImageRenderer(size: CGSize(width: edge, height: edge), format: format).image { _ in
            image.draw(in: CGRect(x: -square.minX * k, y: -square.minY * k, width: image.size.width * k, height: image.size.height * k))
        }
        let tries = [0.92, 0.8, 0.6].lazy.compactMap { cover.jpegData(compressionQuality: $0) }
        return tries.first { $0.count <= 2 * 1024 * 1024 } ?? tries.last
    }
}

/// The square cut: drag to move, pinch or slide to zoom. What the square shows is what is saved.
struct CoverEditor: View {
    let image: UIImage
    let save: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var crop = CoverCrop()
    /// Where the crop was when the fingers went down
    @State private var before: CoverCrop?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                GeometryReader { box in
                    let view = min(box.size.width, box.size.height)
                    preview(view).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(spacing: 12) {
                    Image(systemName: "plus.magnifyingglass").foregroundStyle(Color.lyOnSurfaceVariant)
                    Slider(value: Binding(get: { crop.zoom }, set: { crop = crop.zoomed(to: $0, image.size) }), in: 1...CoverCrop.maxZoom)
                        .tint(Color.gold)
                        .accessibilityLabel("Zoom")
                }
                .frame(maxWidth: 480)
                Text("Drag to move, pinch to zoom").lyrenneType(.secondary).foregroundStyle(Color.lyOnSurfaceVariant)
            }
            .padding(24)
            .background(Color.lyBackground)
            .navigationTitle("Playlist cover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let jpeg = CoverPicture.encode(image, crop) { save(jpeg) }
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled() // a drag down moves the picture, not the sheet
    }

    private func preview(_ view: CGFloat) -> some View {
        let square = crop.square(image.size)
        let k = view / square.width
        return Image(uiImage: image).resizable()
            .frame(width: image.size.width * k, height: image.size.height * k)
            .offset(x: -square.minX * k, y: -square.minY * k)
            .frame(width: view, height: view, alignment: .topLeading)
            .clipShape(.rect(cornerRadius: LyrenneTokens.radiusTile))
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0).simultaneously(with: MagnifyGesture())
                    .onChanged { g in
                        let start = before ?? crop
                        before = start
                        let move = g.first?.translation ?? .zero
                        crop = start.zoomed(to: start.zoom * (g.second?.magnification ?? 1), image.size)
                            .panned(move.width, move.height, view: view, image.size)
                    }
                    .onEnded { _ in before = nil }
            )
            .accessibilityLabel("Cover preview")
    }

    /// A striped picture for the CI screenshot (LYRENNE_COVER=1)
    static var sample: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 1000)).image { c in
            for i in 0..<16 {
                UIColor(hue: CGFloat(i) / 16, saturation: 0.7, brightness: 0.8, alpha: 1).setFill()
                c.fill(CGRect(x: i * 100, y: 0, width: 100, height: 1000))
            }
        }
    }
}
#endif
