import SwiftUI
import AppKit

/// Shared geometry for the bottom-anchored mini recorder and notifications that
/// must clear it. Keep these values as the single source of truth: a hard-coded
/// notification offset previously assumed a 34pt bar and overlapped the 97pt
/// real-time transcript HUD.
enum MiniRecorderLayoutMetrics {
    // Ethan's "minimum text size": processing labels keep this base font instead
    // of shrinking to fit. The user's separate HUD scale still applies normally.
    static let processingFontSize: CGFloat = 12
    static let processingCardWidth: CGFloat = 352
    static let processingChipWidth: CGFloat = 224
    // Keep the expanded width for mixed speech/context, but use the midpoint
    // between the original 12pt and enlarged 24pt type. The separate HUD
    // slider scales the entire panel without changing this layout measurement.
    static let liveTranscriptWidth: CGFloat = 1100
    static let liveTranscriptFontSize: CGFloat = 18
    static let notchTranscriptSideExpansion: CGFloat = 360
    // Ethan's "bottom edge touching the bottom of the screen" means the
    // physical display edge, not the Dock-safe visibleFrame. Keep it flush
    // while the default HUD grows upward; an explicit drag still owns position.
    static let bottomPadding: CGFloat = 0
    static let controlBarHeight: CGFloat = 40
    static let liveTranscriptHeight: CGFloat = 56
    /// One line of recorder text plus the 16pt vertical padding every measured
    /// section adds (the editor's 6pt top/bottom insets plus rounding slack).
    /// Build 347 gave the empty "Click to type" editor a fixed 60pt box and kept
    /// the preview row above it at the 56pt two-line minimum, so both showed tall
    /// empty bands (Ethan, 2026-09-26). While typing is available, both sections
    /// now start at exactly one line and grow only with real content.
    static let singleLineHeight: CGFloat = {
        let bounds = ("\u{200B}" as NSString).boundingRect(
            with: NSSize(width: 1_000, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: liveTranscriptFontSize)]
        )
        return ceil(bounds.height) + 16
    }()
    static var typedInputHeight: CGFloat { singleLineHeight }
    static let separatorHeight: CGFloat = 1
    static let assistantPanelWidth: CGFloat = 520
    static let assistantPanelHeight: CGFloat = 320
    static let stackedCardSpacing: CGFloat = 46

    /// Widen the context surface, not its font. Convert physical display bounds
    /// back to the slider's logical coordinate space so mirroring and UI scaling
    /// cannot put the editor outside a smaller display.
    static func contextWidth(screenWidth: CGFloat, scale: CGFloat) -> CGFloat {
        min(liveTranscriptWidth, max(1, screenWidth / max(0.1, scale) - 48))
    }

    /// The quarter-screen limit includes the live card's controls and divider;
    /// it is not a text-only cap followed by another control bar underneath.
    /// Longer speech/context and typing already own separate scroll surfaces.
    static func contextHeightLimit(screenHeight: CGFloat, scale: CGFloat,
                                   controlsHeight: CGFloat = controlBarHeight) -> CGFloat {
        max(0, screenHeight * 0.25 / max(0.1, scale) - controlsHeight - separatorHeight)
    }

    /// Lay out only the lines that can fit in the current display's envelope.
    /// A character count cannot establish that the HUD is full: at the same
    /// font and width, 3,001 characters measured 919pt but the old shortcut
    /// jumped straight to a 1,450pt panel. TextKit's height-bounded container
    /// avoids that discontinuity. It still shapes a whole paragraph, so a long
    /// single paragraph is not a CPU-bounded operation; reuse exact measurements.
    private static func measuredHeight(_ text: String, width: CGFloat, limit: CGFloat) -> CGFloat {
        let storage = NSTextStorage(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: liveTranscriptFontSize)
        ])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(
            width: max(1, width), height: max(1, limit - 16)
        ))
        container.lineFragmentPadding = 0
        container.lineBreakMode = .byWordWrapping
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        let visibleGlyphs = layout.glyphRange(for: container)
        let visibleCharacters = layout.characterRange(
            forGlyphRange: visibleGlyphs, actualGlyphRange: nil
        )
        if NSMaxRange(visibleCharacters) < storage.length { return limit }
        return min(limit, ceil(layout.usedRect(for: container).height) + 16)
    }

    static func typingHeight(text: String, width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        let limit = max(typedInputHeight, maxHeight)
        // Include the trailing insertion line: NSString otherwise omits it after Return.
        return max(typedInputHeight, measuredHeight(
            text + "\u{200B}", width: width - 34, limit: limit
        ))
    }

    struct ContextLayout {
        let height: CGFloat
        let editorHeight: CGFloat
    }

    static func contextHeight(
        parts: [LiveSelectionReference.PreviewPart], typedText: String?,
        width: CGFloat, maxHeight: CGFloat
    ) -> CGFloat {
        contextLayout(parts: parts, typedText: typedText, width: width, maxHeight: maxHeight).height
    }

    /// Extraction of existing contextHeight measurement, now retaining its numeric
    /// editor component so the rendered editor does not shape the same text again.
    static func contextLayout(
        parts: [LiveSelectionReference.PreviewPart], typedText: String?,
        width: CGFloat, maxHeight: CGFloat
    ) -> ContextLayout {
        // With the editor present, the preview row above it only needs one line
        // at minimum. Reserve exactly that line when capping a long editor, and
        // keep LiveTranscriptView's editor cap on the same reserve so the rendered
        // split matches this envelope. Without typing (after stop, transcribing),
        // the long-standing 56pt preview minimum is unchanged.
        let previewMinimum = typedText == nil ? liveTranscriptHeight : singleLineHeight
        let editor = typedText.map {
            typingHeight(text: $0, width: width, maxHeight: maxHeight - previewMinimum)
        } ?? 0
        return ContextLayout(height: editor + transcriptHeight(
            parts: parts, width: width, maxHeight: maxHeight - editor, minimumHeight: previewMinimum
        ), editorHeight: editor)
    }

    static func transcriptHeight(
        parts: [LiveSelectionReference.PreviewPart],
        width: CGFloat,
        maxHeight: CGFloat,
        minimumHeight: CGFloat = liveTranscriptHeight
    ) -> CGFloat {
        let plain = parts.map { part -> String in
            switch part {
            case .speech(let text): return text
            case .potentialTTS(let text): return "Potential ignore: " + text
            case .selection(let text): return "Selected Text: \(text)"
            case .screenshot(let text): return "Screenshot: \(text)"
            }
        }.joined(separator: "  ")
        let content = plain.isEmpty ? "…" : plain
        let limit = max(minimumHeight, maxHeight)
        return max(minimumHeight, measuredHeight(content, width: width - 32, limit: limit))
    }

    static func notificationBottomReservedHeight(
        showsAssistant: Bool,
        showsRealtimeTranscript: Bool,
        sessionCount: Int,
        realtimeTranscriptHeight: CGFloat = liveTranscriptHeight,
        assistantHeight: CGFloat = assistantPanelHeight,
        controlsHeight: CGFloat = controlBarHeight,
        extraStackHeight: CGFloat = 0,
        scale: CGFloat = 1,
        screenBottomInset: CGFloat = 0
    ) -> CGFloat {
        let baseHeight: CGFloat
        if showsAssistant {
            baseHeight = assistantHeight + separatorHeight + controlsHeight
        } else if showsRealtimeTranscript {
            baseHeight = realtimeTranscriptHeight + separatorHeight + controlsHeight
        } else {
            baseHeight = controlsHeight
        }

        let stackedHeight = CGFloat(max(0, sessionCount - 1)) * stackedCardSpacing + extraStackHeight
        // Notifications use visibleFrame coordinates, while the HUD now starts
        // at frame.minY. Convert once so a bottom Dock isn't reserved twice.
        return max(0, bottomPadding + (baseHeight + stackedHeight) * scale - screenBottomInset)
    }
}

/// Resize only the transparent host window needed for the visible live context.
/// A permanent full-screen nonactivating panel would intercept clicks in other
/// apps even where the recorder draws nothing.
struct RecorderPanelHeightSync: NSViewRepresentable {
    enum Edge: Equatable { case bottom, top }
    let desiredHeight: CGFloat
    let edge: Edge
    let scale: CGFloat
    var onLayoutChange: (NSScreen) -> Void = { NotificationManager.shared.recorderLayoutDidChange(on: $0) }

    final class Coordinator {
        var desiredHeight: CGFloat = 430
        var scale: CGFloat = 1
        var scheduled = false
        var reportedPlacementHeight: CGFloat?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }

    static func resizedFrame(
        _ frame: NSRect, desiredHeight: CGFloat, edge: Edge, scale: CGFloat,
        screenFrame: NSRect, visibleFrame: NSRect, wasDraggedByUser: Bool
    ) -> NSRect {
        let limit = edge == .bottom
            ? visibleFrame.maxY - screenFrame.minY - MiniRecorderLayoutMetrics.bottomPadding - 12
            : screenFrame.height - 12
        let minimum = 120 * scale
        let height = min(max(minimum, desiredHeight * scale), max(minimum, limit))
        var result = frame
        result.size.height = height
        if !wasDraggedByUser {
            result.origin.y = edge == .bottom
                ? screenFrame.minY + MiniRecorderLayoutMetrics.bottomPadding
                : screenFrame.maxY - height
        }
        return result
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.desiredHeight = desiredHeight
        context.coordinator.scale = scale
        guard !context.coordinator.scheduled else { return }
        context.coordinator.scheduled = true
        DispatchQueue.main.async { [weak view, coordinator = context.coordinator] in
            coordinator.scheduled = false
            guard let panel = view?.window,
                  let screen = panel.screen else { return }
            if let mini = panel as? MiniRecorderPanel, mini.placement != nil {
                mini.applyPlacement(contentHeight: coordinator.desiredHeight)
                // A manually positioned card reports its actual window envelope.
                // The automatic layout still tracks the shorter visible content.
                if mini.placement?.hasAdjustedFrame == true { return }
            } else {
                let frame = Self.resizedFrame(
                    panel.frame, desiredHeight: coordinator.desiredHeight, edge: edge,
                    scale: coordinator.scale, screenFrame: screen.frame,
                    visibleFrame: screen.visibleFrame,
                    wasDraggedByUser: (panel as? MiniRecorderPanel)?.wasDraggedByUser == true
                )
                if abs(panel.frame.height - frame.height) > 1 {
                    panel.setFrame(frame, display: true)
                }
            }
            // The visible card can grow inside the host's 120pt minimum, so
            // warning placement follows content geometry even without a resize.
            // Same geometry is a no-op; no new presentation, timer or polling.
            // Found by Claude Opus 5.5. Fixed by GPT-6.1 Sol.
            let placementHeight = coordinator.desiredHeight * coordinator.scale
            if edge == .bottom,
               coordinator.reportedPlacementHeight.map({ abs($0 - placementHeight) > 1 }) ?? true {
                coordinator.reportedPlacementHeight = placementHeight
                onLayoutChange(screen)
            }
        }
    }
}

class MiniRecorderPanel: NSPanel {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        RecorderTypingTextView.handleOwnedShortcut(event, in: self)
            || super.performKeyEquivalent(with: event)
    }
    var wasDraggedByUser = false
    private(set) var hudScale: CGFloat = 1
    var placement: MiniRecorderPlacement?
    private var contentHeight: CGFloat = 120

    func applyPlacement(contentHeight: CGFloat? = nil) {
        guard let placement else { return }
        if let contentHeight { self.contentHeight = contentHeight }
        let proposed = placement.frame(scale: hudScale, height: self.contentHeight * hudScale)
        // AppKit aligns the physical frame to pixels, e.g. at 85% scale.
        // Never turn that rounding into another layout pass on each update.
        let tolerance = 0.99 / max(1, backingScaleFactor)
        if abs(frame.minX - proposed.minX) > tolerance || abs(frame.minY - proposed.minY) > tolerance
            || abs(frame.width - proposed.width) > tolerance || abs(frame.height - proposed.height) > tolerance {
            setFrame(proposed, display: true)
        }
        if placement.hasAdjustedFrame { notifyIfMoved() } else { previousEnvelope = nil }
    }

    private var previousEnvelope: NSRect?
    func notifyIfMoved() {
        guard let screen, isVisible, previousEnvelope != frame else { return }
        previousEnvelope = frame
        NotificationManager.shared.recorderLayoutDidChange(on: screen)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        configurePanel()
    }
    
    private func configurePanel() {
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        // Codex Model Bar is also floating and reorders itself. A distinct level
        // keeps this editor readable without activating it or fighting focus.
        level = .floating + 1
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovable = true
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        standardWindowButton(.closeButton)?.isHidden = true
    }
    
    static func calculateWindowMetrics(
        for screen: NSScreen? = NSScreen.main,
        scale: CGFloat = 1
    ) -> NSRect {
        guard let screen else {
            let contentWidth = MiniRecorderLayoutMetrics.contextWidth(screenWidth: 1440, scale: scale)
            return NSRect(x: 0, y: 0, width: (contentWidth + 32) * scale, height: 430 * scale)
        }
        return calculateWindowMetrics(screenFrame: screen.frame, visibleFrame: screen.visibleFrame, scale: scale)
    }

    static func calculateWindowMetrics(
        screenFrame: NSRect, visibleFrame: NSRect, scale: CGFloat
    ) -> NSRect {
        let contentWidth = MiniRecorderLayoutMetrics.contextWidth(
            screenWidth: visibleFrame.width, scale: scale)
        let width: CGFloat = (contentWidth + 32) * scale
        let height: CGFloat = 430 * scale

        // Host stays large enough for assistant output; SwiftUI controls the visible mini width.
        let centerX = visibleFrame.midX
        let xPosition = centerX - (width / 2)
        let yPosition = screenFrame.minY + MiniRecorderLayoutMetrics.bottomPadding

        return NSRect(
            x: xPosition,
            y: yPosition,
            width: width,
            height: height
        )
    }

    func show(on screen: NSScreen, scale: CGFloat = 1) {
        hudScale = scale
        if let placement {
            placement.updateDisplay(frame: screen.frame, visible: screen.visibleFrame)
            applyPlacement()
        } else {
            setFrame(Self.calculateWindowMetrics(for: screen, scale: scale), display: true)
        }
        orderFrontRegardless()
        // Flush the first hosted frame so a window that passed the manager's visibility
        // postcondition cannot remain blank. Do not make this nonactivating panel key or
        // steal focus from the app Ethan is dictating into.
        displayIfNeeded()
    }
    
} 
