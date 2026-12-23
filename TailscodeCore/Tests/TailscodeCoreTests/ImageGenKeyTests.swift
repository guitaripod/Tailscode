import Testing

@testable import TailscodeCore

/// The Studio's keys are written once and read twice: by the hand that presses one and by the button
/// that wears it.
@Suite struct ImageGenKeyTests {
    @Test func everyCommandAnswersTheKeyItsControlWears() throws {
        for command in ImageGenCommand.allCases {
            let key = try #require(command.key, "\(command) has no key a control could wear")
            #expect(ImageGenCommand.command(for: key.chord) == command, "\(key.chord.spec) means something else")
        }
    }

    @Test func aKeyIsShownAsWorkingWhileTypingOnlyWhereItDoes() throws {
        for command in ImageGenCommand.allCases {
            let key = try #require(command.key)
            #expect(key.works(typesHere: true, typesElsewhere: false) == command.worksWhileTyping)
            #expect(key.works(typesHere: false, typesElsewhere: false))
            #expect(!key.works(typesHere: false, typesElsewhere: true))
        }
    }

    @Test func aVerbAndTheKeyForItAreTheSameThing() {
        let keyed = ImageGenAction.allCases.compactMap(\.command)
        #expect(keyed.count == Set(keyed.map { "\($0)" }).count)
        #expect(ImageGenAction.reference.command == .editThis)
        #expect(ImageGenAction.hide.command == nil)
        #expect(ImageGenAction.discard.command == nil)
    }
}
