import Foundation
import SwiftUI

/// What the app keeps of a model from the Hugging Face models API (cached to disk).
struct HFModel: Codable, Sendable {
    let id: String
    var likes: Int?
    var downloads: Int?
    var createdAt: String?
    var pipeline_tag: String?
    var tags: [String]?
    var trendingScore: Double?
    /// The license's own name when the tag only says "other".
    var licenseName: String?
    /// The number of parameters, if the files say so.
    var parameters: Int?
    /// Whether there is anything to download besides texts, code and samples. Nil if the answer didn't include the files.
    var hasFiles: Bool?

    /// The same model often comes in several answers, and not every answer has all the details.
    func merged(with o: HFModel) -> HFModel {
        var m = self
        m.licenseName = licenseName ?? o.licenseName
        m.parameters = parameters ?? o.parameters
        m.hasFiles = hasFiles ?? o.hasFiles
        m.trendingScore = trendingScore ?? o.trendingScore
        return m
    }
}

/// A model exactly as the API sends it. File lists can have thousands of entries, so they aren't kept.
struct APIModel: Decodable, Sendable {
    struct File: Decodable, Sendable { let rfilename: String }
    struct Size: Decodable, Sendable { let total: Int? }
    struct Card: Decodable, Sendable {
        let license_name: String?
        private enum Keys: String, CodingKey { case license_name }
        init(from d: Decoder) throws {
            // Written by hand by the authors, so anything can be in there.
            license_name = try? d.container(keyedBy: Keys.self).decode(String.self, forKey: .license_name)
        }
    }
    let id: String
    let likes: Int?, downloads: Int?, createdAt: String?, pipeline_tag: String?, tags: [String]?, trendingScore: Double?
    let cardData: Card?, safetensors: Size?, gguf: Size?, siblings: [File]?

    static let fields = ["likes", "downloads", "createdAt", "pipeline_tag", "tags", "trendingScore", "cardData", "safetensors", "gguf", "siblings"]

    var model: HFModel {
        HFModel(id: id, likes: likes, downloads: downloads, createdAt: createdAt, pipeline_tag: pipeline_tag, tags: tags,
                trendingScore: trendingScore, licenseName: cardData?.license_name, parameters: safetensors?.total ?? gguf?.total,
                hasFiles: siblings.map { $0.contains { ModelFiles.isModel($0.rfilename) } })
    }
}

/// Tells a model from an empty page: adverts and announcements only have texts, code and samples.
enum ModelFiles {
    private static let others: Set<String> = [
        "md", "txt", "json", "jsonl", "yaml", "yml", "toml", "cfg", "ini", "csv", "tsv", "xml", "html", "css", "js", "ts", "tsx",
        "py", "ipynb", "sh", "bat", "ps1", "swift", "c", "cpp", "h", "rs", "go", "java", "kt", "lock", "log", "pdf", "svg", "ico",
        "png", "jpg", "jpeg", "gif", "webp", "avif", "bmp", "mp4", "mov", "webm", "wav", "mp3", "flac", "ogg", "m4a", "gitattributes", "gitignore", "gitkeep",
    ]
    static func isModel(_ path: String) -> Bool {
        guard let name = path.split(separator: "/").last, let dot = name.lastIndex(of: ".") else { return false } // LICENSE, NOTICE, Dockerfile
        return !others.contains(name[name.index(after: dot)...].lowercased())
    }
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
    /// The model this one is a smaller copy of.
    let original: String?
    let parameters: Int?
    let hasFiles: Bool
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
        let tag = tags.first { $0.hasPrefix("license:") }.map { String($0.dropFirst(8)) }
        licenseID = tag == "other" ? m.licenseName ?? "other" : tag ?? ""
        license = LicenseKind(licenseID)
        macReady = !lower.isDisjoint(with: Self.macTags)
        original = MacVersions.original(tags)
        parameters = m.parameters
        hasFiles = m.hasFiles ?? true
        isVariant = tags.contains { t in
            t.hasPrefix("base_model:quantized:") || t.hasPrefix("base_model:finetune:")
                || t.hasPrefix("base_model:adapter:") || t.hasPrefix("base_model:merge:")
        }
        self.url = url
        searchKey = m.id.lowercased()
    }
}

extension Item {
    static let macTags = ["mlx", "coreml", "core-ml", "gguf"]

    /// "3.8B", "350M"
    var size: String? {
        guard let n = parameters, n >= 1_000_000 else { return nil }
        let (v, unit) = n >= 999_500_000 ? (Double(n) / 1e9, "B") : (Double(n) / 1e6, "M")
        return v.formatted(.number.precision(.fractionLength(0...(v < 10 && unit == "B" ? 1 : 0))).locale(Locale(identifier: "en_US"))) + unit
    }

    /// "2026-12-22T17:48:55.000Z". The format styles are much faster than ISO8601DateFormatter for thousands of dates.
    private static func date(_ s: String) -> Date? {
        (try? Date(s, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(s, strategy: .iso8601))
    }
}

enum LicenseKind: String, Sendable {
    case commercial, conditions, nonCommercial, unknown, none

    init(_ id: String) {
        let s = id.lowercased()
        if s.isEmpty {
            self = .none
        } else if s.contains("-nc") || s.contains("noncommercial") || s.contains("non-commercial")
            || s.contains("research") || s.contains("proprietary") || s == "apple-amlr" || s.contains("flux-1-dev") {
            self = .nonCommercial
        } else if ["apache-2.0", "mit", "bsd", "bsd-2-clause", "bsd-3-clause", "cc-by-4.0", "cc-by-sa-4.0",
                   "cc0-1.0", "unlicense", "isc", "mpl-2.0", "artistic-2.0", "zlib", "cc-by-3.0"].contains(s) {
            self = .commercial
        } else if s.contains("openrail") || s.hasPrefix("llama") || s == "gemma" || s.hasPrefix("gpl")
                    || s.hasPrefix("lgpl") || s.hasPrefix("agpl") || s.contains("qwen")
                    || s.hasPrefix("stabilityai") || s.hasPrefix("tencent-hunyuan") || s.hasPrefix("nvidia-open-model") || s.hasPrefix("openmdw") {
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
        case .none: "No license"
        }
    }

    var color: Color {
        switch self {
        case .commercial: Color(red: 0.36, green: 0.78, blue: 0.52)
        case .conditions: Color(red: 0.38, green: 0.72, blue: 0.80)
        case .nonCommercial: Color(red: 0.92, green: 0.42, blue: 0.40)
        case .unknown: Color(red: 0.90, green: 0.66, blue: 0.32)
        case .none: Color(red: 0.62, green: 0.64, blue: 0.70)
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

/// Which originals can be run on a Mac through somebody's converted copy, kept on disk. Asked about once a day.
struct MacVersions: Codable, Sendable {
    /// Original → the most liked copy in a Mac format.
    private(set) var copies: [String: String] = [:]
    private(set) var checked = Date.distantPast
    static let maxAge: TimeInterval = 86_400
    static let libraries = ["mlx", "gguf", "coreml"]

    subscript(_ id: String) -> String? { copies[id] }

    init() {}
    init(contentsOf url: URL) {
        if let d = try? Data(contentsOf: url), let m = try? JSONDecoder().decode(Self.self, from: d) { self = m }
    }
    /// From the most to the least liked copy, so the first one wins.
    init(_ models: [HFModel], checked: Date) {
        for m in models.sorted(by: { ($0.likes ?? 0) > ($1.likes ?? 0) }) {
            if let o = Self.original(m.tags ?? []), copies[o] == nil { copies[o] = m.id }
        }
        self.checked = checked
    }
    /// New copies show up in the feed before the next daily check.
    mutating func add(_ items: [Item]) {
        for i in items where i.macReady { if let o = i.original, copies[o] == nil { copies[o] = i.id } }
    }
    func save(to url: URL) {
        if let d = try? JSONEncoder().encode(self) { try? d.write(to: url, options: .atomic) }
    }
    static func original(_ tags: [String]) -> String? {
        tags.first { $0.hasPrefix("base_model:quantized:") }.map { String($0.dropFirst("base_model:quantized:".count)) }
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
