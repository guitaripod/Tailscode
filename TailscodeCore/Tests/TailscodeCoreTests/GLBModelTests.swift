import Foundation
import Testing

@testable import TailscodeCore

/// Writes a GLB the way Blender does: one buffer, each run of numbers with a view of its own.
private struct GLBWriter {
    var buffer = Data()
    var views: [[String: Any]] = []
    var accessors: [[String: Any]] = []

    mutating func view(_ data: Data) -> Int {
        views.append(["buffer": 0, "byteOffset": buffer.count, "byteLength": data.count])
        buffer.append(data)
        while buffer.count % 4 != 0 { buffer.append(0) }
        return views.count - 1
    }

    mutating func floats(_ numbers: [Float], _ type: String, width: Int) -> Int {
        let data = numbers.reduce(into: Data()) { data, number in
            withUnsafeBytes(of: number.bitPattern.littleEndian) { data.append(contentsOf: $0) }
        }
        accessors.append([
            "bufferView": view(data), "componentType": 5126, "count": numbers.count / width, "type": type,
        ])
        return accessors.count - 1
    }

    mutating func shorts(_ numbers: [UInt16]) -> Int {
        let data = numbers.reduce(into: Data()) { data, number in
            withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) }
        }
        accessors.append(["bufferView": view(data), "componentType": 5123, "count": numbers.count, "type": "SCALAR"])
        return accessors.count - 1
    }

    func file(_ json: [String: Any]) -> Data {
        var json = json
        json["asset"] = ["version": "2.0"]
        json["buffers"] = [["byteLength": buffer.count]]
        json["bufferViews"] = views
        json["accessors"] = accessors
        var said = try! JSONSerialization.data(withJSONObject: json)
        while said.count % 4 != 0 { said.append(0x20) }
        func word(_ number: Int) -> Data { withUnsafeBytes(of: UInt32(number).littleEndian) { Data($0) } }
        let chunks = word(said.count) + word(0x4E4F_534A) + said + word(buffer.count) + word(0x004E_4942) + buffer
        return Data("glTF".utf8) + word(2) + word(12 + chunks.count) + chunks
    }
}

@Suite("Reading a GLB") struct GLBModelTests {
    /// A square on the ground, held by an empty that is two up and turns a quarter round in a second.
    private func turning() -> Data {
        var writer = GLBWriter()
        let points = writer.floats([-1, 0, -1, 1, 0, -1, 1, 0, 1, -1, 0, 1], "VEC3", width: 3)
        let places = writer.floats([0, 0, 1, 0, 1, 1, 0, 1], "VEC2", width: 2)
        let indices = writer.shorts([0, 2, 1, 0, 3, 2])
        let times = writer.floats([0, 1], "SCALAR", width: 1)
        let half = Float(0.5).squareRoot()
        let turns = writer.floats([0, 0, 0, 1, 0, half, 0, half], "VEC4", width: 4)
        let picture = writer.view(Data([1, 2, 3]))
        return writer.file([
            "nodes": [
                ["name": "Stand", "children": [1], "translation": [0, 2, 0]],
                ["name": "Plate_L", "mesh": 0, "translation": [3, 0, 0]],
            ],
            "meshes": [
                [
                    "primitives": [
                        ["attributes": ["POSITION": points, "TEXCOORD_0": places], "indices": indices, "material": 0]
                    ]
                ]
            ],
            "materials": [
                [
                    "pbrMetallicRoughness": [
                        "baseColorFactor": [0.5, 0.25, 1, 0.5], "metallicFactor": 0, "roughnessFactor": 0.3,
                        "baseColorTexture": ["index": 0],
                    ],
                    "emissiveFactor": [1, 0, 0], "alphaMode": "BLEND", "doubleSided": true,
                    "extensions": ["KHR_materials_emissive_strength": ["emissiveStrength": 4]],
                ]
            ],
            "textures": [["source": 0]], "images": [["bufferView": picture, "mimeType": "image/png"]],
            "animations": [
                [
                    "channels": [["sampler": 0, "target": ["node": 0, "path": "rotation"]]],
                    "samplers": [["input": times, "output": turns, "interpolation": "LINEAR"]],
                ]
            ],
        ])
    }

    @Test func aModelIsReadAsBlenderWroteIt() throws {
        let model = try GLBModel(turning())
        #expect(model.nodes.map(\.name) == ["Stand", "Plate_L"])
        #expect(model.nodes[1].parent == 0)
        let surface = try #require(model.meshes.first?.first)
        #expect(surface.points.count == 4 && surface.indices.count == 6 && surface.places.count == 4)
        #expect(surface.normals.allSatisfy { $0 == SIMD3(0, 1, 0) })
        let material = try #require(model.materials.first)
        #expect(material.colour == SIMD4(0.5, 0.25, 1, 0.5))
        #expect(material.metal == 0 && material.rough == 0.3)
        #expect(material.glow == SIMD3(4, 0, 0))
        #expect(material.isClear && material.isTwoSided && material.cutoff == nil)
        #expect(material.colourPicture == 0)
        #expect(model.pictures == [Data([1, 2, 3])])
        #expect(model.seconds == 1)
    }

    @Test func anObjectMovesWithWhatHoldsIt() throws {
        let model = try GLBModel(turning())
        let middle = SIMD3<Float>(0, 0, 0)
        let start = model.poses(at: 0)[1].moved(middle)
        let end = model.poses(at: 1)[1].moved(middle)
        let halfway = model.poses(at: 0.5)[1].moved(middle)
        func isNear(_ one: SIMD3<Float>, _ two: SIMD3<Float>) -> Bool { ((one - two) * (one - two)).sum() < 1e-8 }
        #expect(isNear(start, SIMD3(3, 2, 0)))
        #expect(isNear(end, SIMD3(0, 2, -3)))
        #expect(isNear(halfway, SIMD3(3 * Float(0.5).squareRoot(), 2, -3 * Float(0.5).squareRoot())))
        #expect(isNear(model.poses(at: 9)[1].moved(middle), end))
        let box = model.bounds
        #expect(isNear(box.low, SIMD3(2, 2, -1)) && isNear(box.high, SIMD3(4, 2, 1)))
    }

    @Test func aPartIsFoundByTheNameBlenderGaveIt() throws {
        let parts = try GLBModel(turning()).parts()
        #expect(parts.parts.map(\.name) == ["Plate_L"])
        #expect(parts.hit(Model3DRay(from: SIMD3(3, 9, 0), along: SIMD3(0, -1, 0))) == "Plate_L")
        #expect(parts.hit(Model3DRay(from: SIMD3(0, 9, 0), along: SIMD3(0, -1, 0))) == nil)
    }

    @Test func aPictureIsLaidByTheMapItsMaterialNames() throws {
        var writer = GLBWriter()
        let points = writer.floats([0, 0, 0, 1, 0, 0, 0, 1, 0], "VEC3", width: 3)
        let own = writer.floats([0, 0, 0, 0, 0, 0], "VEC2", width: 2)
        let painted = writer.floats([0.25, 0, 1, 0, 0, 1], "VEC2", width: 2)
        let indices = writer.shorts([0, 1, 2])
        let picture = writer.view(Data([1]))
        let model = try GLBModel(
            writer.file([
                "nodes": [["name": "Rock", "mesh": 0]],
                "meshes": [
                    [
                        "primitives": [
                            [
                                "attributes": ["POSITION": points, "TEXCOORD_0": own, "TEXCOORD_1": painted],
                                "indices": indices, "material": 0,
                            ]
                        ]
                    ]
                ],
                "materials": [["pbrMetallicRoughness": ["baseColorTexture": ["index": 0, "texCoord": 1]]]],
                "textures": [["source": 0]], "images": [["bufferView": picture, "mimeType": "image/png"]],
            ]))
        #expect(model.meshes[0][0].places == [SIMD2(0.25, 0), SIMD2(1, 0), SIMD2(0, 1)])
    }

    /// A stick of two bones: what follows the second is a unit up when that bone has gone up by one.
    @Test func aFigureBendsWithItsBones() throws {
        var writer = GLBWriter()
        let points = writer.floats([0, 0, 0, 1, 0, 0, 0, 1, 0], "VEC3", width: 3)
        let indices = writer.shorts([0, 1, 2])
        var follows = Data()
        for joint in [0, 0, 1] { follows.append(contentsOf: [UInt8(joint), 0, 0, 0]) }
        let joints = writer.view(follows)
        writer.accessors.append(["bufferView": joints, "componentType": 5121, "count": 3, "type": "VEC4"])
        let bones = writer.accessors.count - 1
        let pulls = writer.floats([1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0], "VEC4", width: 4)
        let times = writer.floats([0, 1], "SCALAR", width: 1)
        let rises = writer.floats([0, 0, 0, 0, 1, 0], "VEC3", width: 3)
        let model = try GLBModel(
            writer.file([
                "nodes": [
                    ["name": "Stick", "mesh": 0, "skin": 0], ["name": "Low", "children": [2]], ["name": "High"],
                ],
                "skins": [["joints": [1, 2]]],
                "meshes": [
                    [
                        "primitives": [
                            ["attributes": ["POSITION": points, "JOINTS_0": bones, "WEIGHTS_0": pulls], "indices": indices]
                        ]
                    ]
                ],
                "animations": [
                    [
                        "channels": [["sampler": 0, "target": ["node": 2, "path": "translation"]]],
                        "samplers": [["input": times, "output": rises, "interpolation": "LINEAR"]],
                    ]
                ],
            ]))
        #expect(model.nodes[0].isBoned)
        let surface = model.meshes[0][0]
        let rest = try #require(model.bent(surface, by: 0, model.poses(at: 0))).points
        let risen = try #require(model.bent(surface, by: 0, model.poses(at: 1))).points
        #expect(rest == surface.points)
        #expect(risen == [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 2, 0)])
    }

    @Test func whatIsNotAGLBIsRefused() {
        for data in [Data(), Data("glTF".utf8), Data(repeating: 0, count: 64), Data("PK\u{3}\u{4} not a model at all".utf8)] {
            #expect(throws: GLBModel.Failure.self) { try GLBModel(data) }
        }
    }

    @Test func objectsThatHoldEachOtherAreRefused() {
        var writer = GLBWriter()
        let points = writer.floats([0, 0, 0, 1, 0, 0, 0, 1, 0], "VEC3", width: 3)
        let meshes: [[String: Any]] = [["primitives": [["attributes": ["POSITION": points]]]]]
        for nodes: [[String: Any]] in [
            [["children": [1], "mesh": 0], ["children": [0]]], [["children": [0], "mesh": 0]],
            [["children": [7], "mesh": 0]], [["mesh": 0], ["children": [0]], ["children": [0]]],
        ] {
            #expect(throws: GLBModel.Failure.self) { try GLBModel(writer.file(["nodes": nodes, "meshes": meshes])) }
        }
    }

    /// A file cut anywhere, or with any of its bytes changed, is read or refused. It never ends the app.
    @Test func aBrokenFileNeverEndsTheApp() {
        let whole = turning()
        var random = SystemRandomNumberGenerator()
        for size in stride(from: 0, to: whole.count, by: 7) { _ = try? GLBModel(whole.prefix(size)) }
        for _ in 0..<1500 {
            var broken = whole
            for _ in 0..<Int.random(in: 1...6, using: &random) {
                broken[Int.random(in: 0..<broken.count, using: &random)] = UInt8.random(in: 0...255, using: &random)
            }
            guard let model = try? GLBModel(broken) else { continue }
            _ = model.poses(at: 0.4)
            _ = model.parts().hit(Model3DRay(from: SIMD3(3, 9, 0), along: SIMD3(0, -1, 0)))
        }
    }
}
