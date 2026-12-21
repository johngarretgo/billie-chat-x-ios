//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Recently sent stickers, newest first, in `com.bechat.recent_stickers` (shared with Billie Chat).
enum BillieRecentStickers {
    static let type = "com.bechat.recent_stickers"
    private static let maximum = 16

    static func load() async -> [ImagePack.Image] {
        guard let object = await BillieAccount.shared.accountDataObject(type),
              let stickers = object["stickers"] as? [[String: Any]] else {
            return []
        }
        return stickers.compactMap { entry in
            guard let shortcode = entry["shortcode"] as? String,
                  let image = entry["image"] as? [String: Any],
                  let urlString = image["url"] as? String,
                  urlString.hasPrefix("mxc://"),
                  let url = URL(string: urlString) else {
                return nil
            }
            let info = image["info"] as? [String: Any]
            let mimeType = info?["mimetype"] as? String
            guard let mediaSource = try? MediaSourceProxy(url: url, mimeType: mimeType) else { return nil }
            let imageInfo = ImageInfo(width: (info?["w"] as? Int).map(UInt64.init),
                                      height: (info?["h"] as? Int).map(UInt64.init),
                                      mimeType: mimeType,
                                      fileSize: (info?["size"] as? Int).map(UInt64.init))
            return ImagePack.Image(shortcode: shortcode,
                                   body: image["body"] as? String ?? shortcode,
                                   mediaSource: mediaSource,
                                   info: imageInfo)
        }
    }

    static func record(_ image: ImagePack.Image) async {
        let url = image.mediaSource.url.absoluteString
        var info: [String: Any] = [:]
        if let width = image.info?.width { info["w"] = width }
        if let height = image.info?.height { info["h"] = height }
        if let mimeType = image.info?.mimeType { info["mimetype"] = mimeType }
        if let size = image.info?.fileSize { info["size"] = size }
        let entry: [String: Any] = ["shortcode": image.shortcode,
                                    "image": ["url": url, "body": image.body, "info": info, "usage": ["sticker"]]]

        var object = await BillieAccount.shared.accountDataObject(type) ?? [:]
        let current = (object["stickers"] as? [[String: Any]]) ?? []
        let others = current.filter { (($0["image"] as? [String: Any])?["url"] as? String) != url }
        object["stickers"] = Array(([entry] + others).prefix(maximum))
        await BillieAccount.shared.setAccountData(type, object: object)
    }
}
