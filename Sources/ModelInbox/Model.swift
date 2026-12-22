import Foundation
import SwiftUI

/// A model as returned by the Hugging Face models API (raw, cached to disk as-is).
struct HFModel: Codable, Sendable {
    let id: String
    let likes: Int?
    let downloads: Int?
    let createdAt: String?
    let pipeline_tag: String?
    let tags: [String]?
    let trendingScore: Double?
}

/// A feed entry with everything precomputed once, so filtering and sorting are instant.
struct Item: Identifiable, Hashable, Sendable {
    let id: String
    let org: String
    let name: String
    let likes: Int
    let trending: Double
    let created: Date
    let category: Category
    let license: LicenseKind
    let licenseID: String
    let macReady: Bool
    let isVariant: Bool
    let url: URL
    let searchKey: String

    init?(_ m: HFModel) {
        guard let cat = Category.of(pipeline: m.pipeline_tag),
              let c = m.createdAt, let date = Self.date(c),
              let url = URL(string: "https://huggingface.co/\(m.id)") else { return nil }
        let parts = m.id.split(separator: "/", maxSplits: 1).map(String.init)
        let tags = m.tags ?? []
        let lower = Set(tags.map { $0.lowercased() })
        id = m.id
        org = parts.first ?? ""
        name = parts.count > 1 ? parts[1] : m.id
        likes = m.likes ?? 0
        trending = m.trendingScore ?? 0
        created = date
        category = cat
        licenseID = tags.first { $0.hasPrefix("license:") }.map { String($0.dropFirst(8)) } ?? "unknown"
        license = LicenseKind(licenseID)
        macReady = !lower.isDisjoint(with: ["mlx", "coreml", "core-ml", "gguf"])
        isVariant = tags.contains { t in
            t.hasPrefix("base_model:quantized:") || t.hasPrefix("base_model:finetune:")
                || t.hasPrefix("base_model:adapter:") || t.hasPrefix("base_model:merge:")
        }
        self.url = url
        searchKey = m.id.lowercased()
    }
}

extension Item {
    /// "2026-12-22T17:48:55.000Z". The format styles are much faster than ISO8601DateFormatter for thousands of dates.
    private static func date(_ s: String) -> Date? {
        (try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(s, strategy: .iso8601))
    }
}

enum LicenseKind: String, Sendable {
    case commercial, conditions, nonCommercial, unknown

    init(_ id: String) {
        let s = id.lowercased()
        if s.contains("-nc") || s.contains("noncommercial") || s.contains("non-commercial")
            || s.contains("research") || s == "apple-amlr" || s.contains("flux-1-dev") {
            self = .nonCommercial
        } else if ["apache-2.0", "mit", "bsd", "bsd-2-clause", "bsd-3-clause", "cc-by-4.0", "cc-by-sa-4.0",
                   "cc0-1.0", "unlicense", "isc", "mpl-2.0", "artistic-2.0", "zlib", "cc-by-3.0"].contains(s) {
            self = .commercial
        } else if s.contains("openrail") || s.hasPrefix("llama") || s == "gemma" || s.hasPrefix("gpl")
                    || s.hasPrefix("lgpl") || s.hasPrefix("agpl") || s.contains("qwen") {
            self = .conditions
        } else {
            self = .unknown
        }
    }

    var label: String {
        switch self {
        case .commercial: "Commercial OK"
        case .conditions: "Conditions"
        case .nonCommercial: "Non-commercial"
        case .unknown: "Check license"
        }
    }

    var color: Color {
        switch self {
        case .commercial: Color(red: 0.36, green: 0.78, blue: 0.52)
        case .conditions: Color(red: 0.38, green: 0.72, blue: 0.80)
        case .nonCommercial: Color(red: 0.92, green: 0.42, blue: 0.40)
        case .unknown: Color(red: 0.90, green: 0.66, blue: 0.32)
        }
    }

    var allowsCommercial: Bool { self == .commercial || self == .conditions }
}

enum Category: String, CaseIterable, Identifiable, Sendable {
    case music = "Music", voice = "Voice", image = "Image", video = "Video", threeD = "3D", multi = "Multimodal"

    var id: String { rawValue }

    var pipelines: [String] {
        switch self {
        case .music: ["text-to-audio", "audio-to-audio"]
        case .voice: ["text-to-speech", "automatic-speech-recognition"]
        case .image: ["text-to-image", "image-to-image"]
        case .video: ["text-to-video", "image-to-video", "video-to-video"]
        case .threeD: ["image-to-3d", "text-to-3d"]
        case .multi: ["any-to-any"]
        }
    }

    var symbol: String {
        switch self {
        case .music: "waveform"
        case .voice: "mic.fill"
        case .image: "photo.fill"
        case .video: "film.fill"
        case .threeD: "cube.fill"
        case .multi: "square.stack.3d.up.fill"
        }
    }

    var color: Color {
        switch self {
        case .music: Color(red: 0.86, green: 0.52, blue: 0.42)
        case .voice: Color(red: 0.42, green: 0.62, blue: 0.90)
        case .image: Color(red: 0.70, green: 0.50, blue: 0.86)
        case .video: Color(red: 0.36, green: 0.74, blue: 0.66)
        case .threeD: Color(red: 0.88, green: 0.74, blue: 0.40)
        case .multi: Color(red: 0.62, green: 0.64, blue: 0.70)
        }
    }

    static func of(pipeline: String?) -> Category? {
        guard let pipeline else { return nil }
        return allCases.first { $0.pipelines.contains(pipeline) }
    }
}

/// Decides which models are worth a notification: each only once, when it first qualifies.
/// Getting popular can take a few days, so this looks back two weeks; anything older isn't a new release.
enum Arrivals {
    static let window: TimeInterval = 14 * 86_400

    /// `announced` maps model IDs to release times, so old entries can be dropped.
    static func pick(_ items: [Item], announced: [String: Double], now: Date) -> (arrived: [Item], announced: [String: Double]) {
        let start = now.addingTimeInterval(-window)
        let arrived = items.filter { $0.created > start && announced[$0.id] == nil }.sorted { $0.likes > $1.likes }
        var next = announced.filter { $0.value > start.timeIntervalSince1970 }
        for m in arrived { next[m.id] = m.created.timeIntervalSince1970 }
        return (arrived, next)
    }
}
