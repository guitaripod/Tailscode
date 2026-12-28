import AppKit
import CodingAgentKit
import TailscodeCore

extension BrainRowView {
    struct MetricsKey: Equatable {
        let width: Double
        let density: ChatDensity
        let bucket: Int
        let panels: NeuralPanels
    }

    func metrics(forWidth width: Double) -> NeuralStageMetrics {
        let viewport = store?.viewportHeight?().map { Double($0) }
        let key = MetricsKey(width: width, density: density, bucket: Int(viewport ?? 0), panels: BrainPanels.current)
        if let memo = metricsMemo, memo.key == key { return memo.value }
        let made = NeuralStageMetrics.make(
            width: width, density: density, viewportHeight: viewport, panels: key.panels)
        metricsMemo = (key, made)
        return made
    }

    var currentMetrics: NeuralStageMetrics {
        let width = Double(bounds.width > 0 ? bounds.width : (lastWidth > 0 ? lastWidth : 600))
        return metrics(forWidth: width)
    }

    /// The row's metrics in one panel's own points, which is what the panel lays itself out from.
    func metrics(of panel: NeuralPanel) -> NeuralStageMetrics { currentMetrics.seen(by: panel) }

    /// The setup changed: panels that were taken away leave the open Ironwit and ones that came
    /// back are built into it, sizes are taken up, and nothing the person was reading is lost.
    func panelsChanged() {
        BrainPanels.forget()
        metricsMemo = nil
        if let mover { finishMove(snapOpen: mover.isOpening) }
        if isBuilt { syncParts() }
        syncReplayClock()
        widthChanged()
        wordmarkKey = 0
        leader.clear()
        needsLayout = true
        relayout()
        layoutSubtreeIfNeeded()
        updateLeader()
    }

    var restingHeight: CGFloat {
        let m = currentMetrics
        switch phase {
        case .closed: return CGFloat(m.card.height)
        case .open: return CGFloat(m.openHeight.rounded())
        case .moving: return CGFloat(max(m.card.height, m.openHeight).rounded())
        }
    }

    func widthChanged() {
        metricsMemo = nil
        invalidateIntrinsicContentSize()
        if let mover, abs(mover.metricsWidth - Double(lastWidth)) > 0.5 { finishMove(snapOpen: mover.isOpening) }
        syncCard()
        stage?.needsLayout = true
        list?.configure(metrics: metrics(of: .steps))
        chips?.configure(metrics: metrics(of: .steps))
        account?.geometryChanged()
        footer?.needsLayout = true
    }

    /// Every part at the rectangle Core gives it for this width and phase. The card's picture is
    /// made at the head's rectangle and carried to the card; with no head it is made at the card's.
    func place() {
        let m = currentMetrics
        let width = bounds.width
        cardPlace.place(
            CGRect(x: 0, y: 0, width: width, height: bounds.height), zoom: m.panels.scale(.card))
        carrier.frame = bounds
        let head = m.panels.shows(.head) ? m.stage : m.card.picture
        let stageRect = rect(head)
        switch phase {
        case .closed:
            placeClosed(m)
        case .open:
            placeOpen(m, stageRect: stageRect)
        case .moving:
            applyMoveFrame(m)
        }
        picture.place(head)
        if phase != .moving {
            applyCarrier(rect: phase == .closed ? rect(m.card.picture) : stageRect, stage: stageRect)
        }
    }

    func rect(_ r: NeuralRect) -> CGRect { CGRect(x: r.x, y: r.y, width: r.width, height: r.height) }

    private func placeClosed(_ m: NeuralStageMetrics) {
        card.isHidden = false
        card.presentation = .rest
        picture.container.isHidden = false
        picture.container.opacity = 1
        carrier.isHidden = false
        picture.show(
            card: cardInput?.card ?? model.brainCard(now: Date()), inks: inks, hovered: card.hovered,
            lift: 1, liveZone: liveZone, liveMotion: liveMotion)
        stage?.isHidden = true
        placeWordmark(m, alpha: 0)
    }

    /// The name the open stage wears in the row's corner, nil where it wears none.
    var wordmarkText: String? {
        wordmark.isHidden ? nil : wordmark.words?.string
    }

    /// Ironwit's name in the row's top left corner where Core's metrics say the corner is clear of
    /// the head, at the stage's own opacity: one small view of the row standing over the head,
    /// made with its words once per look and only moved after that.
    func placeWordmark(_ m: NeuralStageMetrics, alpha: CGFloat) {
        guard alpha > 0.01, let box = m.stageWordmark else {
            if !wordmark.isHidden { wordmark.isHidden = true }
            return
        }
        let zoom = m.panels.scale(.head)
        let font = MacTheme.Ramp.font(.sectionLabel, scale: zoom)
        var hasher = Hasher()
        hasher.combine(effectiveAppearance.name.rawValue)
        hasher.combine(font.pointSize)
        let key = hasher.finalize()
        if key != wordmarkKey {
            wordmarkKey = key
            wordmark.words = NSAttributedString(
                string: NeuralReading.wordmark,
                attributes: MacTheme.Ramp.attributes(.sectionLabel, color: inks.textDim, scale: zoom))
        }
        wordmark.isHidden = false
        wordmark.alphaValue = alpha
        wordmark.frame = rect(box)
    }

    private func placeOpen(_ m: NeuralStageMetrics, stageRect: CGRect) {
        card.isHidden = true
        picture.container.opacity = stage?.head.isReady == true ? 0 : 1
        picture.container.isHidden = stage == nil
        let extra = m.narrowExtra
        stage?.isHidden = false
        stage?.frame = stageRect
        footerPlace?.place(rect(m.footer).offsetBy(dx: 0, dy: extra), zoom: m.panels.scale(.controls))
        placeWordmark(m, alpha: stage == nil ? 0 : 1)
        placeBrowse(m, readout: nil)
        placeLeader(m)
    }

    func placeBrowse(_ m: NeuralStageMetrics, readout moved: NeuralRect?) {
        let narrow = m.arrangement == .accordion
        let stepsZoom = m.panels.scale(.steps)
        if let rect = m.filterChips { chipsPlace?.place(self.rect(rect), zoom: stepsZoom) }
        list?.isHidden = narrow
        if !narrow { listPlace?.place(rect(m.list), zoom: stepsZoom) }
        let rest =
            narrow
            ? NeuralRect(x: 0, y: m.list.y, width: m.width, height: m.narrowAccountHeight) : m.readout
        var target = rest
        if let moved { target = narrow ? rest.offsetBy(dx: moved.x, dy: moved.y) : moved }
        slide?.frame = rect(rest)
        accountPlace?.place(CGRect(origin: .zero, size: rect(rest).size), zoom: m.panels.scale(.story))
        slide?.setTravel(
            CGAffineTransform(translationX: CGFloat(target.x - rest.x), y: CGFloat(target.y - rest.y)))
    }

    private func placeLeader(_ m: NeuralStageMetrics) {
        leader.layer.frame = bounds
        updateLeader()
    }

    /// The carrier moves the picture and the stage together: a transform about the carrier's own
    /// anchor that puts the head's bounds (`stage`) where `rect` is, which is the card's picture on
    /// a card, the stage on an open brain, and anywhere between during the move.
    func applyCarrier(rect target: CGRect, stage stageRect: CGRect) {
        let k = stageRect.width > 0 ? target.width / stageRect.width : 1
        let held = carrier.layer?.anchorPoint ?? .zero
        let anchor = CGPoint(x: held.x * carrier.bounds.width, y: held.y * carrier.bounds.height)
        let tx = target.minX - k * stageRect.minX - (1 - k) * anchor.x
        let ty = target.minY - k * stageRect.minY - (1 - k) * anchor.y
        carrier.setTravel(CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: tx, ty: ty))
        let radius = phase == .closed ? 8 : 0
        picture.setCornerRadius(CGFloat(radius), designScale: target.width / CGFloat(NeuralStageMetrics.designWidth))
    }
}
