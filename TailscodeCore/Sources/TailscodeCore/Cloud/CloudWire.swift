import Foundation

/// The bodies the picture routes take and give. Every field here is one the server's own tests hold to.
enum CloudWire {
    /// Dates come to the second or finer, as the server wrote them down.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let words = try container.decode(String.self)
            guard let date = moment(words) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "no date: \(words)")
            }
            return date
        }
        return decoder
    }

    static func moment(_ words: String) -> Date? {
        let whole = words.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: whole)
    }

    private struct Body: Encodable {
        let model: String
        let prompt: String
        let n = 1
        let resolution: String?
        let aspectRatio: String
        let background: String?
        let image: [String]?

        private enum CodingKeys: String, CodingKey {
            case model, prompt, n, resolution, background, image
            case aspectRatio = "aspect_ratio"
        }
    }

    static func body(_ order: CloudOrder, model: CloudCatalog.Model, pictures: [CloudAttachment]) throws -> Data {
        let shape = order.aspect.flatMap { $0.cloudShape(among: model.shapes) } ?? "auto"
        let cutout = order.cutout && model.size(order.size)?.takesCutout == true
        let isMax = order.size == .max
        return try JSONEncoder().encode(
            Body(
                model: isMax ? CloudCatalog.maxID : model.id, prompt: order.words,
                resolution: isMax ? nil : order.size.rawValue, aspectRatio: shape,
                background: cutout ? "transparent" : nil,
                image: pictures.isEmpty
                    ? nil : pictures.map { "data:\($0.mime);base64,\($0.data.base64EncodedString())" }))
    }

    private struct Finished: Decodable {
        struct File: Decodable { let url: String? }
        struct Picture: Decodable {
            let counted: Int?
            let model: String?
            let maker: String?
            let resolution: String?
        }
        let data: [File]
        let picture: Picture?
    }

    private struct Failed: Decodable {
        struct Detail: Decodable {
            let message: String?
            let code: String?
            let balance: Int?
            let reason: String?
            let until: Date?
            let status: Int?
        }
        let error: Detail
        let status: Int?
    }

    /// Reads what a picture route answered, as one body or as a stream that ended.
    ///
    /// - Parameter asked: the size it was asked for at, where the answer does not say.
    static func answer(_ status: Int, _ data: Data, asked: CloudSize?) -> CloudAnswer {
        guard status == 200 else { return told(status, data) }
        if let finished = finished(data, asked: asked) { return .painted(finished) }
        guard let last = lastEvent(in: data) else { return .silent }
        switch last.name {
        case "completed": return finished(last.data, asked: asked).map(CloudAnswer.painted) ?? .silent
        case "error": return told((try? decoder.decode(Failed.self, from: last.data))?.status ?? 500, last.data)
        default: return .silent
        }
    }

    private static func finished(_ data: Data, asked: CloudSize?) -> CloudPainted? {
        guard let read = try? decoder.decode(Finished.self, from: data),
            let url = read.data.lazy.compactMap(\.url).compactMap(URL.init(string:)).first
        else { return nil }
        let size = read.picture?.resolution.flatMap(CloudSize.init(rawValue:)) ?? asked ?? .oneK
        return CloudPainted(
            url: url, maker: read.picture?.maker ?? "", model: read.picture?.model ?? "", size: size,
            counted: read.picture?.counted ?? 1)
    }

    /// The last event of a stream that says how it ended. One cut off in the middle has none.
    static func lastEvent(in data: Data) -> (name: String, data: Data)? {
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        for block in text.components(separatedBy: "\n\n").reversed() {
            var name: String?
            var lines: [Substring] = []
            for line in block.split(separator: "\n") {
                if line.hasPrefix("event:") {
                    name = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("data:") {
                    lines.append(line.dropFirst(5).drop { $0 == " " })
                }
            }
            if let name, name == "completed" || name == "error" {
                return (name, Data(lines.joined(separator: "\n").utf8))
            }
        }
        return nil
    }

    /// What an answer that is no picture means for the one that was asked for.
    private static func told(_ status: Int, _ data: Data) -> CloudAnswer {
        let code = (try? decoder.decode(Failed.self, from: data))?.error.code
        switch code {
        case "still_painting": return .stillPainting
        case "already_painting": return .busy
        default: break
        }
        if let refusal = refusal(status, data) { return .refused(refusal) }
        return status == 404 ? .unknown : .silent
    }

    /// A refusal read off an error. Nil for what may pass by itself and says nothing about the picture.
    static func refusal(_ status: Int, _ data: Data) -> CloudRefusal? {
        let detail = (try? decoder.decode(Failed.self, from: data))?.error
        func refused(_ kind: CloudRefusal.Kind) -> CloudRefusal {
            CloudRefusal(
                kind, reason: detail?.reason, until: detail?.until, left: detail?.balance, detail: detail?.message)
        }
        switch detail?.code {
        case "moderation_blocked": return refused(.words)
        case "no_image": return refused(.unclear)
        case "cloud_closed": return refused(.closed)
        case "cloud_full": return refused(.full)
        case "picture_limit": return refused(.limit)
        case "insufficient_credits": return refused(.short)
        case "consent_needed": return refused(.consent)
        case "device_unknown": return refused(.device)
        case "guard_unavailable": return refused(.check)
        case "provider_unavailable": return refused(.down)
        case "picture_gone": return refused(.gone)
        case "key_reused": return refused(.other)
        default: break
        }
        switch status {
        case 400, 413, 422: return refused(.wrong)
        case 401: return refused(.account)
        case 403, 451: return refused(.away)
        default: return nil
        }
    }
}
