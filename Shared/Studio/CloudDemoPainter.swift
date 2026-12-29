import CoreGraphics
import Foundation
import TailscodeCore
import UniformTypeIdentifiers

/// The cloud of the demo world: it waits about as long as the real one and hands over a picture drawn on this
/// device, so everything around a cloud picture can be tried with no account and no network.
struct CloudDemoPainter: CloudPainter {
    var takes: TimeInterval = 6

    func paint(_ order: CloudOrder) async -> CloudAnswer {
        let count = CloudDemo.catalog.model?.counts(order.size) ?? 1
        try? await Task.sleep(for: .seconds(takes))
        guard !Task.isCancelled else { return .silent }
        let shape = (order.aspect ?? .square).ratioLabel
        await CloudDesk.shared.spendPosed(count)
        return .painted(
            CloudPainted(
                url: URL(string: "demo://picture/\(shape)")!, maker: "Google", model: CloudDemo.modelID, size: order.size,
                counted: count))
    }

    func collect(_ name: String) async -> CloudAnswer { .unknown }

    func forget(_ name: String) async -> Bool { true }

    func fetch(_ painted: CloudPainted) async throws -> Data {
        let sides = painted.url.lastPathComponent.split(separator: ":").compactMap { Double($0) }
        let ratio = sides.count == 2 && sides[1] > 0 ? sides[0] / sides[1] : 1
        let size = CGSize(width: (1_024 * ratio.squareRoot()).rounded(), height: (1_024 / ratio.squareRoot()).rounded())
        guard let image = PictureBirth.picture(size), let data = await StudioDemo.png(image) else {
            throw CloudRefusal(.gone)
        }
        return data
    }
}

extension CloudDemo {
    /// The packs at the prices they have in the United States.
    @MainActor static let offers = [
        CloudDesk.Offer(pack: .ten, price: "$2.99", each: "$0.30"),
        CloudDesk.Offer(pack: .forty, price: "$9.99", each: "$0.25"),
        CloudDesk.Offer(pack: .hundredTwenty, price: "$24.99", each: "$0.21"),
    ]
}
