import Foundation

/// A glTF binary read into what a renderer draws: the server writes one for a client that has no
/// viewer of its own to hand a model to.
///
/// Blender wrote it, so it is read as Blender writes: one buffer, triangles, the metallic and
/// roughness material, pictures inside the file, objects that move, turn and grow along a timeline,
/// and figures that bend with their bones. Everything read is checked against the file's own size,
/// since a file is only as honest as whatever wrote it.
public struct GLBModel: Sendable {
    public struct Surface: Sendable {
        public let points: [SIMD3<Float>]
        public let normals: [SIMD3<Float>]
        public let places: [SIMD2<Float>]
        public let colours: [SIMD4<Float>]
        public let indices: [UInt32]
        public let material: Int?
        /// The four bones each point follows and how much, for a figure that has them.
        fileprivate let bones: [SIMD4<UInt16>]
        fileprivate let pulls: [SIMD4<Float>]
    }

    public struct Material: Sendable, Equatable {
        public var colour = SIMD4<Float>(1, 1, 1, 1)
        public var metal: Float = 1
        public var rough: Float = 1
        public var glow = SIMD3<Float>(0, 0, 0)
        public var colourPicture: Int?
        public var surfacePicture: Int?
        public var normalPicture: Int?
        public var glowPicture: Int?
        public var normalDepth: Float = 1
        public var isClear = false
        public var cutoff: Float?
        public var isTwoSided = false

        public init() {}
    }

    public struct Node: Sendable {
        public let name: String
        public let parent: Int?
        public let mesh: Int?
        /// The bones that move its surface, which then stands wherever they take it.
        fileprivate let skin: Int?
        public var isBoned: Bool { skin != nil }
        fileprivate let rest: Pose
        fileprivate let matrix: Matrix?
    }

    /// Four columns, as OpenGL and Metal take them.
    public struct Matrix: Sendable, Equatable {
        public var columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)

        public static let identity = Matrix(
            columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)))

        public static func == (one: Matrix, two: Matrix) -> Bool { one.columns == two.columns }

        static func * (one: Matrix, two: Matrix) -> Matrix {
            Matrix(columns: (one * two.columns.0, one * two.columns.1, one * two.columns.2, one * two.columns.3))
        }

        static func * (one: Matrix, vector: SIMD4<Float>) -> SIMD4<Float> {
            let first = one.columns.0 * vector.x + one.columns.1 * vector.y
            return first + one.columns.2 * vector.z + one.columns.3 * vector.w
        }

        public func moved(_ point: SIMD3<Float>) -> SIMD3<Float> {
            let there = self * SIMD4(point, 1)
            return SIMD3(there.x, there.y, there.z)
        }

        public var list: [Float] {
            [columns.0, columns.1, columns.2, columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] }
        }
    }

    struct Pose: Sendable {
        var place = SIMD3<Float>(0, 0, 0)
        var turn = SIMD4<Float>(0, 0, 0, 1)
        var size = SIMD3<Float>(1, 1, 1)

        var matrix: Matrix {
            let (x, y, z, w) = (turn.x, turn.y, turn.z, turn.w)
            let one = SIMD4(1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0) * size.x
            let two = SIMD4(2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0) * size.y
            let three = SIMD4(2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0) * size.z
            return Matrix(columns: (one, two, three, SIMD4(place, 1)))
        }
    }

    struct Track: Sendable {
        enum Moves: String { case translation, rotation, scale }

        let node: Int
        let moves: Moves
        let times: [Float]
        let values: [SIMD4<Float>]
        let steps: Bool

        func value(at time: Float) -> SIMD4<Float> {
            guard let first = times.first, let last = times.last, time > first else { return values[0] }
            guard time < last else { return values[times.count - 1] }
            var low = 0
            var high = times.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if times[middle] <= time { low = middle } else { high = middle }
            }
            guard !steps, times[high] > times[low] else { return values[low] }
            let share = (time - times[low]) / (times[high] - times[low])
            guard moves == .rotation else { return values[low] + (values[high] - values[low]) * share }
            let near = (values[low] * values[high]).sum() < 0 ? -values[high] : values[high]
            let mixed = values[low] + (near - values[low]) * share
            let long = (mixed * mixed).sum().squareRoot()
            return long > 0 ? mixed / long : values[low]
        }
    }

    public enum Failure: Error, Sendable { case unreadable(String) }

    public private(set) var nodes: [Node] = []
    public private(set) var meshes: [[Surface]] = []
    public private(set) var materials: [Material] = []
    /// The bytes of each picture, a PNG or a JPEG.
    public private(set) var pictures: [Data] = []
    /// How long its animation is in seconds, 0 when it stands still.
    public private(set) var seconds: Double = 0
    private var tracks: [Track] = []
    private var skins: [[(bone: Int, rest: Matrix)]] = []
    private var order: [Int] = []

    public init(_ data: Data) throws {
        let (json, buffer) = try Self.chunks(data)
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: json)
        } catch {
            throw Failure.unreadable("its description: \(error)")
        }
        let reader = Reader(file: file, buffer: buffer)
        pictures = (file.images ?? []).map { $0.bufferView.flatMap(reader.view) ?? Data() }
        materials = (file.materials ?? []).map { Self.material($0, file) }
        meshes = try (file.meshes ?? []).map { try $0.primitives.compactMap(reader.surface) }
        let count = file.nodes?.count ?? 0
        skins = (file.skins ?? []).map { reader.bones($0, nodes: count) }
        try readNodes(file)
        for animation in file.animations ?? [] { tracks += reader.tracks(animation, nodes: nodes.count) }
        seconds = Double(tracks.compactMap(\.times.last).max() ?? 0)
        guard nodes.contains(where: { $0.mesh != nil }) else { throw Failure.unreadable("nothing to draw") }
    }

    /// Where every node stands at a moment of the animation, or as the file rests when it has none.
    public func poses(at time: Double) -> [Matrix] {
        var poses = nodes.map(\.rest)
        var moved = Set<Int>()
        for track in tracks {
            let value = track.value(at: Float(time))
            moved.insert(track.node)
            switch track.moves {
            case .translation: poses[track.node].place = SIMD3(value.x, value.y, value.z)
            case .rotation: poses[track.node].turn = value
            case .scale: poses[track.node].size = SIMD3(value.x, value.y, value.z)
            }
        }
        var found = [Matrix](repeating: .identity, count: nodes.count)
        for index in order {
            let own = moved.contains(index) ? poses[index].matrix : nodes[index].matrix ?? poses[index].matrix
            found[index] = nodes[index].parent.map { found[$0] * own } ?? own
        }
        return found
    }

    /// The box round everything drawn, as the model stands at the start of its animation.
    public var bounds: (low: SIMD3<Float>, high: SIMD3<Float>) {
        var box = Model3DParts.Box()
        let poses = poses(at: 0)
        for node in nodes.indices {
            for (_, points, _) in placed(node, poses) { points.forEach { box.take($0) } }
        }
        return (box.low, box.high)
    }

    /// The surfaces of a node where they stand: moved with their object, or bent by their bones.
    private func placed(_ index: Int, _ poses: [Matrix]) -> [(Surface, points: [SIMD3<Float>], normals: [SIMD3<Float>])] {
        (nodes[index].mesh.map { meshes[$0] } ?? []).map { surface in
            bent(surface, by: index, poses) ?? (surface, surface.points.map(poses[index].moved), surface.normals)
        }
    }

    /// A figure's surface where its bones have taken it, in the model's own space, or nil for one
    /// that has none and moves with its object.
    public func bent(
        _ surface: Surface, by node: Int, _ poses: [Matrix]
    ) -> (Surface, points: [SIMD3<Float>], normals: [SIMD3<Float>])? {
        guard let skin = nodes[node].skin, !surface.bones.isEmpty else { return nil }
        let moves = skins[skin].map { poses[$0.bone] * $0.rest }
        guard !moves.isEmpty else { return nil }
        var points = surface.points
        var normals = surface.normals
        for index in points.indices {
            let (bones, pulls) = (surface.bones[index], surface.pulls[index])
            var point = SIMD4<Float>(0, 0, 0, 0)
            var normal = SIMD4<Float>(0, 0, 0, 0)
            for one in 0..<4 where pulls[one] > 0 {
                let move = moves[min(Int(bones[one]), moves.count - 1)]
                point += (move * SIMD4(surface.points[index], 1)) * pulls[one]
                normal += (move * SIMD4(surface.normals[index], 0)) * pulls[one]
            }
            points[index] = SIMD3(point.x, point.y, point.z)
            normals[index] = SIMD3(normal.x, normal.y, normal.z)
        }
        return (surface, points, normals)
    }

    /// The model's surface for finding the object under a pointer, at a moment of its animation.
    /// `Blender` names each node after the object it was.
    public func parts(at time: Double = 0) -> Model3DParts {
        var parts = Model3DParts()
        let poses = poses(at: time)
        for (index, node) in nodes.enumerated() {
            for (surface, points, _) in placed(index, poses) {
                parts.add(node.name, points: points, indices: surface.indices)
            }
        }
        return parts
    }

    private mutating func readNodes(_ file: File) throws {
        let all = file.nodes ?? []
        var parents = [Int?](repeating: nil, count: all.count)
        for (index, node) in all.enumerated() {
            for child in node.children ?? [] {
                guard all.indices.contains(child), parents[child] == nil, child != index else {
                    throw Failure.unreadable("its objects hold each other")
                }
                parents[child] = index
            }
        }
        nodes = all.enumerated().map { index, node in
            var rest = Pose()
            if let place = node.translation, place.count == 3 { rest.place = SIMD3(place[0], place[1], place[2]) }
            if let turn = node.rotation, turn.count == 4 { rest.turn = SIMD4(turn[0], turn[1], turn[2], turn[3]) }
            if let size = node.scale, size.count == 3 { rest.size = SIMD3(size[0], size[1], size[2]) }
            let matrix = node.matrix.flatMap { list -> Matrix? in
                guard list.count == 16 else { return nil }
                let columns = (0..<4).map { SIMD4(list[$0 * 4], list[$0 * 4 + 1], list[$0 * 4 + 2], list[$0 * 4 + 3]) }
                return Matrix(columns: (columns[0], columns[1], columns[2], columns[3]))
            }
            return Node(
                name: node.name ?? "Object \(index + 1)", parent: parents[index],
                mesh: node.mesh.flatMap { meshes.indices.contains($0) ? $0 : nil }, skin: node.skin.flatMap { skins.indices.contains($0) ? $0 : nil },
                rest: rest, matrix: matrix)
        }
        var children = [[Int]](repeating: [], count: all.count)
        for (index, parent) in parents.enumerated() { if let parent { children[parent].append(index) } }
        order = parents.indices.filter { parents[$0] == nil }
        var next = 0
        while next < order.count {
            order += children[order[next]]
            next += 1
        }
        guard order.count == all.count else { throw Failure.unreadable("its objects hold each other") }
    }

    private static func chunks(_ data: Data) throws -> (json: Data, buffer: Data) {
        let data = Data(data)
        func word(_ at: Int) -> Int {
            Int(data[at]) | Int(data[at + 1]) << 8 | Int(data[at + 2]) << 16 | Int(data[at + 3]) << 24
        }
        guard data.count >= 20, data.starts(with: Array("glTF".utf8)), word(4) == 2 else {
            throw Failure.unreadable("not a GLB")
        }
        var json: Data?
        var buffer = Data()
        var at = 12
        while at + 8 <= data.count {
            let size = word(at)
            guard size <= data.count - at - 8 else { throw Failure.unreadable("cut short") }
            let body = data.subdata(in: at + 8..<at + 8 + size)
            switch word(at + 4) {
            case 0x4E4F_534A: json = json ?? body
            case 0x004E_4942: buffer = buffer.isEmpty ? body : buffer
            default: break
            }
            at += 8 + size + (4 - size % 4) % 4
        }
        guard let json else { throw Failure.unreadable("no description") }
        return (json, buffer)
    }

    private static func material(_ found: File.Material, _ file: File) -> Material {
        func picture(_ info: File.TextureInfo?) -> Int? {
            guard let index = info?.index, let textures = file.textures, textures.indices.contains(index),
                let source = textures[index].source, file.images?.indices.contains(source) == true
            else { return nil }
            return source
        }
        var material = Material()
        let surface = found.pbrMetallicRoughness
        if let colour = surface?.baseColorFactor, colour.count == 4 {
            material.colour = SIMD4(colour[0], colour[1], colour[2], colour[3])
        }
        material.metal = surface?.metallicFactor ?? 1
        material.rough = surface?.roughnessFactor ?? 1
        if let glow = found.emissiveFactor, glow.count == 3 {
            material.glow = SIMD3(glow[0], glow[1], glow[2]) * (found.extensions?.strength?.emissiveStrength ?? 1)
        }
        material.colourPicture = picture(surface?.baseColorTexture)
        material.surfacePicture = picture(surface?.metallicRoughnessTexture)
        material.normalPicture = picture(found.normalTexture)
        material.normalDepth = found.normalTexture?.scale ?? 1
        material.glowPicture = picture(found.emissiveTexture)
        material.isClear = found.alphaMode == "BLEND"
        material.cutoff = found.alphaMode == "MASK" ? found.alphaCutoff ?? 0.5 : nil
        material.isTwoSided = found.doubleSided ?? false
        return material
    }
}

extension GLBModel {
    /// The parts of glTF's description that are read.
    fileprivate struct File: Decodable {
        struct Node: Decodable {
            let name: String?
            let children: [Int]?
            let mesh: Int?
            let skin: Int?
            let translation: [Float]?
            let rotation: [Float]?
            let scale: [Float]?
            let matrix: [Float]?
        }

        struct Mesh: Decodable { let primitives: [Primitive] }

        struct Skin: Decodable {
            let joints: [Int]
            let inverseBindMatrices: Int?
        }

        struct Primitive: Decodable {
            let attributes: [String: Int]
            let indices: Int?
            let material: Int?
            let mode: Int?
        }

        struct Accessor: Decodable {
            let bufferView: Int?
            let byteOffset: Int?
            let componentType: Int
            let normalized: Bool?
            let count: Int
            let type: String
        }

        struct View: Decodable {
            let byteOffset: Int?
            let byteLength: Int
            let byteStride: Int?
        }

        struct TextureInfo: Decodable {
            let index: Int
            let scale: Float?
            let texCoord: Int?
        }

        struct Surface: Decodable {
            let baseColorFactor: [Float]?
            let metallicFactor: Float?
            let roughnessFactor: Float?
            let baseColorTexture: TextureInfo?
            let metallicRoughnessTexture: TextureInfo?
        }

        struct Strength: Decodable { let emissiveStrength: Float? }

        struct Extensions: Decodable {
            let strength: Strength?
            enum CodingKeys: String, CodingKey { case strength = "KHR_materials_emissive_strength" }
        }

        struct Material: Decodable {
            let pbrMetallicRoughness: Surface?
            let normalTexture: TextureInfo?
            let emissiveTexture: TextureInfo?
            let emissiveFactor: [Float]?
            let alphaMode: String?
            let alphaCutoff: Float?
            let doubleSided: Bool?
            let extensions: Extensions?
        }

        struct Texture: Decodable { let source: Int? }
        struct Image: Decodable { let bufferView: Int? }

        struct Animation: Decodable {
            struct Channel: Decodable {
                struct Target: Decodable {
                    let node: Int?
                    let path: String
                }

                let sampler: Int
                let target: Target
            }

            struct Sampler: Decodable {
                let input: Int
                let output: Int
                let interpolation: String?
            }

            let channels: [Channel]
            let samplers: [Sampler]
        }

        let nodes: [Node]?
        let meshes: [Mesh]?
        let skins: [Skin]?
        let accessors: [Accessor]?
        let bufferViews: [View]?
        let materials: [Material]?
        let textures: [Texture]?
        let images: [Image]?
        let animations: [Animation]?
    }

    fileprivate struct Reader {
        let file: File
        let buffer: Data

        func view(_ index: Int) -> Data? {
            guard let views = file.bufferViews, views.indices.contains(index) else { return nil }
            let start = views[index].byteOffset ?? 0
            let size = views[index].byteLength
            guard start >= 0, size >= 0, start <= buffer.count, size <= buffer.count - start else { return nil }
            return buffer.subdata(in: buffer.startIndex + start..<buffer.startIndex + start + size)
        }

        /// The numbers of an accessor in a row, `width` to each, whole numbers brought to 0...1 when
        /// the file says they stand for that.
        /// Which of its maps a material lays its pictures by. A surface here carries one, so the map of
        /// its colour speaks for all of them.
        func map(of material: Int?) -> Int {
            guard let material, let found = file.materials, found.indices.contains(material) else { return 0 }
            let surface = found[material].pbrMetallicRoughness
            let first = surface?.baseColorTexture ?? surface?.metallicRoughnessTexture ?? found[material].normalTexture
            return (first ?? found[material].emissiveTexture)?.texCoord ?? 0
        }

        func numbers(_ index: Int, width: Int) -> [Float]? {
            guard let (accessor, bytes, start, stride) = located(index, width: width) else { return nil }
            let size = Self.size(accessor.componentType)
            let whole = accessor.normalized == true
            var found = [Float](repeating: 0, count: accessor.count * width)
            bytes.withUnsafeBytes { raw in
                for item in 0..<accessor.count {
                    for part in 0..<width {
                        let at = start + item * stride + part * size
                        let value: Float
                        switch accessor.componentType {
                        case 5126: value = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self)))
                        case 5121: value = Float(raw[at]) / (whole ? 255 : 1)
                        case 5123: value = Float(UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt16.self))) / (whole ? 65535 : 1)
                        case 5120: value = Float(raw.loadUnaligned(fromByteOffset: at, as: Int8.self)) / (whole ? 127 : 1)
                        default: value = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: Int16.self))) / (whole ? 32767 : 1)
                        }
                        found[item * width + part] = value.isFinite ? value : 0
                    }
                }
            }
            return found
        }

        func indices(_ index: Int) -> [UInt32]? {
            guard let (accessor, bytes, start, stride) = located(index, width: 1) else { return nil }
            return bytes.withUnsafeBytes { raw in
                (0..<accessor.count).map { item in
                    let at = start + item * stride
                    switch accessor.componentType {
                    case 5125: return UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self))
                    case 5123: return UInt32(UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt16.self)))
                    default: return UInt32(raw[at])
                    }
                }
            }
        }

        private static let widths = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16]

        func bones(_ skin: File.Skin, nodes: Int) -> [(bone: Int, rest: Matrix)] {
            let flat = skin.inverseBindMatrices.flatMap { numbers($0, width: 16) } ?? []
            guard skin.joints.allSatisfy({ $0 >= 0 && $0 < nodes }) else { return [] }
            return skin.joints.enumerated().map { index, bone in
                guard flat.count >= (index + 1) * 16 else { return (bone, .identity) }
                let columns = (0..<4).map { column in
                    SIMD4((0..<4).map { flat[index * 16 + column * 4 + $0] })
                }
                return (bone, Matrix(columns: (columns[0], columns[1], columns[2], columns[3])))
            }
        }

        private static func size(_ type: Int) -> Int {
            switch type {
            case 5120, 5121: 1
            case 5122, 5123: 2
            case 5125, 5126: 4
            default: 0
            }
        }

        /// Where an accessor's numbers lie, once every one of them is known to be inside the file.
        private func located(_ index: Int, width: Int) -> (File.Accessor, Data, Int, Int)? {
            guard let accessors = file.accessors, accessors.indices.contains(index) else { return nil }
            let accessor = accessors[index]
            let size = Self.size(accessor.componentType)
            guard size > 0, accessor.count > 0, accessor.count < 1 << 28, Self.widths[accessor.type] == width,
                let view = accessor.bufferView, let bytes = self.view(view)
            else { return nil }
            let stride = file.bufferViews?[view].byteStride ?? size * width
            let start = accessor.byteOffset ?? 0
            guard stride >= size * width, stride < 1 << 16, start >= 0,
                start + (accessor.count - 1) * stride + size * width <= bytes.count
            else { return nil }
            return (accessor, bytes, start, stride)
        }

        func surface(_ primitive: File.Primitive) throws -> Surface? {
            guard primitive.mode ?? 4 == 4, let position = primitive.attributes["POSITION"] else { return nil }
            guard let flat = numbers(position, width: 3) else { throw Failure.unreadable("a surface runs past its end") }
            let points = Self.threes(flat)
            var indices = primitive.indices.map { self.indices($0) } ?? (0..<UInt32(points.count)).map { $0 }
            if let last = indices?.max(), Int(last) >= points.count { indices = nil }
            guard let indices, indices.count >= 3 else { throw Failure.unreadable("a surface names points it has not got") }
            var normals = primitive.attributes["NORMAL"].flatMap { numbers($0, width: 3) }.map(Self.threes) ?? []
            if normals.count != points.count { normals = Self.normals(points, indices) }
            let places = primitive.attributes["TEXCOORD_\(map(of: primitive.material))"].flatMap { numbers($0, width: 2) } ?? []
            let colours = primitive.attributes["COLOR_0"].flatMap(colour) ?? []
            let bones = primitive.attributes["JOINTS_0"].flatMap { numbers($0, width: 4) } ?? []
            let pulls = primitive.attributes["WEIGHTS_0"].flatMap { numbers($0, width: 4) } ?? []
            let isBoned = bones.count == points.count * 4 && pulls.count == bones.count
            return Surface(
                points: points, normals: normals,
                places: places.count == points.count * 2
                    ? (0..<points.count).map { SIMD2(places[$0 * 2], places[$0 * 2 + 1]) } : [],
                colours: colours.count == points.count ? colours : [], indices: indices, material: primitive.material,
                bones: isBoned
                    ? points.indices.map { point in SIMD4((0..<4).map { UInt16(clamping: Int(max(0, bones[point * 4 + $0]))) }) } : [],
                pulls: isBoned ? points.indices.map { point in SIMD4((0..<4).map { pulls[point * 4 + $0] }) } : [])
        }

        private func colour(_ index: Int) -> [SIMD4<Float>]? {
            if let four = numbers(index, width: 4) {
                return stride(from: 0, to: four.count, by: 4).map { SIMD4(four[$0], four[$0 + 1], four[$0 + 2], four[$0 + 3]) }
            }
            return numbers(index, width: 3).map { Self.threes($0).map { SIMD4($0, 1) } }
        }

        private static func threes(_ flat: [Float]) -> [SIMD3<Float>] {
            stride(from: 0, to: flat.count - flat.count % 3, by: 3).map { SIMD3(flat[$0], flat[$0 + 1], flat[$0 + 2]) }
        }

        private static func normals(_ points: [SIMD3<Float>], _ indices: [UInt32]) -> [SIMD3<Float>] {
            var found = [SIMD3<Float>](repeating: .zero, count: points.count)
            for start in stride(from: 0, to: indices.count - indices.count % 3, by: 3) {
                let three = [Int(indices[start]), Int(indices[start + 1]), Int(indices[start + 2])]
                let face = Model3DParts.cross(points[three[1]] - points[three[0]], points[three[2]] - points[three[0]])
                for corner in three { found[corner] += face }
            }
            return found.map { normal in
                let long = (normal * normal).sum().squareRoot()
                return long > 0 ? normal / long : SIMD3(0, 1, 0)
            }
        }

        func tracks(_ animation: File.Animation, nodes: Int) -> [Track] {
            animation.channels.compactMap { channel in
                guard let node = channel.target.node, node >= 0, node < nodes,
                    let moves = Track.Moves(rawValue: channel.target.path), animation.samplers.indices.contains(channel.sampler)
                else { return nil }
                let sampler = animation.samplers[channel.sampler]
                let width = moves == .rotation ? 4 : 3
                guard let times = numbers(sampler.input, width: 1), var flat = numbers(sampler.output, width: width) else { return nil }
                if sampler.interpolation == "CUBICSPLINE" {
                    guard flat.count == times.count * width * 3 else { return nil }
                    flat = times.indices.flatMap { flat[($0 * 3 + 1) * width..<($0 * 3 + 2) * width] }
                }
                guard flat.count == times.count * width else { return nil }
                let values = times.indices.map { item in
                    SIMD4(flat[item * width], flat[item * width + 1], flat[item * width + 2], width == 4 ? flat[item * width + 3] : 0)
                }
                return Track(node: node, moves: moves, times: times, values: values, steps: sampler.interpolation == "STEP")
            }
        }
    }
}
