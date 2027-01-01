import Foundation
import Testing

private func api(_ json: String) throws -> HFModel { try JSONDecoder().decode(APIModel.self, from: Data(json.utf8)).model }
private func item(_ id: String = "a/b", tags: [String] = [], likes: Int = 0, parameters: Int? = nil, files: Bool? = nil, created: String = "2027-01-01T10:00:00.000Z") throws -> Item {
    try #require(Item(HFModel(id: id, likes: likes, createdAt: created, pipeline_tag: "text-to-speech", tags: tags, parameters: parameters, hasFiles: files)))
}

@Test func advertsHaveNoFiles() throws {
    let advert = try api(#"{"id":"x/Video-API","siblings":[{"rfilename":".gitattributes"},{"rfilename":"LICENSE"},{"rfilename":"README.md"},{"rfilename":"examples/generate.py"},{"rfilename":"openapi.json"}]}"#)
    #expect(advert.hasFiles == false)
    for f in ["model.safetensors", "a/b.gguf", "engines.zip", "Decoder.mlpackage.zip", "x.cmf", "weights.PTH", "model-00001-of-00002.safetensors", "pytorch_model.bin"] { #expect(ModelFiles.isModel(f), "\(f)") }
    for f in ["README.md", "LICENSE", "samples/a.wav", "assets/x.PNG", "model.safetensors.index.json", "", "a/"] { #expect(!ModelFiles.isModel(f), "\(f)") }
}

@Test func missingFileListCountsAsFiles() throws {
    #expect(try api(#"{"id":"x/y"}"#).hasFiles == nil)
    #expect(try item(files: nil).hasFiles)
}

@Test func strangeCardsDontBreakTheAnswer() throws {
    #expect(try api(#"{"id":"x/y","cardData":{"license_name":["a","b"]}}"#).licenseName == nil)
    #expect(try api(#"{"id":"x/y","cardData":null,"safetensors":{"parameters":{}},"gguf":{"total":5}}"#).parameters == 5)
}

@Test(arguments: [("apache-2.0", LicenseKind.commercial), ("cc-by-nc-4.0", .nonCommercial), ("flux-1-dev-non-commercial-license", .nonCommercial), ("qwen-research", .nonCommercial),
                  ("stabilityai-ai-community", .conditions), ("creativeml-openrail-m", .conditions), ("fish-audio-community-license", .unknown), ("proprietary-all-rights-reserved", .nonCommercial), ("other", .unknown), ("", .none)])
func licenses(_ id: String, _ kind: LicenseKind) { #expect(LicenseKind(id) == kind) }

@Test func licenseNameReplacesOther() throws {
    let m = HFModel(id: "a/b", createdAt: "2027-01-01T10:00:00.000Z", pipeline_tag: "text-to-image", tags: ["license:other"], licenseName: "krea-2-non-commercial")
    #expect(Item(m)?.license == .nonCommercial)
    #expect(try item().license == LicenseKind.none)
}

@Test(arguments: [(3_800_000_000, "3.8B"), (36_000_000_000, "36B"), (350_000_000, "350M"), (999_900_000, "1B"), (5_000, nil)] as [(Int, String?)])
func sizes(_ n: Int, _ text: String?) throws { #expect(try item(parameters: n).size == text) }

@Test func mostLikedMacCopyWins() throws {
    func copy(_ id: String, _ likes: Int) -> HFModel { HFModel(id: id, likes: likes, tags: ["mlx", "base_model:org/big", "base_model:quantized:org/big"]) }
    var v = MacVersions([copy("x/small", 2), copy("y/small", 9)], checked: .now)
    #expect(v["org/big"] == "y/small")
    v.add([try item("z/new-gguf", tags: ["gguf", "base_model:quantized:org/new"]), try item("z/tune", tags: ["gguf", "base_model:finetune:org/other"]), try item("z/torch", tags: ["base_model:quantized:org/torch"])])
    #expect(v["org/new"] == "z/new-gguf")
    #expect(v["org/other"] == nil && v["org/torch"] == nil)
}

@Test func mergingKeepsDetails() {
    let bare = HFModel(id: "a/b", likes: 3), full = HFModel(id: "a/b", likes: 3, parameters: 7, hasFiles: false)
    #expect(bare.merged(with: full).hasFiles == false && full.merged(with: bare).parameters == 7)
}

@Test func arrivalsAreAnnouncedOnce() throws {
    let now = try Date("2027-01-02T00:00:00Z", strategy: .iso8601), new = try item("a/new"), old = try item("a/old", created: "2026-11-01T10:00:00.000Z")
    let first = Arrivals.pick([new, old], announced: [:], now: now)
    #expect(first.arrived.map(\.id) == ["a/new"])
    #expect(Arrivals.pick([new, old], announced: first.announced, now: now).arrived.isEmpty)
}

@Test func oldCacheStillLoads() throws {
    let m = try JSONDecoder().decode([HFModel].self, from: Data(#"[{"id":"a/b","likes":1,"tags":["mlx"],"pipeline_tag":"text-to-speech","createdAt":"2027-01-01T10:00:00.000Z"}]"#.utf8))
    #expect(m.compactMap(Item.init).first?.macReady == true)
}
