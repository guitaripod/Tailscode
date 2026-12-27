import Foundation

/// One file the speech engine reads, as it is published: its name, its size and the SHA-256 it must have.
public struct SpeechFile: Sendable, Equatable {
    public let name: String
    public let bytes: Int64
    public let sha256: String

    var url: URL { URL(string: "\(SpeechPack.source)/\(name).gz")! }

    /// The name on this device, which carries the revision, so a newer model never meets an older file.
    var installedName: String { "\(SpeechPack.revision.prefix(8))-\(name)" }
}

/// One language pack of tinyasr: about 35 MB for one to seven languages, fetched the first time one of them is
/// dictated in. Which language is spoken is always said, never guessed.
public struct SpeechPack: Sendable, Equatable, Identifiable {
    public static let modelName = "TinyASR"
    public static let license = "GPL-3.0"
    static let revision = "7a22af6ecb5b28aab96afb92be6b528b079a4d7d"
    static let source = "https://huggingface.co/TelegramMessenger/TinyASR/resolve/\(revision)/models"

    /// Tells speech from silence, for every pack.
    static let detector = SpeechFile(
        name: "silero_vad.onnx", bytes: 1_936_861,
        sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13")

    public let file: SpeechFile
    /// The languages a person can pick, as locale identifiers, and what the engine calls each.
    let languages: [String: String]

    public var id: String { file.name }
    public var bytes: Int64 { file.bytes + Self.detector.bytes }

    init(name: String, bytes: Int64, sha256: String, languages: [String: String]) {
        file = SpeechFile(name: name + ".tzf", bytes: bytes, sha256: sha256)
        self.languages = languages
    }

    /// The language a take would be heard in for the person's choice, nil meaning automatic, and the pack that
    /// hears it. A desktop with no language set is spoken to in English.
    public static func chosen(_ choice: String?, hint: String? = nil) -> (language: String, pack: SpeechPack)? {
        var candidates = [hint, Locale.preferredLanguages.first, Locale.current.identifier].compactMap { $0 }
        #if os(Linux)
            candidates.append("en")
        #endif
        for candidate in choice.map({ [$0] }) ?? candidates {
            if let (pack, _) = hearing(candidate) { return (candidate, pack) }
        }
        return nil
    }

    /// The names of the languages it hears, for a row that says what a download brings.
    public var languageNames: String {
        languages.keys.map(DictationReading.languageName).sorted().joined(separator: ", ")
    }

    /// The pack that hears a locale and the engine's own name for its language, or nil when none does. The
    /// region only matters where it is another language: Hong Kong and Macau speak Cantonese, and Taiwan
    /// writes Chinese in the traditional script.
    static func hearing(_ identifier: String) -> (pack: SpeechPack, code: String)? {
        guard let language = language(of: identifier) else { return nil }
        for pack in all {
            if let code = pack.languages[language] { return (pack, code) }
        }
        return nil
    }

    /// The entry of `offered` a locale means: "en" for en-GB, "nb" for no, "zh-Hant" for zh-TW.
    public static func language(of identifier: String) -> String? {
        let parts = identifier.split(whereSeparator: { "-_@.".contains($0) }).map(String.init)
        guard let base = parts.first?.lowercased(), !base.isEmpty else { return nil }
        let script = parts.dropFirst().first { $0.count == 4 }?.capitalized
        let region = parts.dropFirst().first { $0.count == 2 }?.uppercased()
        let known: String
        switch (base, script, region) {
        case ("no", _, _): known = "nb"
        case ("iw", _, _): known = "he"
        case ("zh", _, "HK"), ("zh", _, "MO"): known = "yue"
        case ("zh", "Hant", _), ("zh", nil, "TW"): known = "zh-Hant"
        case ("zh", _, _): known = "zh-Hans"
        case ("sr", "Latn", _), ("uz", "Cyrl", _): known = "\(base)-\(script ?? "")"
        default: known = base
        }
        return offered.contains(known) ? known : nil
    }

    public static let offered: Set<String> = Set(all.flatMap(\.languages.keys))

    static let all: [SpeechPack] = [
        SpeechPack(
            name: "en-es-it-pt", bytes: 32_201_841,
            sha256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20",
            languages: ["en": "en", "es": "es", "it": "it", "pt": "pt"]),
        SpeechPack(
            name: "en-ru-uk", bytes: 33_400_935,
            sha256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53",
            languages: ["ru": "ru", "uk": "uk"]),
        SpeechPack(
            name: "fr-de", bytes: 32_274_593,
            sha256: "bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226",
            languages: ["fr": "fr", "de": "de"]),
        SpeechPack(
            name: "nl-sv-no-da-is-af", bytes: 38_278_216,
            sha256: "f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234",
            languages: ["nl": "nl", "sv": "sv", "nb": "no-Bokmål", "nn": "no-Nynorsk", "da": "da", "is": "is", "af": "af"]),
        SpeechPack(
            name: "hu-fi-et", bytes: 37_774_766,
            sha256: "1a9748a89206e1dd0d34111d36e9c26e6ce81118da9258287601adcaaebca353",
            languages: ["hu": "hu", "fi": "fi", "et": "et"]),
        SpeechPack(
            name: "pl-cs-sk", bytes: 31_813_763,
            sha256: "66ecf9a7b787e9dc77e8b1eb56357e38f309101ea8c531825b34961f8da891fd",
            languages: ["pl": "pl", "cs": "cs", "sk": "sk"]),
        SpeechPack(
            name: "bg-sr-hr-bs-sl-mk", bytes: 36_792_910,
            sha256: "5a0818f88129b4ca15a6e5684901329a056661d9b8b8025d69ac8bb242d9d189",
            languages: ["bg": "bg", "sr": "sr", "sr-Latn": "sr_latn", "hr": "hr", "bs": "bs", "sl": "sl", "mk": "mk"]),
        SpeechPack(
            name: "ro-sq", bytes: 36_809_390,
            sha256: "3ded1e7a2330cf38ebabbf1521d90f91ab6f3c32fbf01be009910fc190546d91",
            languages: ["ro": "ro", "sq": "sq"]),
        SpeechPack(
            name: "el", bytes: 35_845_004,
            sha256: "d3f8672c1908d2bcc34c92ee33b32ea89deea0c0e94559b923d5b4a7f3cc2361",
            languages: ["el": "el"]),
        SpeechPack(
            name: "lt-lv", bytes: 36_807_639,
            sha256: "908d833e27a77289c20ff114b9567e45836d33eb7b79af037df649906b7d6991",
            languages: ["lt": "lt", "lv": "lv"]),
        SpeechPack(
            name: "be", bytes: 36_771_925,
            sha256: "550c75a2e67f7d9a8f9a294a30d174ea3d4e6823035ce7905581f034c406f744",
            languages: ["be": "be"]),
        SpeechPack(
            name: "tr-az", bytes: 31_313_496,
            sha256: "8c24de3262e4615cb0734a32be7ebf9e48eaddf60d9a9bfd4f95d16bb0691a78",
            languages: ["tr": "tr", "az": "az"]),
        SpeechPack(
            name: "ar", bytes: 31_288_180,
            sha256: "ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3",
            languages: ["ar": "ar"]),
        SpeechPack(
            name: "he", bytes: 37_799_563,
            sha256: "dcda824d137c690816796803af6dfccaab82beb3a1d9387e446803b12aa2d365",
            languages: ["he": "he"]),
        SpeechPack(
            name: "fa", bytes: 35_815_690,
            sha256: "88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f",
            languages: ["fa": "fa"]),
        SpeechPack(
            name: "ku", bytes: 36_787_158,
            sha256: "142e1985f19571e75761fecd7d40d27d67f6c21090e4245cdebbb28205b08ae8",
            languages: ["ku": "ku-Kurmanji", "ckb": "ku-Sorani"]),
        SpeechPack(
            name: "ka-hy", bytes: 36_813_389,
            sha256: "28977ea8f4dae34968e1bc8f717dc8c34773fdbad97e5991c4fa369e22e5d73b",
            languages: ["ka": "ka", "hy": "hy"]),
        SpeechPack(
            name: "kk-ky", bytes: 37_766_858,
            sha256: "9af0bc3bb49824d7c5e02a9f81118b19d5d8984af75479a8ab18e8e0ccc7bd12",
            languages: ["kk": "kk", "ky": "ky"]),
        SpeechPack(
            name: "uz", bytes: 34_192_838,
            sha256: "28593eb4d94907077162a508c3953913e25ee1ae7e1c49888812e86e4a955546",
            languages: ["uz": "uz-Latn", "uz-Cyrl": "uz-Cyrl"]),
        SpeechPack(
            name: "tt-ba", bytes: 37_754_681,
            sha256: "3417ec872ce7cd9fff0935534a01d788d05b66d5c3e1b6c84f2b46d020442052",
            languages: ["tt": "tt", "ba": "ba"]),
        SpeechPack(
            name: "tg", bytes: 36_742_394,
            sha256: "362f72d70df36b7c7dfeb78b440165d2c3035468dcb39eed0997aa371ebe2f69",
            languages: ["tg": "tg"]),
        SpeechPack(
            name: "tk", bytes: 36_778_359,
            sha256: "17c8a03f92f6a80f3d20536fea81b685b8fe801f7b2226c767cf0f27fb27c967",
            languages: ["tk": "tk"]),
        SpeechPack(
            name: "mn", bytes: 36_715_471,
            sha256: "4ad0c074a4996f2e7de27a96504b5967fb53dc218b1c701c7c7b34d87f50f295",
            languages: ["mn": "mn"]),
        SpeechPack(
            name: "hi-mr-ur", bytes: 31_845_582,
            sha256: "e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed",
            languages: ["hi": "hi", "mr": "mr", "ur": "ur"]),
        SpeechPack(
            name: "bn", bytes: 35_834_382,
            sha256: "acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791",
            languages: ["bn": "bn"]),
        SpeechPack(
            name: "gu-bn-pa-si-or-as", bytes: 38_290_793,
            sha256: "5199fb8981ed019731d7baa1b078043607814b9c10ee76f0ef741a4583d9c83d",
            languages: ["gu": "gu", "pa": "pa", "si": "si", "or": "or", "as": "as"]),
        SpeechPack(
            name: "ta-te-kn-ml", bytes: 38_749_394,
            sha256: "650a602c38c3472f0edc7aed79419fa059dc1b8887dc2e49e2333503add04853",
            languages: ["ta": "ta", "te": "te", "kn": "kn", "ml": "ml"]),
        SpeechPack(
            name: "zh", bytes: 37_248_428,
            sha256: "533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59",
            languages: ["zh-Hans": "zh-Hans", "zh-Hant": "zh-Hant"]),
        SpeechPack(
            name: "yue", bytes: 39_728_127,
            sha256: "8e7cce5aed5c546930259bb7f0eb5073b72194c2a403775b5b30e00c32fec29e",
            languages: ["yue": "yue"]),
        SpeechPack(
            name: "ja", bytes: 38_764_152,
            sha256: "a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7",
            languages: ["ja": "ja"]),
        SpeechPack(
            name: "ko", bytes: 37_771_646,
            sha256: "90628502ceb88b0d06f7d47a0d01f2a2c5be7ff5df940050c8a58837396a24f0",
            languages: ["ko": "ko"]),
        SpeechPack(
            name: "vi", bytes: 36_794_068,
            sha256: "57435cb0ccc03aabd571b15fe550dcb5474f7abc75d4e7f541aaa7d5cf6d25fe",
            languages: ["vi": "vi"]),
        SpeechPack(
            name: "th-lo", bytes: 36_804_870,
            sha256: "0293cfe94a3a344c308365e348570427d6436f7bcc737da961d69eedc4c2b7d8",
            languages: ["th": "th", "lo": "lo"]),
        SpeechPack(
            name: "id-ms", bytes: 31_307_736,
            sha256: "5f4dc3a9a59b4ffbac3dfcef3cbd487c1859cb3967f38c1400e7a85230ae7eac",
            languages: ["id": "id", "ms": "ms"]),
        SpeechPack(
            name: "my", bytes: 35_838_550,
            sha256: "d0deec7b8c745e5f66424c3b98e745d300b0c5f881372a040216dfcbdffda7ce",
            languages: ["my": "my"]),
        SpeechPack(
            name: "en-km", bytes: 30_127_841,
            sha256: "3c967ecf85208ef859f8610084df306b844f01a82f072aeda1413f960774d590",
            languages: ["km": "km"]),
        SpeechPack(
            name: "am", bytes: 36_730_123,
            sha256: "51a75b6df8bdc1b1d220015c5a9849499dfe63b8e1c59b7e9d4fa5777f6bb827",
            languages: ["am": "am"]),
    ]
}
