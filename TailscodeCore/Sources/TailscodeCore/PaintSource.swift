import Foundation

/// Who paints a picture: a computer of the person's own, the device in their hand, or the cloud. They stand in
/// the order they are offered in.
public enum PaintSource: String, Sendable, Hashable, CaseIterable {
    case machine
    case device
    case cloud

    /// The others in the order they are offered in, from the one after this.
    var others: [PaintSource] {
        let all = Self.allCases
        let next = (all.firstIndex(of: self) ?? 0) + 1
        return Array(all[next...] + all[..<(next - 1)])
    }

    /// What a picture is told by where none of a computer's engines is named. Nil for a computer, which has a name of
    /// its own.
    public var title: String? {
        switch self {
        case .machine: return nil
        case .device: return DeviceImageGen.title
        case .cloud: return CloudWords.name
        }
    }

    /// The mark it wears wherever a picture or a button says who paints.
    public var symbol: String {
        switch self {
        case .machine: return "desktopcomputer"
        case .device: return DeviceImageGen.symbol
        case .cloud: return CloudWords.symbol
        }
    }
}

extension ImageGenAsk {
    /// Whom it is asked of.
    public var source: PaintSource { cloud != nil ? .cloud : onDevice == true ? .device : .machine }

    /// The same picture asked of the device itself, short of what it cannot do: it paints squares, starts from
    /// one picture and reads no list of what to leave out.
    public var onThisDevice: ImageGenAsk {
        var moved = onMachine
        moved.onDevice = true
        moved.aspect = .square
        moved.negative = ""
        moved.cutout = false
        moved.references = Array(references.prefix(DeviceImageGen.referenceLimit))
        return moved
    }

    /// Whether the device could paint it as it was asked for, with everything it starts from.
    public var fitsDevice: Bool { references.count <= DeviceImageGen.referenceLimit && !isFinishing }
}

extension ImageGenPicture {
    /// Who painted it.
    public var source: PaintSource {
        cloud != nil ? .cloud : machine == DeviceImageGen.endpoint.address ? .device : .machine
    }

    /// Whether this device's file is the only one there is, which is so for everything no computer painted.
    public var isOnlyHere: Bool { source != .machine }
}

extension ImageGenExhibit {
    public var source: PaintSource {
        if case .made(let picture) = self { return picture.source }
        return .machine
    }

    public var isOnlyHere: Bool { source != .machine }
}

extension ImageGenSlot {
    /// Who paints the next picture. A cloud that is not there paints nothing, whatever was chosen.
    public var source: PaintSource { paintsInCloud ? .cloud : onDevice ? .device : .machine }

    public var paintsOnDevice: Bool { source == .device }

    /// The shape the next picture comes in, which the device decides where it paints.
    public var frame: (width: Int, height: Int) {
        paintsOnDevice ? (DeviceImageGen.side, DeviceImageGen.side) : aspect.pixels(size)
    }

    /// The shape itself, by its name.
    public var shape: ImageGenAspect { paintsOnDevice ? .square : aspect }

    /// Whether a decision has a place among the chips. The shape keeps its own while a picture is held, which
    /// says where the shape then comes from; where the device paints there is none to choose.
    public func shows(_ field: ImageGenField) -> Bool { applies(field) || (field == .aspect && !paintsOnDevice) }

    /// Chooses the device itself. It starts from fewer pictures than a computer, and those past its limit are
    /// let go of.
    public mutating func setDevice() {
        cloud = nil
        standOnDevice()
    }

    /// Has the device paint while nobody chose it, which leaves a cloud that is only gone for now the choice it was.
    public mutating func standOnDevice() {
        onDevice = true
        references = Array(references.prefix(DeviceImageGen.referenceLimit))
    }

    /// Who paints while nobody chose: the person's computer, and the device where there is none.
    ///
    /// - Parameters:
    ///   - chosen: whether they chose the device the last time they chose.
    ///   - isReady: whether the device has everything it paints with.
    public static func startsOnDevice(chosen: Bool, isReady: Bool, hasMachine: Bool) -> Bool {
        isReady && (chosen || !hasMachine)
    }
}

extension ImageGenAsk {
    /// What painted it or is to, in a word or two: the computer's engine, the device, or the cloud.
    public var painterName: String {
        switch source {
        case .machine: return engine.short
        case .device: return DeviceImageGen.title
        case .cloud: return CloudWords.name
        }
    }
}
