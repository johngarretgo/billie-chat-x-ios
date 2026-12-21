//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A GIF from Klipy, stored in recents and favourites in the same shape Billie Chat uses.
nonisolated struct BillieGIF: Hashable, Identifiable, Codable {
    var title: String
    var shareUrl: String
    var mediaUrl: String
    var preview_url: String?
    var width: Int?
    var height: Int?
    var size: Int?
    var mimetype: String?

    var id: String { mediaUrl }
    var previewURL: URL? { URL(string: preview_url ?? mediaUrl) }
    var isMatrixMedia: Bool { mediaUrl.hasPrefix("mxc://") }
}

/// Klipy search, popular GIFs, recents and favourites.
enum BillieGIFs {
    // The same public client key Billie Chat ships in its config.
    private static let klipyKey = "14c9TW1VGEGB6xAoDtIm1Jgpat3Lvl7rqxeDKywiHS1btwfDjuVa112KInfVlj5k"
    private static let sizeLimit = 3 * 1024 * 1024
    static let recentType = "com.bechat.recent_gifs"
    static let favouritesType = "moe.sable.favorite_gifs"

    /// Popular GIFs when the query is empty, otherwise search results.
    static func search(_ query: String) async -> [BillieGIF] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var components = URLComponents(string: "https://api.klipy.com/api/v1/\(klipyKey)/gifs/\(trimmed.isEmpty ? "trending" : "search")")
        components?.queryItems = (trimmed.isEmpty ? [] : [URLQueryItem(name: "q", value: trimmed)]) + [URLQueryItem(name: "per_page", value: "50")]
        guard let url = components?.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        return parseKlipy(json)
    }

    static func parseKlipy(_ json: [String: Any]) -> [BillieGIF] {
        guard let outer = json["data"] as? [String: Any], let results = outer["data"] as? [[String: Any]] else { return [] }
        return results.compactMap { result in
            let formats = result["file"] as? [String: Any] ?? [:]
            func gif(_ size: String) -> (url: String, width: Int?, height: Int?, size: Int?)? {
                guard let format = formats[size] as? [String: Any],
                      let gif = format["gif"] as? [String: Any],
                      let url = gif["url"] as? String, !url.isEmpty else { return nil }
                return (url, gif["width"] as? Int, gif["height"] as? Int, gif["size"] as? Int)
            }
            let preview = gif("xs") ?? gif("sm") ?? gif("md")
            let candidates = [gif("hd"), gif("md"), preview].compactMap { $0 }
            guard let full = candidates.first(where: { ($0.size ?? 0) <= sizeLimit }) ?? candidates.last,
                  isAllowedKlipyURL(full.url) else {
                return nil
            }
            let slug = result["slug"] as? String
            return BillieGIF(title: (result["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "GIF",
                             shareUrl: slug.map { "https://klipy.com/gifs/\($0)" } ?? full.url,
                             mediaUrl: full.url,
                             preview_url: preview?.url ?? full.url,
                             width: full.width ?? preview?.width,
                             height: full.height ?? preview?.height,
                             size: full.size,
                             mimetype: "image/gif")
        }
    }

    static func isAllowedKlipyURL(_ string: String) -> Bool {
        guard let url = URL(string: string) else { return false }
        return url.scheme == "https" && url.host == "static.klipy.com" && url.port == nil && url.path.hasPrefix("/ii/")
    }

    // MARK: Recents and favourites

    static func recents() async -> [BillieGIF] {
        await list(recentType)
    }

    static func favourites() async -> [BillieGIF] {
        await list(favouritesType)
    }

    static func recordRecent(_ gif: BillieGIF) async {
        let updated = [gif] + (await recents()).filter { $0.mediaUrl != gif.mediaUrl }
        await save(Array(updated.prefix(20)), to: recentType)
    }

    /// Adds or removes a favourite; returns whether it is now a favourite.
    @discardableResult
    static func toggleFavourite(_ gif: BillieGIF) async -> Bool {
        var list = await favourites()
        let isFavourite = list.contains { $0.mediaUrl == gif.mediaUrl }
        if isFavourite {
            list.removeAll { $0.mediaUrl == gif.mediaUrl }
        } else {
            list.insert(gif, at: 0)
        }
        await save(list, to: favouritesType)
        return !isFavourite
    }

    private static func list(_ type: String) async -> [BillieGIF] {
        guard let object = await BillieAccount.shared.accountDataObject(type),
              let gifs = object["gifs"] as? [[String: Any]],
              let data = try? JSONSerialization.data(withJSONObject: gifs) else {
            return []
        }
        let decoded = (try? JSONDecoder().decode([Lenient].self, from: data)) ?? []
        return decoded.compactMap(\.gif).filter { isAllowedKlipyURL($0.mediaUrl) || $0.isMatrixMedia }
    }

    private static func save(_ gifs: [BillieGIF], to type: String) async {
        guard let data = try? JSONEncoder().encode(gifs),
              let array = try? JSONSerialization.jsonObject(with: data) else { return }
        // Keep any other fields Billie Chat stores beside the list.
        var object = await BillieAccount.shared.accountDataObject(type) ?? [:]
        object["gifs"] = array
        await BillieAccount.shared.setAccountData(type, object: object)
    }

    /// Decodes an entry even when Billie Chat left out optional fields or used `url` (older entries).
    private struct Lenient: Decodable {
        let gif: BillieGIF?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            let media = (try? container.decode(String.self, forKey: .mediaUrl)) ?? (try? container.decode(String.self, forKey: .url))
            guard let media else {
                gif = nil
                return
            }
            gif = BillieGIF(title: (try? container.decode(String.self, forKey: .title)) ?? "GIF",
                            shareUrl: (try? container.decode(String.self, forKey: .shareUrl)) ?? media,
                            mediaUrl: media,
                            preview_url: try? container.decode(String.self, forKey: .preview_url),
                            width: try? container.decode(Int.self, forKey: .width),
                            height: try? container.decode(Int.self, forKey: .height),
                            size: try? container.decode(Int.self, forKey: .size),
                            mimetype: try? container.decode(String.self, forKey: .mimetype))
        }

        enum Keys: String, CodingKey {
            case title, shareUrl, mediaUrl, url, preview_url, width, height, size, mimetype
        }
    }

    // MARK: Sending

    /// Downloads the GIF and writes it plus a first-frame JPEG thumbnail to temporary files.
    static func prepareForSending(_ gif: BillieGIF, mediaProvider: MediaProviderProtocol?) async -> (file: URL, thumbnail: URL, info: ImageInfo)? {
        let data: Data
        if gif.isMatrixMedia {
            guard let url = URL(string: gif.mediaUrl),
                  let source = try? MediaSourceProxy(url: url, mimeType: gif.mimetype ?? "image/gif"),
                  let mediaProvider,
                  case let .success(loaded) = await mediaProvider.loadImageDataFromSource(source) else {
                return nil
            }
            data = loaded
        } else {
            guard isAllowedKlipyURL(gif.mediaUrl), let url = URL(string: gif.mediaUrl),
                  let (loaded, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else {
                return nil
            }
            data = loaded
        }

        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let firstFrame = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let thumbnailData = UIImage(cgImage: firstFrame).jpegData(compressionQuality: 0.7) else {
            return nil
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("billie-gifs/\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safeTitle = gif.title.replacingOccurrences(of: "/", with: " ").prefix(60)
        let fileURL = folder.appendingPathComponent("\(safeTitle.isEmpty ? "GIF" : String(safeTitle)).gif")
        let thumbnailURL = folder.appendingPathComponent("thumbnail.jpg")
        do {
            try data.write(to: fileURL)
            try thumbnailData.write(to: thumbnailURL)
        } catch {
            return nil
        }
        let info = ImageInfo(width: UInt64(firstFrame.width),
                             height: UInt64(firstFrame.height),
                             mimeType: "image/gif",
                             fileSize: UInt64(data.count),
                             thumbnailInfo: ThumbnailInfo(width: UInt64(firstFrame.width),
                                                          height: UInt64(firstFrame.height),
                                                          mimeType: "image/jpeg",
                                                          fileSize: UInt64(thumbnailData.count)),
                             isAnimated: CGImageSourceGetCount(source) > 1)
        return (fileURL, thumbnailURL, info)
    }
}

/// Plays an animated GIF loaded from a URL (used in the GIF picker).
struct BillieAnimatedImage: UIViewRepresentable {
    let url: URL?

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.backgroundColor = .secondarySystemFill
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        guard let url, context.coordinator.loadedURL != url else { return }
        context.coordinator.loadedURL = url
        view.image = nil
        Task {
            guard let image = await BillieGIFImageCache.image(for: url), context.coordinator.loadedURL == url else { return }
            view.image = image
            view.startAnimating()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loadedURL: URL?
    }
}

enum BillieGIFImageCache {
    private static let cache = NSCache<NSURL, UIImage>()

    static func image(for url: URL) async -> UIImage? {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = animatedImage(from: data) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }

    static func animatedImage(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return UIImage(data: data) }
        var frames: [UIImage] = []
        var duration = 0.0
        for index in 0..<min(count, 120) {
            guard let frame = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(UIImage(cgImage: frame))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            duration += delay < 0.02 ? 0.1 : delay
        }
        return UIImage.animatedImage(with: frames, duration: duration)
    }
}
