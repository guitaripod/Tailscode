import CodingAgentKit
import Foundation

/// What the model a turn will run on can actually be handed, and how hard it can be asked to think.
///
/// A capability is a property of the model far more often than of the server: one opencode machine
/// fronts a hundred models, half of which cannot see a picture and most of which take no effort
/// level at all. So the affordances follow the *pick*, not the connection — a surface offers an
/// errand only where the errand can be carried out, because a control that leads to "this model
/// can't read that" is worse than a control that was never drawn, and a level nobody can pick reads
/// as a default nobody set.
///
/// Every client asks these two the same question about the same catalog, so the composer, the quick
/// ask, the paste and the drop can never disagree about one model.

/// What the aim can be handed.
public struct ModelAbilities: Sendable, Equatable {
    /// Whether a file can be handed over at all. The agent opens a file on the server, so this is
    /// the backend's word and never the model's: a model that cannot read a picture can still be
    /// given the log, the diff or the notes the picture was about.
    public var attachments: Bool
    public var vision: Bool
    /// Whether the model itself reads a PDF. A PDF the model cannot read reaches it as an error
    /// line in place of the document, which is worse than refusing it at the door.
    public var documents: Bool
    /// Whether this device has a camera to point at something. A fact about the machine holding
    /// the surface, not about the machine answering it.
    public var camera: Bool
    /// Whether the server takes a large file ahead of its message, which is what a video needs. The
    /// server turns a video into pictures of its frames, so a model that sees none is handed none.
    public var uploads: Bool

    public init(
        attachments: Bool = false, vision: Bool = false, documents: Bool? = nil,
        camera: Bool = false, uploads: Bool = false
    ) {
        self.uploads = uploads
        self.attachments = attachments
        self.vision = vision
        self.documents = documents ?? attachments
        self.camera = camera
    }

    /// Words only — the honest answer for a backend that takes nothing but a prompt.
    public static let words = ModelAbilities()

    /// The backend's word narrowed by the model's own where the model is what decides: a picture
    /// or a PDF is read by the model, so those follow its catalog entry, while any other file is
    /// opened by the agent and follows the backend alone. A model the catalog cannot describe is
    /// trusted to the backend rather than assumed blind: a server that never published per-model
    /// capabilities must not lose its attach affordance over a fact nobody stated.
    public static func resolve(
        supportsAttachments: Bool, model: ModelCapabilities?, camera: Bool = false, uploads: Bool = false
    ) -> ModelAbilities {
        guard supportsAttachments else { return ModelAbilities(camera: false) }
        guard let model else {
            return ModelAbilities(attachments: true, vision: true, camera: camera, uploads: uploads)
        }
        let vision = model.attachment && model.imageInput
        return ModelAbilities(
            attachments: true, vision: vision, documents: model.pdfInput,
            camera: camera && vision, uploads: uploads)
    }

    /// Whether a video can be handed over: a server that reads it and a model that sees.
    public var videos: Bool { attachments && uploads && vision }

    /// The same answer from a catalog and a pick, which is the shape a composer actually holds.
    /// A pick with no provider — the shape a chat carries when the model came from the server's
    /// own session record rather than from this device's catalog — matches on the id alone, so a
    /// reopened conversation is not treated as a model nobody can describe.
    public static func resolve(
        supportsAttachments: Bool, models: [ModelInfo], selection: ModelSelection?,
        camera: Bool = false, uploads: Bool = false
    ) -> ModelAbilities {
        resolve(
            supportsAttachments: supportsAttachments,
            model: capabilities(of: selection, in: models), camera: camera, uploads: uploads)
    }

    public static func capabilities(
        of selection: ModelSelection?, in models: [ModelInfo]
    ) -> ModelCapabilities? {
        guard let selection else { return nil }
        let exact = models.first {
            $0.providerID == selection.providerID && $0.id == selection.modelID
        }
        return (exact ?? models.first { $0.id == selection.modelID })?.capabilities
    }

    /// Whether an attachment already in hand may still go out. A model switch mid-compose is the
    /// one way a picture becomes unsendable after it was picked, and the surface has to drop it
    /// rather than let the send fail on the other machine.
    public func accepts(mime: String) -> Bool {
        guard attachments else { return false }
        if mime.hasPrefix("image/") || mime.hasPrefix("video/") { return vision }
        if mime == "application/pdf" { return documents }
        return true
    }

    /// What to say when a switch just made something in hand unsendable. Said out loud rather than
    /// dropped quietly: a picture that disappears from a composer with no word is the app losing
    /// work, whatever the reason was.
    public static func dropped(_ count: Int) -> String {
        count == 1
            ? Localized.text("Picture removed — this model can't see images.")
            : Localized.text("%d pictures removed — this model can't see images.", count)
    }

    /// The one line a surface shows where the attach affordance is missing, so its absence is a
    /// stated fact rather than a control somebody assumes they failed to find.
    public func unavailableReason(supportsAttachments: Bool) -> String? {
        guard !attachments else { return nil }
        return supportsAttachments
            ? Localized.text("This model takes no attachments")
            : Localized.text("This server does not take attachments")
    }
}

/// How hard the machine is asked to think.
///
/// Effort is a property of the model where the catalog says so — the picked model's own variants —
/// and a property of the agent otherwise. Every surface that offers a level reads it from here, so
/// the chat composer, the quick ask and a command can never offer different levels for one aim.
public enum ModelEffort {
    /// Variants the server names but cannot execute, per provider. opencode 1.18.18 advertises
    /// `xhigh` for xAI models, yet the `@ai-sdk/xai` schema it bundles accepts nothing beyond
    /// none/low/medium/high for `reasoningEffort`, so a send carrying `xhigh` dies locally as
    /// "invalid xai provider options" before it ever reaches xAI. The catalog is the authority
    /// everywhere else; these entries fall away the day the server stops lying.
    private static let unexecutable: [String: Set<String>] = ["xai": ["xhigh"]]

    private static func runworthy(_ variants: [String], on providerID: String) -> [String] {
        guard let withdrawn = unexecutable[providerID] else { return variants }
        return variants.filter { !withdrawn.contains(EffortVocabulary.key($0)) }
    }

    public static func options(
        models: [ModelInfo], selection: ModelSelection?, agentOptions: [String]
    ) -> [String] {
        guard let selection else { return agentOptions }
        guard let model = model(for: selection, in: models) else { return agentOptions }
        guard let variants = model.variants else { return levelless(model, agentOptions: agentOptions) }
        return runworthy(variants, on: model.providerID)
    }

    /// The levels of a model whose catalog entry names none. `agentOptions` are the levels of the
    /// agent the server itself is, so they describe that agent's models only: a model a bridge
    /// hosts for another agent has the levels its own agent said, and when that is none it takes
    /// none — never Claude Code's ladder, whose last rung would send the ultracode word to an
    /// agent that does not answer it.
    private static func levelless(_ model: ModelInfo, agentOptions: [String]) -> [String] {
        model.isAgentModel ? [] : agentOptions
    }

    /// The ladder a dial offers for the model in play: its own levels, and ultracode last wherever
    /// the agent that model runs on answers the word. The agent is read from the model itself —
    /// the catalog's entry for the pick, else the pick's own door, else `host`, the agent the chat
    /// is already with — because one bridge serves Claude Code and every agent it hosts, and what
    /// the server is says nothing about who answers this chat.
    public static func ladder(
        models: [ModelInfo], selection: ModelSelection?, agent: AgentType?, agentOptions: [String],
        host: String? = nil
    ) -> [String] {
        let levels = options(models: models, selection: selection, agentOptions: agentOptions)
        let door =
            selection.flatMap { model(for: $0, in: models) }?.providerID
            ?? selection.map(\.providerID).flatMap { $0 == ActiveModel.unknownDoor ? nil : $0 } ?? host
        guard UltracodeSwitch.supports(agent, hostedBy: door), !levels.contains(Ultracode.effortLevel)
        else { return levels }
        return levels + [Ultracode.effortLevel]
    }

    /// A pick carrying no door — the shape a chat holds once the server's own session record,
    /// rather than this device's pick, says which model is running — still finds its model by id,
    /// so a reopened conversation keeps the model's own levels instead of a list that stopped
    /// matching.
    private static func model(for selection: ModelSelection, in models: [ModelInfo]) -> ModelInfo? {
        models.first {
            $0.providerID == selection.providerID && $0.id == selection.modelID
        } ?? models.first { $0.id == selection.modelID }
            ?? doorFirst(selection.modelID, in: models)
    }

    /// A model id that still carries its door — "openrouter/stealth/union-alpha", the way an
    /// older omp bridge or a session record written by one names a model — found under the
    /// provider and id the catalog keeps apart. Without this the levels of every omp model reached
    /// through a gateway were the agent's fallback rather than the model's own.
    private static func doorFirst(_ modelID: String, in models: [ModelInfo]) -> ModelInfo? {
        guard let parsed = ModelSelection(string: modelID) else { return nil }
        return models.first { $0.providerID == parsed.providerID && $0.id == parsed.modelID }
    }

    /// The levels for a model named only by its id — what a chat holds once the server's session
    /// record, rather than this device's pick, is what says which model is running. A catalog that
    /// names the model without variants is a catalog saying it has none, so the agent's list is
    /// used only where the model itself is unknown.
    public static func options(
        models: [ModelInfo], modelID: String?, agentOptions: [String]
    ) -> [String] {
        guard let modelID,
            let model = models.first(where: { $0.id == modelID }) ?? doorFirst(modelID, in: models)
        else { return agentOptions }
        guard let variants = model.variants else { return levelless(model, agentOptions: agentOptions) }
        return runworthy(variants, on: model.providerID)
    }

    /// What the control says. A level picked by hand is the word itself; nothing picked is the
    /// server deciding, which is a real answer rather than a blank.
    ///
    /// Nil where there is nothing to offer: a model with no levels has no effort control, and the
    /// old answer — a pill reading "no effort control" — spent a permanent slot in the chrome
    /// explaining the absence of something nobody asked for.
    public static func label(_ level: String?, options: [String]) -> String? {
        guard !options.isEmpty else { return nil }
        if let level, !level.isEmpty { return level }
        return Localized.text("server effort")
    }

    /// Whether the control is worth drawing at all.
    public static func isOffered(options: [String]) -> Bool { !options.isEmpty }

    /// A level the picked model cannot run is handed back to the machine rather than kept as a
    /// word the send would not carry. A level it does run comes back in the model's own spelling,
    /// whatever case it was asked in, because that spelling is what the server accepts.
    public static func surviving(_ level: String?, options: [String]) -> String? {
        EffortVocabulary.spelling(of: level, in: options)
    }

    /// What effort becomes after a model pick. Keep the level where the new model offers it; move
    /// it to the nearest cooler level where it does not (`carry`); hand it back to the server only
    /// where nothing cooler exists. Every surface that changes the model runs the level through
    /// here, so a stranded "max" can never stay named, checked nowhere, and shipped with the next
    /// prompt.
    public static func adopt(_ level: String?, for selection: ModelSelection?, models: [ModelInfo],
        agentOptions: [String]
    ) -> String? {
        adoption(level, for: selection, models: models, agentOptions: agentOptions).level
    }

    public static func adopt(
        _ level: String?, modelID: String?, models: [ModelInfo], agentOptions: [String]
    ) -> String? {
        carry(level, options: options(models: models, modelID: modelID, agentOptions: agentOptions)).level
    }
}
