import Foundation

/// Which of the model files a turn made or named are one and the same model.
///
/// An agent saves a model as Blender's own file and hands over a GLB and a USDZ beside it, and a
/// person wants to see one model, not three. Files of one name in one folder are one model, shown
/// from the file that holds the most of it: Blender's own, with the scene its picture is taken in,
/// then the formats a viewer reads, then the rest. A model a call made on the way is shown only in a
/// turn whose words name none, and then the last few.
enum Model3DSiblings {
    static let best = ["blend", "usdz", "glb", "usdc", "usda", "usd", "gltf", "fbx", "obj", "ply", "stl"]
    static let mostUnnamed = 3

    /// The paths left out, of the models a turn holds in the order it came to them.
    static func folded(_ models: [(path: String, isMade: Bool)]) -> Set<String> {
        guard models.count > 1 else { return [] }
        let named = Set(models.filter { !$0.isMade }.map { stem($0.path) })
        var kept: [String: String] = [:]
        var order: [String] = []
        for model in models {
            let stem = stem(model.path)
            guard named.isEmpty || named.contains(stem) else { continue }
            guard let held = kept[stem] else {
                kept[stem] = model.path
                order.append(stem)
                continue
            }
            if rank(model.path) < rank(held) { kept[stem] = model.path }
        }
        if named.isEmpty { for stem in order.dropLast(mostUnnamed) { kept[stem] = nil } }
        return Set(models.map(\.path)).subtracting(kept.values)
    }

    private static func stem(_ path: String) -> String {
        path.lastIndex(of: ".").map { String(path[..<$0]) } ?? path
    }

    private static func rank(_ path: String) -> Int {
        guard let dot = path.lastIndex(of: ".") else { return best.count }
        return best.firstIndex(of: path[path.index(after: dot)...].lowercased()) ?? best.count
    }
}
