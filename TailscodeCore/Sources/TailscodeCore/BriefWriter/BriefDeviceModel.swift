import Foundation
import Synchronization

/// The model inside this device as the Studio's writer asks it. It answers two kinds of question: a form it
/// can only fill in, and words it is free to write. What is asked, and what is made of the answer, is
/// ``DeviceBriefWriter``'s, so that both are the same wherever such a model is.
public protocol BriefDeviceModel: AnyObject, Sendable {
    var name: String { get }
    /// What the device is called: "this iPhone".
    var place: String { get }
    /// Whether it can write now, as last read. Asked on every drawing of the Studio, so it never waits.
    var isReady: Bool { get }
    /// The language words are written in, and whether this model reads it. Nil where it cannot be told, which
    /// is most requests of two or three words.
    func language(of words: String) -> BriefLanguage?
    /// One of the choices for each question, in the questions' order, or nil where it gave no answer.
    func choose(system: String, user: String, questions: [BriefQuestion]) async -> [String]?
    /// Everything written so far, each time there is more of it.
    func write(system: String, user: String) -> AsyncThrowingStream<String, any Error>
    /// Has the system load the model, so that the first answer does not wait for it. Returns at once.
    func warm(system: String)
}

/// The language somebody writes in, with its name in English, which is what the model is told.
public struct BriefLanguage: Sendable, Equatable {
    public let english: String
    public let isRead: Bool

    public init(english: String, isRead: Bool) {
        self.english = english
        self.isRead = isRead
    }
}

/// A question of a form. With no choices it is answered in words.
public struct BriefQuestion: Sendable, Equatable {
    public let name: String
    public let about: String
    public let choices: [String]

    public init(name: String, about: String, choices: [String] = []) {
        self.name = name
        self.about = about
        self.choices = choices
    }
}

/// Why the model inside the device wrote nothing.
public enum BriefDeviceFailure: Error, Sendable, Equatable {
    case language
    /// The system's own safety rules stopped it.
    case declined
    case silent

    public var reason: String {
        switch self {
        case .language: return BriefDeviceWords.language
        case .declined: return BriefDeviceWords.declined
        case .silent: return BriefDeviceWords.silent
        }
    }
}

public enum BriefDeviceWords {
    static var language: String {
        Localized.text("Apple's model does not read this language yet. Your own words can be painted as they are.")
    }

    static var declined: String {
        Localized.text("Apple's safety rules stopped this rewrite. Your own words are still here.")
    }

    static var silent: String {
        Localized.text("Apple's model gave no answer. Your own words are still here.")
    }

    /// What stands under the model inside the device in the list of helpers.
    public static var staysHere: String { Localized.text("Nothing leaves this device") }

    /// What the guide says such a writer cannot do, on a device that has one.
    static var guideLimits: [String] {
        guard BriefDevice.helper != nil else { return [] }
        return [
            Localized.text(
                "Enhance can write with Apple's model inside this device. It adds place, light and detail, but it knows few facts and reads only some languages."
            )
        ]
    }
}

/// The one model inside this device, where there is one. A client hands it over as it starts; Linux and a
/// device without such a model have none, and nothing about it is offered there.
public enum BriefDevice {
    private static let held = Mutex<(any BriefDeviceModel)?>(nil)
    private static let warmed = Mutex<ContinuousClock.Instant?>(nil)
    /// How long a model that was asked for is taken to stay loaded.
    private static let warmth: Duration = .seconds(60)

    public static func use(_ model: (any BriefDeviceModel)?) { held.withLock { $0 = model } }

    static var model: (any BriefDeviceModel)? { held.withLock { $0 } }

    /// Has the model loaded ahead of the press when it is the one that would write. The first answer of a cold
    /// model takes two or three seconds longer than the next. Asked on every key press and answered once a
    /// minute, so that a key press costs one lock and reads nothing that is filed.
    static func warm(when isNext: () -> Bool) {
        let isDue = warmed.withLock { last in
            if let last, last.duration(to: .now) < warmth { return false }
            last = .now
            return true
        }
        guard isDue, let model, model.isReady, isNext() else { return }
        model.warm(system: DeviceBriefPrompt.sorting)
    }

    /// It as a helper, while it can write.
    public static var helper: ImageGenHelper? {
        guard let model, model.isReady else { return nil }
        return ImageGenHelper(address: ImageGenHelper.onDevice, model: ImageGenHelper.onDevice, label: model.name)
    }
}

extension ImageGenHelper {
    /// The address of the model inside the device, which is no machine's. It is never filed: what is filed is
    /// the person's own model, which other parts of the app ask as well.
    static let onDevice = "on-device"

    public var isOnDevice: Bool { address == Self.onDevice }
}

/// Who writes a brief out, and who does when the first cannot.
public enum BriefWriters {
    /// What the person chose from the list of helpers, where they chose at all.
    public enum Choice: String, Sendable {
        case device
        case machine
    }

    /// The writers in the order they are asked.
    ///
    /// Somebody who chose is asked nothing more. Without a choice a picture painted in the cloud is written by
    /// the device, because a cloud picture is what somebody without a computer of their own makes, and its
    /// painters want a short, clear description. One painted on the person's own computer is written there:
    /// those painters were trained on long descriptions, which a larger model writes better.
    public static func order(
        filed: ImageGenHelper?, device: ImageGenHelper?, choice: Choice?, inCloud: Bool
    ) -> [ImageGenHelper] {
        let filed = filed?.enabled == true ? filed : nil
        let isDeviceFirst = choice.map { $0 == .device } ?? inCloud
        return (isDeviceFirst ? [device, filed] : [filed, device]).compactMap(\.self)
    }

    public static func now(inCloud: Bool) -> [ImageGenHelper] {
        order(
            filed: ImageGenStore.helper(), device: BriefDevice.helper, choice: ImageGenStore.writerChoice(),
            inCloud: inCloud)
    }

    /// Told as words are typed in the Studio, so that a model inside the device is ready when Enhance is pressed.
    public static func expect(inCloud: Bool) {
        BriefDevice.warm { now(inCloud: inCloud).first?.isOnDevice == true }
    }

    /// Who the Studio says would write: the first of them, or the filed one that is switched off.
    public static func shown(inCloud: Bool) -> ImageGenHelper? {
        now(inCloud: inCloud).first ?? ImageGenStore.helper()
    }
}
