import AppKit
import AVFoundation
import ImageIO
import SwiftUI

enum Thumbnails {
    private static let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 200
        return c
    }()

    private static let animatedCache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.countLimit = 24
        return c
    }()

    /// 一覧用の静止サムネイル(GIF は 1 コマ目)。重いのでバックグラウンドで作る。
    static func load(_ url: URL, kind: Kind) async -> NSImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        let image: NSImage? = await Task.detached(priority: .utility) {
            if Task.isCancelled { return nil }
            if kind == .video {
                let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 480, height: 480)
                guard let cg = try? await gen.image(at: .zero).image else { return nil }
                return NSImage(cgImage: cg, size: .zero)
            }
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 480,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return NSImage(cgImage: cg, size: .zero)
        }.value
        guard !Task.isCancelled else { return nil }
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }

    /// ホバー中の GIF アニメーションをバックグラウンドで読み込みキャッシュする。
    static func loadAnimated(_ url: URL) async -> NSImage? {
        if let hit = animatedCache.object(forKey: url as NSURL) { return hit }
        let image: NSImage? = await Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return nil }
            return NSImage(contentsOf: url)
        }.value
        guard !Task.isCancelled else { return nil }
        if let image { animatedCache.setObject(image, forKey: url as NSURL) }
        return image
    }

    /// アイテム削除時にサムネイル・GIF キャッシュを解放する。
    static func evict(_ url: URL) {
        cache.removeObject(forKey: url as NSURL)
        animatedCache.removeObject(forKey: url as NSURL)
    }
}

/// ホバー中の GIF をアニメーション表示する(NSImageView が動かす)
struct AnimatedImage: NSViewRepresentable {
    let url: URL

    final class Coordinator {
        var currentURL: URL?
        var loadTask: Task<Void, Never>?
        deinit { loadTask?.cancel() }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSImageView {
        let v = NSImageView()
        v.imageScaling = .scaleProportionallyUpOrDown
        v.animates = true
        load(url, into: v, coordinator: context.coordinator)
        return v
    }

    func updateNSView(_ v: NSImageView, context: Context) {
        guard context.coordinator.currentURL != url else { return }
        load(url, into: v, coordinator: context.coordinator)
    }

    private func load(_ url: URL, into view: NSImageView, coordinator: Coordinator) {
        coordinator.loadTask?.cancel()
        coordinator.currentURL = url
        coordinator.loadTask = Task { @MainActor in
            let img = await Thumbnails.loadAnimated(url)
            guard !Task.isCancelled, coordinator.currentURL == url else { return }
            view.image = img
        }
    }
}
