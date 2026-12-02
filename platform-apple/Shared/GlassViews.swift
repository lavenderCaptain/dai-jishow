import SwiftUI
import UniformTypeIdentifiers
import DaiJishowCore
// Pure morphology core (PitchAccentContour, InflectionForm, KanaNormalizer) lives
// in the DaiJishowMorph library so it can be unit-tested.
import DaiJishowMorph
#if os(macOS)
import AppKit
#elseif canImport(UIKit) && !os(watchOS)
import UIKit
#endif

// MARK: - Glass Surface Primitive

enum CardSurfaceStyle {
    case glass
    case content
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 20
    var highlightOpacity: Double = 0.28
    var surface: CardSurfaceStyle = .glass
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let highContrast = (contrast == .increased)
        let borderWidth: CGFloat = highContrast ? 1.35 : 1.0
        content()
            .background {
                if surface == .content {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(DJTheme.contentCardFill(for: colorScheme, reduceTransparency: reduceTransparency, highContrast: highContrast))
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            DJTheme.hairlineColor(for: colorScheme, baseOpacity: highlightOpacity * 0.65, highContrast: highContrast),
                                            DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.08, highContrast: highContrast)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: borderWidth
                                )
                        }
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                        .overlay {
                            if !reduceTransparency {
                                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                    .fill(DJTheme.glassSheenGradient(for: colorScheme))
                            }
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            DJTheme.hairlineColor(for: colorScheme, baseOpacity: highlightOpacity, highContrast: highContrast),
                                            DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.08, highContrast: highContrast)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: borderWidth
                                )
                        }
                }
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? (surface == .content ? 0.20 : 0.28) : (surface == .content ? 0.08 : 0.14)),
                radius: surface == .content ? 12 : 18,
                x: 0,
                y: surface == .content ? 5 : 8
            )
    }
}

// MARK: - Ruby Text Layout (Furigana Above Kanji)

struct RubyWordView: View {
    let cells: [RubyCell]
    let hideKana: Bool
    let fontSize: CGFloat
    var onTapKanji: ((UInt32) -> Void)?

    var body: some View {
        WrappingHStack(alignment: .bottom, horizontalSpacing: 2, verticalSpacing: 4) {
            ForEach(cells) { cell in
                let cellView = VStack(spacing: 1) {
                    Text(hideKana || cell.furigana.isEmpty ? " " : cell.furigana)
                        .font(.system(size: max(11, fontSize * 0.30), weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .opacity(hideKana || cell.furigana.isEmpty ? 0 : 0.95)
                        .lineLimit(1)
                        .fixedSize()

                    Text(cell.surface)
                        .font(.system(size: fontSize, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, cell.kanjiCodepoint > 0 ? 3 : 0)
                        .background {
                            if cell.kanjiCodepoint > 0 {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.07))
                            }
                        }
                }
                .contentShape(Rectangle())

                if cell.kanjiCodepoint > 0, let onTapKanji {
                    Button {
                        onTapKanji(cell.kanjiCodepoint)
                    } label: {
                        cellView
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(
                        label: cell.furigana.isEmpty || hideKana ? cell.surface : "\(cell.surface), reading \(cell.furigana)",
                        hint: "Open kanji detail for \(cell.surface)"
                    )
                } else {
                    cellView
                }
            }
        }
    }
}

// MARK: - Z-Stack Coverflow History Overlay (Scaled Live Previews + Smooth Focus)

struct ZStackHistoryOverlay: View {
    @ObservedObject var engine: DaiJishowEngine
    @State private var dragDelta: CGFloat = 0
    @State private var scrollAccumulator: CGFloat = 0
    @State private var scrollMonitor: Any?
    @FocusState private var deckFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private let baseCardWidth: CGFloat = 860
    private let baseCardHeight: CGFloat = 540

    private var isCompactWidth: Bool {
        #if os(macOS)
        return false
        #else
        return horizontalSizeClass == .compact
        #endif
    }

    var body: some View {
        ZStack {
            Group {
                if reduceTransparency {
                    Color.black.opacity(0.86)
                } else {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .background(Color.black.opacity(0.62))
                }
            }
            .ignoresSafeArea()
            .onTapGesture {
                djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.85)) {
                    engine.isZStackOpen = false
                }
            }

            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Label("Navigation Deck", systemImage: "square.stack.3d.down.right")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)

                    if !engine.history.isEmpty {
                        Text("\(engine.zStackFocusedIndex + 1) of \(engine.history.count)")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.primary.opacity(0.12)))
                    }

                    Spacer()

                    #if os(macOS)
                    Text("← / → or Scroll • Enter to Open • Esc to Close")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                    #else
                    if !isCompactWidth {
                        Text("Swipe or Tap • Tap Selected Card to Open")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    #endif

                    Button {
                        djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.86)) {
                            engine.isZStackOpen = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.82))
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(label: "Close navigation deck", hint: "Tap to return")
                }
                .padding(.horizontal, isCompactWidth ? 18 : 36)
                .padding(.top, isCompactWidth ? 14 : 20)

                if engine.history.isEmpty {
                    Spacer()
                    Text("No history entries yet. Explore a Kanji or Word first.")
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                } else {
                    GeometryReader { geo in
                        let horizontalMargin: CGFloat = geo.size.width < 520 ? 36 : 80
                        let availW = max(280, geo.size.width - horizontalMargin)
                        let availH = max(220, geo.size.height - 24)
                        let cardScale = min(availW / baseCardWidth, availH / baseCardHeight, 0.92)
                        let cardW = baseCardWidth * cardScale
                        let cardH = baseCardHeight * cardScale
                        let stepSpacing = min(145, cardW * 0.24)
                        let focused = CGFloat(engine.zStackFocusedIndex) - (dragDelta / max(80, stepSpacing))

                        ZStack {
                            ForEach(Array(engine.history.enumerated()), id: \.element.id) { idx, item in
                                let rel = CGFloat(idx) - focused
                                let absRel = abs(rel)

                                if absRel <= 5.5 {
                                    let depthScale = max(0.56, 1.0 - absRel * 0.115)
                                    let xOffset = rel * stepSpacing + (rel > 0 ? 18 : (rel < 0 ? -18 : 0))
                                    let yOffset = absRel * 10
                                    let yawDegrees = reduceMotion ? 0 : Double(max(-36, min(36, -rel * 16)))
                                    let cardOpacity = max(0.0, 1.0 - Double(absRel) * 0.21)
                                    let isFocused = (idx == engine.zStackFocusedIndex)

                                    ZStackScreenSnapshotCard(
                                        engine: engine,
                                        item: item,
                                        index: idx,
                                        isActiveCurrent: idx == engine.historyIndex,
                                        isFocused: isFocused,
                                        renderScale: cardScale,
                                        baseWidth: baseCardWidth,
                                        baseHeight: baseCardHeight
                                    )
                                    .frame(width: cardW, height: cardH)
                                    .scaleEffect(depthScale)
                                    .rotation3DEffect(
                                        .degrees(yawDegrees),
                                        axis: (x: 0, y: 1, z: 0),
                                        perspective: 0.55
                                    )
                                    .offset(x: xOffset, y: yOffset)
                                    .opacity(cardOpacity)
                                    .zIndex(100 - Double(absRel) * 10)
                                    .focusable(interactions: .activate)
                                    .djAccessibleControl(
                                        label: "\(item.label), \(item.subtitle)",
                                        hint: isFocused ? "Open this history screen" : "Focus this history screen",
                                        selected: isFocused,
                                        isButton: true
                                    )
                                    .onTapGesture {
                                        if isFocused {
                                            djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.85)) {
                                                engine.jumpToHistory(index: idx)
                                            }
                                        } else {
                                            djWithAnimation(reduceMotion, .interactiveSpring(response: 0.28, dampingFraction: 0.82)) {
                                                engine.zStackFocusedIndex = idx
                                                engine.ensureHistorySnapshot(at: idx)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 8)
                                .onChanged { value in
                                    dragDelta = value.translation.width
                                }
                                .onEnded { value in
                                    let predicted = value.predictedEndTranslation.width
                                    let steps = Int((-predicted / max(80, stepSpacing)).rounded())
                                    withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.82)) {
                                        dragDelta = 0
                                        if steps != 0 {
                                            engine.stepZStack(by: steps)
                                        }
                                    }
                                }
                        )
                    }

                    DJGlassContainer(spacing: isCompactWidth ? 10 : 20) {
                        HStack(spacing: isCompactWidth ? 10 : 20) {
                            Button {
                                djWithAnimation(reduceMotion, .interactiveSpring(response: 0.26, dampingFraction: 0.82)) {
                                    engine.stepZStack(by: -1)
                                }
                            } label: {
                                Label(isCompactWidth ? "Prev" : "Previous", systemImage: "chevron.left")
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, isCompactWidth ? 11 : 14)
                                    .padding(.vertical, 8)
                                    .djGlassCapsule(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .disabled(engine.zStackFocusedIndex <= 0)
                            .opacity(engine.zStackFocusedIndex <= 0 ? 0.4 : 1)
                            .djAccessibleControl(label: "Previous card")

                            Button {
                                djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.85)) {
                                    engine.jumpToHistory(index: engine.zStackFocusedIndex)
                                }
                            } label: {
                                Label(isCompactWidth ? "Open" : "Open Selected Card", systemImage: "arrow.up.forward.app.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, isCompactWidth ? 16 : 20)
                                    .padding(.vertical, 9)
                                    .background(Capsule().fill(Color.accentColor))
                            }
                            .buttonStyle(.plain)
                            .djAccessibleControl(label: "Open selected card")

                            Button {
                                djWithAnimation(reduceMotion, .interactiveSpring(response: 0.26, dampingFraction: 0.82)) {
                                    engine.stepZStack(by: 1)
                                }
                            } label: {
                                Label("Next", systemImage: "chevron.right")
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, isCompactWidth ? 11 : 14)
                                    .padding(.vertical, 8)
                                    .djGlassCapsule(interactive: true)
                            }
                            .buttonStyle(.plain)
                            .disabled(engine.zStackFocusedIndex + 1 >= engine.history.count)
                            .opacity(engine.zStackFocusedIndex + 1 >= engine.history.count ? 0.4 : 1)
                            .djAccessibleControl(label: "Next card")
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.bottom, 22)
                }
            }
        }
        .focusable()
        .focused($deckFocused)
        .onAppear {
            deckFocused = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                deckFocused = true
            }
            #if os(macOS)
            if scrollMonitor == nil {
                scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                    guard engine.isZStackOpen else { return event }
                    let primary = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                        ? event.scrollingDeltaX
                        : event.scrollingDeltaY
                    scrollAccumulator += primary
                    let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 36 : 1
                    if abs(scrollAccumulator) >= threshold {
                        let dir = scrollAccumulator > 0 ? -1 : 1
                        scrollAccumulator = 0
                        withAnimation(.interactiveSpring(response: 0.26, dampingFraction: 0.82)) {
                            engine.stepZStack(by: dir)
                        }
                    }
                    if event.phase == .ended || event.phase == .cancelled {
                        scrollAccumulator = 0
                    }
                    return nil
                }
            }
            #endif
        }
        .onDisappear {
            #if os(macOS)
            if let monitor = scrollMonitor {
                NSEvent.removeMonitor(monitor)
                scrollMonitor = nil
            }
            #endif
        }
    }
}

private struct ZStackScreenSnapshotCard: View {
    @ObservedObject var engine: DaiJishowEngine
    let item: NavBreadcrumb
    let index: Int
    let isActiveCurrent: Bool
    let isFocused: Bool
    let renderScale: CGFloat
    let baseWidth: CGFloat
    let baseHeight: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let highContrast = (contrast == .increased)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: iconForKind(item.kind))
                    .foregroundStyle(isFocused ? Color.accentColor : Color.secondary)
                Text(item.label)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("•")
                    .foregroundStyle(.tertiary)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if isActiveCurrent {
                    Text("Current")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor.opacity(0.85)))
                        .foregroundStyle(.white)
                }
                Text("#\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(DJTheme.contentCardFill(for: colorScheme, reduceTransparency: reduceTransparency, highContrast: highContrast))

            ZStack {
                DJTheme.workspaceBackground(for: colorScheme, reduceTransparency: reduceTransparency, highContrast: highContrast)

                snapshotContent
                    .frame(width: baseWidth, height: baseHeight - 40)
                    .scaleEffect(renderScale, anchor: .center)
                    .allowsHitTesting(false)
            }
            .clipped()
        }
        .background(DJTheme.solidGlassFallbackFill(for: colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    isFocused ? Color.accentColor.opacity(0.95) : DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.24, highContrast: highContrast),
                    lineWidth: isFocused ? 2.5 : 1
                )
        }
        .shadow(color: Color.black.opacity(isFocused ? 0.65 : 0.40), radius: isFocused ? 28 : 16, x: 0, y: 14)
        .onAppear {
            engine.ensureHistorySnapshot(at: index)
        }
    }

    @ViewBuilder
    private var snapshotContent: some View {
        switch engine.snapshot(for: item) {
        case .wordEntry(let detail):
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom, spacing: 18) {
                    RubyWordView(cells: detail.rubyCells, hideKana: false, fontSize: 64)
                    if detail.header.pitchAccent != 255 {
                        Text("[\(detail.header.pitchAccent)]")
                            .font(.title2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 10)
                    }
                    Spacer()
                }
                Divider().opacity(0.25)
                ForEach(detail.senses.prefix(4)) { sense in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(sense.id + 1).")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(sense.enGlosses)
                            .font(.title3)
                            .lineLimit(2)
                    }
                }
                if let firstSent = detail.sentences.first {
                    Spacer(minLength: 4)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(firstSent.jpText)
                            .font(.headline)
                            .lineLimit(2)
                        Text(firstSent.enText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.06)))
                }
                Spacer()
            }
            .padding(28)

        case .kanjiDetail(let kanji):
            HStack(spacing: 28) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                    KanjiVectorDiagram(polylines: kanji.strokePolylines, visibleCount: kanji.strokePolylines.count)
                        .padding(24)
                }
                .frame(width: 240, height: 240)

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Text(kanji.glyph)
                            .font(.system(size: 56, weight: .bold))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(kanji.meanings.isEmpty ? (kanji.specialCaseTitle ?? kanji.unicodeHex) : kanji.meanings)
                                .font(.title2.weight(.bold))
                                .lineLimit(2)
                            Text(kanji.strokes > 0 ? "\(kanji.strokes) strokes • Radical #\(kanji.radicalId)" : "\(kanji.unicodeHex) • \(kanji.unicodeBlockLabel)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !kanji.onReadings.isEmpty {
                        Text("On: \(kanji.onReadings.joined(separator: "、"))")
                            .font(.headline)
                    }
                    if !kanji.kunReadings.isEmpty {
                        Text("Kun: \(kanji.kunReadings.joined(separator: "、"))")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    if let firstWord = kanji.relatedWords.first {
                        Text("Top Word: \(firstWord.displayHeadword) (\(firstWord.kanaHead)) — \(firstWord.primaryGloss)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                }
                Spacer()
            }
            .padding(28)

        case .fisheye(let kanji, let nodes, let leftOv, let rightOv):
            GeometryReader { g in
                let w = g.size.width
                let h = g.size.height
                let cx = w * 0.5
                let cy = h * 0.5
                let nodeFontSize: CGFloat = min(28, max(16, min(w, h) * 0.048))

                ZStack {
                    ForEach(nodes) { node in
                        let nx = cx + node.normX * (w * 0.46)
                        let ny = cy + node.normY * (h * 0.44)
                        Path { path in
                            path.move(to: CGPoint(x: cx, y: cy))
                            path.addQuadCurve(
                                to: CGPoint(x: nx, y: ny),
                                control: CGPoint(x: (cx + nx) * 0.5, y: cy)
                            )
                        }
                        .stroke(node.tierColor.opacity(0.32), lineWidth: 1.5)
                    }

                    ForEach(nodes) { node in
                        let nx = cx + node.normX * (w * 0.46)
                        let ny = cy + node.normY * (h * 0.44)
                        VStack(spacing: 1) {
                            Text(node.glyph)
                                .font(.system(size: nodeFontSize, weight: .bold))
                                .foregroundStyle(.primary)
                            Text(node.shareText)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(node.tierColor)
                        }
                        .frame(width: nodeFontSize * 1.9, height: nodeFontSize * 1.9)
                        .background(Circle().fill(.ultraThinMaterial))
                        .overlay(Circle().strokeBorder(node.tierColor.opacity(0.75), lineWidth: 1.5))
                        .scaleEffect(node.scale)
                        .position(x: nx, y: ny)
                    }

                    VStack(spacing: 2) {
                        Text(kanji.glyph)
                            .font(.system(size: min(56, min(w, h) * 0.11), weight: .heavy))
                            .foregroundStyle(.primary)
                        Text(kanji.meanings.split(separator: ";").first.map(String.init) ?? "")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(width: 112, height: 112)
                    .background(Circle().fill(Color.accentColor.opacity(0.24)))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.42), lineWidth: 2))
                    .position(x: cx, y: cy)

                    if leftOv > 0 {
                        Text("+\(leftOv) left")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.primary.opacity(0.14)))
                            .position(x: 68, y: h - 26)
                    }
                    if rightOv > 0 {
                        Text("+\(rightOv) right")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.primary.opacity(0.14)))
                            .position(x: w - 68, y: h - 26)
                    }
                }
            }

        case .radicalBuilder(let sel, let strokes, let matches):
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Text("7-Slot Radical Builder")
                        .font(.title2.weight(.bold))
                    if strokes > 0 {
                        Text("• \(strokes) strokes")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 12) {
                    ForEach(0..<7, id: \.self) { idx in
                        let isFilled = idx < sel.count
                        Text(isFilled ? RadicalCatalog.glyph(for: sel[idx]) : "＋")
                            .font(.system(size: 28, weight: .bold))
                            .frame(width: 56, height: 56)
                            .background(RoundedRectangle(cornerRadius: 12).fill(isFilled ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06)))
                    }
                }
                Text("\(matches.count) Matching Kanji")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 54))], spacing: 10) {
                    ForEach(matches.prefix(24), id: \.self) { cp in
                        Text(String(UnicodeScalar(cp)!))
                            .font(.system(size: 26, weight: .semibold))
                            .frame(width: 52, height: 52)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.08)))
                    }
                }
                Spacer()
            }
            .padding(28)

        case .kanjiLookup(let mode, let strokeCount, let sortOrder, let results):
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Text("Kanji Index")
                        .font(.title2.weight(.bold))
                    Text("• \(mode.rawValue) • \(sortOrder.rawValue)")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    if mode == .strokes {
                        Text("(\(strokeCount) strokes)")
                            .font(.headline)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text("\(results.count) Indexed Kanji")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64))], spacing: 10) {
                    ForEach(results.prefix(24)) { item in
                        VStack(spacing: 2) {
                            Text(item.glyph)
                                .font(.system(size: 28, weight: .bold))
                            Text("\(item.strokes)画")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 62, height: 62)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.08)))
                    }
                }
                Spacer()
            }
            .padding(28)

        case .wordCosmos(let words, let tier, let layout, let colorMode):
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Text("Word Cloud")
                        .font(.title2.weight(.bold))
                    Text("• \(tier.label) • \(layout.label) • \(colorMode.label)")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                Text("\(words.count) Sampled Words")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 10) {
                    ForEach(words.prefix(12)) { word in
                        VStack(spacing: 2) {
                            Text(word.displayHeadword)
                                .font(.headline.weight(.bold))
                                .lineLimit(1)
                            if !word.kanaHead.isEmpty {
                                Text(word.kanaHead)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.08)))
                    }
                }
                Spacer()
            }
            .padding(28)

        case .compoundWord(let entryId):
            if let detail = engine.fetchEntryDetail(entryId) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        Image(systemName: "square.split.2x2.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        Text("Compound Kanji Breakdown")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    RubyWordView(cells: detail.rubyCells, hideKana: false, fontSize: 54)
                    Text(detail.header.primaryGloss)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(28)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "square.split.2x2.fill")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                    Text(item.label)
                        .font(.system(size: 52, weight: .bold))
                    Text("Compound Kanji")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }

        case .studyLibrary(let deckCount, let itemCount):
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "star.square.on.square.fill")
                        .font(.title2)
                        .foregroundStyle(Color.yellow)
                    Text("Saved Study Decks")
                        .font(.title2.weight(.bold))
                }
                Text("\(deckCount) \(deckCount == 1 ? "deck" : "decks") • \(itemCount) saved items")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                if let items = engine.studyStore.decks.first?.items, !items.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 10) {
                        ForEach(items.prefix(8)) { saved in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(saved.headword)
                                    .font(.headline.weight(.bold))
                                Text(saved.gloss)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.08)))
                        }
                    }
                }
                Spacer()
            }
            .padding(28)

        case .none:
            VStack(spacing: 10) {
                Text(item.label)
                    .font(.system(size: 54, weight: .bold))
                Text(item.subtitle)
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func iconForKind(_ kind: ActiveScreenKind) -> String {
        switch kind {
        case .fisheye: return "circle.hexagongrid.fill"
        case .wordEntry: return "text.book.closed.fill"
        case .kanjiDetail: return "character.book.closed.fill"
        case .radicalBuilder: return "puzzlepiece.extension.fill"
        case .kanjiLookup: return "list.bullet.rectangle.portrait.fill"
        case .wordCosmos: return "sparkles"
        case .compoundKanji: return "square.split.2x2.fill"
        case .studyLibrary: return "star.square.on.square.fill"
        }
    }
}

// MARK: - Fisheye Kanji Graph View (Adaptive Sizing + Interactive Hover & Selection)

// MARK: - Fisheye Kanji Graph View (Adaptive Sizing + Interactive Hover & Escalating Overflow Fan)

private struct OverflowPlacedBubble: Identifiable {
    let node: FisheyeNode
    let pos: CGPoint
    var id: String { node.id }
}

private struct OverflowFanLayout {
    let placed: [OverflowPlacedBubble]
    let maxRadius: CGFloat
    let totalAvailable: Int
}

private struct PortraitArcPlacedItem: Identifiable {
    let node: FisheyeNode
    let index: Int
    let pos: CGPoint
    let bubbleDiameter: CGFloat
    let fontSize: CGFloat
    let opacity: Double
    let isFocused: Bool
    let isEmphasized: Bool
    var id: String { node.id }
}

private struct PortraitArcLayoutResult {
    let placed: [PortraitArcPlacedItem]
    let visibleNodes: [FisheyeNode]
    let allNodes: [FisheyeNode]
    let overflowCount: Int
    let totalPages: Int
    let currentPage: Int
}

private struct PortraitRailSideChoice: Identifiable {
    let side: UInt8
    var id: UInt8 { side }
}

private struct BoundedHemisphereShape: Shape {
    let side: UInt8
    var cornerRadius: CGFloat = 24

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let r = min(cornerRadius, min(w, h) * 0.22)
        let flatH = h * 0.42
        var p = Path()

        if side == 0 {
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + r))
            p.addQuadCurve(
                to: CGPoint(x: rect.minX + r, y: rect.minY),
                control: CGPoint(x: rect.minX, y: rect.minY)
            )
            p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.minY + r),
                control: CGPoint(x: rect.maxX, y: rect.minY)
            )
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + flatH))
            p.addCurve(
                to: CGPoint(x: rect.midX, y: rect.maxY),
                control1: CGPoint(x: rect.maxX, y: rect.minY + flatH + (h - flatH) * 0.72),
                control2: CGPoint(x: rect.maxX - w * 0.20, y: rect.maxY)
            )
            p.addCurve(
                to: CGPoint(x: rect.minX, y: rect.minY + flatH),
                control1: CGPoint(x: rect.minX + w * 0.20, y: rect.maxY),
                control2: CGPoint(x: rect.minX, y: rect.minY + flatH + (h - flatH) * 0.72)
            )
            p.closeSubpath()
        } else {
            p.move(to: CGPoint(x: rect.minX, y: rect.maxY - r))
            p.addQuadCurve(
                to: CGPoint(x: rect.minX + r, y: rect.maxY),
                control: CGPoint(x: rect.minX, y: rect.maxY)
            )
            p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.maxY - r),
                control: CGPoint(x: rect.maxX, y: rect.maxY)
            )
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - flatH))
            p.addCurve(
                to: CGPoint(x: rect.midX, y: rect.minY),
                control1: CGPoint(x: rect.maxX, y: rect.maxY - flatH - (h - flatH) * 0.72),
                control2: CGPoint(x: rect.maxX - w * 0.20, y: rect.minY)
            )
            p.addCurve(
                to: CGPoint(x: rect.minX, y: rect.maxY - flatH),
                control1: CGPoint(x: rect.minX + w * 0.20, y: rect.minY),
                control2: CGPoint(x: rect.minX, y: rect.maxY - flatH - (h - flatH) * 0.72)
            )
            p.closeSubpath()
        }

        return p
    }
}

#if !os(macOS)
private struct ShortLandscapePlacedNode: Identifiable {
    let node: FisheyeNode
    let pos: CGPoint
    let scale: CGFloat
    let opacity: Double
    var id: String { node.id }
}

private struct ShortLandscapeLayoutResult {
    let placed: [ShortLandscapePlacedNode]
    let leftOverflowNodes: [FisheyeNode]
    let rightOverflowNodes: [FisheyeNode]
}
#endif

private struct OrbitDisplayItem: Identifiable {
    let node: FisheyeNode
    let normX: CGFloat
    let normY: CGFloat
    let scale: CGFloat
    let opacity: Double
    var id: String { node.id }
}

private struct BoundedSectorShape: Shape {
    let side: UInt8
    var cornerRadius: CGFloat = 24

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let r = min(cornerRadius, min(w, h) * 0.22)
        let flatW = w * 0.34
        var p = Path()

        if side == 0 {
            p.move(to: CGPoint(x: rect.minX, y: rect.minY + r))
            p.addQuadCurve(
                to: CGPoint(x: rect.minX + r, y: rect.minY),
                control: CGPoint(x: rect.minX, y: rect.minY)
            )
            p.addLine(to: CGPoint(x: rect.minX + flatW, y: rect.minY))
            p.addCurve(
                to: CGPoint(x: rect.maxX, y: rect.midY),
                control1: CGPoint(x: rect.minX + flatW + (w - flatW) * 0.72, y: rect.minY),
                control2: CGPoint(x: rect.maxX, y: rect.minY + h * 0.22)
            )
            p.addCurve(
                to: CGPoint(x: rect.minX + flatW, y: rect.maxY),
                control1: CGPoint(x: rect.maxX, y: rect.maxY - h * 0.22),
                control2: CGPoint(x: rect.minX + flatW + (w - flatW) * 0.72, y: rect.maxY)
            )
            p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
            p.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.maxY - r),
                control: CGPoint(x: rect.minX, y: rect.maxY)
            )
            p.closeSubpath()
        } else {
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY + r))
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX - r, y: rect.minY),
                control: CGPoint(x: rect.maxX, y: rect.minY)
            )
            p.addLine(to: CGPoint(x: rect.maxX - flatW, y: rect.minY))
            p.addCurve(
                to: CGPoint(x: rect.minX, y: rect.midY),
                control1: CGPoint(x: rect.maxX - flatW - (w - flatW) * 0.72, y: rect.minY),
                control2: CGPoint(x: rect.minX, y: rect.minY + h * 0.22)
            )
            p.addCurve(
                to: CGPoint(x: rect.maxX - flatW, y: rect.maxY),
                control1: CGPoint(x: rect.minX, y: rect.maxY - h * 0.22),
                control2: CGPoint(x: rect.maxX - flatW - (w - flatW) * 0.72, y: rect.maxY)
            )
            p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.maxY - r),
                control: CGPoint(x: rect.maxX, y: rect.maxY)
            )
            p.closeSubpath()
        }

        return p
    }
}

struct FisheyeGraphView: View {
    @ObservedObject var engine: DaiJishowEngine
    @State private var focusPoint: CGPoint?
    @State private var expandedOverflowSide: UInt8?
    @State private var overflowStage: Int = 0
    @State private var overflowPinnedByTap: Bool = false
    @State private var overflowPointerPos: CGPoint?
    @State private var hoveredOverflowPos: CGPoint?
    @State private var peekCenterGloss: Bool = false
    @State private var controlsHeight: CGFloat = 46
    @State private var portraitControlsHeight: CGFloat = 34
    @State private var portraitScrubSide: UInt8?
    @State private var portraitScrubProgress: CGFloat = 0
    @State private var portraitScrubSigned: CGFloat?
    @State private var trackpadStartSigned: CGFloat?
    @State private var portraitFocusPoint: CGPoint?
    @State private var portraitOverflowSheetSide: PortraitRailSideChoice?
    @State private var isPortraitCanvasDragging: Bool = false
    @State private var lastHapticNodeId: String?
    @State private var sectorPanOffset: CGSize = .zero
    @State private var sectorDragBaseOffset: CGSize = .zero
    @State private var sectorFocusPoint: CGPoint?
    @State private var isDraggingSectorScrollbar: Bool = false
    @State private var isHoveringSectorScrollbar: Bool = false
    @State private var isHoveringBoundedSector: Bool = false
    @State private var sectorMaxPanUp: CGFloat = 0
    @State private var sectorScrollMonitor: Any?
    @State private var sectorScrollbarAnchorProgress: CGFloat?
    @State private var sheetSelectedTier: UInt8?
    @State private var leftOrbitPage: Int = 0
    @State private var rightOrbitPage: Int = 0
    @State private var orbitScrubStartPage: [UInt8: Int] = [:]
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var activeInspectorNode: FisheyeNode? {
        engine.hoveredFisheyeNode ?? engine.selectedFisheyeNode
    }

    private func tierStrokeStyle(for tier: UInt8, highlighted: Bool) -> StrokeStyle {
        let w: CGFloat = highlighted ? 2.8 : (tier == 0 ? 2.0 : 1.5)
        switch tier {
        case 2:
            return StrokeStyle(lineWidth: w, dash: [4, 2.5])
        case 3...:
            return StrokeStyle(lineWidth: w, dash: [2, 2.5])
        default:
            return StrokeStyle(lineWidth: w)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            #if os(macOS)
            landscapeFisheyeBody(w: w, h: h)
            #else
            if h > w {
                portraitFisheyeBody(w: w, h: h)
            } else {
                landscapeFisheyeBody(w: w, h: h)
            }
            #endif
        }
        .sheet(item: $portraitOverflowSheetSide) { choice in
            portraitOverflowSheet(side: choice.side)
        }
        .onChange(of: expandedOverflowSide) { _, _ in
            sheetSelectedTier = nil
        }
    }

    @ViewBuilder
    private func landscapeFisheyeBody(w: CGFloat, h: CGFloat) -> some View {
            let minDim = min(w, h)
            let behavior = engine.fisheyeOverflowBehavior
            let isOverlayExpanded = (expandedOverflowSide != nil && overflowStage > 0)
            let isFanOpen = isOverlayExpanded && behavior == .radialFan
            let isBoundedSectorOpen = isOverlayExpanded && behavior == .boundedSector
            let isDockedSheetOpen = isOverlayExpanded && behavior == .dockedSheet
            let isAnyExpanded = isFanOpen || isBoundedSectorOpen || isDockedSheetOpen

            let dockedShiftX: CGFloat = {
                guard isDockedSheetOpen, let activeSide = expandedOverflowSide else { return 0 }
                let sheetW = min(460, max(230, w * 0.48))
                let baseCx = w * 0.5
                if activeSide == 0 {
                    let openMaxX = max(8 + 96, w - 8 - sheetW)
                    let openMidX = (8 + openMaxX) * 0.5
                    let targetX = max(68, min(baseCx, openMidX))
                    return targetX - baseCx
                } else {
                    let openMinX = min(w - 8 - 96, 8 + sheetW)
                    let openMidX = (openMinX + (w - 8)) * 0.5
                    let targetX = min(w - 68, max(baseCx, openMidX))
                    return targetX - baseCx
                }
            }()
            let cx = w * 0.5 + dockedShiftX
            let aspectRatio = Float(max(0.5, w / max(1.0, h)))
            let highContrast = (contrast == .increased)

            let leftAllNodes = allSideNodes(side: 0)
            let rightAllNodes = allSideNodes(side: 1)
            let regularPageSize = max(1, engine.maxFisheyePerSide)
            let leftRegularPages = max(1, Int(ceil(Double(leftAllNodes.count) / Double(regularPageSize))))
            let rightRegularPages = max(1, Int(ceil(Double(rightAllNodes.count) / Double(regularPageSize))))
            let activeLeftRegularPage = min(max(0, leftOrbitPage), leftRegularPages - 1)
            let activeRightRegularPage = min(max(0, rightOrbitPage), rightRegularPages - 1)

            #if os(macOS)
            let cy = h * 0.5
            let spanX = w * 0.455
            let spanY = h * 0.435
            let centerDiameter: CGFloat = min(132, max(88, minDim * 0.165))
            let centerGlyphSize: CGFloat = centerDiameter * 0.48
            let nodeDiameter: CGFloat = min(56, max(36, minDim * 0.068))
            let nodePctSize: CGFloat = max(10, nodeDiameter * 0.20)
            let anchorBottomOffset: CGFloat = (w < 700 && activeInspectorNode != nil) ? 128 : 50
            let anchorEdgeInset: CGFloat = 48
            let guideTopY: CGFloat = isBoundedSectorOpen ? 16 : (controlsHeight + 26)
            let guideBottomY: CGFloat = isBoundedSectorOpen ? (h - 16) : (h - 56)
            let hintsHorizPad: CGFloat = 28
            let hintsTopPad: CGFloat = controlsHeight + 24
            let compactOverflowButton = false
            let orbitItems = buildOrbitDisplayItems(
                behavior: behavior,
                leftAllNodes: leftAllNodes,
                rightAllNodes: rightAllNodes,
                pageSize: regularPageSize,
                leftPage: activeLeftRegularPage,
                rightPage: activeRightRegularPage
            )
            #else
            let isShortLandscape = (w > h && h < 520)
            let shortCap = (6...8).contains(engine.maxFisheyePerSide) ? engine.maxFisheyePerSide : 7
            let leftShortPages = max(1, Int(ceil(Double(leftAllNodes.count) / Double(shortCap))))
            let rightShortPages = max(1, Int(ceil(Double(rightAllNodes.count) / Double(shortCap))))
            let activeLeftShortPage = min(max(0, leftOrbitPage), leftShortPages - 1)
            let activeRightShortPage = min(max(0, rightOrbitPage), rightShortPages - 1)
            let shortLeftOverride: [FisheyeNode]? = (behavior == .orbitPaging && leftShortPages > 1)
                ? Array(leftAllNodes.dropFirst(activeLeftShortPage * shortCap).prefix(shortCap))
                : nil
            let shortRightOverride: [FisheyeNode]? = (behavior == .orbitPaging && rightShortPages > 1)
                ? Array(rightAllNodes.dropFirst(activeRightShortPage * shortCap).prefix(shortCap))
                : nil

            let cy = h * (isShortLandscape ? 0.485 : 0.5)
            let spanX = w * (isShortLandscape ? 0.445 : 0.455)
            let spanY = h * (isShortLandscape ? 0.395 : 0.435)
            let centerDiameter: CGFloat = isShortLandscape
                ? min(98, max(76, h * 0.29))
                : min(132, max(88, minDim * 0.165))
            let centerGlyphSize: CGFloat = centerDiameter * (isShortLandscape ? 0.44 : 0.48)
            let nodeDiameter: CGFloat = isShortLandscape
                ? min(44, max(34, h * 0.132))
                : min(56, max(36, minDim * 0.068))
            let nodePctSize: CGFloat = isShortLandscape
                ? max(8.5, nodeDiameter * 0.21)
                : max(10, nodeDiameter * 0.20)
            let anchorBottomOffset: CGFloat = isShortLandscape
                ? 24
                : ((w < 700 && activeInspectorNode != nil) ? 128 : 50)
            let anchorEdgeInset: CGFloat = isShortLandscape ? 32 : 48
            let guideTopY: CGFloat = isBoundedSectorOpen ? 12 : (isShortLandscape ? 22 : (controlsHeight + 26))
            let guideBottomY: CGFloat = isBoundedSectorOpen ? (h - 12) : (isShortLandscape ? (h - 20) : (h - 56))
            let hintsHorizPad: CGFloat = isShortLandscape ? 20 : 28
            let hintsTopPad: CGFloat = isShortLandscape ? 6 : (controlsHeight + 24)
            let compactOverflowButton = isShortLandscape
            let shortLayout: ShortLandscapeLayoutResult? = isShortLandscape
                ? computeShortLandscapeLayout(
                    w: w,
                    h: h,
                    cx: cx,
                    cy: cy,
                    centerDiameter: centerDiameter,
                    nodeDiameter: nodeDiameter,
                    focusPoint: focusPoint,
                    leftNodesOverride: shortLeftOverride,
                    rightNodesOverride: shortRightOverride
                )
                : nil
            let extraLeftOverflowNodes = shortLayout?.leftOverflowNodes ?? []
            let extraRightOverflowNodes = shortLayout?.rightOverflowNodes ?? []
            let effectiveLeftOverflow = engine.leftOverflowCount + extraLeftOverflowNodes.count
            let effectiveRightOverflow = engine.rightOverflowCount + extraRightOverflowNodes.count
            let orbitItems: [OrbitDisplayItem] = isShortLandscape
                ? []
                : buildOrbitDisplayItems(
                    behavior: behavior,
                    leftAllNodes: leftAllNodes,
                    rightAllNodes: rightAllNodes,
                    pageSize: regularPageSize,
                    leftPage: activeLeftRegularPage,
                    rightPage: activeRightRegularPage
                )
            #endif

            let nodeGlyphSize: CGFloat = nodeDiameter * 0.48
            let leftAnchor = CGPoint(x: anchorEdgeInset, y: h - anchorBottomOffset)
            let rightAnchor = CGPoint(x: w - anchorEdgeInset, y: h - anchorBottomOffset)

            let dimLeft = isFanOpen || isBoundedSectorOpen || (isDockedSheetOpen && expandedOverflowSide != 0)
            let dimRight = isFanOpen || isBoundedSectorOpen || (isDockedSheetOpen && expandedOverflowSide != 1)
            let leftSpanX: CGFloat = (isDockedSheetOpen && expandedOverflowSide == 0)
                ? min(spanX, max(centerDiameter * 0.5 + nodeDiameter + 20, cx - nodeDiameter * 0.5 - 20))
                : spanX
            let rightSpanX: CGFloat = (isDockedSheetOpen && expandedOverflowSide == 1)
                ? min(spanX, max(centerDiameter * 0.5 + nodeDiameter + 20, w - cx - nodeDiameter * 0.5 - 20))
                : spanX
            let boundedBgOffsetX: CGFloat = {
                guard isBoundedSectorOpen, let activeSide = expandedOverflowSide else { return 0 }
                return (activeSide == 0 ? 1 : -1) * (centerDiameter * 0.28 + 16)
            }()

            let activeFan: OverflowFanLayout? = {
                guard isFanOpen, let side = expandedOverflowSide else { return nil }
                let anchor = (side == 0) ? leftAnchor : rightAnchor
                #if os(macOS)
                return computeOverflowFan(side: side, stage: overflowStage, anchor: anchor)
                #else
                let extraItems = (side == 0) ? extraLeftOverflowNodes : extraRightOverflowNodes
                return computeOverflowFan(side: side, stage: overflowStage, anchor: anchor, extraItems: extraItems)
                #endif
            }()

            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isAnyExpanded {
                            collapseOverflow()
                        } else if engine.selectedFisheyeNode != nil {
                            djWithAnimation(reduceMotion, .easeOut(duration: 0.18)) {
                                engine.selectedFisheyeNode = nil
                            }
                        }
                    }

                #if !os(macOS)
                if let pt = focusPoint, !isAnyExpanded, !reduceMotion {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.accentColor.opacity(0.16), Color.accentColor.opacity(0.0)],
                                center: .center,
                                startRadius: 6,
                                endRadius: 88
                            )
                        )
                        .frame(width: 176, height: 176)
                        .position(pt)
                        .allowsHitTesting(false)
                }
                #endif

                ZStack {
                    // Subtle orbital arc indicator when Orbit Paging is active
                if behavior == .orbitPaging {
                    #if os(macOS)
                    if leftRegularPages > 1 {
                        orbitPageArcOverlay(side: 0, page: activeLeftRegularPage, totalPages: leftRegularPages, cx: cx, cy: cy, spanX: spanX * 0.92, spanY: spanY * 0.92)
                    }
                    if rightRegularPages > 1 {
                        orbitPageArcOverlay(side: 1, page: activeRightRegularPage, totalPages: rightRegularPages, cx: cx, cy: cy, spanX: spanX * 0.92, spanY: spanY * 0.92)
                    }
                    #else
                    let leftArcPages = isShortLandscape ? leftShortPages : leftRegularPages
                    let leftArcPage = isShortLandscape ? activeLeftShortPage : activeLeftRegularPage
                    let rightArcPages = isShortLandscape ? rightShortPages : rightRegularPages
                    let rightArcPage = isShortLandscape ? activeRightShortPage : activeRightRegularPage
                    if leftArcPages > 1 {
                        orbitPageArcOverlay(side: 0, page: leftArcPage, totalPages: leftArcPages, cx: cx, cy: cy, spanX: spanX * (isShortLandscape ? 0.88 : 0.92), spanY: spanY * (isShortLandscape ? 0.86 : 0.92))
                    }
                    if rightArcPages > 1 {
                        orbitPageArcOverlay(side: 1, page: rightArcPage, totalPages: rightArcPages, cx: cx, cy: cy, spanX: spanX * (isShortLandscape ? 0.88 : 0.92), spanY: spanY * (isShortLandscape ? 0.86 : 0.92))
                    }
                    #endif
                }

                // Background radial connections & fisheye nodes
                #if os(macOS)
                ForEach(orbitItems) { item in
                    let node = item.node
                    let nx = cx + item.normX * (node.side == 0 ? leftSpanX : rightSpanX)
                    let ny = cy + item.normY * spanY
                    let sideDimmed = (node.side == 0) ? dimLeft : dimRight
                    let isHighlighted = !sideDimmed && activeInspectorNode?.id == node.id

                    Path { path in
                        path.move(to: CGPoint(x: cx, y: cy))
                        path.addQuadCurve(
                            to: CGPoint(x: nx, y: ny),
                            control: CGPoint(x: (cx + nx) * 0.5, y: cy)
                        )
                    }
                    .stroke(
                        node.tierColor.opacity(sideDimmed ? 0.05 : (isHighlighted ? 0.85 : 0.30 * item.opacity)),
                        lineWidth: isHighlighted ? 2.6 : 1.5
                    )
                }

                ForEach(orbitItems) { item in
                    let node = item.node
                    let nx = cx + item.normX * (node.side == 0 ? leftSpanX : rightSpanX)
                    let ny = cy + item.normY * spanY
                    let sideDimmed = (node.side == 0) ? dimLeft : dimRight
                    fisheyeNodeBubbleView(
                        node: node,
                        nx: nx,
                        ny: ny,
                        scale: item.scale,
                        opacity: item.opacity,
                        nodeDiameter: nodeDiameter,
                        nodeGlyphSize: nodeGlyphSize,
                        nodePctSize: nodePctSize,
                        isFanOpen: sideDimmed
                    )
                }
                #else
                if let shortLayout {
                    ForEach(shortLayout.placed) { item in
                        let node = item.node
                        let nx = item.pos.x
                        let ny = item.pos.y
                        let sideDimmed = (node.side == 0) ? dimLeft : dimRight
                        let isHighlighted = !sideDimmed && activeInspectorNode?.id == node.id

                        Path { path in
                            path.move(to: CGPoint(x: cx, y: cy))
                            path.addQuadCurve(
                                to: CGPoint(x: nx, y: ny),
                                control: CGPoint(x: (cx + nx) * 0.5, y: cy)
                            )
                        }
                        .stroke(
                            node.tierColor.opacity(sideDimmed ? 0.05 : (isHighlighted ? 0.85 : 0.30 * item.opacity)),
                            lineWidth: isHighlighted ? 2.6 : 1.5
                        )
                    }

                    ForEach(shortLayout.placed) { item in
                        let sideDimmed = (item.node.side == 0) ? dimLeft : dimRight
                        fisheyeNodeBubbleView(
                            node: item.node,
                            nx: item.pos.x,
                            ny: item.pos.y,
                            scale: item.scale,
                            opacity: item.opacity,
                            nodeDiameter: nodeDiameter,
                            nodeGlyphSize: nodeGlyphSize,
                            nodePctSize: nodePctSize,
                            isFanOpen: sideDimmed
                        )
                    }
                } else {
                    ForEach(orbitItems) { item in
                        let node = item.node
                        let nx = cx + item.normX * (node.side == 0 ? leftSpanX : rightSpanX)
                        let ny = cy + item.normY * spanY
                        let sideDimmed = (node.side == 0) ? dimLeft : dimRight
                        let isHighlighted = !sideDimmed && activeInspectorNode?.id == node.id

                        Path { path in
                            path.move(to: CGPoint(x: cx, y: cy))
                            path.addQuadCurve(
                                to: CGPoint(x: nx, y: ny),
                                control: CGPoint(x: (cx + nx) * 0.5, y: cy)
                            )
                        }
                        .stroke(
                            node.tierColor.opacity(sideDimmed ? 0.05 : (isHighlighted ? 0.85 : 0.30 * item.opacity)),
                            lineWidth: isHighlighted ? 2.6 : 1.5
                        )
                    }

                    ForEach(orbitItems) { item in
                        let node = item.node
                        let nx = cx + item.normX * (node.side == 0 ? leftSpanX : rightSpanX)
                        let ny = cy + item.normY * spanY
                        let sideDimmed = (node.side == 0) ? dimLeft : dimRight
                        fisheyeNodeBubbleView(
                            node: node,
                            nx: nx,
                            ny: ny,
                            scale: item.scale,
                            opacity: item.opacity,
                            nodeDiameter: nodeDiameter,
                            nodeGlyphSize: nodeGlyphSize,
                            nodePctSize: nodePctSize,
                            isFanOpen: sideDimmed
                        )
                    }
                }
                #endif

                // Center Kanji glyph
                if let kanji = engine.activeKanji {
                    let hideCenterGloss = (engine.recallMode == .hideGloss && !peekCenterGloss)
                    Button {
                        if isAnyExpanded {
                            collapseOverflow()
                        } else {
                            engine.openKanjiDetail(codepoint: kanji.codepoint)
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text(kanji.glyph)
                                .font(.system(size: centerGlyphSize, weight: .heavy))
                                .foregroundStyle(.primary)
                            if hideCenterGloss {
                                Text("•••")
                                    .font(.system(size: max(9.5, centerDiameter * 0.095), weight: .bold))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(kanji.meanings.split(separator: ";").first.map(String.init) ?? "")
                                    .font(.system(size: max(9.5, centerDiameter * 0.095), weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, centerDiameter * 0.16)
                            }
                        }
                        .frame(width: centerDiameter, height: centerDiameter)
                        .background {
                            Circle()
                                .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.regularMaterial))
                                .overlay {
                                    Circle()
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: [
                                                    DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.48, highContrast: highContrast),
                                                    DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.12, highContrast: highContrast)
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: highContrast ? 2.4 : 2
                                        )
                                }
                        }
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.32 : 0.14), radius: 22, x: 0, y: 10)
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(
                        label: "Center kanji \(kanji.glyph)",
                        hint: isAnyExpanded ? "Close overflow explorer" : "Open kanji detail for \(kanji.glyph)"
                    )
                    .opacity(isBoundedSectorOpen ? 0.94 : 1.0)
                    .position(x: cx, y: cy)
                    .zIndex(15)
                }

                    // Subtle center dividing guide line
                    Path { p in
                        p.move(to: CGPoint(x: cx, y: guideTopY))
                        p.addLine(to: CGPoint(x: cx, y: max(guideTopY + 12, guideBottomY)))
                    }
                    .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
                    .foregroundStyle(Color.primary.opacity(0.14))
                }
                .frame(width: w, height: h)
                .offset(x: boundedBgOffsetX)

                // Faint directional hints (← PREFIX + CENTER and CENTER + SUFFIX →)
                if !isBoundedSectorOpen {
                    HStack {
                        Text("← PREFIX + CENTER")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.primary.opacity(isDockedSheetOpen && expandedOverflowSide != 0 ? 0.18 : 0.45))
                        Spacer()
                        Text("CENTER + SUFFIX →")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.primary.opacity(isDockedSheetOpen && expandedOverflowSide != 1 ? 0.18 : 0.45))
                    }
                    .padding(.horizontal, hintsHorizPad)
                    .padding(.top, hintsTopPad)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                }

                // Classic Overflow Fan-out bubbles (Option 4)
                if let fan = activeFan {
                    ForEach(fan.placed) { item in
                        let sub = item.node
                        let dockScale: CGFloat = {
                            guard let pt = overflowPointerPos else { return 0.94 }
                            let dist = hypot(item.pos.x - pt.x, item.pos.y - pt.y)
                            let radius: CGFloat = 76.0
                            if dist < radius {
                                let t = cos((dist / radius) * (.pi / 2.0))
                                return 1.0 + 0.46 * t * t
                            } else {
                                return 0.90
                            }
                        }()

                        let baseSize: CGFloat = engine.showFisheyePercentages ? 42.0 : 36.0
                        let diam = baseSize * dockScale
                        let isSelected = engine.selectedFisheyeNode?.id == sub.id
                        let isHov = engine.hoveredFisheyeNode?.id == sub.id
                        let active = isSelected || isHov

                        Button {
                            if isSelected {
                                engine.openFisheye(codepoint: sub.codepoint, recordHistory: true)
                            } else {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                    engine.selectedFisheyeNode = sub
                                }
                            }
                        } label: {
                            VStack(spacing: 0) {
                                Text(sub.glyph)
                                    .font(.system(size: 15.0 * dockScale, weight: active ? .bold : .semibold))
                                    .foregroundStyle(.primary)
                                if engine.showFisheyePercentages {
                                    Text(sub.shareText)
                                        .font(.system(size: max(10, 8.5 * dockScale), weight: .semibold, design: .monospaced))
                                        .foregroundStyle(sub.tierColor)
                                }
                            }
                            .frame(width: diam, height: diam)
                            .background {
                                Circle()
                                    .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                                    .overlay(Circle().fill(sub.tierColor.opacity(active ? 0.36 : 0.18)))
                                    .overlay(
                                        Circle().strokeBorder(
                                            active ? Color.primary : sub.tierColor.opacity(0.85),
                                            style: tierStrokeStyle(for: sub.commonalityTier, highlighted: active)
                                        )
                                    )
                            }
                            .shadow(color: active ? sub.tierColor.opacity(0.55) : Color.black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 8)
                        }
                        .buttonStyle(.plain)
                        .djAccessibleControl(
                            label: "\(sub.glyph), \(sub.tierLabel), \(sub.shareText)",
                            hint: isSelected ? "Re-center graph on \(sub.glyph)" : "Select \(sub.glyph) to inspect",
                            selected: isSelected
                        )
                        .frame(width: diam, height: diam)
                        .contentShape(Circle())
                        .position(item.pos)
                        .zIndex(25.0 + Double(dockScale * 10.0))
                        .transition(.scale(scale: 0.35).combined(with: .opacity))
                    }
                }

                // Option 1: Bounded Scrollable Sector + Opposite-Side Readout Pill
                if isBoundedSectorOpen, let activeSide = expandedOverflowSide {
                    let sectorNodes = (activeSide == 0) ? leftAllNodes : rightAllNodes
                    boundedSectorOverlay(
                        side: activeSide,
                        nodes: sectorNodes,
                        w: w,
                        h: h,
                        cx: cx,
                        centerDiameter: centerDiameter
                    )
                    .zIndex(34)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: activeSide == 0 ? .leading : .trailing).combined(with: .opacity))
                }

                // Option 2: Half-Screen Docked Sheet on Opposite Side
                if isDockedSheetOpen, let activeSide = expandedOverflowSide {
                    let sheetNodes = (activeSide == 0) ? leftAllNodes : rightAllNodes
                    let serverOverflow = (activeSide == 0) ? engine.leftOverflowCount : engine.rightOverflowCount
                    let totalAvailableEstimate = max(sheetNodes.count, (activeSide == 0 ? engine.fisheyeNodes.filter { $0.side == 0 }.count : engine.fisheyeNodes.filter { $0.side == 1 }.count) + serverOverflow)
                    #if os(macOS)
                    let topClearance: CGFloat = max(14, controlsHeight + 22)
                    let compactDrawer = false
                    #else
                    let topClearance: CGFloat = isShortLandscape ? 8 : max(14, controlsHeight + 22)
                    let compactDrawer = isShortLandscape
                    #endif
                    dockedOverflowSheet(
                        side: activeSide,
                        nodes: sheetNodes,
                        totalEstimate: totalAvailableEstimate,
                        w: w,
                        h: h,
                        topClearance: topClearance,
                        compact: compactDrawer
                    )
                    .zIndex(35)
                    .transition(reduceMotion ? .opacity : .move(edge: activeSide == 0 ? .trailing : .leading).combined(with: .opacity))
                }

                // Overflow Triggers or Orbit Paging Steppers
                if !isBoundedSectorOpen {
                    if behavior == .orbitPaging {
                        #if os(macOS)
                        if leftRegularPages > 1 {
                            orbitPagingControl(
                                side: 0,
                                page: activeLeftRegularPage,
                                totalPages: leftRegularPages,
                                totalNodes: leftAllNodes.count,
                                pageSize: regularPageSize,
                                anchor: leftAnchor,
                                canvasWidth: w,
                                compact: compactOverflowButton
                            )
                        }
                        if rightRegularPages > 1 {
                            orbitPagingControl(
                                side: 1,
                                page: activeRightRegularPage,
                                totalPages: rightRegularPages,
                                totalNodes: rightAllNodes.count,
                                pageSize: regularPageSize,
                                anchor: rightAnchor,
                                canvasWidth: w,
                                compact: compactOverflowButton
                            )
                        }
                        #else
                        let leftP = isShortLandscape ? activeLeftShortPage : activeLeftRegularPage
                        let leftTotalP = isShortLandscape ? leftShortPages : leftRegularPages
                        let leftPageSz = isShortLandscape ? shortCap : regularPageSize
                        let rightP = isShortLandscape ? activeRightShortPage : activeRightRegularPage
                        let rightTotalP = isShortLandscape ? rightShortPages : rightRegularPages
                        let rightPageSz = isShortLandscape ? shortCap : regularPageSize
                        if leftTotalP > 1 {
                            orbitPagingControl(
                                side: 0,
                                page: leftP,
                                totalPages: leftTotalP,
                                totalNodes: leftAllNodes.count,
                                pageSize: leftPageSz,
                                anchor: leftAnchor,
                                canvasWidth: w,
                                compact: compactOverflowButton
                            )
                        }
                        if rightTotalP > 1 {
                            orbitPagingControl(
                                side: 1,
                                page: rightP,
                                totalPages: rightTotalP,
                                totalNodes: rightAllNodes.count,
                                pageSize: rightPageSz,
                                anchor: rightAnchor,
                                canvasWidth: w,
                                compact: compactOverflowButton
                            )
                        }
                        #endif
                    } else {
                        #if os(macOS)
                        if engine.leftOverflowCount > 0 && !(isDockedSheetOpen && expandedOverflowSide != 0) {
                            overflowTriggerButton(
                                side: 0,
                                totalOverflow: engine.leftOverflowCount,
                                shownCount: (isFanOpen && expandedOverflowSide == 0) ? (activeFan?.placed.count ?? 0) : 0,
                                anchor: leftAnchor,
                                compact: compactOverflowButton
                            )
                        }

                        if engine.rightOverflowCount > 0 && !(isDockedSheetOpen && expandedOverflowSide != 1) {
                            overflowTriggerButton(
                                side: 1,
                                totalOverflow: engine.rightOverflowCount,
                                shownCount: (isFanOpen && expandedOverflowSide == 1) ? (activeFan?.placed.count ?? 0) : 0,
                                anchor: rightAnchor,
                                compact: compactOverflowButton
                            )
                        }
                        #else
                        if effectiveLeftOverflow > 0 && !(isDockedSheetOpen && expandedOverflowSide != 0) {
                            overflowTriggerButton(
                                side: 0,
                                totalOverflow: effectiveLeftOverflow,
                                shownCount: (isFanOpen && expandedOverflowSide == 0) ? (activeFan?.placed.count ?? 0) : 0,
                                anchor: leftAnchor,
                                compact: compactOverflowButton
                            )
                        }

                        if effectiveRightOverflow > 0 && !(isDockedSheetOpen && expandedOverflowSide != 1) {
                            overflowTriggerButton(
                                side: 1,
                                totalOverflow: effectiveRightOverflow,
                                shownCount: (isFanOpen && expandedOverflowSide == 1) ? (activeFan?.placed.count ?? 0) : 0,
                                anchor: rightAnchor,
                                compact: compactOverflowButton
                            )
                        }
                        #endif
                    }
                }

                // Overlaid controls and bottom inspector card / floating readout pill
                if !isBoundedSectorOpen {
                    VStack {
                        #if os(macOS)
                        landscapeControlsBar(w: w, aspectRatio: aspectRatio)
                        #else
                        if !isShortLandscape {
                            iPadLandscapeFilterControlsBar(w: w, aspectRatio: aspectRatio)
                        }
                        #endif

                        Spacer()

                        if !isDockedSheetOpen {
                            let bottomClearance: CGFloat = {
                                if w < 700 { return 14 }
                                if behavior == .orbitPaging && (leftRegularPages > 1 || rightRegularPages > 1) && w < 1140 {
                                    return 168
                                }
                                if (engine.leftOverflowCount > 0 || engine.rightOverflowCount > 0) && w < 920 {
                                    return 94
                                }
                                return 84
                            }()
                            #if os(macOS)
                            landscapeInspectorCard(compactInspector: w < 700, horizontalPadding: bottomClearance)
                            #else
                            if isShortLandscape {
                                shortLandscapeFloatingInspector()
                                    .animation(.spring(response: 0.24, dampingFraction: 0.82), value: activeInspectorNode?.id)
                            } else {
                                landscapeInspectorCard(compactInspector: w < 700, horizontalPadding: bottomClearance)
                            }
                            #endif
                        }
                    }
                    .zIndex(32)
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in
                        guard !isBoundedSectorOpen && !isDockedSheetOpen else { return }
                        guard let cp = engine.activeKanji?.codepoint else { return }
                        let loc = value.location

                        if let fan = activeFan, let activeSide = expandedOverflowSide {
                            let anchor = (activeSide == 0) ? leftAnchor : rightAnchor
                            let distFromAnchor = hypot(loc.x - anchor.x, loc.y - anchor.y)
                            let withinHemisphere = (activeSide == 0) ? (loc.x <= cx + 48.0) : (loc.x >= cx - 48.0)
                            if withinHemisphere && distFromAnchor <= fan.maxRadius + 72.0 {
                                overflowPointerPos = loc
                                let baseSize: CGFloat = engine.showFisheyePercentages ? 42.0 : 36.0
                                var bestSub: FisheyeNode?
                                var bestDist: CGFloat = .greatestFiniteMagnitude
                                for item in fan.placed {
                                    let d = hypot(item.pos.x - loc.x, item.pos.y - loc.y)
                                    let dockScale: CGFloat = d < 76.0 ? (1.0 + 0.46 * pow(cos((d / 76.0) * (.pi / 2.0)), 2)) : 0.90
                                    let hitR = max(34.0, (baseSize * dockScale) * 0.72)
                                    if d <= hitR && d < bestDist {
                                        bestDist = d
                                        bestSub = item.node
                                    }
                                }
                                if let sub = bestSub, engine.selectedFisheyeNode?.id != sub.id {
                                    engine.selectedFisheyeNode = sub
                                }
                                return
                            }
                        }

                        #if !os(macOS)
                        if isShortLandscape {
                            focusPoint = loc
                            let draggedLayout = computeShortLandscapeLayout(
                                w: w,
                                h: h,
                                cx: cx,
                                cy: cy,
                                centerDiameter: centerDiameter,
                                nodeDiameter: nodeDiameter,
                                focusPoint: loc,
                                leftNodesOverride: shortLeftOverride,
                                rightNodesOverride: shortRightOverride
                            )
                            var bestNode: FisheyeNode?
                            var bestDist: CGFloat = .greatestFiniteMagnitude
                            for item in draggedLayout.placed {
                                let d = hypot(loc.x - item.pos.x, loc.y - item.pos.y)
                                let hitRadius = max(36.0, (nodeDiameter * item.scale) * 0.80)
                                if d <= hitRadius && d < bestDist {
                                    bestDist = d
                                    bestNode = item.node
                                }
                            }
                            if let bestNode, engine.selectedFisheyeNode?.id != bestNode.id {
                                engine.selectedFisheyeNode = bestNode
                            }
                            return
                        }
                        #endif

                        let activeSpanX = (loc.x < cx) ? leftSpanX : rightSpanX
                        let fx = Float((loc.x - cx) / max(1.0, activeSpanX))
                        let fy = Float((loc.y - cy) / max(1.0, spanY))
                        focusPoint = loc
                        engine.solveFisheye(center: cp, hasFocus: true, focusX: fx, focusY: fy, aspectRatio: aspectRatio, animated: false)

                        var bestNode: FisheyeNode?
                        var bestDist: CGFloat = .greatestFiniteMagnitude
                        for item in orbitItems {
                            let itemSpanX = (item.node.side == 0) ? leftSpanX : rightSpanX
                            let bx = cx + item.normX * itemSpanX
                            let by = cy + item.normY * spanY
                            let d = hypot(loc.x - bx, loc.y - by)
                            let hitRadius = max(36.0, (nodeDiameter * item.scale) * 0.78)
                            if d <= hitRadius && d < bestDist {
                                bestDist = d
                                bestNode = item.node
                            }
                        }
                        if let bestNode, engine.selectedFisheyeNode?.id != bestNode.id {
                            engine.selectedFisheyeNode = bestNode
                        }
                    }
                    .onEnded { _ in
                        guard !isBoundedSectorOpen && !isDockedSheetOpen else { return }
                        guard let cp = engine.activeKanji?.codepoint else { return }
                        overflowPointerPos = nil
                        #if !os(macOS)
                        if isShortLandscape {
                            djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.82)) {
                                focusPoint = nil
                            }
                            return
                        }
                        #endif
                        focusPoint = nil
                        engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: aspectRatio, animated: true)
                    }
            )
            .onContinuousHover { phase in
                guard !isBoundedSectorOpen && !isDockedSheetOpen else { return }
                guard let cp = engine.activeKanji?.codepoint else { return }
                switch phase {
                case .active(let loc):
                    if behavior == .radialFan {
                        #if os(macOS)
                        let leftCount = engine.leftOverflowCount
                        let rightCount = engine.rightOverflowCount
                        #else
                        let leftCount = effectiveLeftOverflow
                        let rightCount = effectiveRightOverflow
                        #endif
                        let nearLeftTrigger = leftCount > 0 && hypot(loc.x - leftAnchor.x, loc.y - leftAnchor.y) <= 36.0
                        let nearRightTrigger = rightCount > 0 && hypot(loc.x - rightAnchor.x, loc.y - rightAnchor.y) <= 36.0

                        if nearLeftTrigger || nearRightTrigger {
                            let targetSide: UInt8 = nearLeftTrigger ? 0 : 1
                            if expandedOverflowSide != targetSide || overflowStage == 0 {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                    expandedOverflowSide = targetSide
                                    overflowStage = 1
                                    overflowPinnedByTap = false
                                }
                            }
                            overflowPointerPos = loc
                            hoveredOverflowPos = nil
                            if engine.hoveredFisheyeNode?.isOverflowPreview == true {
                                engine.hoveredFisheyeNode = nil
                            }
                            return
                        }

                        if let activeSide = expandedOverflowSide, overflowStage > 0 {
                            let anchor = (activeSide == 0) ? leftAnchor : rightAnchor
                            #if os(macOS)
                            let fan = computeOverflowFan(side: activeSide, stage: overflowStage, anchor: anchor)
                            #else
                            let extraItems = (activeSide == 0) ? extraLeftOverflowNodes : extraRightOverflowNodes
                            let fan = computeOverflowFan(side: activeSide, stage: overflowStage, anchor: anchor, extraItems: extraItems)
                            #endif
                            let distFromAnchor = hypot(loc.x - anchor.x, loc.y - anchor.y)
                            let withinHemisphere = (activeSide == 0) ? (loc.x <= cx + 48.0) : (loc.x >= cx - 48.0)

                            if withinHemisphere && distFromAnchor <= fan.maxRadius + 60.0 {
                                overflowPointerPos = loc
                                let baseSize: CGFloat = engine.showFisheyePercentages ? 42.0 : 36.0
                                var bestSub: FisheyeNode?
                                var bestPos: CGPoint?
                                var bestDist: CGFloat = .greatestFiniteMagnitude

                                for item in fan.placed {
                                    let d = hypot(item.pos.x - loc.x, item.pos.y - loc.y)
                                    let dockScale: CGFloat = d < 76.0 ? (1.0 + 0.46 * pow(cos((d / 76.0) * (.pi / 2.0)), 2)) : 0.90
                                    let hitR = (baseSize * dockScale) * 0.58
                                    if d <= hitR && d < bestDist {
                                        bestDist = d
                                        bestSub = item.node
                                        bestPos = item.pos
                                    }
                                }

                                hoveredOverflowPos = bestPos
                                if engine.hoveredFisheyeNode?.id != bestSub?.id {
                                    engine.hoveredFisheyeNode = bestSub
                                }
                                return
                            } else if !overflowPinnedByTap {
                                collapseOverflow()
                            }
                        }
                    }

                    #if !os(macOS)
                    if isShortLandscape {
                        let nearCenter = hypot(loc.x - cx, loc.y - cy) < (centerDiameter * 0.52)
                        if nearCenter {
                            engine.hoveredFisheyeNode = nil
                            focusPoint = nil
                        } else {
                            focusPoint = loc
                            let hoveredLayout = computeShortLandscapeLayout(
                                w: w,
                                h: h,
                                cx: cx,
                                cy: cy,
                                centerDiameter: centerDiameter,
                                nodeDiameter: nodeDiameter,
                                focusPoint: loc,
                                leftNodesOverride: shortLeftOverride,
                                rightNodesOverride: shortRightOverride
                            )
                            var bestNode: FisheyeNode?
                            var bestDist: CGFloat = .greatestFiniteMagnitude
                            for item in hoveredLayout.placed {
                                let d = hypot(loc.x - item.pos.x, loc.y - item.pos.y)
                                let hitRadius = (nodeDiameter * item.scale) * 0.62
                                if d <= hitRadius && d < bestDist {
                                    bestDist = d
                                    bestNode = item.node
                                }
                            }
                            if engine.hoveredFisheyeNode?.id != bestNode?.id {
                                engine.hoveredFisheyeNode = bestNode
                            }
                        }
                        return
                    }
                    #endif

                    let activeSpanX = (loc.x < cx) ? leftSpanX : rightSpanX
                    let fx = Float((loc.x - cx) / max(1.0, activeSpanX))
                    let fy = Float((loc.y - cy) / max(1.0, spanY))
                    let nearCenter = hypot(loc.x - cx, loc.y - cy) < (centerDiameter * 0.54)

                    if nearCenter {
                        engine.hoveredFisheyeNode = nil
                        if focusPoint != nil {
                            focusPoint = nil
                            engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: aspectRatio, animated: true)
                        }
                    } else {
                        let wasFocused = (focusPoint != nil)
                        focusPoint = loc
                        engine.solveFisheye(center: cp, hasFocus: true, focusX: fx, focusY: fy, aspectRatio: aspectRatio, animated: !wasFocused)

                        var bestNode: FisheyeNode?
                        var bestDist: CGFloat = .greatestFiniteMagnitude
                        for item in orbitItems {
                            let itemSpanX = (item.node.side == 0) ? leftSpanX : rightSpanX
                            let bx = cx + item.normX * itemSpanX
                            let by = cy + item.normY * spanY
                            let d = hypot(loc.x - bx, loc.y - by)
                            let isAlreadyHov = (engine.hoveredFisheyeNode?.id == item.node.id)
                            let hitRadius = (nodeDiameter * item.scale) * 0.62 + (isAlreadyHov ? 6.0 : 0.0)
                            if d <= hitRadius && d < bestDist {
                                bestDist = d
                                bestNode = item.node
                            }
                        }
                        if engine.hoveredFisheyeNode?.id != bestNode?.id {
                            engine.hoveredFisheyeNode = bestNode
                        }
                    }

                case .ended:
                    focusPoint = nil
                    engine.hoveredFisheyeNode = nil
                    if behavior == .radialFan && !overflowPinnedByTap {
                        collapseOverflow()
                    }
                    #if !os(macOS)
                    if isShortLandscape { return }
                    #endif
                    engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: aspectRatio, animated: true)
                }
            }
            .onChange(of: engine.activeKanji?.codepoint) { _, _ in
                focusPoint = nil
                peekCenterGloss = false
                leftOrbitPage = 0
                rightOrbitPage = 0
                collapseOverflow()
            }
            .onChange(of: engine.fisheyeMode) { _, _ in
                leftOrbitPage = 0
                rightOrbitPage = 0
                collapseOverflow()
            }
            .onChange(of: engine.fisheyeOverflowBehavior) { _, _ in
                leftOrbitPage = 0
                rightOrbitPage = 0
                collapseOverflow()
            }
            .onChange(of: engine.maxFisheyePerSide) { _, _ in
                leftOrbitPage = 0
                rightOrbitPage = 0
                collapseOverflow()
            }
            .onChange(of: engine.includeNames) { _, _ in
                leftOrbitPage = 0
                rightOrbitPage = 0
                collapseOverflow()
            }
            .onKeyPress(.escape) {
                if isAnyExpanded {
                    collapseOverflow()
                    return .handled
                }
                return .ignored
            }
            .onDisappear {
                #if os(macOS)
                if let monitor = sectorScrollMonitor {
                    NSEvent.removeMonitor(monitor)
                    sectorScrollMonitor = nil
                }
                #endif
                if engine.isFisheyeChromeHidden {
                    engine.isFisheyeChromeHidden = false
                }
            }
    }

    @ViewBuilder
    private func fisheyeNodeBubbleView(
        node: FisheyeNode,
        nx: CGFloat,
        ny: CGFloat,
        scale: CGFloat,
        opacity: Double,
        nodeDiameter: CGFloat,
        nodeGlyphSize: CGFloat,
        nodePctSize: CGFloat,
        isFanOpen: Bool
    ) -> some View {
        let isHighlighted = !isFanOpen && activeInspectorNode?.id == node.id

        Button {
            if engine.selectedFisheyeNode?.id == node.id {
                engine.openFisheye(codepoint: node.codepoint, recordHistory: true)
            } else {
                djWithAnimation(reduceMotion, .spring(response: 0.25, dampingFraction: 0.8)) {
                    engine.selectedFisheyeNode = node
                }
            }
        } label: {
            VStack(spacing: 1) {
                Text(node.glyph)
                    .font(.system(size: nodeGlyphSize, weight: .bold))
                    .foregroundStyle(.primary)

                if engine.showFisheyePercentages {
                    Text(node.shareText)
                        .font(.system(size: nodePctSize, weight: .bold, design: .rounded))
                        .foregroundStyle(node.tierColor)
                        .lineLimit(1)
                }
            }
            .frame(width: nodeDiameter, height: nodeDiameter)
            .background {
                Circle()
                    .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                    .overlay(
                        Circle()
                            .fill(isHighlighted ? node.tierColor.opacity(0.24) : Color.clear)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                node.tierColor.opacity(isHighlighted ? 1.0 : 0.72),
                                style: tierStrokeStyle(for: node.commonalityTier, highlighted: isHighlighted)
                            )
                    )
            }
            .shadow(color: node.tierColor.opacity(isHighlighted ? 0.45 : 0.16), radius: isHighlighted ? 14 : 8)
        }
        .buttonStyle(.plain)
        .djAccessibleControl(
            label: "\(node.glyph), \(node.tierLabel), \(node.shareText)",
            hint: engine.selectedFisheyeNode?.id == node.id ? "Re-center graph on \(node.glyph)" : "Select \(node.glyph) to inspect",
            value: node.compoundWord.isEmpty ? nil : node.compoundWord,
            selected: engine.selectedFisheyeNode?.id == node.id
        )
        .scaleEffect(scale * (isHighlighted ? 1.12 : 1.0))
        .opacity(isFanOpen ? 0.12 : opacity)
        .allowsHitTesting(!isFanOpen)
        .position(x: nx, y: ny)
    }

    #if !os(macOS)
    private func computeShortLandscapeLayout(
        w: CGFloat,
        h: CGFloat,
        cx: CGFloat,
        cy: CGFloat,
        centerDiameter: CGFloat,
        nodeDiameter: CGFloat,
        focusPoint: CGPoint?,
        leftNodesOverride: [FisheyeNode]? = nil,
        rightNodesOverride: [FisheyeNode]? = nil
    ) -> ShortLandscapeLayoutResult {
        let shortCap = (6...8).contains(engine.maxFisheyePerSide) ? engine.maxFisheyePerSide : 7
        let allLeft = engine.fisheyeNodes.filter { $0.side == 0 }
        let allRight = engine.fisheyeNodes.filter { $0.side == 1 }

        let leftVisible = leftNodesOverride ?? Array(allLeft.prefix(shortCap))
        let rightVisible = rightNodesOverride ?? Array(allRight.prefix(shortCap))
        let leftTrimmed = leftNodesOverride == nil ? Array(allLeft.dropFirst(leftVisible.count)) : []
        let rightTrimmed = rightNodesOverride == nil ? Array(allRight.dropFirst(rightVisible.count)) : []

        let nodeBaseRadius = nodeDiameter * 0.5
        // Anisotropic elliptical radii: stretch horizontally (1.85x - 2.15x Ry) while
        // keeping vertical fan strictly inside ±52° (out of ±55° pinch zones above/below center).
        let topHintClearY: CGFloat = 24.0 + nodeBaseRadius * 1.12
        let bottomClearY: CGFloat = h - (20.0 + nodeBaseRadius * 1.12)
        let maxVertDisp = max(62.0, min(cy - topHintClearY, bottomClearY - cy))
        let outerMaxAngleDeg: CGFloat = 52.0
        let sinOuter = sin(outerMaxAngleDeg * .pi / 180.0)
        let ryOuter = min(h * 0.44, maxVertDisp / max(0.5, sinOuter))

        let maxHorizExtentLeft = max(centerDiameter * 0.8 + 48.0, cx - (nodeBaseRadius * 1.12 + 20.0))
        let maxHorizExtentRight = max(centerDiameter * 0.8 + 48.0, w - cx - (nodeBaseRadius * 1.12 + 20.0))
        let desiredRx = min(ryOuter * 2.15, max(ryOuter * 1.85, ryOuter * 1.98))

        let minCenterClear = centerDiameter * 0.5 + nodeBaseRadius + 24.0
        let ryInner = max(46.0, ryOuter * 0.62)

        func baseScale(for tier: UInt8) -> CGFloat {
            switch tier {
            case 0: return 1.07
            case 1: return 1.00
            case 2: return 0.94
            default: return 0.90
            }
        }

        func placeSide(_ sideNodes: [FisheyeNode], side: UInt8) -> [ShortLandscapePlacedNode] {
            let count = sideNodes.count
            guard count > 0 else { return [] }
            let dirX: CGFloat = (side == 0) ? -1.0 : 1.0
            let rxOuter = min(side == 0 ? maxHorizExtentLeft : maxHorizExtentRight, desiredRx)
            let rxInner = max(minCenterClear, rxOuter * 0.53)

            // Split 7/8 nodes into 3+4 (at 7) or 4+4 (at 8) or 3+3 (at 6)
            let innerCount: Int
            let outerCount: Int
            if count <= 4 {
                innerCount = 0
                outerCount = count
            } else {
                innerCount = (count <= 7) ? 3 : 4
                outerCount = count - innerCount
            }

            struct WorkingNode {
                let node: FisheyeNode
                var pos: CGPoint
                var scale: CGFloat
                var opacity: Double
            }

            var working: [WorkingNode] = []
            working.reserveCapacity(count)

            let innerSpanDeg: CGFloat = (innerCount >= 4) ? 48.0 : 42.0
            let innerRy = (innerCount >= 4) ? max(ryInner, ryOuter * 0.70) : ryInner

            for idx in 0..<count {
                let node = sideNodes[idx]
                let isInner = (innerCount > 0 && idx < innerCount)
                let ringIdx = isInner ? idx : (idx - innerCount)
                let ringCount = isInner ? innerCount : outerCount

                let t: CGFloat = ringCount <= 1 ? 0.5 : CGFloat(ringIdx) / CGFloat(ringCount - 1)
                let spanDeg: CGFloat = isInner ? innerSpanDeg : (count <= 4 ? 46.0 : outerMaxAngleDeg)
                let theta = ((t - 0.5) * 2.0 * spanDeg) * (.pi / 180.0)

                let rx: CGFloat = isInner ? rxInner : (count <= 4 ? rxOuter * 0.74 : rxOuter)
                let ry: CGFloat = isInner ? innerRy : (count <= 4 ? ryOuter * 0.78 : ryOuter)

                var px = cx + dirX * cos(theta) * rx
                var py = cy + sin(theta) * ry

                var nodeScale = baseScale(for: node.commonalityTier)
                var nodeOpacity = Double(node.opacity)

                if let pt = focusPoint {
                    let dx = px - pt.x
                    let dy = py - pt.y
                    let dist = hypot(dx, dy)
                    let lensRadius: CGFloat = 128.0
                    if dist < lensRadius {
                        let u = dist / lensRadius
                        let falloff = cos(u * (.pi * 0.5))
                        let dock = falloff * falloff
                        nodeScale = min(1.42, nodeScale * (1.0 + 0.36 * dock))
                        let push = 14.0 * sin(u * .pi) * falloff
                        if dist > 0.5 {
                            px += (dx / dist) * push
                            py += (dy / dist) * push
                        }
                        nodeOpacity = 1.0
                    } else {
                        let farT = min(1.0, (dist - lensRadius) / 170.0)
                        nodeScale *= (1.0 - 0.12 * farT)
                        nodeOpacity = max(0.55, nodeOpacity * (1.0 - 0.25 * farT))
                    }
                }

                working.append(WorkingNode(node: node, pos: CGPoint(x: px, y: py), scale: nodeScale, opacity: nodeOpacity))
            }

            let minEdgeX: CGFloat = 18.0 + nodeBaseRadius * 1.15
            let maxEdgeX: CGFloat = w - minEdgeX
            let minEdgeY: CGFloat = 22.0 + nodeBaseRadius * 1.15
            let maxEdgeY: CGFloat = h - (14.0 + nodeBaseRadius * 1.15)
            let centerMinDist = centerDiameter * 0.5 + nodeBaseRadius * 1.10 + 10.0

            for _ in 0..<5 {
                if working.count > 1 {
                    for i in 0..<(working.count - 1) {
                        for j in (i + 1)..<working.count {
                            let dx = working[j].pos.x - working[i].pos.x
                            let dy = working[j].pos.y - working[i].pos.y
                            let dist = hypot(dx, dy)
                            let req = nodeBaseRadius * (working[i].scale + working[j].scale) + 8.0
                            if dist < req {
                                let nx: CGFloat
                                let ny: CGFloat
                                if dist > 0.5 {
                                    nx = dx / dist
                                    ny = dy / dist
                                } else {
                                    nx = 0
                                    ny = (i % 2 == 0) ? -1.0 : 1.0
                                }
                                let push = (req - dist) * 0.52
                                working[i].pos.x -= nx * push
                                working[i].pos.y -= ny * push
                                working[j].pos.x += nx * push
                                working[j].pos.y += ny * push
                            }
                        }
                    }
                }

                for i in 0..<working.count {
                    let cdx = working[i].pos.x - cx
                    let cdy = working[i].pos.y - cy
                    let cdist = hypot(cdx, cdy)
                    if cdist < centerMinDist {
                        if cdist > 0.5 {
                            working[i].pos.x = cx + (cdx / cdist) * centerMinDist
                            working[i].pos.y = cy + (cdy / cdist) * centerMinDist
                        } else {
                            working[i].pos.x = cx + dirX * centerMinDist
                        }
                    }

                    if side == 0 {
                        working[i].pos.x = min(working[i].pos.x, cx - centerDiameter * 0.45 - nodeBaseRadius)
                    } else {
                        working[i].pos.x = max(working[i].pos.x, cx + centerDiameter * 0.45 + nodeBaseRadius)
                    }
                    working[i].pos.x = min(maxEdgeX, max(minEdgeX, working[i].pos.x))
                    working[i].pos.y = min(maxEdgeY, max(minEdgeY, working[i].pos.y))
                }
            }

            return working.map {
                ShortLandscapePlacedNode(node: $0.node, pos: $0.pos, scale: $0.scale, opacity: $0.opacity)
            }
        }

        let placed = placeSide(leftVisible, side: 0) + placeSide(rightVisible, side: 1)
        return ShortLandscapeLayoutResult(
            placed: placed,
            leftOverflowNodes: leftTrimmed,
            rightOverflowNodes: rightTrimmed
        )
    }
    #endif

    @ViewBuilder
    private func landscapeControlsBar(w: CGFloat, aspectRatio: Float) -> some View {
        DJGlassContainer(spacing: 10) {
            WrappingHStack(alignment: .center, horizontalSpacing: 12, verticalSpacing: 8) {
                let modePicker = Picker("Graph Mode", selection: $engine.fisheyeMode) {
                    Text("Compounds").tag(DJ_EDGE_COMPOUNDS)
                    Text("Yojijukugo").tag(DJ_EDGE_YOJIJUKUGO)
                    Text("Components").tag(DJ_EDGE_COMPONENTS)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .onChange(of: engine.fisheyeMode) { _, _ in
                    collapseOverflow()
                    if let cp = engine.activeKanji?.codepoint {
                        engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: aspectRatio)
                    }
                }

                if w < 1100 {
                    modePicker.labelsHidden().accessibilityLabel("Graph Mode")
                } else {
                    modePicker
                }

                Menu {
                    ForEach([6, 10, 12, 16, 24], id: \.self) { count in
                        Button("Show Top \(count) per side") {
                            collapseOverflow()
                            engine.maxFisheyePerSide = count
                            if let cp = engine.activeKanji?.codepoint {
                                engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: aspectRatio)
                            }
                        }
                    }
                } label: {
                    Label("Top \(engine.maxFisheyePerSide)/side", systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .djGlassCapsule(interactive: true)
                }
                .djBorderlessMenu()
                .fixedSize()
                .help("Top-N per side — how many neighbor kanji to show on each side of the center kanji. More = fuller graph; fewer = calmer view.")

                Menu {
                    ForEach(FisheyeOverflowBehavior.allCases) { behavior in
                        Button {
                            engine.fisheyeOverflowBehavior = behavior
                        } label: {
                            if engine.fisheyeOverflowBehavior == behavior {
                                Label(behavior.label, systemImage: "checkmark")
                            } else {
                                Label(behavior.label, systemImage: behavior.symbolName)
                            }
                        }
                    }
                } label: {
                    Label(engine.fisheyeOverflowBehavior.shortLabel, systemImage: engine.fisheyeOverflowBehavior.symbolName)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .djGlassCapsule(interactive: true)
                }
                .djBorderlessMenu()
                .fixedSize()
                .help("Overflow behavior — choose how '+ more' kanji are explored: \(engine.fisheyeOverflowBehavior.description)")

                Button {
                    engine.showFisheyePercentages.toggle()
                } label: {
                    Label("% Share", systemImage: engine.showFisheyePercentages ? "percent" : "circle")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .djGlassCapsule(
                            interactive: true,
                            tint: engine.showFisheyePercentages ? Color.accentColor : nil
                        )
                }
                .buttonStyle(.plain)
                .fixedSize()
                .djAccessibleControl(
                    label: "Show Percentage Share",
                    value: engine.showFisheyePercentages ? "On" : "Off",
                    selected: engine.showFisheyePercentages
                )
                .help("Toggle % Share — show each node's share of the center kanji's compound frequency in addition to its commonality tier color.")

                if let kanji = engine.activeKanji {
                    BookmarkDeckControl(
                        engine: engine,
                        studyStore: engine.studyStore,
                        item: engine.studyItem(for: kanji),
                        compact: true
                    )
                }

                HStack(spacing: 12) {
                    legendDot(color: Color(red: 0.22, green: 0.74, blue: 0.97), label: "Core",
                              help: "Core kanji — overall frequency rank ≤ 2,500. Solid thick ring.")
                    legendDot(color: Color(red: 0.20, green: 0.83, blue: 0.60), label: "Jōyō",
                              help: "Jōyō kanji — overall frequency rank ≤ 12,000. Solid ring.")
                    legendDot(color: Color(red: 0.98, green: 0.75, blue: 0.14), label: "Literary",
                              help: "Literary kanji — overall frequency rank > 12,000. Dashed ring.")
                    legendDot(color: Color(red: 0.65, green: 0.55, blue: 0.98), label: "Kyūjitai",
                              help: "Kyūjitai / non-Jōyō — ungraded legacy characters. Dotted ring.")
                }
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(height: 26)
                .djGlassCapsule()
                .fixedSize()
            }
        }
        .frame(maxWidth: max(1, w - 32))
        .background(
            GeometryReader { barGeo in
                Color.clear
                    .onAppear { controlsHeight = barGeo.size.height }
                    .onChange(of: barGeo.size.height) { _, newH in controlsHeight = newH }
            }
        )
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    @ViewBuilder
    private func landscapeInspectorCard(compactInspector: Bool, horizontalPadding: CGFloat = 84) -> some View {
        HStack(alignment: .bottom, spacing: 14) {
            Spacer(minLength: 0)

            if let active = activeInspectorNode {
                let speakTarget = active.compoundKana.isEmpty ? active.glyph : active.compoundKana
                let infoText = VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(active.compoundWord.isEmpty ? active.glyph : active.compoundWord)
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        if !active.compoundKana.isEmpty && engine.recallMode != .hideKana {
                            Text("(\(active.compoundKana))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Text("\(active.tierLabel) • \(active.shareText)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(active.tierColor.opacity(0.22)))
                            .foregroundStyle(active.tierColor)
                            .fixedSize()
                    }
                    if engine.recallMode != .hideGloss {
                        Text(active.compoundGloss.isEmpty ? "Tap to inspect kanji or word entry" : active.compoundGloss)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(compactInspector ? 2 : 1)
                    }
                }

                let actionButtons = HStack(spacing: 8) {
                    SpeakerButton(text: speakTarget, variant: .compact, extraHelp: "Hear compound reading aloud")
                        .fixedSize()

                    if active.topEntryId > 0 {
                        Button {
                            engine.openWordEntry(entryId: active.topEntryId)
                        } label: {
                            Label("Word", systemImage: "book.fill")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.accentColor))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }

                    Button {
                        engine.openKanjiDetail(codepoint: active.codepoint)
                    } label: {
                        Label("Kanji", systemImage: "character.book.closed")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color.primary.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()

                    Button {
                        engine.openFisheye(codepoint: active.codepoint)
                    } label: {
                        Label("Re-Center", systemImage: "scope")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color.primary.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }

                GlassCard(cornerRadius: 18) {
                    if compactInspector {
                        VStack(alignment: .leading, spacing: 10) {
                            infoText
                            actionButtons
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                    } else {
                        HStack(spacing: 12) {
                            infoText
                            actionButtons
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                HStack(spacing: 10) {
                    #if os(macOS)
                    Text("Hover or drag to focus · Tap node to inspect · Tap again to re-center")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    #else
                    Text("Drag to scrub & focus · Tap node to inspect · Tap again to re-center")
                        .font(compactInspector ? .caption : .subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    #endif
                    if engine.recallMode == .hideGloss {
                        Button(peekCenterGloss ? "Hide Center" : "Peek Center") {
                            peekCenterGloss.toggle()
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    }
                }
                .padding(.horizontal, compactInspector ? 12 : 16)
                .padding(.vertical, compactInspector ? 8 : 10)
                .djGlassCapsule()
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.bottom, 16)
    }

    #if !os(macOS)
    @ViewBuilder
    private func shortLandscapeFloatingInspector() -> some View {
        if let active = activeInspectorNode {
            let speakTarget = active.compoundKana.isEmpty ? active.glyph : active.compoundKana
            HStack {
                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    Text(active.compoundWord.isEmpty ? active.glyph : active.compoundWord)
                        .font(.callout.weight(.bold))
                        .lineLimit(1)
                        .fixedSize()

                    if !active.compoundKana.isEmpty && engine.recallMode != .hideKana {
                        Text("【\(active.compoundKana)】")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if engine.recallMode != .hideGloss {
                        Text(active.compoundGloss.isEmpty ? "Tap to inspect" : active.compoundGloss)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Text("\(active.tierLabel) · \(active.shareText)")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(active.tierColor.opacity(0.20)))
                        .foregroundStyle(active.tierColor)
                        .fixedSize()

                    Divider()
                        .frame(height: 15)
                        .opacity(0.22)

                    SpeakerButton(text: speakTarget, variant: .compact, extraHelp: "Hear compound reading aloud")
                        .fixedSize()

                    if active.topEntryId > 0 {
                        Button {
                            engine.openWordEntry(entryId: active.topEntryId)
                        } label: {
                            Label("Word", systemImage: "book.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.accentColor))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }

                    Button {
                        engine.openKanjiDetail(codepoint: active.codepoint)
                    } label: {
                        Image(systemName: "character.book.closed")
                            .font(.caption.weight(.semibold))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.primary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(label: "Kanji Detail", hint: "Open kanji details for \(active.glyph)")

                    Button {
                        engine.openFisheye(codepoint: active.codepoint)
                    } label: {
                        Image(systemName: "scope")
                            .font(.caption.weight(.semibold))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.primary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(label: "Re-Center", hint: "Re-center graph on \(active.glyph)")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .djGlassCapsule()
                .transition(.move(edge: .bottom).combined(with: .opacity))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 68)
            .padding(.bottom, 6)
        } else if engine.recallMode == .hideGloss {
            Button(peekCenterGloss ? "Hide Center" : "Peek Center") {
                peekCenterGloss.toggle()
            }
            .font(.caption2.weight(.semibold))
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .djGlassCapsule()
            .padding(.bottom, 6)
        }
    }
    #endif

    // MARK: - Portrait Dual-Layout Mode (Top/Bottom Hemispheres & Curved Dual Arcs)

    private func setFisheyeMaxPerSide(_ count: Int, aspectRatio: Float) {
        collapseOverflow()
        portraitScrubSide = nil
        portraitScrubSigned = nil
        trackpadStartSigned = nil
        leftOrbitPage = 0
        rightOrbitPage = 0
        engine.maxFisheyePerSide = count
        if let cp = engine.activeKanji?.codepoint {
            engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: aspectRatio)
        }
    }

    @ViewBuilder
    private func portraitFisheyeBody(w: CGFloat, h: CGFloat) -> some View {
        let isPadPortrait = w >= 600
        let highContrast = (contrast == .increased)
        let aspectRatio = Float(max(0.45, w / max(1.0, h)))

        let behavior = engine.fisheyeOverflowBehavior
        let layoutMode = engine.fisheyePortraitLayout
        let isOverlayExpanded = (expandedOverflowSide != nil && overflowStage > 0)
        let isFanOpen = isOverlayExpanded && behavior == .radialFan
        let isBoundedSectorOpen = isOverlayExpanded && behavior == .boundedSector
        let isDockedSheetOpen = isOverlayExpanded && behavior == .dockedSheet
        let isAnyExpanded = isFanOpen || isBoundedSectorOpen || isDockedSheetOpen

        let leftAllNodes = allSideNodes(side: 0)
        let rightAllNodes = allSideNodes(side: 1)
        let pageSize = max(1, engine.maxFisheyePerSide)
        let leftPages = max(1, Int(ceil(Double(leftAllNodes.count) / Double(pageSize))))
        let rightPages = max(1, Int(ceil(Double(rightAllNodes.count) / Double(pageSize))))
        let activeLeftPage = min(max(0, leftOrbitPage), leftPages - 1)
        let activeRightPage = min(max(0, rightOrbitPage), rightPages - 1)

        let leftOverride: [FisheyeNode]? = (behavior == .orbitPaging)
            ? Array(leftAllNodes.dropFirst(activeLeftPage * pageSize).prefix(pageSize))
            : nil
        let rightOverride: [FisheyeNode]? = (behavior == .orbitPaging)
            ? Array(rightAllNodes.dropFirst(activeRightPage * pageSize).prefix(pageSize))
            : nil

        let inspectorBottomPad: CGFloat = isPadPortrait ? 14 : 8
        let inspectorReservedHeight: CGFloat = isDockedSheetOpen ? 16 : (isPadPortrait ? 124 : 114)
        let topSafeY = portraitControlsHeight + (isPadPortrait ? 38 : 34)
        let bottomSafeY = max(topSafeY + 200, h - inspectorReservedHeight - inspectorBottomPad - (isPadPortrait ? 12 : 8))
        let canvasH = max(200, bottomSafeY - topSafeY)

        let maxVisibleCount = max((leftOverride ?? Array(leftAllNodes.prefix(pageSize))).count,
                                  (rightOverride ?? Array(rightAllNodes.prefix(pageSize))).count)
        let centerDiameter: CGFloat = isPadPortrait ? 122 : (maxVisibleCount >= 16 ? 86 : 96)
        let centerGlyphSize: CGFloat = centerDiameter * 0.43

        let dockedShiftX: CGFloat = {
            guard isDockedSheetOpen, layoutMode == .curvedArcs, let activeSide = expandedOverflowSide else { return 0 }
            let isNarrowPortrait = (h > w && w < 520)
            let sheetW = isNarrowPortrait ? min(300, max(226, w * 0.58)) : min(460, max(230, w * 0.48))
            let baseCx = w * 0.5
            if activeSide == 0 {
                let openMaxX = max(8 + centerDiameter, w - 8 - sheetW)
                let openMidX = (8 + openMaxX) * 0.5
                let targetX = max(centerDiameter * 0.5 + 10, min(baseCx, openMidX))
                return targetX - baseCx
            } else {
                let openMinX = min(w - 8 - centerDiameter, 8 + sheetW)
                let openMidX = (openMinX + (w - 8)) * 0.5
                let targetX = min(w - centerDiameter * 0.5 - 10, max(baseCx, openMidX))
                return targetX - baseCx
            }
        }()
        let dockedShiftY: CGFloat = {
            guard isDockedSheetOpen, layoutMode == .hemispheres, let activeSide = expandedOverflowSide else { return 0 }
            let topClearance: CGFloat = portraitControlsHeight + (isPadPortrait ? 18 : 12)
            let sheetH: CGFloat = max(240, (h - topClearance) * 0.56)
            let baseCy = topSafeY + canvasH * 0.50
            if activeSide == 0 {
                let sheetTop = h - 8 - sheetH
                let openMidY = (topSafeY + sheetTop) * 0.5
                let targetY = max(topSafeY + centerDiameter * 0.5 + 6, min(sheetTop - centerDiameter * 0.5 - 10, openMidY))
                return targetY - baseCy
            } else {
                let sheetBottom = topClearance + sheetH
                let openMidY = (sheetBottom + bottomSafeY) * 0.5
                let targetY = min(bottomSafeY - centerDiameter * 0.5 - 6, max(sheetBottom + centerDiameter * 0.5 + 10, openMidY))
                return targetY - baseCy
            }
        }()

        let cx = w * 0.5 + dockedShiftX
        let cy = topSafeY + canvasH * 0.50 + dockedShiftY

        let leftLayout = computePortraitArcLayout(
            side: 0,
            layoutMode: layoutMode,
            w: w,
            topSafeY: topSafeY,
            bottomSafeY: bottomSafeY,
            cx: cx,
            cy: cy,
            centerDiameter: centerDiameter,
            isPadPortrait: isPadPortrait,
            focusPoint: portraitFocusPoint,
            nodesOverride: leftOverride
        )
        let rightLayout = computePortraitArcLayout(
            side: 1,
            layoutMode: layoutMode,
            w: w,
            topSafeY: topSafeY,
            bottomSafeY: bottomSafeY,
            cx: cx,
            cy: cy,
            centerDiameter: centerDiameter,
            isPadPortrait: isPadPortrait,
            focusPoint: portraitFocusPoint,
            nodesOverride: rightOverride
        )

        let headerHintY = portraitControlsHeight + (isPadPortrait ? 28 : 24)
        let leftAnchor: CGPoint = {
            if layoutMode == .hemispheres {
                return CGPoint(x: w - (isPadPortrait ? 42 : 30), y: headerHintY + (isPadPortrait ? 6 : 4))
            } else {
                return CGPoint(x: isPadPortrait ? 42 : 30, y: bottomSafeY - (isPadPortrait ? 18 : 16))
            }
        }()
        let rightAnchor: CGPoint = CGPoint(
            x: w - (isPadPortrait ? 42 : 30),
            y: bottomSafeY - (isPadPortrait ? 18 : 16)
        )

        let dimLeft = isFanOpen || isBoundedSectorOpen || (isDockedSheetOpen && expandedOverflowSide != 0)
        let dimRight = isFanOpen || isBoundedSectorOpen || (isDockedSheetOpen && expandedOverflowSide != 1)
        let boundedBgOffset: CGSize = {
            guard isBoundedSectorOpen, let activeSide = expandedOverflowSide else { return .zero }
            if layoutMode == .hemispheres {
                let sectorH = max(240, min(h * 0.64, h - 156))
                if activeSide == 0 {
                    let apexY = 8 + sectorH
                    let readoutTop = h - 114
                    let targetY = min(readoutTop - centerDiameter * 0.5 - 8, max(apexY + centerDiameter * 0.5 + 8, (apexY + readoutTop) * 0.5))
                    return CGSize(width: 0, height: targetY - cy)
                } else {
                    let readoutBottom: CGFloat = 114
                    let apexY = h - 8 - sectorH
                    let targetY = max(readoutBottom + centerDiameter * 0.5 + 8, min(apexY - centerDiameter * 0.5 - 8, (readoutBottom + apexY) * 0.5))
                    return CGSize(width: 0, height: targetY - cy)
                }
            } else {
                let isNarrowPortrait = (h > w && w < 520)
                let sectorW: CGFloat = isNarrowPortrait
                    ? max(210, w * 0.58)
                    : max(170, w * 0.5 - centerDiameter * 0.54 - 8)
                let sectorCenterY: CGFloat = isNarrowPortrait ? (8 + max(220, h - 142) * 0.5) : cy
                let shiftY: CGFloat = isNarrowPortrait ? -min(36, max(-24, cy - sectorCenterY)) : 0
                if isNarrowPortrait {
                    if activeSide == 0 {
                        let openMidX = (8 + sectorW + (w - 8)) * 0.5
                        let targetX = min(w - centerDiameter * 0.5 - 12, max(cx, openMidX))
                        return CGSize(width: targetX - cx, height: shiftY)
                    } else {
                        let sectorMinX = max(8, w - 8 - sectorW)
                        let openMidX = (8 + sectorMinX) * 0.5
                        let targetX = max(centerDiameter * 0.5 + 12, min(cx, openMidX))
                        return CGSize(width: targetX - cx, height: shiftY)
                    }
                } else {
                    let shiftX = (activeSide == 0 ? 1 : -1) * (centerDiameter * 0.28 + 18)
                    return CGSize(width: shiftX, height: 0)
                }
            }
        }()

        let activeFan: OverflowFanLayout? = {
            guard isFanOpen, let side = expandedOverflowSide else { return nil }
            let anchor = (side == 0) ? leftAnchor : rightAnchor
            let shownCount = (side == 0) ? leftLayout.visibleNodes.count : rightLayout.visibleNodes.count
            let allSide = (side == 0) ? leftAllNodes : rightAllNodes
            let extraItems = Array(allSide.dropFirst(shownCount))
            // Use `extraItems` which already includes both engine trimmed + preview items if any, deduplicated
            let fanItems = extraItems.isEmpty ? [] : extraItems
            if layoutMode == .hemispheres && side == 0 {
                return computeOverflowFan(
                    side: side,
                    stage: overflowStage,
                    anchor: anchor,
                    extraItems: fanItems.filter { !$0.isOverflowPreview },
                    fanDownward: true,
                    inwardDirX: -1.0
                )
            }
            return computeOverflowFan(
                side: side,
                stage: overflowStage,
                anchor: anchor,
                extraItems: fanItems.filter { !$0.isOverflowPreview }
            )
        }()

        let maxRailCountForActiveSide = max(
            1,
            (portraitScrubSide == 0 ? leftLayout.visibleNodes.count :
                (portraitScrubSide == 1 ? rightLayout.visibleNodes.count :
                    max(leftLayout.visibleNodes.count, rightLayout.visibleNodes.count)))
        )

        ZStack {
            // Interactive canvas + concentric arc region
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isAnyExpanded {
                            collapseOverflow()
                        } else if engine.selectedFisheyeNode != nil {
                            djWithAnimation(reduceMotion, .easeOut(duration: 0.18)) {
                                engine.selectedFisheyeNode = nil
                            }
                        }
                    }

                if let pt = portraitFocusPoint, !isAnyExpanded, !reduceMotion {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.accentColor.opacity(0.14), Color.accentColor.opacity(0.0)],
                                center: .center,
                                startRadius: 6,
                                endRadius: 80
                            )
                        )
                        .frame(width: 160, height: 160)
                        .position(pt)
                        .allowsHitTesting(false)
                }

                // Slide background constellation & root kanji clear of bounded selector
                ZStack {
                    // Subtle center dividing dashed guide line
                Path { p in
                    let gap = centerDiameter * 0.5 + 10
                    if layoutMode == .hemispheres {
                        let leftEnd = max(18, cx - gap)
                        if leftEnd > 18 {
                            p.move(to: CGPoint(x: 18, y: cy))
                            p.addLine(to: CGPoint(x: leftEnd, y: cy))
                        }
                        let rightStart = min(w - 18, cx + gap)
                        if w - 18 > rightStart {
                            p.move(to: CGPoint(x: rightStart, y: cy))
                            p.addLine(to: CGPoint(x: w - 18, y: cy))
                        }
                    } else {
                        let topEnd = max(topSafeY - 6, cy - gap)
                        if topEnd > topSafeY - 6 {
                            p.move(to: CGPoint(x: cx, y: topSafeY - 6))
                            p.addLine(to: CGPoint(x: cx, y: topEnd))
                        }
                        let botStart = min(bottomSafeY + 4, cy + gap)
                        if bottomSafeY + 4 > botStart {
                            p.move(to: CGPoint(x: cx, y: botStart))
                            p.addLine(to: CGPoint(x: cx, y: bottomSafeY + 4))
                        }
                    }
                }
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 6]))
                .foregroundStyle(Color.primary.opacity(0.14))
                .allowsHitTesting(false)

                // Subtle orbital arc guide tracks for Curved Dual Arcs
                if layoutMode == .curvedArcs {
                    ForEach([UInt8(0), UInt8(1)], id: \.self) { guideSide in
                        let sideLayout = (guideSide == 0) ? leftLayout : rightLayout
                        let gCount = sideLayout.placed.count
                        if gCount > 0 && gCount <= 9 {
                            let dirX: CGFloat = (guideSide == 0) ? -1.0 : 1.0
                            let availEdge = (guideSide == 0)
                                ? (cx - (isPadPortrait ? 26 : 16))
                                : (w - cx - (isPadPortrait ? 26 : 16))
                            let baseMaxHoriz = max(84, w * 0.5 - (isPadPortrait ? 34 : 24))
                            let maxHoriz = min(baseMaxHoriz, max(centerDiameter * 0.56, availEdge))
                            let isHorizCompressed = maxHoriz < baseMaxHoriz * 0.72
                            let maxVert = max(92, min(cy - topSafeY, bottomSafeY - cy) - (isPadPortrait ? 18 : 14))
                            let minClear = centerDiameter * 0.5 + (isPadPortrait ? 28 : 22) + (isPadPortrait ? 18 : 13)
                            let guideRx = min(maxHoriz * 0.90, max(minClear + 28, w * 0.36))
                            let guideRy = isHorizCompressed
                                ? min(maxVert * 0.94, max(guideRx * 1.18, maxVert * 0.80))
                                : min(maxVert * 0.92, guideRx * 1.18)
                            let baseDeg: CGFloat = gCount <= 3 ? 48.0 : (gCount <= 5 ? 62.0 : (gCount <= 7 ? 72.0 : 78.0))
                            let deg: CGFloat = isHorizCompressed ? min(84.0, baseDeg + 8.0) : baseDeg
                            let spanRad: CGFloat = deg * (.pi / 180.0)

                            Path { p in
                                let steps = 32
                                for s in 0...steps {
                                    let frac = CGFloat(s) / CGFloat(steps)
                                    let theta = (frac - 0.5) * 2.0 * spanRad
                                    let pt = CGPoint(
                                        x: cx + dirX * cos(theta) * guideRx,
                                        y: cy + sin(theta) * guideRy
                                    )
                                    if s == 0 {
                                        p.move(to: pt)
                                    } else {
                                        p.addLine(to: pt)
                                    }
                                }
                            }
                            .stroke(
                                Color.primary.opacity((guideSide == 0 ? dimLeft : dimRight) ? 0.04 : 0.14),
                                style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                            )
                            .allowsHitTesting(false)
                        }
                    }
                }

                // Connecting curves from Center Kanji to visible arc bubbles (subtle; strongest on active node)
                ForEach(leftLayout.placed + rightLayout.placed) { item in
                    let node = item.node
                    let sideDimmed = (node.side == 0) ? dimLeft : dimRight
                    let isActive = !sideDimmed && (item.isFocused || activeInspectorNode?.id == node.id)
                    let dx = item.pos.x - cx
                    let dy = item.pos.y - cy
                    let dist = max(1.0, hypot(dx, dy))
                    let trim = item.bubbleDiameter * 0.5
                    let lineEnd = CGPoint(
                        x: item.pos.x - (dx / dist) * trim,
                        y: item.pos.y - (dy / dist) * trim
                    )
                    let ctrl = (layoutMode == .hemispheres)
                        ? CGPoint(x: cx + (lineEnd.x - cx) * 0.22, y: cy + (lineEnd.y - cy) * 0.48)
                        : CGPoint(x: cx + (lineEnd.x - cx) * 0.48, y: cy + (lineEnd.y - cy) * 0.22)

                    Path { path in
                        path.move(to: CGPoint(x: cx, y: cy))
                        path.addQuadCurve(to: lineEnd, control: ctrl)
                    }
                    .stroke(
                        node.tierColor.opacity(sideDimmed ? 0.05 : (isActive ? 0.88 : (0.22 * item.opacity))),
                        lineWidth: isActive ? 2.4 : 1.2
                    )
                    .allowsHitTesting(false)
                }

                // Peripheral arc bubbles
                ForEach(leftLayout.placed + rightLayout.placed) { item in
                    let node = item.node
                    let sideDimmed = (node.side == 0) ? dimLeft : dimRight
                    let isSelected = engine.selectedFisheyeNode?.id == node.id
                    let isActive = !sideDimmed && (item.isFocused || isSelected)
                    let showPct = engine.showFisheyePercentages && item.bubbleDiameter >= 28

                    Button {
                        guard !isPortraitCanvasDragging else { return }
                        if isSelected {
                            engine.openFisheye(codepoint: node.codepoint, recordHistory: true)
                        } else {
                            djWithAnimation(reduceMotion, .spring(response: 0.24, dampingFraction: 0.80)) {
                                engine.selectedFisheyeNode = node
                            }
                            triggerPortraitSelectionHaptic(for: node.id)
                        }
                    } label: {
                        VStack(spacing: 0.5) {
                            Text(node.glyph)
                                .font(.system(size: item.fontSize, weight: isActive ? .heavy : (item.isEmphasized ? .bold : .semibold)))
                                .foregroundStyle(.primary)
                            if showPct {
                                Text(node.shareText)
                                    .font(.system(size: max(7.5, item.bubbleDiameter * 0.19), weight: .bold, design: .rounded))
                                    .foregroundStyle(node.tierColor)
                                    .lineLimit(1)
                            }
                        }
                        .frame(width: item.bubbleDiameter, height: item.bubbleDiameter)
                        .background {
                            Circle()
                                .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                                .overlay(
                                    Circle()
                                        .fill(node.tierColor.opacity(isActive ? 0.24 : 0.08))
                                )
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            node.tierColor.opacity(isActive ? 1.0 : 0.72),
                                            style: tierStrokeStyle(for: node.commonalityTier, highlighted: isActive)
                                        )
                                )
                        }
                        .shadow(
                            color: node.tierColor.opacity(isActive ? 0.45 : 0.16),
                            radius: isActive ? 12 : 6
                        )
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(
                        label: "\(node.glyph), \(node.tierLabel), \(node.shareText)",
                        hint: isSelected ? "Re-center graph on \(node.glyph)" : "Select \(node.glyph) to inspect",
                        value: node.compoundWord.isEmpty ? nil : node.compoundWord,
                        selected: isSelected
                    )
                    .opacity(sideDimmed ? 0.12 : item.opacity)
                    .allowsHitTesting(!sideDimmed)
                    .position(item.pos)
                    .zIndex(isActive ? 22 : (item.isEmphasized ? 12 : 6))
                }

                // Directional labels
                if !isBoundedSectorOpen {
                    if layoutMode == .hemispheres {
                        VStack {
                            HStack {
                                Text("↑ PREFIX")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.primary.opacity(portraitScrubSide == 0 ? 0.88 : 0.48))
                                    .opacity(isDockedSheetOpen && expandedOverflowSide == 1 ? 0 : 1)
                                Spacer()
                            }
                            .padding(.horizontal, isPadPortrait ? 28 : 16)
                            .padding(.top, portraitControlsHeight + (isPadPortrait ? 18 : 14))

                            Spacer()

                            HStack {
                                Text("↓ SUFFIX")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.primary.opacity(portraitScrubSide == 1 ? 0.88 : 0.48))
                                    .opacity(isDockedSheetOpen && expandedOverflowSide == 0 ? 0 : 1)
                                Spacer()
                            }
                            .padding(.horizontal, isPadPortrait ? 28 : 16)
                            .padding(.bottom, inspectorReservedHeight + inspectorBottomPad + 8)
                        }
                        .allowsHitTesting(false)
                    } else {
                        HStack {
                            Text("← PREFIX")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.primary.opacity(portraitScrubSide == 0 ? 0.88 : 0.48))
                                .opacity(isDockedSheetOpen && expandedOverflowSide == 1 ? 0 : 1)
                            Spacer()
                            Text("SUFFIX →")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.primary.opacity(portraitScrubSide == 1 ? 0.88 : 0.48))
                                .opacity(isDockedSheetOpen && expandedOverflowSide == 0 ? 0 : 1)
                        }
                        .padding(.horizontal, isPadPortrait ? 32 : 16)
                        .padding(.top, portraitControlsHeight + (isPadPortrait ? 18 : 14))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .allowsHitTesting(false)
                    }
                }

                // Center Kanji glyph
                if let kanji = engine.activeKanji {
                    let hideCenterGloss = (engine.recallMode == .hideGloss && !peekCenterGloss)
                    Button {
                        if isAnyExpanded {
                            collapseOverflow()
                        } else {
                            engine.openKanjiDetail(codepoint: kanji.codepoint)
                        }
                    } label: {
                        VStack(spacing: 1) {
                            Text(kanji.glyph)
                                .font(.system(size: centerGlyphSize, weight: .heavy))
                                .foregroundStyle(.primary)
                            if hideCenterGloss {
                                Text("•••")
                                    .font(.system(size: max(9.5, centerDiameter * 0.095), weight: .bold))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(kanji.meanings.split(separator: ";").first.map(String.init) ?? "")
                                    .font(.system(size: max(9.5, centerDiameter * 0.095), weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                    .padding(.horizontal, centerDiameter * 0.16)
                            }
                        }
                        .frame(width: centerDiameter, height: centerDiameter)
                        .background {
                            Circle()
                                .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.regularMaterial))
                                .overlay {
                                    Circle()
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: [
                                                    DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.48, highContrast: highContrast),
                                                    DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.12, highContrast: highContrast)
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: highContrast ? 2.4 : 2
                                        )
                                }
                        }
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.32 : 0.14), radius: 22, x: 0, y: 10)
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(
                        label: "Center kanji \(kanji.glyph)",
                        hint: isAnyExpanded ? "Close overflow explorer" : "Open kanji detail for \(kanji.glyph)"
                    )
                    .opacity(isBoundedSectorOpen ? 0.94 : 1.0)
                    .position(x: cx, y: cy)
                    .zIndex(18)
                }
                }
                .frame(width: w, height: h)
                .offset(x: boundedBgOffset.width, y: boundedBgOffset.height)

                // Classic Overflow Fan-out bubbles
                if let fan = activeFan {
                    ForEach(fan.placed) { item in
                        let sub = item.node
                        let dockScale: CGFloat = {
                            guard let pt = overflowPointerPos else { return 0.94 }
                            let dist = hypot(item.pos.x - pt.x, item.pos.y - pt.y)
                            let radius: CGFloat = 76.0
                            if dist < radius {
                                let t = cos((dist / radius) * (.pi / 2.0))
                                return 1.0 + 0.46 * t * t
                            } else {
                                return 0.90
                            }
                        }()

                        let baseSize: CGFloat = engine.showFisheyePercentages ? 42.0 : 36.0
                        let diam = baseSize * dockScale
                        let isSelected = engine.selectedFisheyeNode?.id == sub.id
                        let active = isSelected

                        Button {
                            if isSelected {
                                engine.openFisheye(codepoint: sub.codepoint, recordHistory: true)
                            } else {
                                djWithAnimation(reduceMotion, .spring(response: 0.25, dampingFraction: 0.8)) {
                                    engine.selectedFisheyeNode = sub
                                }
                                triggerPortraitSelectionHaptic(for: sub.id)
                            }
                        } label: {
                            VStack(spacing: 0) {
                                Text(sub.glyph)
                                    .font(.system(size: 15.0 * dockScale, weight: active ? .bold : .semibold))
                                    .foregroundStyle(.primary)
                                if engine.showFisheyePercentages {
                                    Text(sub.shareText)
                                        .font(.system(size: max(9, 8.2 * dockScale), weight: .semibold, design: .monospaced))
                                        .foregroundStyle(sub.tierColor)
                                }
                            }
                            .frame(width: diam, height: diam)
                            .background {
                                Circle()
                                    .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                                    .overlay(Circle().fill(sub.tierColor.opacity(active ? 0.36 : 0.18)))
                                    .overlay(
                                        Circle().strokeBorder(
                                            active ? Color.primary : sub.tierColor.opacity(0.85),
                                            style: tierStrokeStyle(for: sub.commonalityTier, highlighted: active)
                                        )
                                    )
                            }
                            .shadow(color: active ? sub.tierColor.opacity(0.55) : Color.black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 8)
                        }
                        .buttonStyle(.plain)
                        .frame(width: diam, height: diam)
                        .contentShape(Circle())
                        .position(item.pos)
                        .zIndex(25.0 + Double(dockScale * 10.0))
                        .transition(.scale(scale: 0.35).combined(with: .opacity))
                    }
                }

                // Overflow: Bounded Sector / Bounded Hemisphere
                if isBoundedSectorOpen, let activeSide = expandedOverflowSide {
                    let sectorNodes = (activeSide == 0) ? leftAllNodes : rightAllNodes
                    if layoutMode == .hemispheres {
                        boundedHemisphereOverlay(
                            side: activeSide,
                            nodes: sectorNodes,
                            w: w,
                            h: h,
                            centerDiameter: centerDiameter
                        )
                        .zIndex(34)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: activeSide == 0 ? .top : .bottom).combined(with: .opacity))
                    } else {
                        boundedSectorOverlay(
                            side: activeSide,
                            nodes: sectorNodes,
                            w: w,
                            h: h,
                            cx: cx,
                            centerDiameter: centerDiameter
                        )
                        .zIndex(34)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: activeSide == 0 ? .leading : .trailing).combined(with: .opacity))
                    }
                }

                // Overflow: Docked Sheet
                if isDockedSheetOpen, let activeSide = expandedOverflowSide {
                    let sheetNodes = (activeSide == 0) ? leftAllNodes : rightAllNodes
                    let serverOverflow = (activeSide == 0) ? engine.leftOverflowCount : engine.rightOverflowCount
                    let baseCount = (activeSide == 0) ? engine.fisheyeNodes.filter { $0.side == 0 }.count : engine.fisheyeNodes.filter { $0.side == 1 }.count
                    let totalEstimate = max(sheetNodes.count, baseCount + serverOverflow)
                    let topClearance: CGFloat = portraitControlsHeight + (isPadPortrait ? 18 : 12)

                    if layoutMode == .hemispheres {
                        dockedHemisphereSheet(
                            side: activeSide,
                            nodes: sheetNodes,
                            totalEstimate: totalEstimate,
                            w: w,
                            h: h,
                            topClearance: topClearance
                        )
                        .zIndex(35)
                        .transition(reduceMotion ? .opacity : .move(edge: activeSide == 0 ? .bottom : .top).combined(with: .opacity))
                    } else {
                        dockedOverflowSheet(
                            side: activeSide,
                            nodes: sheetNodes,
                            totalEstimate: totalEstimate,
                            w: w,
                            h: h,
                            topClearance: topClearance,
                            compact: !isPadPortrait
                        )
                        .zIndex(35)
                        .transition(reduceMotion ? .opacity : .move(edge: activeSide == 0 ? .trailing : .leading).combined(with: .opacity))
                    }
                }

                // Overflow Triggers or Orbit Paging Steppers
                if !isBoundedSectorOpen {
                    if behavior == .orbitPaging {
                        if leftPages > 1 {
                            orbitPagingControl(
                                side: 0,
                                page: activeLeftPage,
                                totalPages: leftPages,
                                totalNodes: leftAllNodes.count,
                                pageSize: pageSize,
                                anchor: leftAnchor,
                                canvasWidth: w,
                                compact: !isPadPortrait,
                                customPillX: layoutMode == .hemispheres ? max(70, w - (isPadPortrait ? 82 : 66)) : nil
                            )
                        }
                        if rightPages > 1 {
                            orbitPagingControl(
                                side: 1,
                                page: activeRightPage,
                                totalPages: rightPages,
                                totalNodes: rightAllNodes.count,
                                pageSize: pageSize,
                                anchor: rightAnchor,
                                canvasWidth: w,
                                compact: !isPadPortrait
                            )
                        }
                    } else {
                        if leftLayout.overflowCount > 0 && !(isDockedSheetOpen && expandedOverflowSide != 0) {
                            overflowTriggerButton(
                                side: 0,
                                totalOverflow: leftLayout.overflowCount,
                                shownCount: (isFanOpen && expandedOverflowSide == 0) ? (activeFan?.placed.count ?? 0) : 0,
                                anchor: leftAnchor,
                                compact: !isPadPortrait
                            )
                        }
                        if rightLayout.overflowCount > 0 && !(isDockedSheetOpen && expandedOverflowSide != 1) {
                            overflowTriggerButton(
                                side: 1,
                                totalOverflow: rightLayout.overflowCount,
                                shownCount: (isFanOpen && expandedOverflowSide == 1) ? (activeFan?.placed.count ?? 0) : 0,
                                anchor: rightAnchor,
                                compact: !isPadPortrait
                            )
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .local)
                    .onChanged { value in
                        guard !isBoundedSectorOpen && !isDockedSheetOpen else { return }
                        isPortraitCanvasDragging = true
                        let loc = value.location

                        if let fan = activeFan, let activeSide = expandedOverflowSide {
                            let anchor = (activeSide == 0) ? leftAnchor : rightAnchor
                            let distFromAnchor = hypot(loc.x - anchor.x, loc.y - anchor.y)
                            let withinSide = (layoutMode == .hemispheres)
                                ? (activeSide == 0 ? loc.y <= cy + 40 : loc.y >= cy - 40)
                                : (activeSide == 0 ? loc.x <= cx + 40 : loc.x >= cx - 40)
                            if withinSide && distFromAnchor <= fan.maxRadius + 72.0 {
                                overflowPointerPos = loc
                                let baseSize: CGFloat = engine.showFisheyePercentages ? 42.0 : 36.0
                                var bestSub: FisheyeNode?
                                var bestDist: CGFloat = .greatestFiniteMagnitude
                                for item in fan.placed {
                                    let d = hypot(item.pos.x - loc.x, item.pos.y - loc.y)
                                    let dockScale: CGFloat = d < 76.0 ? (1.0 + 0.46 * pow(cos((d / 76.0) * (.pi / 2.0)), 2)) : 0.90
                                    let hitR = max(34.0, (baseSize * dockScale) * 0.72)
                                    if d <= hitR && d < bestDist {
                                        bestDist = d
                                        bestSub = item.node
                                    }
                                }
                                if let sub = bestSub, engine.selectedFisheyeNode?.id != sub.id {
                                    engine.selectedFisheyeNode = sub
                                    triggerPortraitSelectionHaptic(for: sub.id)
                                }
                                return
                            }
                        }

                        guard loc.y <= bottomSafeY + 14 else { return }
                        portraitFocusPoint = loc

                        let hitLayoutLeft = computePortraitArcLayout(
                            side: 0,
                            layoutMode: layoutMode,
                            w: w,
                            topSafeY: topSafeY,
                            bottomSafeY: bottomSafeY,
                            cx: cx,
                            cy: cy,
                            centerDiameter: centerDiameter,
                            isPadPortrait: isPadPortrait,
                            focusPoint: loc,
                            nodesOverride: leftOverride
                        )
                        let hitLayoutRight = computePortraitArcLayout(
                            side: 1,
                            layoutMode: layoutMode,
                            w: w,
                            topSafeY: topSafeY,
                            bottomSafeY: bottomSafeY,
                            cx: cx,
                            cy: cy,
                            centerDiameter: centerDiameter,
                            isPadPortrait: isPadPortrait,
                            focusPoint: loc,
                            nodesOverride: rightOverride
                        )

                        var bestNode: FisheyeNode?
                        var bestDist: CGFloat = .greatestFiniteMagnitude
                        for item in (hitLayoutLeft.placed + hitLayoutRight.placed) {
                            let d = hypot(loc.x - item.pos.x, loc.y - item.pos.y)
                            let hitRadius = max(36.0, item.bubbleDiameter * 0.80)
                            if d <= hitRadius && d < bestDist {
                                bestDist = d
                                bestNode = item.node
                            }
                        }
                        if let bestNode, engine.selectedFisheyeNode?.id != bestNode.id {
                            engine.selectedFisheyeNode = bestNode
                            triggerPortraitSelectionHaptic(for: bestNode.id)
                        }
                    }
                    .onEnded { _ in
                        overflowPointerPos = nil
                        djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.82)) {
                            portraitFocusPoint = nil
                        }
                        lastHapticNodeId = nil
                        DispatchQueue.main.async {
                            isPortraitCanvasDragging = false
                        }
                    }
            )

            // Overlaid Top Controls + Fixed Bottom Live Readout & Scrubber Card
            if !isBoundedSectorOpen {
                VStack(spacing: 0) {
                    portraitControlsBar(w: w, isPadPortrait: isPadPortrait, aspectRatio: aspectRatio)
                        .background(
                            GeometryReader { barGeo in
                                Color.clear
                                    .onAppear { portraitControlsHeight = barGeo.size.height }
                                    .onChange(of: barGeo.size.height) { _, newH in portraitControlsHeight = newH }
                            }
                        )
                        .padding(.horizontal, isPadPortrait ? 20 : 12)
                        .padding(.top, isPadPortrait ? 12 : 6)

                    Spacer(minLength: 0)

                    if !isDockedSheetOpen {
                        portraitInspectorTrackpadCard(
                            w: w,
                            isPadPortrait: isPadPortrait,
                            prefixCount: leftAllNodes.count,
                            suffixCount: rightAllNodes.count,
                            activeSideNodeCount: maxRailCountForActiveSide,
                            leftNodes: leftLayout.visibleNodes,
                            rightNodes: rightLayout.visibleNodes
                        )
                        .padding(.horizontal, isPadPortrait ? 20 : 12)
                        .padding(.bottom, inspectorBottomPad)
                    }
                }
                .zIndex(32)
            }
        }
        .onChange(of: engine.activeKanji?.codepoint) { _, _ in
            peekCenterGloss = false
            portraitScrubSide = nil
            portraitScrubSigned = nil
            trackpadStartSigned = nil
            portraitFocusPoint = nil
            portraitOverflowSheetSide = nil
            leftOrbitPage = 0
            rightOrbitPage = 0
            lastHapticNodeId = nil
            collapseOverflow()
        }
        .onChange(of: engine.fisheyeMode) { _, _ in
            portraitScrubSide = nil
            portraitScrubSigned = nil
            trackpadStartSigned = nil
            portraitFocusPoint = nil
            leftOrbitPage = 0
            rightOrbitPage = 0
            collapseOverflow()
        }
        .onChange(of: engine.fisheyeOverflowBehavior) { _, _ in
            portraitScrubSide = nil
            portraitScrubSigned = nil
            trackpadStartSigned = nil
            leftOrbitPage = 0
            rightOrbitPage = 0
            collapseOverflow()
        }
        .onChange(of: engine.fisheyePortraitLayout) { _, _ in
            portraitScrubSide = nil
            portraitScrubSigned = nil
            trackpadStartSigned = nil
            portraitFocusPoint = nil
            collapseOverflow()
        }
        .onChange(of: engine.maxFisheyePerSide) { _, _ in
            portraitScrubSide = nil
            portraitScrubSigned = nil
            trackpadStartSigned = nil
            leftOrbitPage = 0
            rightOrbitPage = 0
            collapseOverflow()
        }
        .onChange(of: engine.includeNames) { _, _ in
            portraitScrubSide = nil
            portraitScrubSigned = nil
            trackpadStartSigned = nil
            leftOrbitPage = 0
            rightOrbitPage = 0
            collapseOverflow()
        }
        .onDisappear {
            if engine.isFisheyeChromeHidden {
                engine.isFisheyeChromeHidden = false
            }
        }
    }

    @ViewBuilder
    private func iPadLandscapeFilterControlsBar(w: CGFloat, aspectRatio: Float) -> some View {
        fisheyeFilterControlsBar(
            w: w,
            isPad: true,
            includePortraitLayout: false,
            aspectRatio: aspectRatio
        )
        .background(
            GeometryReader { barGeo in
                Color.clear
                    .onAppear { controlsHeight = barGeo.size.height }
                    .onChange(of: barGeo.size.height) { _, newH in controlsHeight = newH }
            }
        )
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    @ViewBuilder
    private func portraitControlsBar(w: CGFloat, isPadPortrait: Bool, aspectRatio: Float) -> some View {
        fisheyeFilterControlsBar(
            w: w,
            isPad: isPadPortrait,
            includePortraitLayout: true,
            aspectRatio: aspectRatio
        )
    }

    @ViewBuilder
    private func fisheyeFilterControlsBar(
        w: CGFloat,
        isPad: Bool,
        includePortraitLayout: Bool,
        aspectRatio: Float
    ) -> some View {
        let countPresets: [Int] = {
            var base = [6, 7, 10, 12, 16, 24]
            if !base.contains(engine.maxFisheyePerSide) {
                base.append(engine.maxFisheyePerSide)
                base.sort()
            }
            return base
        }()

        DJGlassContainer(spacing: 8) {
            HStack(spacing: isPad ? 10 : 6) {
                Picker("Graph Mode", selection: $engine.fisheyeMode) {
                    Text("Compounds").tag(DJ_EDGE_COMPOUNDS)
                    Text("Yojijukugo").tag(DJ_EDGE_YOJIJUKUGO)
                    Text("Components").tag(DJ_EDGE_COMPONENTS)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(isPad ? .regular : .small)
                .fixedSize()
                .accessibilityLabel("Graph Mode")
                .onChange(of: engine.fisheyeMode) { _, _ in
                    collapseOverflow()
                    portraitScrubSide = nil
                    portraitScrubSigned = nil
                    trackpadStartSigned = nil
                    if let cp = engine.activeKanji?.codepoint {
                        engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: aspectRatio)
                    }
                }

                if let kanji = engine.activeKanji {
                    BookmarkDeckControl(
                        engine: engine,
                        studyStore: engine.studyStore,
                        item: engine.studyItem(for: kanji),
                        compact: true
                    )
                }

                Menu {
                    if includePortraitLayout {
                        Section("Portrait Layout") {
                            ForEach(FisheyePortraitLayout.allCases) { layout in
                                Button {
                                    djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.84)) {
                                        engine.fisheyePortraitLayout = layout
                                    }
                                } label: {
                                    Label(
                                        layout.label,
                                        systemImage: engine.fisheyePortraitLayout == layout ? "checkmark" : layout.symbolName
                                    )
                                }
                            }
                        }
                    }

                    Section("Graph Options") {
                        ForEach(countPresets, id: \.self) { count in
                            Button {
                                setFisheyeMaxPerSide(count, aspectRatio: aspectRatio)
                            } label: {
                                Label(
                                    "Top \(count) per side",
                                    systemImage: engine.maxFisheyePerSide == count ? "checkmark" : "circle"
                                )
                            }
                        }

                        Button {
                            engine.showFisheyePercentages.toggle()
                        } label: {
                            Label(
                                "% Share Labels",
                                systemImage: engine.showFisheyePercentages ? "checkmark.circle.fill" : "percent"
                            )
                        }
                    }

                    Section("Overflow Behavior") {
                        ForEach(FisheyeOverflowBehavior.allCases) { behavior in
                            Button {
                                engine.fisheyeOverflowBehavior = behavior
                            } label: {
                                Label(
                                    behavior.label,
                                    systemImage: engine.fisheyeOverflowBehavior == behavior ? "checkmark" : behavior.symbolName
                                )
                            }
                        }
                    }

                    Section("Kanji Tier Colors") {
                        Label("Core (Rank ≤ 2,500)", systemImage: "circle.fill")
                            .tint(Color(red: 0.22, green: 0.74, blue: 0.97))
                        Label("Jōyō (Rank ≤ 12,000)", systemImage: "circle.fill")
                            .tint(Color(red: 0.20, green: 0.83, blue: 0.60))
                        Label("Literary (Rank > 12,000)", systemImage: "circle.fill")
                            .tint(Color(red: 0.98, green: 0.75, blue: 0.14))
                        Label("Kyūjitai / Legacy", systemImage: "circle.fill")
                            .tint(Color(red: 0.65, green: 0.55, blue: 0.98))
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 30, height: 28)
                        .djGlassCapsule(interactive: true)
                }
                .djBorderlessMenu()
                .fixedSize()
                .djAccessibleControl(label: "Fisheye options and legend")
            }
        }
    }

    private func computePortraitArcLayout(
        side: UInt8,
        layoutMode: FisheyePortraitLayout,
        w: CGFloat,
        topSafeY: CGFloat,
        bottomSafeY: CGFloat,
        cx: CGFloat,
        cy: CGFloat,
        centerDiameter: CGFloat,
        isPadPortrait: Bool,
        focusPoint: CGPoint?,
        nodesOverride: [FisheyeNode]? = nil
    ) -> PortraitArcLayoutResult {
        let allNodes = allSideNodes(side: side)
        let pageSize = max(1, engine.maxFisheyePerSide)
        let totalPages = max(1, Int(ceil(Double(allNodes.count) / Double(pageSize))))
        let currentPage = min(max(0, side == 0 ? leftOrbitPage : rightOrbitPage), totalPages - 1)
        let visibleNodes = nodesOverride ?? Array(allNodes.prefix(pageSize))

        let baseVisibleCount = engine.fisheyeNodes.filter { $0.side == side }.count
        let serverOverflow = (side == 0) ? engine.leftOverflowCount : engine.rightOverflowCount
        let totalAvailable = max(allNodes.count, baseVisibleCount + serverOverflow)
        let overflowCount = (nodesOverride == nil) ? max(0, totalAvailable - visibleNodes.count) : 0

        let count = visibleNodes.count
        guard count > 0 else {
            return PortraitArcLayoutResult(
                placed: [],
                visibleNodes: [],
                allNodes: allNodes,
                overflowCount: overflowCount,
                totalPages: totalPages,
                currentPage: currentPage
            )
        }

        let scrubFocusIdx: CGFloat? = {
            if portraitScrubSide == side {
                return portraitScrubProgress * CGFloat(max(0, count - 1))
            }
            return nil
        }()
        let selectedIdx: Int? = {
            if let sel = activeInspectorNode, sel.side == side {
                return visibleNodes.firstIndex(where: { $0.id == sel.id })
            }
            return nil
        }()

        // Bubble sizing adapts smoothly as Top N per side scales from 4 to 24
        let minRestBubble: CGFloat
        let maxRestBubble: CGFloat
        let focusedBubble: CGFloat
        if layoutMode == .curvedArcs {
            if count <= 9 {
                minRestBubble = isPadPortrait ? 44 : 36
                maxRestBubble = isPadPortrait ? 56 : 44
                focusedBubble = isPadPortrait ? 68 : 56
            } else if count <= 16 {
                minRestBubble = isPadPortrait ? 36 : 29
                maxRestBubble = isPadPortrait ? 48 : 38
                focusedBubble = isPadPortrait ? 60 : 50
            } else {
                minRestBubble = isPadPortrait ? 30 : 24
                maxRestBubble = isPadPortrait ? 42 : 33
                focusedBubble = isPadPortrait ? 54 : 45
            }
        } else if count <= 8 {
            minRestBubble = isPadPortrait ? 38 : 30
            maxRestBubble = isPadPortrait ? 58 : 48
            focusedBubble = isPadPortrait ? 68 : 56
        } else if count <= 14 {
            minRestBubble = isPadPortrait ? 33 : 26
            maxRestBubble = isPadPortrait ? 50 : 41
            focusedBubble = isPadPortrait ? 62 : 52
        } else {
            minRestBubble = isPadPortrait ? 28 : 22
            maxRestBubble = isPadPortrait ? 44 : 35
            focusedBubble = isPadPortrait ? 54 : 46
        }

        let ringCounts: [Int]
        if layoutMode == .hemispheres {
            if count <= 6 {
                ringCounts = [count]
            } else if count <= 14 {
                let inner = min(5, max(3, Int((Double(count) * 0.40).rounded())))
                ringCounts = [inner, count - inner]
            } else {
                let inner = 5
                let mid = min(9, max(6, Int((Double(count - inner) * 0.44).rounded())))
                ringCounts = [inner, mid, count - inner - mid]
            }
        } else {
            if count <= 9 {
                ringCounts = [count]
            } else if count <= 16 {
                let inner = min(6, max(4, Int((Double(count) * 0.40).rounded())))
                ringCounts = [inner, count - inner]
            } else {
                let inner = 5
                let mid = min(8, max(6, Int((Double(count - inner) * 0.42).rounded())))
                ringCounts = [inner, mid, count - inner - mid]
            }
        }

        var ringAssignment: [(ring: Int, idxInRing: Int, ringLen: Int)] = []
        ringAssignment.reserveCapacity(count)
        for (rIdx, rLen) in ringCounts.enumerated() {
            for k in 0..<rLen {
                ringAssignment.append((rIdx, k, rLen))
            }
        }

        let maxShare = CGFloat(visibleNodes.map(\.sharePct).max() ?? 0)
        var rawPositions: [CGPoint] = []
        var restBubbles: [CGFloat] = []
        var prevalenceWeights: [CGFloat] = []
        rawPositions.reserveCapacity(count)
        restBubbles.reserveCapacity(count)
        prevalenceWeights.reserveCapacity(count)

        let minCenterClear = centerDiameter * 0.5 + maxRestBubble * 0.5 + (isPadPortrait ? 18 : 13)

        if layoutMode == .hemispheres {
            let maxHoriz = max(84, w * 0.5 - (isPadPortrait ? 34 : 24))
            let availAbove = max(84, cy - topSafeY - (isPadPortrait ? 18 : 14))
            let availBelow = max(84, bottomSafeY - cy - (isPadPortrait ? 18 : 14))
            let maxVert = (side == 0) ? availAbove : availBelow

            let radiiX: [CGFloat]
            let radiiY: [CGFloat]
            let padDegs: [CGFloat]
            if ringCounts.count == 1 {
                radiiX = [min(maxHoriz, max(minCenterClear + 18, maxHoriz * 0.80))]
                radiiY = [min(maxVert, max(minCenterClear + 14, maxVert * 0.64))]
                padDegs = [count <= 3 ? 42.0 : 26.0]
            } else if ringCounts.count == 2 {
                let rx0 = max(minCenterClear + 8, maxHoriz * 0.58)
                let ry0 = max(minCenterClear + 6, maxVert * 0.45)
                let rx1 = min(maxHoriz, max(rx0 + 38, maxHoriz * 0.94))
                let ry1 = min(maxVert, max(ry0 + 40, maxVert * 0.89))
                radiiX = [rx0, rx1]
                radiiY = [ry0, ry1]
                padDegs = [26.0, 15.0]
            } else {
                let rx0 = max(minCenterClear + 6, maxHoriz * 0.48)
                let ry0 = max(minCenterClear + 4, maxVert * 0.35)
                let rx1 = min(maxHoriz * 0.82, max(rx0 + 34, maxHoriz * 0.74))
                let ry1 = min(maxVert * 0.70, max(ry0 + 36, maxVert * 0.63))
                let rx2 = min(maxHoriz, max(rx1 + 32, maxHoriz * 0.96))
                let ry2 = min(maxVert, max(ry1 + 36, maxVert * 0.93))
                radiiX = [rx0, rx1, rx2]
                radiiY = [ry0, ry1, ry2]
                padDegs = [28.0, 18.0, 12.0]
            }

            let yDir: CGFloat = (side == 0) ? -1.0 : 1.0
            for i in 0..<count {
                let info = ringAssignment[i]
                let padRad = padDegs[info.ring] * (.pi / 180.0)
                let frac: CGFloat = info.ringLen <= 1 ? 0.5 : CGFloat(info.idxInRing) / CGFloat(info.ringLen - 1)
                let theta = (.pi - padRad) - frac * (.pi - 2.0 * padRad)
                let px = cx + cos(theta) * radiiX[info.ring]
                let py = cy + yDir * sin(theta) * radiiY[info.ring]
                rawPositions.append(CGPoint(x: px, y: py))
            }
        } else {
            let dirX: CGFloat = (side == 0) ? -1.0 : 1.0
            let availEdge = (side == 0)
                ? (cx - (isPadPortrait ? 26 : 16))
                : (w - cx - (isPadPortrait ? 26 : 16))
            let baseMaxHoriz = max(84, w * 0.5 - (isPadPortrait ? 34 : 24))
            let maxHoriz = min(baseMaxHoriz, max(centerDiameter * 0.56, availEdge))
            let isHorizCompressed = maxHoriz < baseMaxHoriz * 0.72
            let maxVert = max(92, min(cy - topSafeY, bottomSafeY - cy) - (isPadPortrait ? 18 : 14))
            let primaryRx = min(maxHoriz * 0.90, max(minCenterClear + 28, w * 0.36))
            let primaryRy = isHorizCompressed
                ? min(maxVert * 0.94, max(primaryRx * 1.18, maxVert * 0.80))
                : min(maxVert * 0.92, primaryRx * 1.18)

            let radiiX: [CGFloat]
            let radiiY: [CGFloat]
            let spanDegs: [CGFloat]
            if ringCounts.count == 1 {
                radiiX = [primaryRx]
                radiiY = [primaryRy]
                let baseDeg: CGFloat = count <= 3 ? 42.0 : (count <= 5 ? 56.0 : (count <= 7 ? 66.0 : 73.0))
                let deg: CGFloat = isHorizCompressed ? min(82.0, baseDeg + 10.0) : baseDeg
                spanDegs = [deg]
            } else if ringCounts.count == 2 {
                let rx0 = min(maxHoriz * 0.72, max(minCenterClear + 6, primaryRx * 0.68))
                let ry0 = isHorizCompressed
                    ? min(maxVert * 0.78, max(minCenterClear + 12, primaryRy * 0.72))
                    : max(minCenterClear + 12, primaryRy * 0.72)
                let rx1 = min(maxHoriz * 0.96, max(rx0 + (isHorizCompressed ? 16 : 40), primaryRx * 1.06))
                let ry1 = min(maxVert * 0.96, max(ry0 + (isHorizCompressed ? 34 : 42), rx1 * 1.16))
                radiiX = [rx0, rx1]
                radiiY = [ry0, ry1]
                spanDegs = isHorizCompressed ? [64.0, 82.0] : [58.0, 74.0]
            } else {
                let rx0 = min(maxHoriz * 0.56, max(minCenterClear + 4, maxHoriz * 0.48))
                let ry0 = maxVert * 0.54
                let rx1 = min(maxHoriz * 0.80, max(rx0 + (isHorizCompressed ? 14 : 32), maxHoriz * 0.73))
                let ry1 = maxVert * 0.76
                let rx2 = min(maxHoriz * 0.98, max(rx1 + (isHorizCompressed ? 12 : 32), maxHoriz * 0.96))
                let ry2 = maxVert * 0.96
                radiiX = [rx0, rx1, rx2]
                radiiY = [ry0, ry1, ry2]
                spanDegs = isHorizCompressed ? [62.0, 78.0, 86.0] : [56.0, 72.0, 82.0]
            }

            for i in 0..<count {
                let info = ringAssignment[i]
                let spanRad = spanDegs[info.ring] * (.pi / 180.0)
                let frac: CGFloat = info.ringLen <= 1 ? 0.5 : CGFloat(info.idxInRing) / CGFloat(info.ringLen - 1)
                let theta = (frac - 0.5) * 2.0 * spanRad
                let px = cx + dirX * cos(theta) * radiiX[info.ring]
                let py = cy + sin(theta) * radiiY[info.ring]
                rawPositions.append(CGPoint(x: px, y: py))
            }
        }

        for i in 0..<count {
            let weight: CGFloat = {
                if maxShare > 0.01 {
                    let normalized = max(0, min(1, CGFloat(visibleNodes[i].sharePct) / maxShare))
                    return pow(normalized, 0.52)
                }
                return max(0.15, 1.0 - CGFloat(i) * 0.08)
            }()
            prevalenceWeights.append(weight)
            restBubbles.append(minRestBubble + (maxRestBubble - minRestBubble) * weight)
        }

        // Determine active lens center (either 2D finger drag or horizontal scrubber index)
        let lensCenterPos: CGPoint? = {
            if let fp = focusPoint {
                return fp
            }
            if let sIdx = scrubFocusIdx {
                let lo = max(0, min(count - 1, Int(floor(sIdx))))
                let hi = max(0, min(count - 1, Int(ceil(sIdx))))
                let frac = sIdx - CGFloat(lo)
                let p0 = rawPositions[lo]
                let p1 = rawPositions[hi]
                return CGPoint(x: p0.x + (p1.x - p0.x) * frac, y: p0.y + (p1.y - p0.y) * frac)
            }
            return nil
        }()

        let nearestScrubInt: Int? = scrubFocusIdx.map { max(0, min(count - 1, Int($0.rounded()))) }

        struct WorkingBubble {
            var pos: CGPoint
            var diameter: CGFloat
            var opacity: Double
            var isFocused: Bool
            var isEmphasized: Bool
        }

        var working: [WorkingBubble] = []
        working.reserveCapacity(count)

        let lensRadius: CGFloat = isPadPortrait ? 136.0 : 108.0

        for i in 0..<count {
            let restD = restBubbles[i]
            let weight = prevalenceWeights[i]
            var pos = rawPositions[i]
            var diam = restD
            var op = 0.66 + 0.34 * Double(weight)
            var isFocused = false
            var isEmphasized = (weight >= 0.45 || i < 3)

            if let lc = lensCenterPos {
                let dx = pos.x - lc.x
                let dy = pos.y - lc.y
                let dist = hypot(dx, dy)
                if dist < lensRadius {
                    let u = dist / lensRadius
                    let falloff = cos(u * (.pi * 0.5))
                    let lens = falloff * falloff
                    let dampedRest = restD * (0.86 + 0.14 * lens)
                    diam = dampedRest + (focusedBubble - dampedRest) * lens
                    let push = (isPadPortrait ? 14.0 : 10.0) * sin(u * .pi) * falloff
                    if dist > 0.5 {
                        pos.x += (dx / dist) * push
                        pos.y += (dy / dist) * push
                    }
                    op = min(1.0, 0.72 + 0.28 * Double(lens))
                    isFocused = (nearestScrubInt == i) || (selectedIdx == i && focusPoint == nil)
                    isEmphasized = lens > 0.32 || isFocused
                } else {
                    let farT = min(1.0, (dist - lensRadius) / 160.0)
                    diam = max(minRestBubble * 0.88, restD * (1.0 - 0.12 * farT))
                    op = max(0.45, op * (1.0 - 0.28 * Double(farT)))
                }
            } else if selectedIdx == i {
                diam = max(restD * 1.15, min(focusedBubble, restD + 10))
                op = 1.0
                isFocused = true
                isEmphasized = true
            }

            working.append(WorkingBubble(pos: pos, diameter: diam, opacity: op, isFocused: isFocused, isEmphasized: isEmphasized))
        }

        // Iterative collision separation + center clearance + safe canvas bounds
        let minMarginX: CGFloat = isPadPortrait ? 20 : 12
        let minMarginYTop: CGFloat = topSafeY + 6
        let maxMarginYBot: CGFloat = bottomSafeY - 6
        let sepPad: CGFloat = isPadPortrait ? 6.0 : 4.0

        for _ in 0..<4 {
            if count > 1 {
                for i in 0..<(count - 1) {
                    for j in (i + 1)..<count {
                        let dx = working[j].pos.x - working[i].pos.x
                        let dy = working[j].pos.y - working[i].pos.y
                        let dist = hypot(dx, dy)
                        let req = (working[i].diameter + working[j].diameter) * 0.5 + sepPad
                        if dist < req {
                            let nx: CGFloat
                            let ny: CGFloat
                            if dist > 0.5 {
                                nx = dx / dist
                                ny = dy / dist
                            } else {
                                nx = (i % 2 == 0) ? -1.0 : 1.0
                                ny = 0
                            }
                            let push = (req - dist) * 0.52
                            working[i].pos.x -= nx * push
                            working[i].pos.y -= ny * push
                            working[j].pos.x += nx * push
                            working[j].pos.y += ny * push
                        }
                    }
                }
            }

            for i in 0..<count {
                let r = working[i].diameter * 0.5
                let minCenterDist = centerDiameter * 0.5 + r + 8.0
                let cdx = working[i].pos.x - cx
                let cdy = working[i].pos.y - cy
                let cdist = hypot(cdx, cdy)
                if cdist < minCenterDist {
                    if cdist > 0.5 {
                        working[i].pos.x = cx + (cdx / cdist) * minCenterDist
                        working[i].pos.y = cy + (cdy / cdist) * minCenterDist
                    } else if layoutMode == .hemispheres {
                        working[i].pos.y = cy + (side == 0 ? -minCenterDist : minCenterDist)
                    } else {
                        working[i].pos.x = cx + (side == 0 ? -minCenterDist : minCenterDist)
                    }
                }

                if layoutMode == .hemispheres {
                    if side == 0 {
                        working[i].pos.y = min(working[i].pos.y, cy - r - 6)
                    } else {
                        working[i].pos.y = max(working[i].pos.y, cy + r + 6)
                    }
                } else {
                    if side == 0 {
                        working[i].pos.x = min(working[i].pos.x, cx - r - 6)
                    } else {
                        working[i].pos.x = max(working[i].pos.x, cx + r + 6)
                    }
                }

                working[i].pos.x = min(w - minMarginX - r, max(minMarginX + r, working[i].pos.x))
                working[i].pos.y = min(maxMarginYBot - r, max(minMarginYTop + r, working[i].pos.y))
            }
        }

        let placed = (0..<count).map { i in
            let d = working[i].diameter
            let showPct = engine.showFisheyePercentages && d >= 28
            let fontSize = d * (showPct ? 0.42 : 0.48)
            return PortraitArcPlacedItem(
                node: visibleNodes[i],
                index: i,
                pos: working[i].pos,
                bubbleDiameter: d,
                fontSize: fontSize,
                opacity: working[i].opacity,
                isFocused: working[i].isFocused,
                isEmphasized: working[i].isEmphasized
            )
        }

        return PortraitArcLayoutResult(
            placed: placed,
            visibleNodes: visibleNodes,
            allNodes: allNodes,
            overflowCount: overflowCount,
            totalPages: totalPages,
            currentPage: currentPage
        )
    }

    @ViewBuilder
    private func portraitInspectorTrackpadCard(
        w: CGFloat,
        isPadPortrait: Bool,
        prefixCount: Int,
        suffixCount: Int,
        activeSideNodeCount: Int,
        leftNodes: [FisheyeNode],
        rightNodes: [FisheyeNode]
    ) -> some View {
        let isCompactButtons = w < 520

        let activeSideForLabel = portraitScrubSide ?? activeInspectorNode?.side
        let currentSigned: CGFloat? = {
            if let s = portraitScrubSigned {
                return s
            }
            if let sel = activeInspectorNode {
                if sel.side == 0 {
                    if let idx = leftNodes.firstIndex(where: { $0.id == sel.id }), leftNodes.count > 1 {
                        let u = CGFloat(idx) / CGFloat(leftNodes.count - 1)
                        return -max(0.05, u)
                    }
                    return -0.35
                } else {
                    if let idx = rightNodes.firstIndex(where: { $0.id == sel.id }), rightNodes.count > 1 {
                        let u = CGFloat(idx) / CGFloat(rightNodes.count - 1)
                        return max(0.05, u)
                    }
                    return 0.35
                }
            }
            return nil
        }()

        GlassCard(cornerRadius: 20) {
            GeometryReader { cardGeo in
                let cardW = max(1, cardGeo.size.width)
                let cardH = max(1, cardGeo.size.height)

                VStack(alignment: .leading, spacing: isPadPortrait ? 8 : 6) {
                    // Horizontal scrubber bar across top of card: ← PREFIX | SUFFIX →
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 9, weight: .bold))
                            Text("PREFIX")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(activeSideForLabel == 0 ? Color.accentColor : Color.secondary.opacity(0.75))

                        GeometryReader { trackGeo in
                            let tw = trackGeo.size.width
                            let halfW = tw * 0.5
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.09))
                                    .frame(height: 5)

                                Rectangle()
                                    .fill(Color.primary.opacity(0.24))
                                    .frame(width: 1.5, height: 10)
                                    .offset(x: max(0, halfW - 0.75))

                                if let s = currentSigned {
                                    let clampedS = min(1.0, max(-1.0, s))
                                    let norm = (clampedS + 1.0) * 0.5
                                    let knobX = max(0, tw - 24) * norm
                                    Capsule()
                                        .fill(activeInspectorNode?.tierColor ?? Color.accentColor)
                                        .frame(width: 24, height: 6)
                                        .offset(x: knobX)
                                } else {
                                    Circle()
                                        .fill(Color.secondary.opacity(0.45))
                                        .frame(width: 6, height: 6)
                                        .offset(x: max(0, halfW - 3))
                                }
                            }
                            .frame(maxHeight: .infinity, alignment: .center)
                        }
                        .frame(height: 12)

                        HStack(spacing: 4) {
                            Text("SUFFIX")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(activeSideForLabel == 1 ? Color.accentColor : Color.secondary.opacity(0.75))
                    }
                    .frame(height: 14)

                    if let active = activeInspectorNode {
                        let speakTarget = active.compoundKana.isEmpty ? active.glyph : active.compoundKana

                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(active.compoundWord.isEmpty ? active.glyph : active.compoundWord)
                                .font(.title3.weight(.bold))
                                .lineLimit(1)
                                .layoutPriority(1)

                            if !active.compoundKana.isEmpty && engine.recallMode != .hideKana {
                                Text("【\(active.compoundKana)】")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.accentColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                            }

                            Spacer(minLength: 4)

                            Text("\(active.tierLabel) · \(active.shareText)")
                                .font(.caption2.weight(.bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(active.tierColor.opacity(0.22)))
                                .foregroundStyle(active.tierColor)
                        }

                        HStack(alignment: .center, spacing: 8) {
                            if engine.recallMode != .hideGloss {
                                Text(active.compoundGloss.isEmpty ? "Tap Word or Kanji to open" : active.compoundGloss)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text("••• (Definition hidden)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            HStack(spacing: 6) {
                                SpeakerButton(text: speakTarget, variant: .compact, extraHelp: "Hear compound reading aloud")

                                if active.topEntryId > 0 {
                                    Button {
                                        engine.openWordEntry(entryId: active.topEntryId)
                                    } label: {
                                        Label("Word", systemImage: "book.fill")
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 6)
                                            .background(Capsule().fill(Color.accentColor))
                                            .foregroundStyle(.white)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    engine.openKanjiDetail(codepoint: active.codepoint)
                                } label: {
                                    Group {
                                        if isCompactButtons {
                                            Image(systemName: "character.book.closed")
                                        } else {
                                            Label("Kanji", systemImage: "character.book.closed")
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Color.primary.opacity(0.12)))
                                }
                                .buttonStyle(.plain)
                                .djAccessibleControl(label: "Kanji Detail for \(active.glyph)")

                                Button {
                                    engine.openFisheye(codepoint: active.codepoint)
                                } label: {
                                    Group {
                                        if isCompactButtons {
                                            Image(systemName: "scope")
                                        } else {
                                            Label("Center", systemImage: "scope")
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Color.primary.opacity(0.12)))
                                }
                                .buttonStyle(.plain)
                                .djAccessibleControl(label: "Re-center Fisheye on \(active.glyph)")
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    } else if let kanji = engine.activeKanji {
                        let readingsSummary = (kanji.onReadings.prefix(2) + kanji.kunReadings.prefix(2))
                            .joined(separator: "・")
                        let hideCenterGloss = (engine.recallMode == .hideGloss && !peekCenterGloss)
                        let speakTarget = kanji.kunReadings.first ?? kanji.onReadings.first ?? kanji.glyph

                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(kanji.glyph)
                                .font(.title3.weight(.bold))
                                .layoutPriority(1)
                            if !readingsSummary.isEmpty && engine.recallMode != .hideKana {
                                Text("【\(readingsSummary)】")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.accentColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                            }
                            Spacer(minLength: 4)
                            Text("Pre \(prefixCount) · Suf \(suffixCount)")
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                        }

                        HStack(alignment: .center, spacing: 8) {
                            if hideCenterGloss {
                                HStack(spacing: 8) {
                                    Text("•••")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Button("Peek") {
                                        peekCenterGloss = true
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.plain)
                                    .foregroundStyle(Color.accentColor)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text(kanji.meanings.isEmpty ? "Slide thumb left or right to scrub compounds" : kanji.meanings)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            HStack(spacing: 6) {
                                SpeakerButton(text: speakTarget, variant: .compact, extraHelp: "Hear kanji reading")

                                Button {
                                    engine.openKanjiDetail(codepoint: kanji.codepoint)
                                } label: {
                                    Label("Kanji", systemImage: "character.book.closed")
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(Color.primary.opacity(0.12)))
                                }
                                .buttonStyle(.plain)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
                .padding(.horizontal, isPadPortrait ? 16 : 13)
                .padding(.vertical, isPadPortrait ? 11 : 9)
                .frame(width: cardW, height: cardH, alignment: .topLeading)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .local)
                        .onChanged { value in
                            guard !leftNodes.isEmpty || !rightNodes.isEmpty else { return }

                            var rawS: CGFloat
                            if value.startLocation.y <= 34 {
                                // Direct 1:1 horizontal groove tracking under the finger
                                let inset: CGFloat = isPadPortrait ? 72 : 66
                                let trackSpan = max(60, cardW - inset * 2)
                                let norm = (value.location.x - inset) / trackSpan
                                rawS = min(1.0, max(-1.0, norm * 2.0 - 1.0))
                            } else {
                                if trackpadStartSigned == nil {
                                    if let cur = currentSigned {
                                        trackpadStartSigned = cur
                                    } else {
                                        let norm = (value.startLocation.x / max(1, cardW)) * 2.0 - 1.0
                                        trackpadStartSigned = min(1.0, max(-1.0, norm))
                                    }
                                }
                                let baseS = trackpadStartSigned ?? 0
                                let halfSpan = max(95, min(160, CGFloat(max(4, activeSideNodeCount)) * 10))
                                rawS = min(1.0, max(-1.0, baseS + value.translation.width / halfSpan))
                            }

                            if leftNodes.isEmpty { rawS = max(0.0, rawS) }
                            if rightNodes.isEmpty { rawS = min(-0.001, rawS) }

                            let side: UInt8 = rawS < 0 ? 0 : 1
                            let nodes = (side == 0) ? leftNodes : rightNodes
                            guard !nodes.isEmpty else { return }

                            let u = min(1.0, max(0.0, abs(rawS)))
                            portraitScrubSide = side
                            portraitScrubProgress = u
                            portraitScrubSigned = rawS

                            let nearestIdx = max(0, min(nodes.count - 1, Int((u * CGFloat(nodes.count - 1)).rounded())))
                            let node = nodes[nearestIdx]
                            if engine.selectedFisheyeNode?.id != node.id {
                                engine.selectedFisheyeNode = node
                                triggerPortraitSelectionHaptic(for: node.id)
                            }
                        }
                        .onEnded { _ in
                            djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.82)) {
                                portraitScrubSide = nil
                                portraitScrubSigned = nil
                            }
                            trackpadStartSigned = nil
                            lastHapticNodeId = nil
                        }
                )
            }
            .frame(height: isPadPortrait ? 118 : 108)
        }
    }

    @ViewBuilder
    private func portraitOverflowSheet(side: UInt8) -> some View {
        let allNodes = allSideNodes(side: side)
        let title = side == 0 ? "All Prefix Compounds (\(allNodes.count))" : "All Suffix Compounds (\(allNodes.count))"

        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(allNodes) { node in
                        HStack(spacing: 12) {
                            Button {
                                portraitOverflowSheetSide = nil
                                engine.openFisheye(codepoint: node.codepoint, recordHistory: true)
                            } label: {
                                Text(node.glyph)
                                    .font(.title2.weight(.bold))
                                    .foregroundStyle(node.tierColor)
                                    .frame(width: 38, height: 38)
                                    .background(Circle().fill(node.tierColor.opacity(0.16)))
                                    .overlay(Circle().strokeBorder(node.tierColor.opacity(0.50), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .contentShape(Circle())
                            .djAccessibleControl(
                                label: "Kanji \(node.glyph)",
                                hint: "Put \(node.glyph) in Fisheye context"
                            )
                            .help("Put \(node.glyph) in Fisheye context")

                            Button {
                                portraitOverflowSheetSide = nil
                                if node.topEntryId > 0 {
                                    engine.openWordEntry(entryId: node.topEntryId)
                                } else {
                                    engine.openKanjiDetail(codepoint: node.codepoint)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(node.compoundWord.isEmpty ? node.glyph : node.compoundWord)
                                                .font(.headline.weight(.bold))
                                            if !node.compoundKana.isEmpty && engine.recallMode != .hideKana {
                                                Text(node.compoundKana)
                                                    .font(.subheadline)
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                        }
                                        if engine.recallMode != .hideGloss && !node.compoundGloss.isEmpty {
                                            Text(node.compoundGloss)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }

                                    Spacer()

                                    Text("\(node.tierLabel) · \(node.shareText)")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(node.tierColor.opacity(0.18)))
                                        .foregroundStyle(node.tierColor)

                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .djAccessibleControl(
                                label: node.compoundWord.isEmpty ? node.glyph : node.compoundWord,
                                hint: node.topEntryId > 0 ? "Open definition for \(node.compoundWord)" : "Open kanji details for \(node.glyph)"
                            )
                            .help(node.topEntryId > 0 ? "Open definition for \(node.compoundWord)" : "Open kanji details for \(node.glyph)")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
                    }
                }
                .padding(16)
            }
            .navigationTitle(title)
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { portraitOverflowSheetSide = nil }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 520, idealHeight: 640)
        #endif
        .presentationDetents([.medium, .large])
    }

    private func triggerPortraitSelectionHaptic(for nodeId: String) {
        guard lastHapticNodeId != nodeId else { return }
        lastHapticNodeId = nodeId
        #if canImport(UIKit) && !os(watchOS)
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
        #endif
    }

    private func allSideNodes(side: UInt8) -> [FisheyeNode] {
        var seen = Set<UInt32>()
        var result: [FisheyeNode] = []
        for node in engine.fisheyeNodes where node.side == side {
            if seen.insert(node.codepoint).inserted {
                result.append(node)
            }
        }
        for node in engine.overflowPreviewNodes where node.side == side {
            if seen.insert(node.codepoint).inserted {
                result.append(node)
            }
        }
        return result
    }

    private func buildOrbitDisplayItems(
        behavior: FisheyeOverflowBehavior,
        leftAllNodes: [FisheyeNode],
        rightAllNodes: [FisheyeNode],
        pageSize: Int,
        leftPage: Int,
        rightPage: Int
    ) -> [OrbitDisplayItem] {
        let baseLeft = engine.fisheyeNodes.filter { $0.side == 0 }
        let baseRight = engine.fisheyeNodes.filter { $0.side == 1 }
        guard behavior == .orbitPaging else {
            return (baseLeft + baseRight).map {
                OrbitDisplayItem(node: $0, normX: $0.normX, normY: $0.normY, scale: $0.scale, opacity: Double($0.opacity))
            }
        }

        func mapSide(base: [FisheyeNode], all: [FisheyeNode], page: Int) -> [OrbitDisplayItem] {
            if page == 0 || base.isEmpty {
                return base.map {
                    OrbitDisplayItem(node: $0, normX: $0.normX, normY: $0.normY, scale: $0.scale, opacity: Double($0.opacity))
                }
            }
            let slice = Array(all.dropFirst(page * pageSize).prefix(pageSize))
            return slice.enumerated().map { idx, node in
                let slot = base[min(idx, base.count - 1)]
                return OrbitDisplayItem(
                    node: node,
                    normX: slot.normX,
                    normY: slot.normY,
                    scale: slot.scale,
                    opacity: Double(slot.opacity)
                )
            }
        }

        return mapSide(base: baseLeft, all: leftAllNodes, page: leftPage)
            + mapSide(base: baseRight, all: rightAllNodes, page: rightPage)
    }

    private func setOrbitPage(side: UInt8, to targetPage: Int, totalPages: Int) {
        let clamped = max(0, min(max(0, totalPages - 1), targetPage))
        let current = (side == 0) ? leftOrbitPage : rightOrbitPage
        guard current != clamped else { return }
        djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.84)) {
            if side == 0 {
                leftOrbitPage = clamped
            } else {
                rightOrbitPage = clamped
            }
        }
        #if canImport(UIKit) && !os(watchOS)
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
        #endif
    }

    @ViewBuilder
    private func orbitPageArcOverlay(side: UInt8, page: Int, totalPages: Int, cx: CGFloat, cy: CGFloat, spanX: CGFloat, spanY: CGFloat) -> some View {
        let dirX: CGFloat = (side == 0) ? -1.0 : 1.0
        let dotCount = min(totalPages, 9)

        ZStack {
            Path { p in
                let steps = 28
                for i in 0...steps {
                    let frac = CGFloat(i) / CGFloat(steps)
                    let deg = -54.0 + frac * 108.0
                    let rad = deg * .pi / 180.0
                    let pt = CGPoint(
                        x: cx + dirX * cos(rad) * spanX * 1.06,
                        y: cy + sin(rad) * spanY * 1.04
                    )
                    if i == 0 {
                        p.move(to: pt)
                    } else {
                        p.addLine(to: pt)
                    }
                }
            }
            .stroke(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 2, lineCap: .round))

            ForEach(0..<dotCount, id: \.self) { idx in
                let frac = dotCount <= 1 ? 0.5 : CGFloat(idx) / CGFloat(dotCount - 1)
                let deg = -42.0 + frac * 84.0
                let rad = deg * .pi / 180.0
                let px = cx + dirX * cos(rad) * spanX * 1.06
                let py = cy + sin(rad) * spanY * 1.04
                let activeIdx = totalPages <= dotCount
                    ? page
                    : Int((Double(page) / Double(max(1, totalPages - 1))) * Double(dotCount - 1) + 0.5)
                let isActive = (idx == activeIdx)
                Circle()
                    .fill(isActive ? Color.cyan : Color.primary.opacity(0.22))
                    .frame(width: isActive ? 7 : 4.5, height: isActive ? 7 : 4.5)
                    .position(x: px, y: py)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func orbitPagingControl(
        side: UInt8,
        page: Int,
        totalPages: Int,
        totalNodes: Int,
        pageSize: Int,
        anchor: CGPoint,
        canvasWidth: CGFloat,
        compact: Bool,
        customPillX: CGFloat? = nil
    ) -> some View {
        let startItem = page * pageSize + 1
        let endItem = min(totalNodes, (page + 1) * pageSize)
        let pillX = customPillX ?? (side == 0
            ? max(compact ? 68 : 92, anchor.x + (compact ? 26 : 36))
            : min(canvasWidth - (compact ? 68 : 92), anchor.x - (compact ? 26 : 36)))

        HStack(spacing: compact ? 6 : 8) {
            Button {
                setOrbitPage(side: side, to: page - 1, totalPages: totalPages)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: compact ? 10 : 11, weight: .bold))
                    .frame(width: compact ? 22 : 24, height: compact ? 22 : 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(page <= 0)
            .opacity(page <= 0 ? 0.35 : 0.95)
            .djAccessibleControl(label: "Previous \(side == 0 ? "prefix" : "suffix") orbit page")

            VStack(spacing: 0) {
                Text("\(page + 1) / \(totalPages)")
                    .font(.system(size: compact ? 11 : 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(.primary)
                if !compact {
                    Text("\(startItem)–\(endItem) of \(totalNodes)")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                setOrbitPage(side: side, to: page + 1, totalPages: totalPages)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: compact ? 10 : 11, weight: .bold))
                    .frame(width: compact ? 22 : 24, height: compact ? 22 : 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(page >= totalPages - 1)
            .opacity(page >= totalPages - 1 ? 0.35 : 0.95)
            .djAccessibleControl(label: "Next \(side == 0 ? "prefix" : "suffix") orbit page")
        }
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, compact ? 4 : 6)
        .djGlassCapsule(interactive: true)
        .overlay(
            Capsule()
                .strokeBorder(Color.cyan.opacity(0.65), lineWidth: 1.2)
        )
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    if orbitScrubStartPage[side] == nil {
                        orbitScrubStartPage[side] = page
                    }
                    let basePage = orbitScrubStartPage[side] ?? page
                    let stepPx: CGFloat = compact ? 18 : 22
                    let delta = Int((value.translation.width / stepPx).rounded())
                    setOrbitPage(side: side, to: basePage + delta, totalPages: totalPages)
                }
                .onEnded { _ in
                    orbitScrubStartPage[side] = nil
                }
        )
        .help("Tap arrows or drag horizontally to page through all \(totalNodes) \(side == 0 ? "prefix" : "suffix") kanji")
        .position(x: pillX, y: anchor.y)
        .zIndex(45)
    }

    private enum BoundedScrollbarEdge {
        case leading
        case trailing
    }

    private func boundedSectorBaseX(
        col: Int,
        cols: Int,
        curveSpan: CGFloat,
        sectorW: CGFloat,
        side: UInt8,
        hasScrollbar: Bool
    ) -> CGFloat {
        let scrollGutterInset: CGFloat = hasScrollbar ? 50 : 26
        let curvedEdgeInset: CGFloat = hasScrollbar ? 22 : 26
        let availW = max(64, sectorW * curveSpan - scrollGutterInset - curvedEdgeInset)
        let colFrac = cols <= 1 ? 0.5 : CGFloat(col) / CGFloat(cols - 1)
        return side == 0
            ? (scrollGutterInset + colFrac * availW)
            : ((sectorW - scrollGutterInset) - colFrac * availW)
    }

    private func boundedHemisphereBaseX(
        col: Int,
        cols: Int,
        curveSpan: CGFloat,
        sectorW: CGFloat,
        hasScrollbar: Bool
    ) -> CGFloat {
        let spanW = sectorW * curveSpan
        let shapeLeft = (sectorW - spanW) * 0.5
        let shapeRight = shapeLeft + spanW
        let minX = shapeLeft + 24
        let maxRightEdge = hasScrollbar ? (sectorW - 50) : (sectorW - 24)
        let maxX = max(minX + 64, min(shapeRight - 24, maxRightEdge))
        let colFrac = cols <= 1 ? 0.5 : CGFloat(col) / CGFloat(cols - 1)
        return minX + colFrac * (maxX - minX)
    }

    @ViewBuilder
    private func boundedSectorScrollbar(
        edge: BoundedScrollbarEdge,
        sectorW: CGFloat,
        trackTop: CGFloat,
        trackHeight: CGFloat,
        viewHeight: CGFloat,
        contentHeight: CGFloat,
        maxPanUp: CGFloat,
        clampedPanY: CGFloat
    ) -> some View {
        let progress = min(1.0, max(0.0, -clampedPanY / maxPanUp))
        let safeTrackH = max(44, trackHeight)
        let thumbH = min(safeTrackH, max(36, safeTrackH * (viewHeight / max(viewHeight, contentHeight))))
        let thumbRange = max(1.0, safeTrackH - thumbH)
        let thumbTop = progress * thumbRange
        let isActive = isDraggingSectorScrollbar || isHoveringSectorScrollbar
        let barW: CGFloat = isDraggingSectorScrollbar ? 10 : (isHoveringSectorScrollbar ? 8 : 6)
        let hitW: CGFloat = 38
        let hitH: CGFloat = safeTrackH + 16
        let hitCenterX: CGFloat = edge == .leading ? (hitW * 0.5) : (sectorW - hitW * 0.5)
        let hitCenterY: CGFloat = trackTop + safeTrackH * 0.5
        let trackCenterOffsetX: CGFloat = edge == .leading ? -4 : 4

        ZStack(alignment: .top) {
            Capsule()
                .fill(Color.primary.opacity(colorScheme == .dark ? (isActive ? 0.22 : 0.14) : (isActive ? 0.16 : 0.09)))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.cyan.opacity(isActive ? 0.45 : 0.22), lineWidth: 0.75)
                )
                .frame(width: barW, height: safeTrackH)
                .offset(x: trackCenterOffsetX, y: 8)

            Capsule()
                .fill(Color.cyan.opacity(isDraggingSectorScrollbar ? 0.96 : (isHoveringSectorScrollbar ? 0.88 : 0.76)))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(isDraggingSectorScrollbar ? 0.55 : 0.28), lineWidth: 0.8)
                )
                .shadow(color: Color.cyan.opacity(isDraggingSectorScrollbar ? 0.55 : 0.20), radius: isDraggingSectorScrollbar ? 6 : 2)
                .frame(width: barW, height: thumbH)
                .offset(x: trackCenterOffsetX, y: 8 + thumbTop)
        }
        .frame(width: hitW, height: hitH, alignment: .top)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringSectorScrollbar = hovering
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    if sectorScrollbarAnchorProgress == nil {
                        isDraggingSectorScrollbar = true
                        sectorFocusPoint = nil
                        engine.hoveredFisheyeNode = nil
                        let startLocalY = value.startLocation.y - 8
                        let curProgress = min(1.0, max(0.0, -sectorPanOffset.height / maxPanUp))
                        let curThumbCenter = curProgress * thumbRange + thumbH * 0.5
                        if abs(startLocalY - curThumbCenter) <= max(26, thumbH * 0.6) {
                            sectorScrollbarAnchorProgress = curProgress
                        } else {
                            let jumpProgress = min(1.0, max(0.0, (startLocalY - thumbH * 0.5) / thumbRange))
                            sectorScrollbarAnchorProgress = jumpProgress
                            let jumpY = -jumpProgress * maxPanUp
                            sectorPanOffset = CGSize(width: 0, height: jumpY)
                            sectorDragBaseOffset = sectorPanOffset
                        }
                    }

                    let anchor = sectorScrollbarAnchorProgress ?? min(1.0, max(0.0, -sectorPanOffset.height / maxPanUp))
                    let deltaProgress = value.translation.height / thumbRange
                    let nextProgress = min(1.0, max(0.0, anchor + deltaProgress))
                    let nextY = -nextProgress * maxPanUp
                    sectorPanOffset = CGSize(width: 0, height: nextY)
                    sectorDragBaseOffset = sectorPanOffset
                }
                .onEnded { _ in
                    let clamped = min(0, max(-maxPanUp, sectorPanOffset.height))
                    isDraggingSectorScrollbar = false
                    sectorScrollbarAnchorProgress = nil
                    sectorPanOffset = CGSize(width: 0, height: clamped)
                    sectorDragBaseOffset = sectorPanOffset
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kanji list scrollbar")
        .accessibilityValue("\(Int(round(progress * 100)))%")
        .accessibilityAdjustableAction { direction in
            let step = max(viewHeight * 0.35, 60)
            switch direction {
            case .increment:
                let nextY = min(0, max(-maxPanUp, sectorPanOffset.height - step))
                sectorPanOffset = CGSize(width: 0, height: nextY)
                sectorDragBaseOffset = sectorPanOffset
            case .decrement:
                let nextY = min(0, max(-maxPanUp, sectorPanOffset.height + step))
                sectorPanOffset = CGSize(width: 0, height: nextY)
                sectorDragBaseOffset = sectorPanOffset
            @unknown default:
                break
            }
        }
        .position(x: hitCenterX, y: hitCenterY)
        .zIndex(50)
    }

    @ViewBuilder
    private func boundedSectorOverlay(
        side: UInt8,
        nodes: [FisheyeNode],
        w: CGFloat,
        h: CGFloat,
        cx: CGFloat,
        centerDiameter: CGFloat
    ) -> some View {
        let isNarrowPortrait = (h > w && w < 520)
        let sectorX: CGFloat = side == 0
            ? 8
            : (isNarrowPortrait ? max(8, w - 8 - max(210, w * 0.58)) : min(w - 170, cx + centerDiameter * 0.54))
        let sectorW: CGFloat = isNarrowPortrait
            ? max(210, w * 0.58)
            : (side == 0
                ? max(170, cx - centerDiameter * 0.54 - 8)
                : max(170, w - 8 - sectorX))
        let sectorH: CGFloat = isNarrowPortrait ? max(220, h - 142) : max(180, h - 16)
        let sectorY: CGFloat = 8

        let headerH: CGFloat = 42
        let isCompactHeight = h < 500
        let cellPitch: CGFloat = isNarrowPortrait ? 42 : (isCompactHeight ? 45 : 54)
        let cols = max(4, min(7, Int(floor((sectorW - 24) / cellPitch))))
        let rowPitch: CGFloat = isNarrowPortrait ? 44 : (isCompactHeight ? 46 : 54)
        let totalRows = Int(ceil(Double(nodes.count) / Double(cols)))
        let viewH = max(60, sectorH - headerH - 12)
        let contentH = CGFloat(totalRows) * rowPitch + 16
        let maxPanUp = max(0, contentH - viewH)
        let hasScrollbar = maxPanUp > 0
        let clampedPanY = min(18, max(-(maxPanUp + 18), sectorPanOffset.height))
        let baseBubble: CGFloat = isNarrowPortrait ? 33 : (isCompactHeight ? 35 : 41)
        let sectorCenterX = sectorX + sectorW * 0.5
        let sectorCenterY = sectorY + sectorH * 0.5

        let readoutMargin: CGFloat = 14
        let oppW = isNarrowPortrait
            ? max(220, w - 24)
            : max(180, min(330, (side == 0 ? (w - (cx + centerDiameter * 0.48)) : (cx - centerDiameter * 0.48)) - readoutMargin * 2))
        let oppCenterX = isNarrowPortrait
            ? (w * 0.5)
            : (side == 0 ? (w - readoutMargin - oppW * 0.5) : (readoutMargin + oppW * 0.5))
        let oppCenterY = isNarrowPortrait ? (h - 62) : (h - (isCompactHeight ? 54 : 66))

        ZStack {
            // Bounded curved half-screen fisheye container
            ZStack(alignment: .topLeading) {
                BoundedSectorShape(side: side, cornerRadius: 24)
                    .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.regularMaterial))

                // Interactive pannable fisheye nodes clipped cleanly inside the sector
                ZStack {
                    ForEach(Array(nodes.enumerated()), id: \.element.id) { idx, node in
                        let row = idx / cols
                        let col = idx % cols
                        let rawY = headerH + 8 + CGFloat(row) * rowPitch + rowPitch * 0.5 + clampedPanY

                        if rawY >= headerH - 14 && rawY <= sectorH + 22 {
                            let ny = ((rawY - sectorH * 0.5) / max(1.0, sectorH * 0.5))
                            let clampedNY = min(1.0, max(-1.0, ny))
                            let curveSpan = max(0.42, 1.0 - 0.54 * clampedNY * clampedNY)
                            let baseX = boundedSectorBaseX(
                                col: col,
                                cols: cols,
                                curveSpan: curveSpan,
                                sectorW: sectorW,
                                side: side,
                                hasScrollbar: hasScrollbar
                            )

                            let edgeScale = max(0.72, 1.0 - 0.22 * pow(abs(clampedNY), 2.2))
                            let lensScaleAndPos: (CGPoint, CGFloat, Double) = {
                                let tierBoost: CGFloat = node.commonalityTier == 0 ? 1.08 : (node.commonalityTier == 1 ? 1.0 : 0.92)
                                guard let fp = sectorFocusPoint else {
                                    return (CGPoint(x: baseX, y: rawY), edgeScale * tierBoost, max(0.72, 1.0 - 0.18 * abs(clampedNY)))
                                }
                                let dx = baseX - fp.x
                                let dy = rawY - fp.y
                                let dist = hypot(dx, dy)
                                let lensR: CGFloat = 112
                                if dist < lensR {
                                    let u = dist / lensR
                                    let falloff = cos(u * .pi * 0.5)
                                    let dome = falloff * falloff
                                    let mag = min(1.44, edgeScale * (1.0 + 0.48 * dome)) * tierBoost
                                    let dead = min(1.0, max(0.0, (u - 0.16) / 0.28))
                                    let deadSmooth = dead * dead * (3.0 - 2.0 * dead)
                                    let push = 6.0 * sin(u * .pi) * falloff * deadSmooth
                                    let px = dist > 0.5 ? baseX + (dx / dist) * push : baseX
                                    let py = dist > 0.5 ? rawY + (dy / dist) * push : rawY
                                    return (CGPoint(x: px, y: py), mag, 1.0)
                                } else {
                                    let farT = min(1.0, (dist - lensR) / 140.0)
                                    return (CGPoint(x: baseX, y: rawY), max(0.68, edgeScale * (1.0 - 0.12 * farT)) * tierBoost, max(0.62, 0.92 - 0.22 * farT))
                                }
                            }()

                            let pos = lensScaleAndPos.0
                            let sc = lensScaleAndPos.1
                            let op = lensScaleAndPos.2
                            let diam = baseBubble * sc
                            let isSelected = engine.selectedFisheyeNode?.id == node.id
                            let isHov = engine.hoveredFisheyeNode?.id == node.id
                            let active = isSelected || isHov

                            Button {
                                if isSelected {
                                    engine.openFisheye(codepoint: node.codepoint, recordHistory: true)
                                } else {
                                    djWithAnimation(reduceMotion, .spring(response: 0.22, dampingFraction: 0.82)) {
                                        engine.selectedFisheyeNode = node
                                    }
                                }
                            } label: {
                                VStack(spacing: 0) {
                                    Text(node.glyph)
                                        .font(.system(size: max(11, 15.0 * sc), weight: active ? .bold : .semibold))
                                        .foregroundStyle(.primary)
                                    if engine.showFisheyePercentages {
                                        Text(node.shareText)
                                            .font(.system(size: max(7.5, 8.2 * sc), weight: .semibold, design: .monospaced))
                                            .foregroundStyle(node.tierColor)
                                    }
                                }
                                .frame(width: diam, height: diam)
                                .background {
                                    Circle()
                                        .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                                        .overlay(Circle().fill(node.tierColor.opacity(active ? 0.36 : 0.18)))
                                        .overlay(
                                            Circle().strokeBorder(
                                                active ? Color.primary : node.tierColor.opacity(0.85),
                                                style: tierStrokeStyle(for: node.commonalityTier, highlighted: active)
                                            )
                                        )
                                }
                                .shadow(color: active ? node.tierColor.opacity(0.55) : Color.black.opacity(colorScheme == .dark ? 0.28 : 0.10), radius: active ? 8 : 4)
                            }
                            .buttonStyle(.plain)
                            .opacity(op)
                            .position(pos)
                            .zIndex(active ? 20 : Double(sc * 10.0))
                        }
                    }
                }
                .frame(width: sectorW, height: sectorH)
                .contentShape(BoundedSectorShape(side: side, cornerRadius: 24))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .local)
                        .onChanged { value in
                            guard !isDraggingSectorScrollbar else { return }
                            if hasScrollbar && value.startLocation.y >= headerH + 2 {
                                let inScrollbarGutter = side == 0
                                    ? (value.startLocation.x <= 40)
                                    : (value.startLocation.x >= sectorW - 40)
                                if inScrollbarGutter { return }
                            }
                            let newY = min(18, max(-(maxPanUp + 18), sectorDragBaseOffset.height + value.translation.height))
                            sectorPanOffset = CGSize(width: 0, height: newY)
                            sectorFocusPoint = value.location

                            var bestNode: FisheyeNode?
                            var bestDist: CGFloat = .greatestFiniteMagnitude
                            for (idx, node) in nodes.enumerated() {
                                let row = idx / cols
                                let col = idx % cols
                                let rawY = headerH + 8 + CGFloat(row) * rowPitch + rowPitch * 0.5 + newY
                                guard rawY >= headerH - 14 && rawY <= sectorH + 22 else { continue }
                                let ny = ((rawY - sectorH * 0.5) / max(1.0, sectorH * 0.5))
                                let clampedNY = min(1.0, max(-1.0, ny))
                                let curveSpan = max(0.42, 1.0 - 0.54 * clampedNY * clampedNY)
                                let baseX = boundedSectorBaseX(
                                    col: col,
                                    cols: cols,
                                    curveSpan: curveSpan,
                                    sectorW: sectorW,
                                    side: side,
                                    hasScrollbar: hasScrollbar
                                )
                                let d = hypot(baseX - value.location.x, rawY - value.location.y)
                                if d <= 38 && d < bestDist {
                                    bestDist = d
                                    bestNode = node
                                }
                            }
                            if let bestNode, engine.selectedFisheyeNode?.id != bestNode.id {
                                engine.selectedFisheyeNode = bestNode
                                triggerPortraitSelectionHaptic(for: bestNode.id)
                            }
                        }
                        .onEnded { _ in
                            guard !isDraggingSectorScrollbar else { return }
                            let clamped = min(0, max(-maxPanUp, sectorPanOffset.height))
                            djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.82)) {
                                sectorPanOffset = CGSize(width: 0, height: clamped)
                                sectorDragBaseOffset = sectorPanOffset
                                sectorFocusPoint = nil
                            }
                            lastHapticNodeId = nil
                        }
                )
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        if isDraggingSectorScrollbar || isHoveringSectorScrollbar {
                            sectorFocusPoint = nil
                            engine.hoveredFisheyeNode = nil
                            return
                        }
                        sectorFocusPoint = loc
                        var bestNode: FisheyeNode?
                        var bestDist: CGFloat = .greatestFiniteMagnitude
                        for (idx, node) in nodes.enumerated() {
                            let row = idx / cols
                            let col = idx % cols
                            let rawY = headerH + 8 + CGFloat(row) * rowPitch + rowPitch * 0.5 + clampedPanY
                            guard rawY >= headerH - 14 && rawY <= sectorH + 22 else { continue }
                            let ny = ((rawY - sectorH * 0.5) / max(1.0, sectorH * 0.5))
                            let clampedNY = min(1.0, max(-1.0, ny))
                            let curveSpan = max(0.42, 1.0 - 0.54 * clampedNY * clampedNY)
                            let baseX = boundedSectorBaseX(
                                col: col,
                                cols: cols,
                                curveSpan: curveSpan,
                                sectorW: sectorW,
                                side: side,
                                hasScrollbar: hasScrollbar
                            )
                            let d = hypot(baseX - loc.x, rawY - loc.y)
                            if d <= 34 && d < bestDist {
                                bestDist = d
                                bestNode = node
                            }
                        }
                        if engine.hoveredFisheyeNode?.id != bestNode?.id {
                            engine.hoveredFisheyeNode = bestNode
                        }
                    case .ended:
                        sectorFocusPoint = nil
                        engine.hoveredFisheyeNode = nil
                    }
                }

                // Header bar inside sector (tucked inside straight upper shoulder so X and title never clip)
                HStack(spacing: 6) {
                    if side == 0 {
                        Button {
                            collapseOverflow()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 19))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .djAccessibleControl(label: "Close bounded sector")
                        Text("Prefixes (\(nodes.count))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    } else {
                        Text("Suffixes (\(nodes.count))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Button {
                            collapseOverflow()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 19))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .djAccessibleControl(label: "Close bounded sector")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: side == 0 ? .leading : .trailing)
                .background(
                    LinearGradient(
                        colors: [Color.black.opacity(colorScheme == .dark ? 0.32 : 0.07), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Touchable vertical scrollbar gutter along straight outer edge when scrollable
                if hasScrollbar {
                    boundedSectorScrollbar(
                        edge: side == 0 ? .leading : .trailing,
                        sectorW: sectorW,
                        trackTop: headerH + 8,
                        trackHeight: max(44, sectorH - headerH - 24),
                        viewHeight: viewH,
                        contentHeight: contentH,
                        maxPanUp: maxPanUp,
                        clampedPanY: clampedPanY
                    )
                }
            }
            .frame(width: sectorW, height: sectorH)
            .clipShape(BoundedSectorShape(side: side, cornerRadius: 24))
            .overlay(
                BoundedSectorShape(side: side, cornerRadius: 24)
                    .stroke(Color.cyan.opacity(0.45), lineWidth: 1.2)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.16), radius: 18, x: 0, y: 8)
            .onHover { hovering in
                isHoveringBoundedSector = hovering
            }
            .position(x: sectorCenterX, y: sectorCenterY)
            #if os(macOS)
            .onAppear {
                sectorMaxPanUp = maxPanUp
                if sectorScrollMonitor == nil {
                    sectorScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                        guard expandedOverflowSide != nil,
                              overflowStage > 0,
                              engine.fisheyeOverflowBehavior == .boundedSector,
                              isHoveringBoundedSector,
                              sectorMaxPanUp > 0 else { return event }
                        let stepScale: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 18.0
                        let nextY = min(0, max(-sectorMaxPanUp, sectorPanOffset.height + event.scrollingDeltaY * stepScale))
                        sectorPanOffset = CGSize(width: 0, height: nextY)
                        sectorDragBaseOffset = sectorPanOffset
                        return nil
                    }
                }
            }
            .onChange(of: maxPanUp) { _, newMax in
                sectorMaxPanUp = newMax
                if sectorPanOffset.height < -newMax {
                    sectorPanOffset = CGSize(width: 0, height: -newMax)
                    sectorDragBaseOffset = sectorPanOffset
                }
            }
            .onDisappear {
                isHoveringBoundedSector = false
                if let monitor = sectorScrollMonitor {
                    NSEvent.removeMonitor(monitor)
                    sectorScrollMonitor = nil
                }
            }
            #endif

            // Docked readout card on opposite (dimmed) half
            oppositeHalfReadoutCard(width: oppW, onClose: collapseOverflow)
                .position(x: oppCenterX, y: oppCenterY)
        }
    }

    @ViewBuilder
    private func oppositeHalfReadoutCard(width: CGFloat, onClose: @escaping () -> Void) -> some View {
        GlassCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 6) {
                if let active = activeInspectorNode {
                    let speakTarget = active.compoundKana.isEmpty ? active.glyph : active.compoundKana
                    HStack(spacing: 6) {
                        Text(active.compoundWord.isEmpty ? active.glyph : active.compoundWord)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        if !active.compoundKana.isEmpty && engine.recallMode != .hideKana {
                            Text("【\(active.compoundKana)】")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        Text("\(active.tierLabel) · \(active.shareText)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(active.tierColor.opacity(0.20)))
                            .foregroundStyle(active.tierColor)
                    }
                    if engine.recallMode != .hideGloss {
                        Text(active.compoundGloss.isEmpty ? "Tap again to re-center" : active.compoundGloss)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        SpeakerButton(text: speakTarget, variant: .compact, extraHelp: "Hear compound reading")
                        if active.topEntryId > 0 {
                            Button {
                                engine.openWordEntry(entryId: active.topEntryId)
                            } label: {
                                Label("Word", systemImage: "book.fill")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.accentColor))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            engine.openKanjiDetail(codepoint: active.codepoint)
                        } label: {
                            Image(systemName: "character.book.closed")
                                .font(.caption2.weight(.semibold))
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.primary.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        Button {
                            engine.openFisheye(codepoint: active.codepoint)
                        } label: {
                            Image(systemName: "scope")
                                .font(.caption2.weight(.semibold))
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.primary.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 0)
                        Button("Done", action: onClose)
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                } else if let kanji = engine.activeKanji {
                    let readings = (kanji.onReadings.prefix(1) + kanji.kunReadings.prefix(1)).joined(separator: "・")
                    HStack(spacing: 6) {
                        Text(kanji.glyph)
                            .font(.subheadline.weight(.bold))
                        if !readings.isEmpty && engine.recallMode != .hideKana {
                            Text("【\(readings)】")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        Button("Done", action: onClose)
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                    if engine.recallMode != .hideGloss {
                        Text(kanji.meanings.isEmpty ? "Drag inside sector to pan & focus" : kanji.meanings)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .frame(width: width)
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 12, x: 0, y: 6)
    }

    @ViewBuilder
    private func dockedOverflowSheet(
        side: UInt8,
        nodes: [FisheyeNode],
        totalEstimate: Int,
        w: CGFloat,
        h: CGFloat,
        topClearance: CGFloat,
        compact: Bool
    ) -> some View {
        let isNarrowPortrait = (h > w && w < 520)
        let sheetW = isNarrowPortrait ? min(300, max(226, w * 0.58)) : min(460, max(230, w * 0.48))
        let bottomInset: CGFloat = compact ? 8 : 14
        let sheetH = max(200, h - topClearance - bottomInset)

        let tierOrder: [UInt8] = [0, 1, 2, 3]
        let tiers: [(UInt8, String, Color, [FisheyeNode])] = tierOrder.compactMap { tier in
            let matches = nodes.filter { $0.commonalityTier == tier }
            guard !matches.isEmpty else { return nil }
            return (tier, matches[0].tierLabel, matches[0].tierColor, matches)
        }

        let tileMin: CGFloat = compact ? 40 : 46
        let innerGridWidth = max(120, sheetW - 24)
        let colCount = max(1, Int((innerGridWidth + 6) / (tileMin + 6)))

        HStack(spacing: 0) {
            if side == 0 { Spacer(minLength: 0) }

            VStack(spacing: 0) {
                // Header
                HStack(spacing: 8) {
                    Text(side == 0 ? "Prefixes (\(totalEstimate))" : "Suffixes (\(totalEstimate))")
                        .font(compact ? .subheadline.weight(.bold) : .headline.weight(.bold))
                        .lineLimit(1)
                    if totalEstimate > nodes.count {
                        Text("top \(nodes.count)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        collapseOverflow()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(label: "Close drawer")
                }
                .padding(.horizontal, 12)
                .padding(.top, compact ? 10 : 12)
                .padding(.bottom, 6)

                ScrollViewReader { proxy in
                    // Quick-jump tier pills
                    if !tiers.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(tiers, id: \.0) { tier, label, color, groupNodes in
                                    let isActive = sheetSelectedTier == tier
                                    Button {
                                        sheetSelectedTier = tier
                                        let targetId = "sheet-tier-\(tier)"
                                        if reduceMotion {
                                            proxy.scrollTo(targetId, anchor: .top)
                                        } else {
                                            withAnimation(.easeInOut(duration: 0.22)) {
                                                proxy.scrollTo(targetId, anchor: .top)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Circle().fill(color).frame(width: 6, height: 6)
                                            Text("\(label) (\(groupNodes.count))")
                                                .font(.caption2.weight(.semibold))
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule().fill(color.opacity(isActive ? 0.26 : 0.12))
                                        )
                                        .overlay(
                                            Capsule().strokeBorder(color.opacity(isActive ? 0.85 : 0.35), lineWidth: 1)
                                        )
                                        .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 12)
                        }
                        .padding(.bottom, 6)
                    }

                    Divider().opacity(0.25)

                    // Tier-grouped kanji grid (eager layout so ScrollViewReader always resolves exact section offsets)
                    ScrollView {
                        if tiers.isEmpty {
                            Text("No kanji")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                        } else {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(tiers, id: \.0) { tier, label, color, groupNodes in
                                    let rows: [[FisheyeNode]] = stride(from: 0, to: groupNodes.count, by: colCount).map { start in
                                        Array(groupNodes[start..<min(start + colCount, groupNodes.count)])
                                    }
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            Text(label)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(color)
                                            Text("\(groupNodes.count)")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                        }

                                        VStack(spacing: 6) {
                                            ForEach(Array(rows.enumerated()), id: \.offset) { _, rowNodes in
                                                HStack(spacing: 6) {
                                                    ForEach(rowNodes) { node in
                                                        let isSel = engine.selectedFisheyeNode?.id == node.id
                                                        let isHov = engine.hoveredFisheyeNode?.id == node.id
                                                        let highlighted = isSel || isHov

                                                        Button {
                                                            if isSel {
                                                                engine.openFisheye(codepoint: node.codepoint, recordHistory: true)
                                                            } else {
                                                                djWithAnimation(reduceMotion, .spring(response: 0.22, dampingFraction: 0.82)) {
                                                                    engine.selectedFisheyeNode = node
                                                                }
                                                            }
                                                        } label: {
                                                            VStack(spacing: 1) {
                                                                Text(node.glyph)
                                                                    .font(.system(size: compact ? 16 : 18, weight: highlighted ? .bold : .semibold))
                                                                    .foregroundStyle(.primary)
                                                                if engine.showFisheyePercentages {
                                                                    Text(node.shareText)
                                                                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                                                        .foregroundStyle(node.tierColor)
                                                                        .lineLimit(1)
                                                                }
                                                            }
                                                            .frame(maxWidth: .infinity)
                                                            .frame(height: compact ? 38 : 44)
                                                            .background(
                                                                RoundedRectangle(cornerRadius: 8)
                                                                    .fill(node.tierColor.opacity(highlighted ? 0.34 : 0.14))
                                                            )
                                                            .overlay(
                                                                RoundedRectangle(cornerRadius: 8)
                                                                    .strokeBorder(
                                                                        highlighted ? Color.primary : node.tierColor.opacity(0.60),
                                                                        lineWidth: highlighted ? 1.8 : 1.0
                                                                    )
                                                            )
                                                            .contentShape(RoundedRectangle(cornerRadius: 8))
                                                        }
                                                        .buttonStyle(.plain)
                                                        .onHover { hovering in
                                                            if hovering {
                                                                engine.hoveredFisheyeNode = node
                                                            } else if engine.hoveredFisheyeNode?.id == node.id {
                                                                engine.hoveredFisheyeNode = nil
                                                            }
                                                        }
                                                    }
                                                    if rowNodes.count < colCount {
                                                        ForEach(0..<(colCount - rowNodes.count), id: \.self) { _ in
                                                            Color.clear
                                                                .frame(maxWidth: .infinity)
                                                                .frame(height: compact ? 38 : 44)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .id("sheet-tier-\(tier)")
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                        }
                    }
                }

                Divider().opacity(0.25)

                // Master-Detail Readout Dock at Bottom of Drawer
                oppositeHalfReadoutCardFooter(compact: compact)
            }
            .frame(width: sheetW, height: sheetH)
            .background {
                RoundedRectangle(cornerRadius: 20)
                    .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.regularMaterial))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.28, highContrast: contrast == .increased), lineWidth: 1)
                    )
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.18), radius: 20, x: 0, y: 8)
            .padding(.horizontal, 8)
            .padding(.top, topClearance)
            .padding(.bottom, bottomInset)
            .frame(maxHeight: .infinity, alignment: .top)

            if side != 0 { Spacer(minLength: 0) }
        }
    }

    @ViewBuilder
    private func oppositeHalfReadoutCardFooter(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let active = activeInspectorNode {
                let speakTarget = active.compoundKana.isEmpty ? active.glyph : active.compoundKana
                HStack(spacing: 6) {
                    Text(active.compoundWord.isEmpty ? active.glyph : active.compoundWord)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                    if !active.compoundKana.isEmpty && engine.recallMode != .hideKana {
                        Text("【\(active.compoundKana)】")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text("\(active.tierLabel) · \(active.shareText)")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(active.tierColor.opacity(0.20)))
                        .foregroundStyle(active.tierColor)
                }

                HStack(spacing: 6) {
                    if engine.recallMode != .hideGloss {
                        Text(active.compoundGloss.isEmpty ? "Tap again to re-center" : active.compoundGloss)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    SpeakerButton(text: speakTarget, variant: .compact, extraHelp: "Hear compound reading")
                    if active.topEntryId > 0 {
                        Button {
                            engine.openWordEntry(entryId: active.topEntryId)
                        } label: {
                            Label("Word", systemImage: "book.fill")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.accentColor))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        engine.openKanjiDetail(codepoint: active.codepoint)
                    } label: {
                        Image(systemName: "character.book.closed")
                            .font(.caption2.weight(.semibold))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.primary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    Button {
                        engine.openFisheye(codepoint: active.codepoint)
                    } label: {
                        Image(systemName: "scope")
                            .font(.caption2.weight(.semibold))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.primary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            } else if let kanji = engine.activeKanji {
                let readings = (kanji.onReadings.prefix(2) + kanji.kunReadings.prefix(1)).joined(separator: "・")
                let speakTarget = kanji.kunReadings.first ?? kanji.onReadings.first ?? kanji.glyph
                HStack(spacing: 6) {
                    Text(kanji.glyph)
                        .font(.subheadline.weight(.bold))
                    if !readings.isEmpty && engine.recallMode != .hideKana {
                        Text("【\(readings)】")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                    }
                    Spacer()
                    SpeakerButton(text: speakTarget, variant: .compact, extraHelp: "Hear kanji reading")
                    Button {
                        engine.openKanjiDetail(codepoint: kanji.codepoint)
                    } label: {
                        Image(systemName: "character.book.closed")
                            .font(.caption2.weight(.semibold))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.primary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
                if engine.recallMode != .hideGloss {
                    Text(kanji.meanings.isEmpty ? "Tap any kanji above to highlight & preview" : kanji.meanings)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 7 : 9)
    }

    @ViewBuilder
    private func boundedHemisphereOverlay(
        side: UInt8,
        nodes: [FisheyeNode],
        w: CGFloat,
        h: CGFloat,
        centerDiameter: CGFloat
    ) -> some View {
        let isPadPortrait = w >= 600
        let sectorW: CGFloat = max(220, w - 16)
        let sectorH: CGFloat = max(240, min(h * 0.64, h - 156))
        let sectorX: CGFloat = w * 0.5
        let sectorY: CGFloat = side == 0 ? (8 + sectorH * 0.5) : (h - 8 - sectorH * 0.5)

        let headerH: CGFloat = 42
        let cellPitch: CGFloat = isPadPortrait ? 52 : 44
        let cols = max(5, min(9, Int(floor((sectorW - 28) / cellPitch))))
        let rowPitch: CGFloat = isPadPortrait ? 52 : 46
        let totalRows = Int(ceil(Double(nodes.count) / Double(cols)))
        let viewH = max(60, sectorH - headerH - 16)
        let contentH = CGFloat(totalRows) * rowPitch + 20
        let maxPanUp = max(0, contentH - viewH)
        let hasScrollbar = maxPanUp > 0
        let clampedPanY = min(18, max(-(maxPanUp + 18), sectorPanOffset.height))
        let baseBubble: CGFloat = isPadPortrait ? 40 : 34
        let hemiTrackTop: CGFloat = side == 0
            ? (headerH + 8)
            : min(sectorH - headerH - 68, sectorH * 0.44)
        let hemiTrackBottom: CGFloat = side == 0
            ? max(hemiTrackTop + 60, sectorH * 0.56)
            : (sectorH - headerH - 8)
        let hemiTrackH: CGFloat = max(56, hemiTrackBottom - hemiTrackTop)

        let oppW: CGFloat = min(440, max(240, w - 28))
        let oppCenterX: CGFloat = w * 0.5
        let oppCenterY: CGFloat = side == 0 ? (h - 62) : 64

        ZStack {
            ZStack(alignment: .topLeading) {
                BoundedHemisphereShape(side: side, cornerRadius: 24)
                    .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.regularMaterial))

                ZStack {
                    ForEach(Array(nodes.enumerated()), id: \.element.id) { idx, node in
                        let row = idx / cols
                        let col = idx % cols
                        let rawY = (side == 0 ? headerH + 8 : 16) + CGFloat(row) * rowPitch + rowPitch * 0.5 + clampedPanY

                        if rawY >= 12 && rawY <= sectorH - 12 {
                            // Taper width softly along the curved apex side
                            let curveDepth: CGFloat = side == 0
                                ? max(0, (rawY - sectorH * 0.42) / max(1, sectorH * 0.58))
                                : max(0, ((sectorH * 0.58) - rawY) / max(1, sectorH * 0.58))
                            let curveSpan = max(0.38, 1.0 - 0.56 * curveDepth * curveDepth)
                            let baseX = boundedHemisphereBaseX(
                                col: col,
                                cols: cols,
                                curveSpan: curveSpan,
                                sectorW: sectorW,
                                hasScrollbar: hasScrollbar
                            )

                            let edgeScale = max(0.76, 1.0 - 0.18 * curveDepth * curveDepth)
                            let lensScaleAndPos: (CGPoint, CGFloat, Double) = {
                                let tierBoost: CGFloat = node.commonalityTier == 0 ? 1.08 : (node.commonalityTier == 1 ? 1.0 : 0.92)
                                guard let fp = sectorFocusPoint else {
                                    return (CGPoint(x: baseX, y: rawY), edgeScale * tierBoost, max(0.76, 1.0 - 0.16 * Double(curveDepth)))
                                }
                                let dx = baseX - fp.x
                                let dy = rawY - fp.y
                                let dist = hypot(dx, dy)
                                let lensR: CGFloat = 116
                                if dist < lensR {
                                    let u = dist / lensR
                                    let falloff = cos(u * .pi * 0.5)
                                    let dome = falloff * falloff
                                    let mag = min(1.44, edgeScale * (1.0 + 0.48 * dome)) * tierBoost
                                    let push = 10.0 * sin(u * .pi) * falloff
                                    let px = dist > 0.5 ? baseX + (dx / dist) * push : baseX
                                    let py = dist > 0.5 ? rawY + (dy / dist) * push : rawY
                                    return (CGPoint(x: px, y: py), mag, 1.0)
                                } else {
                                    let farT = min(1.0, (dist - lensR) / 140.0)
                                    return (CGPoint(x: baseX, y: rawY), max(0.70, edgeScale * (1.0 - 0.12 * farT)) * tierBoost, max(0.64, 0.92 - 0.20 * Double(farT)))
                                }
                            }()

                            let pos = lensScaleAndPos.0
                            let sc = lensScaleAndPos.1
                            let op = lensScaleAndPos.2
                            let diam = baseBubble * sc
                            let isSelected = engine.selectedFisheyeNode?.id == node.id
                            let isHov = engine.hoveredFisheyeNode?.id == node.id
                            let active = isSelected || isHov

                            Button {
                                if isSelected {
                                    engine.openFisheye(codepoint: node.codepoint, recordHistory: true)
                                } else {
                                    djWithAnimation(reduceMotion, .spring(response: 0.22, dampingFraction: 0.82)) {
                                        engine.selectedFisheyeNode = node
                                    }
                                    triggerPortraitSelectionHaptic(for: node.id)
                                }
                            } label: {
                                VStack(spacing: 0) {
                                    Text(node.glyph)
                                        .font(.system(size: max(11, 15.0 * sc), weight: active ? .bold : .semibold))
                                        .foregroundStyle(.primary)
                                    if engine.showFisheyePercentages {
                                        Text(node.shareText)
                                            .font(.system(size: max(7.5, 8.2 * sc), weight: .semibold, design: .monospaced))
                                            .foregroundStyle(node.tierColor)
                                    }
                                }
                                .frame(width: diam, height: diam)
                                .background {
                                    Circle()
                                        .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                                        .overlay(Circle().fill(node.tierColor.opacity(active ? 0.36 : 0.18)))
                                        .overlay(
                                            Circle().strokeBorder(
                                                active ? Color.primary : node.tierColor.opacity(0.85),
                                                style: tierStrokeStyle(for: node.commonalityTier, highlighted: active)
                                            )
                                        )
                                }
                                .shadow(color: active ? node.tierColor.opacity(0.55) : Color.black.opacity(colorScheme == .dark ? 0.28 : 0.10), radius: active ? 8 : 4)
                            }
                            .buttonStyle(.plain)
                            .opacity(op)
                            .position(pos)
                            .zIndex(active ? 20 : Double(sc * 10.0))
                        }
                    }
                }
                .frame(width: sectorW, height: sectorH)
                .contentShape(BoundedHemisphereShape(side: side, cornerRadius: 24))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .local)
                        .onChanged { value in
                            guard !isDraggingSectorScrollbar else { return }
                            if hasScrollbar
                                && value.startLocation.x >= sectorW - 40
                                && value.startLocation.y >= hemiTrackTop - 8
                                && value.startLocation.y <= hemiTrackTop + hemiTrackH + 8
                            {
                                return
                            }
                            let newY = min(18, max(-(maxPanUp + 18), sectorDragBaseOffset.height + value.translation.height))
                            sectorPanOffset = CGSize(width: 0, height: newY)
                            sectorFocusPoint = value.location

                            var bestNode: FisheyeNode?
                            var bestDist: CGFloat = .greatestFiniteMagnitude
                            for (idx, node) in nodes.enumerated() {
                                let row = idx / cols
                                let col = idx % cols
                                let rawY = (side == 0 ? headerH + 8 : 16) + CGFloat(row) * rowPitch + rowPitch * 0.5 + newY
                                guard rawY >= 12 && rawY <= sectorH - 12 else { continue }
                                let curveDepth: CGFloat = side == 0
                                    ? max(0, (rawY - sectorH * 0.42) / max(1, sectorH * 0.58))
                                    : max(0, ((sectorH * 0.58) - rawY) / max(1, sectorH * 0.58))
                                let curveSpan = max(0.38, 1.0 - 0.56 * curveDepth * curveDepth)
                                let baseX = boundedHemisphereBaseX(
                                    col: col,
                                    cols: cols,
                                    curveSpan: curveSpan,
                                    sectorW: sectorW,
                                    hasScrollbar: hasScrollbar
                                )
                                let d = hypot(baseX - value.location.x, rawY - value.location.y)
                                if d <= 38 && d < bestDist {
                                    bestDist = d
                                    bestNode = node
                                }
                            }
                            if let bestNode, engine.selectedFisheyeNode?.id != bestNode.id {
                                engine.selectedFisheyeNode = bestNode
                                triggerPortraitSelectionHaptic(for: bestNode.id)
                            }
                        }
                        .onEnded { _ in
                            guard !isDraggingSectorScrollbar else { return }
                            let clamped = min(0, max(-maxPanUp, sectorPanOffset.height))
                            djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.82)) {
                                sectorPanOffset = CGSize(width: 0, height: clamped)
                                sectorDragBaseOffset = sectorPanOffset
                                sectorFocusPoint = nil
                            }
                            lastHapticNodeId = nil
                        }
                )

                // Header bar inside top/bottom hemisphere
                HStack(spacing: 8) {
                    Text(side == 0 ? "↑ Prefixes (\(nodes.count))" : "↓ Suffixes (\(nodes.count))")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 4)
                    Button {
                        collapseOverflow()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(label: "Close bounded hemisphere")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side == 0 ? .top : .bottom)

                // Touchable vertical scrollbar gutter along straight right edge when scrollable
                if hasScrollbar {
                    boundedSectorScrollbar(
                        edge: .trailing,
                        sectorW: sectorW,
                        trackTop: hemiTrackTop,
                        trackHeight: hemiTrackH,
                        viewHeight: viewH,
                        contentHeight: contentH,
                        maxPanUp: maxPanUp,
                        clampedPanY: clampedPanY
                    )
                }
            }
            .frame(width: sectorW, height: sectorH)
            .clipShape(BoundedHemisphereShape(side: side, cornerRadius: 24))
            .overlay(
                BoundedHemisphereShape(side: side, cornerRadius: 24)
                    .stroke(Color.cyan.opacity(0.45), lineWidth: 1.2)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.16), radius: 18, x: 0, y: 8)
            .position(x: sectorX, y: sectorY)

            oppositeHalfReadoutCard(width: oppW, onClose: collapseOverflow)
                .position(x: oppCenterX, y: oppCenterY)
        }
    }

    @ViewBuilder
    private func dockedHemisphereSheet(
        side: UInt8,
        nodes: [FisheyeNode],
        totalEstimate: Int,
        w: CGFloat,
        h: CGFloat,
        topClearance: CGFloat
    ) -> some View {
        let isPadPortrait = w >= 600
        let sheetW: CGFloat = max(240, w - 16)
        let sheetH: CGFloat = max(240, (h - topClearance) * 0.56)

        let tierOrder: [UInt8] = [0, 1, 2, 3]
        let tiers: [(UInt8, String, Color, [FisheyeNode])] = tierOrder.compactMap { tier in
            let matches = nodes.filter { $0.commonalityTier == tier }
            guard !matches.isEmpty else { return nil }
            return (tier, matches[0].tierLabel, matches[0].tierColor, matches)
        }

        let tileMin: CGFloat = isPadPortrait ? 46 : 42
        let innerGridWidth = max(120, sheetW - 28)
        let colCount = max(1, Int((innerGridWidth + 6) / (tileMin + 6)))

        VStack(spacing: 0) {
            if side == 0 { Spacer(minLength: 0) }

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(side == 0 ? "Prefixes (\(totalEstimate))" : "Suffixes (\(totalEstimate))")
                        .font(isPadPortrait ? .headline.weight(.bold) : .subheadline.weight(.bold))
                        .lineLimit(1)
                    if totalEstimate > nodes.count {
                        Text("top \(nodes.count)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        collapseOverflow()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(label: "Close drawer")
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 6)

                ScrollViewReader { proxy in
                    if !tiers.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(tiers, id: \.0) { tier, label, color, groupNodes in
                                    let isActive = sheetSelectedTier == tier
                                    Button {
                                        sheetSelectedTier = tier
                                        let targetId = "hemi-tier-\(tier)"
                                        if reduceMotion {
                                            proxy.scrollTo(targetId, anchor: .top)
                                        } else {
                                            withAnimation(.easeInOut(duration: 0.22)) {
                                                proxy.scrollTo(targetId, anchor: .top)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Circle().fill(color).frame(width: 6, height: 6)
                                            Text("\(label) (\(groupNodes.count))")
                                                .font(.caption2.weight(.semibold))
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(color.opacity(isActive ? 0.26 : 0.12)))
                                        .overlay(Capsule().strokeBorder(color.opacity(isActive ? 0.85 : 0.35), lineWidth: 1))
                                        .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 14)
                        }
                        .padding(.bottom, 6)
                    }

                    Divider().opacity(0.25)

                    ScrollView {
                        if tiers.isEmpty {
                            Text("No kanji")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        } else {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(tiers, id: \.0) { tier, label, color, groupNodes in
                                    let rows: [[FisheyeNode]] = stride(from: 0, to: groupNodes.count, by: colCount).map { start in
                                        Array(groupNodes[start..<min(start + colCount, groupNodes.count)])
                                    }
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            Text(label)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(color)
                                            Text("\(groupNodes.count)")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                        }

                                        VStack(spacing: 6) {
                                            ForEach(Array(rows.enumerated()), id: \.offset) { _, rowNodes in
                                                HStack(spacing: 6) {
                                                    ForEach(rowNodes) { node in
                                                        let isSel = engine.selectedFisheyeNode?.id == node.id
                                                        Button {
                                                            if isSel {
                                                                engine.openFisheye(codepoint: node.codepoint, recordHistory: true)
                                                            } else {
                                                                djWithAnimation(reduceMotion, .spring(response: 0.22, dampingFraction: 0.82)) {
                                                                    engine.selectedFisheyeNode = node
                                                                }
                                                                triggerPortraitSelectionHaptic(for: node.id)
                                                            }
                                                        } label: {
                                                            VStack(spacing: 1) {
                                                                Text(node.glyph)
                                                                    .font(.system(size: isPadPortrait ? 18 : 16, weight: isSel ? .bold : .semibold))
                                                                    .foregroundStyle(.primary)
                                                                if engine.showFisheyePercentages {
                                                                    Text(node.shareText)
                                                                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                                                        .foregroundStyle(node.tierColor)
                                                                        .lineLimit(1)
                                                                }
                                                            }
                                                            .frame(maxWidth: .infinity)
                                                            .frame(height: isPadPortrait ? 44 : 38)
                                                            .background(RoundedRectangle(cornerRadius: 8).fill(node.tierColor.opacity(isSel ? 0.34 : 0.14)))
                                                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isSel ? Color.primary : node.tierColor.opacity(0.60), lineWidth: isSel ? 1.8 : 1.0))
                                                            .contentShape(RoundedRectangle(cornerRadius: 8))
                                                        }
                                                        .buttonStyle(.plain)
                                                    }
                                                    if rowNodes.count < colCount {
                                                        ForEach(0..<(colCount - rowNodes.count), id: \.self) { _ in
                                                            Color.clear
                                                                .frame(maxWidth: .infinity)
                                                                .frame(height: isPadPortrait ? 44 : 38)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .id("hemi-tier-\(tier)")
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                        }
                    }
                }

                Divider().opacity(0.25)

                oppositeHalfReadoutCardFooter(compact: !isPadPortrait)
            }
            .frame(width: sheetW, height: sheetH)
            .background {
                RoundedRectangle(cornerRadius: 20)
                    .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.regularMaterial))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.28, highContrast: contrast == .increased), lineWidth: 1)
                    )
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.18), radius: 20, x: 0, y: 8)
            .padding(.top, side == 1 ? topClearance : 0)
            .padding(.bottom, side == 0 ? 8 : 0)

            if side != 0 { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func overflowTriggerButton(side: UInt8, totalOverflow: Int, shownCount: Int, anchor: CGPoint, compact: Bool = false) -> some View {
        let behavior = engine.fisheyeOverflowBehavior
        let isExpanded = (expandedOverflowSide == side && overflowStage > 0)
        let remaining = max(0, totalOverflow - shownCount)
        let badgeSize: CGFloat = compact ? 42 : 52

        Button {
            if behavior == .detailedList {
                collapseOverflow()
                portraitOverflowSheetSide = PortraitRailSideChoice(side: side)
                return
            }
            djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.78)) {
                if behavior == .radialFan {
                    if expandedOverflowSide != side || overflowStage == 0 {
                        expandedOverflowSide = side
                        overflowStage = 1
                        overflowPinnedByTap = true
                    } else if overflowStage == 1 && remaining > 0 {
                        overflowStage = 2
                        overflowPinnedByTap = true
                    } else if overflowStage == 2 && remaining > 0 {
                        overflowStage = 3
                        overflowPinnedByTap = true
                    } else {
                        collapseOverflow()
                    }
                } else {
                    if expandedOverflowSide == side && overflowStage > 0 {
                        collapseOverflow()
                    } else {
                        expandedOverflowSide = side
                        overflowStage = 1
                        overflowPinnedByTap = true
                        sectorPanOffset = .zero
                        sectorDragBaseOffset = .zero
                        sectorFocusPoint = nil
                        isDraggingSectorScrollbar = false
                        isHoveringSectorScrollbar = false
                        sectorScrollbarAnchorProgress = nil
                        sheetSelectedTier = nil
                        engine.isFisheyeChromeHidden = (behavior == .boundedSector)
                    }
                }
            }
        } label: {
            VStack(spacing: compact ? 0 : 1) {
                if behavior == .radialFan {
                    Text(!isExpanded ? "+\(totalOverflow)" : (remaining > 0 ? "+\(remaining)" : "All \(totalOverflow)"))
                        .font(compact ? .system(size: 11, weight: .bold) : .caption.bold())
                        .foregroundStyle(.primary)
                    Text(!isExpanded ? "more" : (remaining > 0 ? "expand" : "close"))
                        .font(.system(size: compact ? 8.5 : 10, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if behavior == .detailedList {
                    Text("+\(totalOverflow)")
                        .font(compact ? .system(size: 11, weight: .bold) : .caption.bold())
                        .foregroundStyle(.primary)
                    Text("list")
                        .font(.system(size: compact ? 8.5 : 10, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    Text(isExpanded ? "Close" : "+\(totalOverflow)")
                        .font(compact ? .system(size: 11, weight: .bold) : .caption.bold())
                        .foregroundStyle(.primary)
                    Text(isExpanded ? "list" : "more")
                        .font(.system(size: compact ? 8.5 : 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: badgeSize, height: badgeSize)
            .background(
                Circle().fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
            )
            .overlay(
                Circle()
                    .strokeBorder(
                        Color.cyan.opacity(0.85),
                        style: StrokeStyle(lineWidth: 1.5, dash: isExpanded ? [] : [3, 3])
                    )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.12), radius: 8)
        }
        .buttonStyle(.plain)
        .contentShape(Circle())
        .djAccessibleControl(
            label: isExpanded
                ? (behavior == .radialFan && remaining > 0 ? "Expand \(side == 0 ? "prefix" : "suffix") overflow (\(remaining) left)" : "Close \(side == 0 ? "prefix" : "suffix") overflow")
                : "Show \(totalOverflow) more \(side == 0 ? "prefix" : "suffix") kanji"
        )
        .help(isExpanded ? "Tap to close overflow view" : "Tap to explore all \(totalOverflow) more kanji (\(behavior.label))")
        .position(anchor)
        .zIndex(45)
    }

    private func computeOverflowFan(
        side: UInt8,
        stage: Int,
        anchor: CGPoint,
        extraItems: [FisheyeNode] = [],
        fanDownward: Bool = false,
        inwardDirX: CGFloat? = nil
    ) -> OverflowFanLayout {
        let allItems = extraItems + engine.overflowPreviewNodes.filter { $0.side == side }
        let maxRings: Int = {
            switch stage {
            case 1: return 2
            case 2: return 4
            default: return 99
            }
        }()

        let dir: CGFloat = inwardDirX ?? ((side == 0) ? 1.0 : -1.0)
        let dirY: CGFloat = fanDownward ? -1.0 : 1.0
        let arcSpanDeg: CGFloat = 84.0
        let arcSpanRad: CGFloat = arcSpanDeg * .pi / 180.0
        let minArcSpacing: CGFloat = 40.0

        var rings: [[FisheyeNode]] = []
        var cursor = 0
        var ringIdx = 0
        while cursor < allItems.count && ringIdx < maxRings {
            let r = 68.0 + CGFloat(ringIdx) * 43.0
            let cap = max(3, Int(floor((r * arcSpanRad) / minArcSpacing)))
            let end = min(allItems.count, cursor + cap)
            rings.append(Array(allItems[cursor..<end]))
            cursor = end
            ringIdx += 1
        }

        var placed: [OverflowPlacedBubble] = []
        var outerRadius: CGFloat = 68.0

        for (rIdx, ringNodes) in rings.enumerated() {
            let r = 68.0 + CGFloat(rIdx) * 43.0
            outerRadius = r
            let count = ringNodes.count
            for (i, node) in ringNodes.enumerated() {
                let t = count <= 1 ? 0.5 : CGFloat(i) / CGFloat(count - 1)
                let angleDeg = -86.0 + t * arcSpanDeg
                let rad = angleDeg * .pi / 180.0
                let pos = CGPoint(
                    x: anchor.x + dir * cos(rad) * r,
                    y: anchor.y + dirY * sin(rad) * r
                )
                placed.append(OverflowPlacedBubble(node: node, pos: pos))
            }
        }

        return OverflowFanLayout(placed: placed, maxRadius: outerRadius, totalAvailable: allItems.count)
    }

    private func collapseOverflow() {
        if expandedOverflowSide != nil || overflowStage != 0 || overflowPinnedByTap || engine.isFisheyeChromeHidden {
            djWithAnimation(reduceMotion, .spring(response: 0.24, dampingFraction: 0.82)) {
                expandedOverflowSide = nil
                overflowStage = 0
                overflowPinnedByTap = false
                overflowPointerPos = nil
                hoveredOverflowPos = nil
                sectorPanOffset = .zero
                sectorDragBaseOffset = .zero
                sectorFocusPoint = nil
                isDraggingSectorScrollbar = false
                isHoveringSectorScrollbar = false
                isHoveringBoundedSector = false
                sectorScrollbarAnchorProgress = nil
                sheetSelectedTier = nil
                engine.isFisheyeChromeHidden = false
            }
        }
    }

    private func legendDot(color: Color, label: String, help: String? = nil) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).foregroundStyle(.secondary)
        }
        .help(help ?? "")
    }
}

// MARK: - Word Cosmos View (Randomized Prevalence Bubble Cloud)

/// A deterministic, seed-driven RNG (splitmix64) so the cloud re-flows to a
/// *new* but *stable* arrangement on every dice-roll instead of jumping to a
/// fresh random layout on each re-render.
private struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func fraction() -> Double {
        Double(next() & 0xFFFFFFFF) / Double(0xFFFFFFFF)
    }
}

/// Halton low-discrepancy sequence — even 2D coverage with no rejection cost,
/// used as the base of the "Cloud" Poisson-ish scatter.
private func halton(_ index: Int, base: Int) -> Double {
    var f = 1.0
    var r = 0.0
    var i = index
    while i > 0 {
        f /= Double(base)
        r += f * Double(i % base)
        i /= base
    }
    return r
}

/// One placed bubble: a sampled word with its deterministic position + tier.
private struct CosmosBubble: Identifiable {
    let word: WordHit
    var id: UInt32 { word.id }
    let pos: CGPoint
    let ratio: Double
    let color: Color
    let tierLabel: String
    let rankStr: String
    let hasKanji: Bool
    let diameter: CGFloat
}

/// Lay the current sample out for a given layout + seed + canvas.
/// `cloud` = Halton-jittered scatter; `constellation` = concentric rings by tier.
private func cosmosLayout(
    words: [WordHit],
    seed: UInt64,
    layout: WordCosmosLayout,
    colorFor: (WordHit) -> Color,
    w: CGFloat,
    h: CGFloat,
    topMargin: CGFloat = 78
) -> [CosmosBubble] {
    guard w > 0, h > 0, !words.isEmpty else { return [] }

    let bottomMargin: CGFloat = 96   // clears the bottom inspector ribbon
    let sideMargin: CGFloat = 56
    let minDim = min(w, h)

    // Shrink bubble footprint as the sample grows so a 300-word roll stays legible.
    let countFactor = pow(50.0 / Double(max(1, words.count)), 0.35)
    let base = minDim * 0.135 * CGFloat(countFactor)

    var rng = SeededRNG(seed: seed)
    var bubbles: [CosmosBubble] = []
    bubbles.reserveCapacity(words.count)

    if layout == .constellation {
        let cx = w * 0.5
        let cy = topMargin + (h - topMargin - bottomMargin) * 0.5
        let maxR = minDim * 0.40

        // Group words into the six tier rings (ring 0 = innermost = most common).
        var rings: [[WordHit]] = Array(repeating: [], count: 6)
        for word in words {
            let info = CosmosTierInfo.of(word)
            let t = max(0.0, min(1.0, (info.ratio - 0.16) / (1.0 - 0.16))) // 1 = inner
            let ring = Int((1.0 - t) * 5.999)
            rings[max(0, min(5, ring))].append(word)
        }

        for (ring, group) in rings.enumerated() where !group.isEmpty {
            var ordered = group
            ordered.shuffle(using: &rng)
            let r = maxR * (CGFloat(ring) / 5.0 + 0.14)
            let n = ordered.count
            for (i, word) in ordered.enumerated() {
                let info = CosmosTierInfo.of(word)
                let angle = (2 * .pi * CGFloat(i) / CGFloat(n)) + rng.fraction() * 0.35
                let jitter = 1.0 + (rng.fraction() - 0.5) * 0.12
                let pos = CGPoint(x: cx + cos(angle) * r * CGFloat(jitter),
                                  y: cy + sin(angle) * r * CGFloat(jitter))
                bubbles.append(CosmosBubble(
                    word: word,
                    pos: pos,
                    ratio: info.ratio,
                    color: colorFor(word),
                    tierLabel: info.label,
                    rankStr: info.rankStr,
                    hasKanji: word.firstKanjiCodepoint != nil,
                    diameter: max(22, base * CGFloat(info.ratio))
                ))
            }
        }
    } else {
        let innerW = max(1, w - sideMargin * 2)
        let innerH = max(1, h - topMargin - bottomMargin)
        for (i, word) in words.enumerated() {
            let info = CosmosTierInfo.of(word)
            let hx = halton(i + 1, base: 2)
            let hy = halton(i + 1, base: 3)
            let jx = (rng.fraction() - 0.5) * 0.16
            let jy = (rng.fraction() - 0.5) * 0.16
            let x = sideMargin + innerW * min(1.0, max(0.0, hx + jx))
            let y = topMargin + innerH * min(1.0, max(0.0, hy + jy))
            bubbles.append(CosmosBubble(
                word: word,
                pos: CGPoint(x: x, y: y),
                ratio: info.ratio,
                color: colorFor(word),
                tierLabel: info.label,
                rankStr: info.rankStr,
                hasKanji: word.firstKanjiCodepoint != nil,
                diameter: max(22, base * CGFloat(info.ratio))
            ))
        }
    }

    return bubbles
}

struct WordCosmosView: View {
    @ObservedObject var engine: DaiJishowEngine

    @State private var pointerPos: CGPoint?
    @State private var hoveredWord: WordHit?
    @State private var selectedWord: WordHit?

    @State private var controlBarHeight: CGFloat = 62
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var activeWord: WordHit? { hoveredWord ?? selectedWord }

    var body: some View {
        GeometryReader { viewGeo in
            let availableWidth = viewGeo.size.width
            ZStack {
                if engine.wordCosmosMode == .ranked {
                    rankedListView(availableWidth: availableWidth)
                } else {
                    cosmosCloudView
                }
            }
            .frame(width: viewGeo.size.width, height: viewGeo.size.height)
            .overlay(alignment: .top) {
                controlBar(availableWidth: availableWidth)
            }
            .overlay(alignment: .bottom) {
                if engine.wordCosmosMode == .cosmos {
                    inspectorRibbon(availableWidth: availableWidth)
                }
            }
        }
    }

    // MARK: - Cosmos / Constellation cloud

    @ViewBuilder
    private var cosmosCloudView: some View {
        GeometryReader { geo in
            let cloudTopMargin = max(78, controlBarHeight + 16)
            let bubbles = cosmosLayout(
                words: engine.wordCosmosWords,
                seed: engine.wordCosmosSeed,
                layout: engine.wordCosmosLayout,
                colorFor: { engine.cosmosColor(for: $0) },
                w: geo.size.width,
                h: geo.size.height,
                topMargin: cloudTopMargin
            )

            ZStack {
                if engine.wordCosmosLayout == .constellation {
                    constellationGuides(w: geo.size.width, h: geo.size.height, topMargin: cloudTopMargin)
                }

                if bubbles.isEmpty {
                    emptyState
                } else {
                    ForEach(bubbles) { b in
                        bubble(for: b)
                    }
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        pointerPos = value.location
                        var best: CosmosBubble?
                        var bestDist: CGFloat = .greatestFiniteMagnitude
                        for b in bubbles {
                            let d = hypot(b.pos.x - value.location.x, b.pos.y - value.location.y)
                            let hitR = b.diameter * 0.65
                            if d <= hitR && d < bestDist {
                                bestDist = d
                                best = b
                            }
                        }
                        if let found = best {
                            selectedWord = found.word
                        }
                    }
                    .onEnded { _ in
                        pointerPos = nil
                    }
            )
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    pointerPos = loc
                    var best: CosmosBubble?
                    var bestDist: CGFloat = .greatestFiniteMagnitude
                    for b in bubbles {
                        let d = hypot(b.pos.x - loc.x, b.pos.y - loc.y)
                        let hitR = b.diameter * 0.62
                        if d <= hitR && d < bestDist {
                            bestDist = d
                            best = b
                        }
                    }
                    if hoveredWord?.id != best?.word.id {
                        hoveredWord = best?.word
                    }
                case .ended:
                    pointerPos = nil
                    withAnimation(.easeOut(duration: 0.15)) {
                        hoveredWord = nil
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bubble(for b: CosmosBubble) -> some View {
        let isHovered = (hoveredWord?.id == b.id)
        let isSelected = (selectedWord?.id == b.id)
        let isActive = isHovered || isSelected
        let diameter = b.diameter

        // Fisheye lens: magnify bubbles near the pointer with a cosine bell (disabled if Reduce Motion)
        let lensScale: CGFloat = {
            guard !reduceMotion, let p = pointerPos else { return 1.0 }
            let d = hypot(b.pos.x - p.x, b.pos.y - p.y)
            let reach = diameter + 96
            if d < reach {
                let t = cos((d / reach) * (.pi / 2.0))
                return 1.0 + 0.55 * t * t
            }
            return 1.0
        }()
        let scaled = diameter * lensScale
        let fontSize = max(10, scaled * 0.34)
        let showKana = b.hasKanji && !b.word.kanaHead.isEmpty
            && engine.recallMode != .hideKana && scaled >= 38
        let nonColorTag: String? = {
            guard scaled >= 38 else { return nil }
            switch engine.wordCosmosColorMode {
            case .jlpt:
                if let jlpt = engine.derivedDifficultyChips(for: b.word).jlptLevel {
                    return "N\(jlpt)"
                }
                return nil
            case .grade:
                if let g = engine.derivedDifficultyChips(for: b.word).gradeLevel {
                    return "G\(g)"
                }
                return nil
            case .prevalence:
                return nil
            }
        }()
        let strokeStyle = b.hasKanji
            ? StrokeStyle(lineWidth: isActive ? 2.4 : 1.5)
            : StrokeStyle(lineWidth: isActive ? 2.2 : 1.3, dash: [3, 2.5])

        VStack(spacing: 1) {
            Text(b.word.displayHeadword)
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if showKana {
                Text(b.word.kanaHead)
                    .font(.system(size: max(10, fontSize * 0.36), weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else if let tag = nonColorTag {
                Text(tag)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(b.color)
            }
        }
        .frame(width: scaled, height: scaled)
        .background {
            Circle()
                .fill(reduceTransparency ? AnyShapeStyle(DJTheme.solidGlassFallbackFill(for: colorScheme)) : AnyShapeStyle(.ultraThinMaterial))
                .overlay(Circle().fill(b.color.opacity(isActive ? 0.34 : 0.18)))
                .overlay(
                    Circle().strokeBorder(
                        isActive ? Color.primary : b.color.opacity(0.82),
                        style: strokeStyle
                    )
                )
        }
        .shadow(color: b.color.opacity(isActive ? 0.5 : 0.14), radius: isActive ? 12 : 6)
        .contentShape(Circle())
        .focusable(interactions: .activate)
        .djAccessibleControl(
            label: b.word.kanaHead.isEmpty ? "\(b.word.displayHeadword), \(b.tierLabel)" : "\(b.word.displayHeadword), \(b.word.kanaHead), \(b.tierLabel)",
            hint: isSelected ? "Open detailed word entry" : "Select word",
            value: b.word.primaryGloss,
            selected: isSelected,
            isButton: true
        )
        // Tap selects immediately (zero gesture timeout); tapping the selected bubble opens it.
        .onTapGesture {
            if selectedWord?.id == b.word.id {
                djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.82)) {
                    engine.openWordFromCosmos(b.word)
                }
            } else {
                djWithAnimation(reduceMotion, .spring(response: 0.24, dampingFraction: 0.82)) {
                    selectedWord = b.word
                }
            }
        }
        .position(b.pos)
        .zIndex(isActive ? 30 : 10 + Double(b.ratio))
        .transition(.scale(scale: 0.3).combined(with: .opacity))
    }

    @ViewBuilder
    private func constellationGuides(w: CGFloat, h: CGFloat, topMargin: CGFloat) -> some View {
        let cx = w * 0.5
        let cy = topMargin + (h - topMargin - 96) * 0.5
        let maxR = min(w, h) * 0.40
        ZStack {
            ForEach(0...5, id: \.self) { ring in
                Circle()
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    .frame(
                        width: maxR * 2 * (CGFloat(ring) / 5.0 + 0.14),
                        height: maxR * 2 * (CGFloat(ring) / 5.0 + 0.14)
                    )
                    .position(x: cx, y: cy)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 44, weight: .thin))
                .foregroundStyle(.secondary)
            Text("The cloud is empty")
                .font(.title2.weight(.semibold))
            Text("Roll the dice to summon a randomized cloud of words")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                    engine.diceRollWordCosmos()
                }
            } label: {
                Label("Roll the Dice", systemImage: "dice")
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(30)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
        )
    }

    // MARK: - Ranked "words by prevalence" list

    @ViewBuilder
    private func rankedListView(availableWidth: CGFloat) -> some View {
        let sorted = engine.wordCosmosWords.sorted { $0.freqRank < $1.freqRank }
        let compactRows = availableWidth < 920
        ScrollView {
            LazyVStack(alignment: .leading, spacing: compactRows ? 8 : 4) {
                ForEach(Array(sorted.enumerated()), id: \.element.id) { index, word in
                    rankedRow(word: word, rank: index + 1, compact: compactRows)
                }
            }
            .padding(compactRows ? 10 : 16)
            .textSelection(.enabled)
        }
        .padding(.top, controlBarHeight + 14)   // clear the control bar even when wrapped
        .padding(.horizontal, compactRows ? 8 : 16)
    }

    @ViewBuilder
    private func rankedRow(word: WordHit, rank: Int, compact: Bool) -> some View {
        let info = CosmosTierInfo.of(word)
        let chips = engine.derivedDifficultyChips(for: word)
        let badgeCluster = HStack(spacing: 6) {
            Text("\(info.label) · \(info.rankStr)")
                .font(.caption2.weight(.bold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(info.color.opacity(0.2)))
                .foregroundStyle(info.color)
                .help("\(info.label) — corpus frequency rank \(info.rankStr).")

            if let n = chips.jlptLevel {
                let jlptColor = DaiJishowEngine.cosmosJlptRamp(n)
                Text("N\(n)")
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(jlptColor.opacity(0.22)))
                    .foregroundStyle(jlptColor)
                    .help("JLPT N\(n) — \(DaiJishowEngine.jlptLevelDescription(n)) (the word's hardest head kanji.)")
            }

            if let g = chips.gradeLevel {
                let gradeColor = DaiJishowEngine.cosmosGradeRamp(g)
                Text("G\(g)")
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(gradeColor.opacity(0.22)))
                    .foregroundStyle(gradeColor)
                    .help("Grade \(g) — the school year the word's hardest head kanji is typically taught.")
            }
        }
        .fixedSize(horizontal: true, vertical: false)

        let actionsCluster = HStack(spacing: 8) {
            SpeakerButton(
                text: word.kanaHead.isEmpty ? word.displayHeadword : word.kanaHead,
                variant: .compact,
                extraHelp: "Hear pronunciation"
            )

            BookmarkDeckControl(
                engine: engine,
                studyStore: engine.studyStore,
                item: engine.studyItem(for: word),
                compact: true
            )

            Button {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                    engine.openWordFromCosmos(word)
                }
            } label: {
                Label("Open", systemImage: "book.fill")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)

            if word.firstKanjiCodepoint != nil {
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                        engine.pivotCosmosToKanjiFisheye(word)
                    }
                } label: {
                    Image(systemName: "scope")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.primary.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .djAccessibleControl(label: "Open Kanji Fisheye for \(word.displayHeadword)")
            }
        }
        .fixedSize(horizontal: true, vertical: false)

        Group {
            if compact {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("#\(rank)")
                            .font(.caption.monospaced().weight(.bold))
                            .foregroundStyle(.secondary)
                        Text(word.displayHeadword)
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        if engine.recallMode != .hideKana && !word.kanaHead.isEmpty {
                            Text(word.kanaHead)
                                .font(.subheadline)
                                .foregroundStyle(Color.accentColor)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    if engine.recallMode != .hideGloss && !word.primaryGloss.isEmpty {
                        Text(word.primaryGloss)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 6) {
                        badgeCluster
                        actionsCluster
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
            } else {
                HStack(spacing: 12) {
                    Text("#\(rank)")
                        .font(.caption.monospaced().weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)

                    Text(word.displayHeadword)
                        .font(.title3.weight(.bold))
                        .lineLimit(1)
                        .frame(minWidth: 90, alignment: .leading)

                    if engine.recallMode != .hideKana {
                        Text(word.kanaHead)
                            .font(.subheadline)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .frame(minWidth: 96, alignment: .leading)
                    }

                    if engine.recallMode != .hideGloss {
                        Text(word.primaryGloss)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer(minLength: 4)
                    }

                    badgeCluster
                        .layoutPriority(1)
                    actionsCluster
                        .layoutPriority(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill((hoveredWord?.id == word.id) ? Color.primary.opacity(0.06) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                engine.openWordFromCosmos(word)
            }
        }
        .onHover { inside in
            if inside { hoveredWord = word }
        }
    }

    // MARK: - Top control bar

    private func controlBar(availableWidth: CGFloat) -> some View {
        let cosmosCompact = availableWidth < 1180
        let hidePickerLabels = availableWidth < 1280

        return WrappingHStack(alignment: .center, horizontalSpacing: 10, verticalSpacing: 8) {
            let layoutPicker = Picker("Layout", selection: $engine.wordCosmosLayout) {
                ForEach(WordCosmosLayout.allCases) { l in
                    Text(l.label).tag(l)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .opacity(engine.wordCosmosMode == .cosmos ? 1 : 0.35)
            .help("Layout: Constellation or Cloud")

            if hidePickerLabels {
                layoutPicker.labelsHidden().accessibilityLabel("Layout")
            } else {
                layoutPicker
            }

            let viewPicker = Picker("View", selection: $engine.wordCosmosMode) {
                ForEach(WordCosmosMode.allCases) { m in
                    Text(m == .cosmos ? "Cloud" : "Ranked").tag(m)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("View: Cloud bubbles or Ranked frequency list")

            if hidePickerLabels {
                viewPicker.labelsHidden().accessibilityLabel("View Mode")
            } else {
                viewPicker
            }

            let tierPicker = Picker("Tier", selection: $engine.wordCosmosTier) {
                ForEach(WordCosmosTier.allCases) { t in
                    Text(t.label).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .onChange(of: engine.wordCosmosTier) { _, new in
                engine.setWordCosmosTier(new)
            }
            .help("Tier: Core, Common, or All corpus words")

            if hidePickerLabels {
                tierPicker.labelsHidden().accessibilityLabel("Frequency Tier")
            } else {
                tierPicker
            }

            Menu {
                ForEach([50, 150, 300], id: \.self) { count in
                    Button("Sample \(count) words") {
                        engine.sampleWordCosmos(count: count)
                    }
                }
            } label: {
                if cosmosCompact {
                    HStack(spacing: 4) {
                        Image(systemName: "number")
                        Text("\(engine.wordCosmosCount)")
                            .monospacedDigit()
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(.ultraThinMaterial))
                } else {
                    Label("\(engine.wordCosmosCount) words", systemImage: "number")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.ultraThinMaterial))
                }
            }
            .djBorderlessMenu()
            .fixedSize()
            .help("Sample size — how many words to draw into the cloud (50 / 150 / 300)")

            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                    engine.diceRollWordCosmos()
                }
            } label: {
                if cosmosCompact {
                    Image(systemName: "dice")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.accentColor))
                        .foregroundStyle(.white)
                } else {
                    Label("Roll", systemImage: "dice")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.accentColor))
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .fixedSize()
            .djAccessibleControl(label: "Roll New Word Sample", hint: "Shuffle a new randomized sample of words")
            .help("Re-roll a fresh randomized sample")

            Toggle(isOn: Binding(
                get: { engine.includeNames },
                set: { engine.setNamesIncluded($0, userInitiated: true) }
            )) {
                Text("Names").font(.caption.weight(.semibold))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .fixedSize()

            Menu {
                ForEach(WordCosmosColorMode.allCases) { mode in
                    Button(mode.label) {
                        engine.wordCosmosColorMode = mode
                    }
                }
            } label: {
                if cosmosCompact {
                    Image(systemName: "paintpalette")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.ultraThinMaterial))
                } else {
                    Label("Color: \(engine.wordCosmosColorMode.label)", systemImage: "paintpalette")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.ultraThinMaterial))
                }
            }
            .djBorderlessMenu()
            .fixedSize()
            .help("Tint bubbles by prevalence, JLPT level, or kanji grade")

            cosmosLegend
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .djGlassCapsule()
        }
        .frame(maxWidth: max(1, availableWidth - (availableWidth < 640 ? 20 : 32)))
        .padding(.horizontal, availableWidth < 640 ? 12 : 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .opacity(0.65)
                .background(
                    GeometryReader { barGeo in
                        Color.clear
                            .onAppear { controlBarHeight = barGeo.size.height + 8 }
                            .onChange(of: barGeo.size.height) { _, newH in controlBarHeight = newH + 8 }
                    }
                )
        )
        .padding(.horizontal, availableWidth < 640 ? 10 : 16)
        .padding(.top, 8)
    }

    /// The colour legend, matched to the active `wordCosmosColorMode`: the
    /// frequency tiers for `prevalence`, a green→red N5…N1 ramp for JLPT, and a
    /// light→deep slate ramp for grade. Kana-only words always show a neutral dot.
    @ViewBuilder
    private var cosmosLegend: some View {
        switch engine.wordCosmosColorMode {
        case .prevalence:
            HStack(spacing: 10) {
                legendDot(color: Color.purple, label: "Names",
                          help: "Names — proper names (人名), tinted purple.")
                legendDot(color: Color(red: 0.22, green: 0.74, blue: 0.97), label: "Core",
                          help: "Core — overall frequency rank ≤ 2,500; the most common words.")
                legendDot(color: Color(red: 0.20, green: 0.83, blue: 0.60), label: "Jōyō",
                          help: "Jōyō — overall frequency rank ≤ 12,000; common modern-use words.")
                legendDot(color: Color(red: 0.98, green: 0.75, blue: 0.14), label: "Std",
                          help: "Standard — outside the Jōyō band but still in everyday written use.")
                legendDot(color: Color(red: 0.65, green: 0.55, blue: 0.98), label: "Lit",
                          help: "Literary — rare, classical, or literary-register words.")
            }
            .help("Bubble colours by prevalence tier. Hover any dot for its meaning — the labels hide when the window is narrow, so the dots alone carry the legend.")
        case .jlpt:
            HStack(spacing: 10) {
                legendDot(color: DaiJishowEngine.cosmosJlptRamp(5), label: "N5",
                          help: "JLPT N5 — \(DaiJishowEngine.jlptLevelDescription(5))")
                legendDot(color: DaiJishowEngine.cosmosJlptRamp(4), label: "N4",
                          help: "JLPT N4 — \(DaiJishowEngine.jlptLevelDescription(4))")
                legendDot(color: DaiJishowEngine.cosmosJlptRamp(3), label: "N3",
                          help: "JLPT N3 — \(DaiJishowEngine.jlptLevelDescription(3))")
                legendDot(color: DaiJishowEngine.cosmosJlptRamp(2), label: "N2",
                          help: "JLPT N2 — \(DaiJishowEngine.jlptLevelDescription(2))")
                legendDot(color: DaiJishowEngine.cosmosJlptRamp(1), label: "N1",
                          help: "JLPT N1 — \(DaiJishowEngine.jlptLevelDescription(1))")
                legendDot(color: Color(white: 0.62), label: "Kana",
                          help: "Kana-only words (no head kanji) carry a neutral dot — they have no JLPT band.")
            }
            .help("Bubble colours by JLPT level (green→red, N5→N1) from each word's hardest head kanji. Hover any dot for what that level covers — the labels hide when the window is narrow.")
        case .grade:
            HStack(spacing: 9) {
                legendDot(color: DaiJishowEngine.cosmosGradeRamp(1), label: "G1",
                          help: "Grade 1 — the earliest band; the word's hardest head kanji is taught in 1st grade of elementary school (小学 1年生), i.e. the most basic kanji.")
                legendDot(color: DaiJishowEngine.cosmosGradeRamp(4), label: "G4",
                          help: "Grade 4 — a mid band by the school year the head kanji is first taught.")
                legendDot(color: DaiJishowEngine.cosmosGradeRamp(7), label: "G7",
                          help: "Grade 7 — a later band; in KANJIDIC2 grade 7 marks high-school (高校) kanji.")
                legendDot(color: DaiJishowEngine.cosmosGradeRamp(10), label: "G10",
                          help: "Grade 10 — the latest band; the word's hardest head kanji is taught well into school (grades 8–10 are Jōyō/Jinmeiyō/variant, not a single year).")
                legendDot(color: Color(white: 0.55), label: "Kana",
                          help: "Kana-only words (no head kanji) carry a neutral dot — they have no grade.")
            }
            .help("Bubble colours by head-kanji study grade (light→deep slate, G1→G10): earlier grades (G1, light) are the most basic kanji, later grades (G10, deep) the most advanced. Hover any dot for its meaning — the labels hide when the window is narrow.")
        }
    }

    // MARK: - Bottom inspector ribbon

    @ViewBuilder
    private func inspectorRibbon(availableWidth: CGFloat) -> some View {
        let stackedRibbon = availableWidth < 680
        let compactRibbon = availableWidth < 920
        HStack(alignment: .bottom, spacing: 14) {
            Spacer(minLength: 0)

            if let word = activeWord {
                let info = CosmosTierInfo.of(word)
                // The pill reflects the active colour mode: the frequency tier for
                // `prevalence`, otherwise the word's derived JLPT level / grade.
                let pillColor = engine.cosmosColor(for: word)
                let pillText = engine.wordCosmosColorMode == .prevalence
                    ? "\(info.label) • \(info.rankStr)"
                    : engine.cosmosDifficultyLabel(for: word)
                let infoCluster = VStack(alignment: .leading, spacing: 3) {
                    WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 4) {
                        Text(word.displayHeadword)
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        if engine.recallMode != .hideKana && !word.kanaHead.isEmpty {
                            Text("(\(word.kanaHead))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Text(pillText)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(pillColor.opacity(0.22)))
                            .foregroundStyle(pillColor)
                            .fixedSize()
                    }
                    if engine.recallMode != .hideGloss {
                        Text(word.primaryGloss.isEmpty ? "Tap to open the Detailed view" : word.primaryGloss)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(stackedRibbon ? 2 : 1)
                    }
                }
                let actionCluster = WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 6) {
                    SpeakerButton(
                        text: word.kanaHead.isEmpty ? word.displayHeadword : word.kanaHead,
                        variant: .compact,
                        extraHelp: "Hear pronunciation"
                    )
                    .fixedSize()

                    BookmarkDeckControl(
                        engine: engine,
                        studyStore: engine.studyStore,
                        item: engine.studyItem(for: word),
                        compact: true
                    )
                    .fixedSize()

                    Button {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                            engine.openWordFromCosmos(word)
                        }
                    } label: {
                        Label("Detailed", systemImage: "book.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color.accentColor))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()

                    if word.firstKanjiCodepoint != nil {
                        Button {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                                engine.pivotCosmosToKanjiFisheye(word)
                            }
                        } label: {
                            Label(compactRibbon ? "Fisheye" : "Kanji Fisheye", systemImage: "scope")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.primary.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }
                }

                GlassCard(cornerRadius: 18) {
                    Group {
                        if stackedRibbon {
                            VStack(alignment: .leading, spacing: 10) {
                                infoCluster
                                actionCluster
                            }
                        } else {
                            HStack(spacing: compactRibbon ? 10 : 12) {
                                infoCluster
                                actionCluster
                            }
                        }
                    }
                    .padding(.horizontal, compactRibbon ? 14 : 18)
                    .padding(.vertical, 11)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Text("Hover or drag to preview · Tap once to select · Tap again to open Detailed")
                    .font(stackedRibbon ? .caption : .subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(stackedRibbon ? 2 : 1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, stackedRibbon ? 14 : 16)
                    .padding(.vertical, stackedRibbon ? 8 : 10)
                    .djGlassCapsule()
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, stackedRibbon ? 12 : (availableWidth < 960 ? 20 : 64))
        .padding(.bottom, 16)
    }

    private func legendDot(color: Color, label: String, help: String? = nil) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).foregroundStyle(.secondary)
        }
        .help(help ?? "")
    }
}

// MARK: - Word Entry Cockpit View (Reader + Cockpit Modes)

struct WordEntryView: View {
    @ObservedObject var engine: DaiJishowEngine
    let entry: EntryDetail

    @State private var showAllSentences: Bool = false

    // Top-10 expansion toggles for the cockpit pill lists (compounds + homonyms).
    // Reset when the active entry changes so each word starts collapsed.
    @State private var showAllPrefixCompounds: Bool = false
    @State private var showAllSuffixCompounds: Bool = false
    @State private var showAllHomonyms: Bool = false

    @State private var selectedCollocation: CollocationPattern? = nil
    @State private var showCollocationGuide: Bool = false
    @State private var peekedGloss: Bool = false
    @State private var peekedKana: Bool = false
    @State private var copiedInflectionId: String? = nil
    @State private var entryToast: String? = nil
    @State private var pendingExport: DJExportRequest? = nil
    @State private var isExportPresented: Bool = false
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private var isCompactWidth: Bool {
        #if os(macOS)
        return false
        #else
        return horizontalSizeClass == .compact
        #endif
    }

    private func isCardCompact(for availableWidth: CGFloat) -> Bool {
        isCompactWidth || availableWidth < 520
    }

    private var insights: WordLexicalInsights {
        if let active = engine.activeWordInsights, active.entryId == entry.header.id {
            return active
        }
        return engine.ensureWordInsights(for: entry)
    }

    private var pitchContour: PitchAccentContour? {
        guard engine.recallMode != .hideKana || peekedKana else { return nil }
        // Render the trailing が particle only for nouns (posMask bit0); it reads
        // ungrammatically after conjugated verbs/adjectives (taberu-ga, takai-ga).
        let isNoun = (entry.header.posMask & 1) != 0
        return PitchAccentContour.build(kana: entry.header.kanaHead, pitchAccent: entry.header.pitchAccent, showParticle: isNoun)
    }

    private var activeSentences: [SentenceItem] {
        entry.sentences.isEmpty ? insights.fallbackSentences : entry.sentences
    }

    private var displayedSentences: [SentenceItem] {
        guard let col = selectedCollocation else { return activeSentences }
        let cleanParticle = col.pattern
            .replacingOccurrences(of: "〜", with: "")
            .replacingOccurrences(of: entry.header.displayHeadword, with: "")
            .replacingOccurrences(of: insights.fallbackSourceWord ?? "", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanParticle.isEmpty else { return activeSentences }
        let matched = activeSentences.filter { $0.jpText.contains(cleanParticle) }
        return matched.isEmpty ? activeSentences : matched
    }

    private var hideKanaActive: Bool {
        engine.recallMode == .hideKana && !peekedKana
    }

    private var hideGlossActive: Bool {
        engine.recallMode == .hideGloss && !peekedGloss
    }

    /// The headline meaning — the most-common sense's gloss — shown at the top of
    /// the hero card beside the headword. Respects the gloss-language picker
    /// (EN / 国語 / Both) and is hidden in Hide-Gloss recall mode so the
    /// self-quiz stays honest.
    private var primaryTranslation: String? {
        guard !hideGlossActive else { return nil }
        let mode = engine.glossLanguageMode
        let showEn = (mode == .english || mode == .both || !entry.hasJapaneseGlosses)
        let showJa = (mode == .japanese || mode == .both)
        var parts: [String] = []
        if let first = entry.senses.first {
            if showEn {
                let en = first.enGlosses.trimmingCharacters(in: .whitespacesAndNewlines)
                if !en.isEmpty { parts.append(en) }
            }
            if showJa {
                let ja = first.jaGlosses.trimmingCharacters(in: .whitespacesAndNewlines)
                if !ja.isEmpty { parts.append(ja) }
            }
        }
        if parts.isEmpty {
            let fallback = entry.header.primaryGloss.trimmingCharacters(in: .whitespacesAndNewlines)
            return fallback.isEmpty ? nil : fallback
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        GeometryReader { viewportGeo in
            let viewportWidth = max(1, viewportGeo.size.width)
            let horizontalPad: CGFloat = isCompactWidth ? 14 : 24
            let contentWidth = max(1, min(viewportWidth, 1080) - horizontalPad * 2)
            let compactCard = isCardCompact(for: contentWidth)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerHeroCard(availableWidth: contentWidth, compact: compactCard)
                    if engine.isWordCockpitExpanded {
                        cockpitDashboardContent(compact: compactCard)
                    } else {
                        readerCompactContent(compact: compactCard)
                    }
                }
                .padding(horizontalPad)
                .frame(maxWidth: 1080)
                .frame(width: viewportWidth)
                .textSelection(.enabled)
            .contextMenu {
                Button {
                    SpeechEngine.shared.speak(entry.header.kanaHead)
                } label: {
                    Label("Speak Headword", systemImage: "speaker.wave.2.fill")
                }
                .disabled(!SpeechEngine.shared.japaneseVoiceAvailable
                          || entry.header.kanaHead.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Divider()
                Button {
                    engine.copyText(entry.copyText)
                } label: {
                    Label("Copy Entry", systemImage: "doc.on.doc")
                }
                Button {
                    let tsv = engine.studyStore.exportSingleItemText(engine.studyItem(for: entry, insights: insights), format: .ankiTSV)
                    engine.copyText(tsv)
                    flashToast("Copied Flashcard TSV")
                } label: {
                    Label("Copy Flashcard (TSV)", systemImage: "rectangle.stack")
                }
                Divider()
                Button {
                    engine.copyText(entry.header.displayHeadword)
                } label: {
                    Label("Copy Headword", systemImage: "text.cursor")
                }
            }
        }
        #if !os(macOS)
        .fileExporter(
            isPresented: $isExportPresented,
            document: pendingExport?.document ?? DJTextExportDocument(),
            contentType: pendingExport?.contentType ?? .tabSeparatedText,
            defaultFilename: pendingExport?.filename ?? entry.header.displayHeadword
        ) { result in
            if case .success = result {
                flashToast("Saved export file")
            }
            pendingExport = nil
        }
        #endif
        .onAppear {
            resetTransientState()
            _ = engine.ensureWordInsights(for: entry)
        }
        .onChange(of: entry.header.id) { _, _ in
            resetTransientState()
            _ = engine.ensureWordInsights(for: entry)
        }
        .onChange(of: engine.recallMode) { _, _ in
            peekedGloss = false
            peekedKana = false
        }
        }
    }

    private func triggerWordExport(content: String, suggestedName: String, format: AnkiExportFormat) {
        #if os(macOS)
        engine.studyStore.saveExportFile(content: content, suggestedName: suggestedName, format: format)
        #else
        pendingExport = DJExportRequest(
            document: DJTextExportDocument(text: content),
            contentType: format == .csv ? .commaSeparatedText : .tabSeparatedText,
            filename: "\(suggestedName).\(format.fileExtension)"
        )
        isExportPresented = true
        #endif
    }

    private func resetTransientState() {
        showAllSentences = false
        showAllPrefixCompounds = false
        showAllSuffixCompounds = false
        showAllHomonyms = false
        selectedCollocation = nil
        showCollocationGuide = false
        peekedGloss = false
        peekedKana = false
        copiedInflectionId = nil
        entryToast = nil
    }

    private func flashToast(_ message: String) {
        withAnimation { entryToast = message }
        Task {
            try? await Task.sleep(for: .seconds(2.0))
            await MainActor.run {
                if entryToast == message {
                    withAnimation { entryToast = nil }
                }
            }
        }
    }

    // MARK: - 1. Hero Lexical Card (Headword + Pitch Contour + Telemetry + Mode Switch)

    private var heroHeadwordCluster: some View {
        WrappingHStack(alignment: .center, horizontalSpacing: 12, verticalSpacing: 8) {
            RubyWordView(
                cells: entry.rubyCells,
                hideKana: hideKanaActive,
                fontSize: isCompactWidth ? 36 : 48
            ) { cp in
                engine.openKanjiDetail(codepoint: cp)
            }

            SpeakerButton(
                text: entry.header.kanaHead,
                variant: .headword,
                extraHelp: "Hear '\(entry.header.kanaHead)' read aloud in Japanese."
            )

            if let primary = primaryTranslation {
                Text(primary)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 440, alignment: .leading)
                    .help("Primary meaning — the most common sense. See every sense in the Definitions card below.")
            } else if hideGlossActive {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { peekedGloss = true }
                } label: {
                    Label("Reveal Meaning", systemImage: "eye")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.primary.opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func heroControlsCluster(stackHero: Bool) -> some View {
        VStack(alignment: stackHero ? .leading : .trailing, spacing: 10) {
            WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 8) {
                BookmarkDeckControl(
                    engine: engine,
                    studyStore: engine.studyStore,
                    item: engine.studyItem(for: entry, insights: insights),
                    compact: false
                )

                Menu {
                    Button {
                        engine.copyText(entry.copyText)
                        flashToast("Copied entry")
                    } label: {
                        Label("Copy Plain Entry", systemImage: "doc.on.doc")
                    }
                    Button {
                        let tsv = engine.studyStore.exportSingleItemText(
                            engine.studyItem(for: entry, insights: insights),
                            format: .ankiTSV
                        )
                        engine.copyText(tsv)
                        flashToast("Copied Flashcard TSV")
                    } label: {
                        Label("Copy Flashcard (TSV)", systemImage: "rectangle.stack")
                    }
                    Button {
                        let item = engine.studyItem(for: entry, insights: insights)
                        let tsv = engine.studyStore.exportSingleItemText(item, format: .ankiTSV)
                        triggerWordExport(
                            content: tsv,
                            suggestedName: entry.header.displayHeadword,
                            format: .ankiTSV
                        )
                    } label: {
                        Label("Save Flashcard .tsv…", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        let item = engine.studyItem(for: entry, insights: insights)
                        let csv = engine.studyStore.exportSingleItemText(item, format: .csv)
                        triggerWordExport(
                            content: csv,
                            suggestedName: entry.header.displayHeadword,
                            format: .csv
                        )
                    } label: {
                        Label("Save CSV…", systemImage: "tablecells")
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(
                            Circle()
                                .fill(Color.primary.opacity(0.08))
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                                )
                        )
                }
                .djBorderlessMenu()
                .menuIndicator(.hidden)
                .fixedSize()
                .djAccessibleControl(label: "Copy or Export Entry", hint: "Copy plain text, Flashcard TSV, or save CSV")
                .help("Copy or export this entry as Flashcard TSV (Anki-compatible) / CSV")

                // Reader vs. Detailed Toggle (Persisted in UserDefaults)
                Picker("View Mode", selection: $engine.isWordCockpitExpanded) {
                    Label("Reader", systemImage: "doc.plaintext")
                        .tag(false)
                    Label("Detailed", systemImage: "rectangle.3.group.fill")
                        .tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .help("View Mode: Reader shows just the definitions; Detailed reveals the full analysis dashboard (homonyms, compounds, collocations, idioms, conjugations, …).")

                if entry.hasJapaneseGlosses {
                    Picker("Gloss Language", selection: $engine.glossLanguageMode) {
                        ForEach(GlossLanguageMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .help("Show definitions in English, Japanese, or both.")
                }
            }

            if let entryToast {
                Text(entryToast)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.green)
                    .transition(.opacity)
            }

            if engine.recallMode == .hideKana {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { peekedKana.toggle() }
                } label: {
                    Label(peekedKana ? "Hide Kana Peek" : "Peek Kana", systemImage: peekedKana ? "eye.slash" : "eye")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
            }

            // Telemetry Pills
            WrappingHStack(alignment: .center, horizontalSpacing: 6, verticalSpacing: 6) {
                telemetryPill(
                    text: "\(insights.telemetry.frequencyTier) (\(insights.telemetry.frequencyRankText))",
                    tint: insights.telemetry.tierColor
                )
                .help("Corpus frequency tier — how often this word appears, from the most common words down to rare ones.")
                if let jlpt = insights.telemetry.jlptLabel {
                    telemetryPill(text: jlpt, tint: .cyan)
                        .help("JLPT level — the Japanese-Language Proficiency Test tier this word is associated with.")
                }
                if let grade = insights.telemetry.gradeLabel {
                    telemetryPill(text: grade, tint: .green)
                        .help("Grade — the Japanese school year in which this kanji is typically taught.")
                }
                if insights.telemetry.totalStrokes > 0 {
                    telemetryPill(text: "\(insights.telemetry.totalStrokes)画", tint: .orange)
                        .help("Total strokes — the number of strokes in the word's kanji (画 means 'stroke').")
                }
            }
        }
    }

    private func headerHeroCard(availableWidth: CGFloat, compact: Bool) -> some View {
        let pad: CGFloat = compact ? 14 : 20
        let stackHero = availableWidth < 740
        return GlassCard(cornerRadius: 22, surface: .content) {
            VStack(alignment: .leading, spacing: compact ? 12 : 14) {
                if stackHero {
                    VStack(alignment: .leading, spacing: 12) {
                        heroHeadwordCluster
                        heroControlsCluster(stackHero: true)
                    }
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        heroHeadwordCluster
                        Spacer(minLength: 12)
                        heroControlsCluster(stackHero: false)
                    }
                }

                // Pitch Accent Visual Contour & Popularity Meter
                if pitchContour != nil || !entry.header.variantList.isEmpty {
                    let freqMeter = VStack(alignment: compact ? .leading : .trailing, spacing: 4) {
                        Text("Corpus Frequency")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        GeometryReader { barGeo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.10))
                                Capsule()
                                    .fill(insights.telemetry.tierColor)
                                    .frame(width: max(12, barGeo.size.width * insights.telemetry.popularityRatio))
                            }
                        }
                        .frame(width: compact ? 148 : 112, height: 6)
                    }
                    .help("Corpus frequency meter — how common this word is in the corpus, from rare (short bar) to very common (full bar).")

                    if let contour = pitchContour {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .center, spacing: 16) {
                                PitchAccentContourView(contour: contour)
                                    .fixedSize()
                                    .help("Pitch-accent contour — the rise/fall of the spoken syllables; the bracketed number is the accent nucleus position.")

                                Spacer(minLength: 8)

                                freqMeter
                            }

                            VStack(alignment: .leading, spacing: 10) {
                                PitchAccentContourView(contour: contour)
                                    .help("Pitch-accent contour — the rise/fall of the spoken syllables; the bracketed number is the accent nucleus position.")

                                freqMeter
                            }
                        }
                    } else {
                        HStack {
                            Spacer(minLength: 0)
                            freqMeter
                        }
                    }
                }

                // Alternative Orthographic Forms (表記ゆれ)
                if !entry.header.variantList.isEmpty {
                    HStack(spacing: 8) {
                        Text("Also written:")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                            .help("Alternative spellings of this word (表記ゆれ). Click one to open that variant.")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(entry.header.variantList, id: \.self) { variant in
                                    Button {
                                        engine.openVariantForm(variant)
                                    } label: {
                                        Text(variant)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                            .fixedSize()
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Open the variant form \(variant)")
                                }
                            }
                        }
                    }
                }
            }
            .padding(pad)
        }
    }

    // MARK: - 2A. Reader Mode (Clean Distraction-Free Definitions + Sentences)

    private func readerCompactContent(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            definitionsSection(compact: compact)
            transitivityPairBanner(compact: compact)
            if !activeSentences.isEmpty {
                sentencesSection(compact: compact)
            }
        }
    }

    // MARK: - 2B. Cockpit Mode (Full Multi-Dimensional Lexical Dashboard)

    private func cockpitDashboardContent(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            // Kanji DNA Strip (Per-Kanji Breakdown + Active Reading Highlight)
            if !insights.kanjiDNA.isEmpty {
                kanjiDNASection(compact: compact)
            }

            // Contextual Senses + Transitivity Pair
            definitionsSection(compact: compact)
            transitivityPairBanner(compact: compact)

            // Homonyms (同音異義語)
            if !insights.homonyms.isEmpty {
                homonymsSection(compact: compact)
            }

            // Word Family (Prefix & Suffix Compounds)
            if !insights.prefixCompounds.isEmpty || !insights.suffixCompounds.isEmpty {
                wordFamilySection(compact: compact)
            }

            // Idioms, Yojijukugo & Proverbs
            if !insights.idioms.isEmpty {
                idiomsSection(compact: compact)
            }

            // Corpus Collocations + Example Sentences
            if !insights.collocations.isEmpty || !activeSentences.isEmpty {
                sentencesAndCollocationsSection(compact: compact)
            }

            // Verb / Adjective Inflection Matrix
            if !insights.inflections.isEmpty, let header = insights.inflectionHeader {
                inflectionMatrixSection(title: header, forms: insights.inflections, compact: compact)
            }
        }
    }

    // MARK: - Kanji DNA Breakdown Strip

    private func kanjiDNASection(compact: Bool) -> some View {
        let pad: CGFloat = compact ? 14 : 18
        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 4) {
                    Label("Kanji DNA", systemImage: "square.grid.2x2.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .help("The individual kanji that make up this word, with their meanings, stroke counts, and JLPT level. Click one to open its detail page.")
                    Button {
                        engine.openCompoundKanji(seedEntryId: insights.entryId)
                    } label: {
                        Label("Open compound breakdown", systemImage: "arrow.up.right.square.fill")
                            .font(.caption2.weight(.semibold))
                            .fixedSize()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .help("Open the full Compound Kanji screen, seeded with this word")
                }

                WrappingHStack(alignment: .top, horizontalSpacing: 12, verticalSpacing: 12) {
                    ForEach(insights.kanjiDNA) { k in
                        Button {
                            engine.openKanjiDetail(codepoint: k.codepoint)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Text(k.glyph)
                                    .font(.system(size: compact ? 32 : 36, weight: .bold))
                                    .frame(width: compact ? 48 : 54, height: compact ? 48 : 54)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.primary.opacity(0.08))
                                    )

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(hideGlossActive ? "Kanji" : (k.meanings.split(separator: ";").first.map(String.init) ?? "Kanji"))
                                            .font(.subheadline.weight(.bold))
                                            .lineLimit(2)
                                        if k.strokes > 0 {
                                            Text("\(k.strokes)画")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                                .fixedSize()
                                        }
                                        if !k.jlptLabel.isEmpty {
                                            Text(k.jlptLabel)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.cyan)
                                                .fixedSize()
                                        }
                                        if k.isJukujikun && !hideKanaActive {
                                            Text("熟字訓")
                                                .font(.caption2.weight(.bold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(Color.orange.opacity(0.22)))
                                                .foregroundStyle(.orange)
                                                .fixedSize()
                                        }
                                    }

                                    if !hideKanaActive {
                                        if !k.onReadings.isEmpty {
                                            readingTokenRow(
                                                label: "音",
                                                tokens: k.onReadings.prefix(4).map { $0 },
                                                matchedNormalized: k.matchedReadingNormalized
                                            )
                                        }
                                        if !k.kunReadings.isEmpty {
                                            readingTokenRow(
                                                label: "訓",
                                                tokens: k.kunReadings.prefix(4).map { $0 },
                                                matchedNormalized: k.matchedReadingNormalized
                                            )
                                        }
                                    } else {
                                        Text("Readings hidden (Recall Mode)")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: compact ? .infinity : nil, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.primary.opacity(0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Open \(k.glyph)")
                    }
                }
            }
            .padding(pad)
        }
    }

    private func readingTokenRow(label: String, tokens: [String], matchedNormalized: String?) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 14, alignment: .leading)
                .padding(.top, 2)

            WrappingHStack(alignment: .center, horizontalSpacing: 4, verticalSpacing: 4) {
                ForEach(tokens, id: \.self) { tok in
                    let stem = KanaNormalizer.stemBeforeDot(tok)
                    let isActive = (matchedNormalized != nil && !stem.isEmpty && stem == matchedNormalized)
                    Text(tok)
                        .font(.caption.weight(isActive ? .bold : .regular))
                        .foregroundStyle(isActive ? Color.accentColor : .secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, isActive ? 6 : 2)
                        .padding(.vertical, 1)
                        .background {
                            if isActive {
                                Capsule().fill(Color.accentColor.opacity(0.20))
                            }
                        }
                }
            }
        }
    }

    // MARK: - Contextual Senses Section

    private func definitionsSection(compact: Bool) -> some View {
        let pad: CGFloat = compact ? 14 : 18
        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Definitions", systemImage: "book.pages.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .help("The dictionary senses of this word, in order of frequency. Each numbered item is a distinct meaning.")
                    Spacer()
                    if engine.recallMode == .hideGloss {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) { peekedGloss.toggle() }
                        } label: {
                            Label(peekedGloss ? "Hide Definitions" : "Peek Definitions", systemImage: peekedGloss ? "eye.slash" : "eye")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                    Text("\(entry.senses.count) \(entry.senses.count == 1 ? "sense" : "senses")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }

                if hideGlossActive {
                    HStack(spacing: 10) {
                        Image(systemName: "eye.slash.fill")
                        Text("Definitions hidden in Recall Mode.")
                        Spacer()
                        Button("Tap to Reveal") {
                            withAnimation(.easeInOut(duration: 0.18)) { peekedGloss = true }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
                } else {
                    ForEach(entry.senses) { sense in
                        let primaryTags = insights.senseTags[sense.id] ?? []
                        let registerTags = Morph.registerTags(posMask: sense.posMask).filter { !primaryTags.contains($0) }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(sense.id + 1)")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(Circle().fill(Color.accentColor.opacity(0.75)))

                                VStack(alignment: .leading, spacing: 6) {
                                    if !primaryTags.isEmpty || !registerTags.isEmpty {
                                        WrappingHStack(alignment: .center, horizontalSpacing: 6, verticalSpacing: 4) {
                                            ForEach(primaryTags, id: \.self) { tag in
                                                Text(tag)
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 2)
                                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                                            }
                                            ForEach(registerTags, id: \.self) { reg in
                                                Text(reg)
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(Color.cyan)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 2)
                                                    .background(Capsule().fill(Color.cyan.opacity(0.14)))
                                            }
                                        }
                                    }

                                    let showEn = (engine.glossLanguageMode == .english || engine.glossLanguageMode == .both || !entry.hasJapaneseGlosses)
                                    let showJa = (engine.glossLanguageMode == .japanese || engine.glossLanguageMode == .both) && !sense.jaGlosses.isEmpty

                                    if showEn && !sense.enGlosses.isEmpty {
                                        Text(sense.enGlosses)
                                            .font(.body)
                                            .textSelection(.enabled)
                                    }

                                    if showJa {
                                        Text(sense.jaGlosses)
                                            .font(showEn ? .callout : .body)
                                            .foregroundStyle(showEn ? .secondary : .primary)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                        if sense.id != entry.senses.last?.id {
                            Divider().opacity(0.25)
                        }
                    }
                }
            }
            .padding(pad)
        }
    }

    // MARK: - Transitivity Pair Banner (自他ペア)

    @ViewBuilder
    private func transitivityPairBanner(compact: Bool) -> some View {
        if entry.header.pairEntryId > 0 {
            GlassCard(cornerRadius: 16, surface: .content) {
                WrappingHStack(alignment: .center, horizontalSpacing: 10, verticalSpacing: 8) {
                    Label("自他ペア", systemImage: "arrow.left.arrow.right.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                        .help("A self/other verb pair (自他動詞): this verb and its counterpart that flips between the subject acting on itself vs. on something else. Click to open the pair.")

                    Text("Paired Verb:")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize()

                    Button {
                        engine.openWordEntry(entryId: entry.header.pairEntryId)
                    } label: {
                        HStack(spacing: 6) {
                            Text(entry.pairedKanji.isEmpty ? entry.pairedKana : entry.pairedKanji)
                                .font(.headline.weight(.bold))
                            if !entry.pairedKanji.isEmpty && !entry.pairedKana.isEmpty && !hideKanaActive {
                                Text("(\(entry.pairedKana))")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "arrow.right")
                                .font(.caption.bold())
                        }
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, compact ? 14 : 18)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: - Homonyms Section (同音異義語)

    private func homonymsSection(compact: Bool) -> some View {
        let limit = 10
        let items = insights.homonyms
        let visible = showAllHomonyms ? items : Array(items.prefix(limit))
        let hasMore = items.count > limit
        let pad: CGFloat = compact ? 14 : 18
        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Label("Homonyms • 同音異義語 (\(hideKanaActive ? "•••" : entry.header.kanaHead))", systemImage: "waveform.and.magnifyingglass")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .help("Other words that share the same reading but differ in meaning. Click a pill to open that word.")
                    Spacer(minLength: 4)
                    Text("\(items.count) entries")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 148), spacing: 10, alignment: .top)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(visible) { hit in
                        Button {
                            engine.openWordEntry(entryId: hit.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(hit.displayHeadword)
                                        .font(.headline.weight(.bold))
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.85)
                                    if hit.pitchAccent != 255 && !hideKanaActive {
                                        Text("[\(hit.pitchAccent)]")
                                            .font(.caption2.monospacedDigit().weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if !hideGlossActive {
                                    Text(hit.primaryGloss)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.11), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if hasMore {
                    Button {
                        showAllHomonyms.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text(showAllHomonyms ? "Show Less" : "Show more (\(items.count - limit) more)")
                            Image(systemName: showAllHomonyms ? "chevron.up" : "chevron.down")
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 2)
                }
            }
            .padding(pad)
        }
    }

    // MARK: - Word Family Section (Prefix & Suffix Compounds)

    private func wordFamilySection(compact: Bool) -> some View {
        GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Word Family • Compounds", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .help("Other words built from this headword: compounds that start with it (prefixes) and compounds that end with it (suffixes). Click a pill to open that word.")

                if !insights.prefixCompounds.isEmpty {
                    compoundGroupRow(title: "Starts with \(entry.header.displayHeadword)〜", items: insights.prefixCompounds, isExpanded: $showAllPrefixCompounds)
                }

                if !insights.suffixCompounds.isEmpty {
                    compoundGroupRow(title: "Ends with 〜\(entry.header.displayHeadword)", items: insights.suffixCompounds, isExpanded: $showAllSuffixCompounds)
                }
            }
            .padding(compact ? 14 : 18)
        }
    }

    private func compoundGroupRow(title: String, items: [WordHit], isExpanded: Binding<Bool>) -> some View {
        let limit = 10
        let visible = isExpanded.wrappedValue ? items : Array(items.prefix(limit))
        let hasMore = items.count > limit
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .help(title)
                Spacer()
                if hasMore {
                    Text(isExpanded.wrappedValue ? "\(items.count) total" : "showing \(visible.count) of \(items.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 148), spacing: 10, alignment: .top)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(visible) { hit in
                    Button {
                        engine.openWordEntry(entryId: hit.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hit.displayHeadword)
                                .font(.headline.weight(.bold))
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                            if !hideKanaActive {
                                Text(hit.kanaHead)
                                    .font(.caption)
                                    .foregroundStyle(Color.accentColor)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.85)
                            }
                            if !hideGlossActive {
                                Text(hit.primaryGloss)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.primary.opacity(0.055))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if hasMore {
                Button {
                    isExpanded.wrappedValue.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Text(isExpanded.wrappedValue ? "Show Less" : "Show more (\(items.count - limit) more)")
                        Image(systemName: isExpanded.wrappedValue ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Idioms, Yojijukugo & Proverbs Section

    private func idiomsSection(compact: Bool) -> some View {
        let pad: CGFloat = compact ? 14 : 18
        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Idioms, Yojijukugo & Proverbs", systemImage: "quote.opening")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer()
                    Text("\(insights.idioms.count) expressions")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220), spacing: 10, alignment: .top)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(insights.idioms) { idiom in
                        Button {
                            engine.openWordEntry(entryId: idiom.entryId)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(idiom.displayHeadword)
                                        .font(.headline.weight(.bold))
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.85)
                                    Text(idiom.shortKindLabel)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.orange.opacity(0.18)))
                                        .foregroundStyle(.orange)
                                        .fixedSize()
                                }
                                if !hideKanaActive && !idiom.kanaHead.isEmpty {
                                    Text(idiom.kanaHead)
                                        .font(.caption)
                                        .foregroundStyle(Color.accentColor)
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.85)
                                }
                                if !hideGlossActive && !idiom.figurativeGloss.isEmpty {
                                    Text(idiom.figurativeGloss)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(0.055))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.11), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(pad)
        }
    }

    // MARK: - Corpus Collocations & Sentences Section

    private func sentencesAndCollocationsSection(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if !insights.collocations.isEmpty {
                GlassCard(cornerRadius: 18, surface: .content) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Corpus Collocations", systemImage: "link")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.secondary)
                            Button {
                                showCollocationGuide.toggle()
                            } label: {
                                Image(systemName: "questionmark.circle")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .djAccessibleControl(label: "Collocation Guide", hint: "Explain corpus collocation patterns")
                            .popover(isPresented: $showCollocationGuide, arrowEdge: .bottom) {
                                Text("Particles that appear directly beside this word in example sentences. Tap a chip to filter matching sentences below.")
                                    .font(.caption)
                                    .frame(width: 260)
                                    .padding(12)
                            }
                            Spacer()
                            if let sel = selectedCollocation {
                                Button("Show all sentences") {
                                    selectedCollocation = nil
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.accentColor)
                                .help("Clear filter for \(sel.pattern)")
                            }
                        }

                        WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 8) {
                            ForEach(insights.collocations) { col in
                                let active = selectedCollocation?.id == col.id
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        selectedCollocation = active ? nil : col
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(col.pattern)
                                            .font(.subheadline.weight(.bold))
                                        Text("×\(col.count)")
                                            .font(.caption2.monospacedDigit().weight(.bold))
                                            .foregroundStyle(active ? .white : Color.accentColor)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(active ? Color.accentColor : Color.primary.opacity(0.08)))
                                    .foregroundStyle(active ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                                .help(collocationHelp(col))
                            }
                        }
                    }
                    .padding(16)
                }
            }

            if !activeSentences.isEmpty {
                sentencesSection(compact: compact)
            }
        }
    }

    private func sentencesSection(compact: Bool) -> some View {
        let sourceSentences = displayedSentences
        let visibleList = showAllSentences ? sourceSentences : Array(sourceSentences.prefix(4))
        let pad: CGFloat = compact ? 14 : 18

        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 14) {
                WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 6) {
                    Label("Example Sentences", systemImage: "text.quote")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .help("Real example sentences that use this word. Click any underlined word to open it.")

                    if let src = insights.fallbackSourceWord {
                        if let srcId = insights.fallbackSourceEntryId {
                            Button {
                                engine.openWordEntry(entryId: srcId)
                            } label: {
                                Label("via \(src)", systemImage: "arrow.up.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                                    .fixedSize()
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.orange.opacity(0.18)))
                            }
                            .buttonStyle(.plain)
                            .help("No direct examples; showing usage from related word \(src). Click to open \(src).")
                        } else {
                            Text("via \(src)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.orange)
                                .fixedSize()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.orange.opacity(0.18)))
                        }
                    }

                    if sourceSentences.count > 4 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showAllSentences.toggle()
                            }
                        } label: {
                            Text(showAllSentences ? "Show Less" : "Show All (\(sourceSentences.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .fixedSize()
                        }
                        .buttonStyle(.plain)
                    }
                }

                ForEach(visibleList) { sent in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Spacer(minLength: 0)
                            SpeakerButton(text: sent.jpText, variant: .compact,
                                          extraHelp: "Hear this sentence read aloud in Japanese.")
                        }

                        SentenceFlowView(
                            segments: sent.segments,
                            hideKana: hideKanaActive
                        ) { targetEntryId in
                            engine.openWordEntry(entryId: targetEntryId)
                        }

                        if !hideGlossActive {
                            Text(sent.enText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if sent.id != visibleList.last?.id {
                        Divider().opacity(0.25)
                    }
                }
            }
            .padding(pad)
        }
    }

    // MARK: - Verb / Adjective Conjugation Matrix

    private func inflectionMatrixSection(title: String, forms: [InflectionForm], compact: Bool) -> some View {
        let pad: CGFloat = compact ? 14 : 18
        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 4) {
                    Label(title, systemImage: "tablecells")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                        .help("Conjugation matrix — tap a card to copy, or click Speak to hear it.")
                    Text("Tap card to copy")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize()
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(forms) { form in
                        let isCopied = copiedInflectionId == form.id
                        HStack(alignment: .center, spacing: 8) {
                            Button {
                                engine.copyText(form.surface)
                                copiedInflectionId = form.id
                                Task {
                                    try? await Task.sleep(for: .seconds(1.2))
                                    await MainActor.run {
                                        if copiedInflectionId == form.id { copiedInflectionId = nil }
                                    }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 4) {
                                        Text(form.label.uppercased())
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.secondary)
                                        if isCopied {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    Text(form.surface)
                                        .font(.headline.weight(.bold))
                                    if !hideKanaActive && form.kana != form.surface {
                                        Text(form.kana)
                                            .font(.caption)
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            SpeakerButton(
                                text: form.kana.isEmpty ? form.surface : form.kana,
                                variant: .compact,
                                extraHelp: "Hear \(form.label) form (\(form.surface))"
                            )
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.primary.opacity(isCopied ? 0.10 : 0.055))
                        )
                        .help("\(form.label): \(form.surface)\(form.kana != form.surface ? " (\(form.kana))" : "") — tap to copy")
                    }
                }
            }
            .padding(pad)
        }
    }

    /// Hover tooltip for a single Corpus Collocation chip. Decodes the
    /// particle-slot `pattern` (the `〜` marks the open side), names its
    /// grammatical `roleLabel`, and explains the `×N` count as the number
    /// of example sentences that show the pairing (a relative-frequency
    /// signal: higher = a more typical neighbour).
    private func collocationHelp(_ col: CollocationPattern) -> String {
        var position: String
        var particle: String
        if col.pattern.hasPrefix("〜") {
            particle = String(col.pattern.dropFirst().split(separator: " ").first ?? "…")
            position = "just before"
        } else {
            particle = String(col.pattern.dropLast().last ?? "…")
            position = "just after"
        }
        let inSentences = col.count == 1 ? "1 example sentence" : "\(col.count) example sentences"
        return "『\(col.pattern)』  \(col.roleLabel) — the particle \(particle) sits \(position) the headword. "
            + "The ×\(col.count) shows this pairing occurs in \(inSentences); higher numbers mark more typical neighbours."
    }

    private func telemetryPill(text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(0.16)))
    }
}

// MARK: - Pitch-Accent Mora Contour Diagram

struct PitchAccentContourView: View {
    let contour: PitchAccentContour

    var body: some View {
        let labelCluster = VStack(alignment: .leading, spacing: 2) {
            Text(contour.patternName)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Text(contour.patternSublabel)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }

        let diagram = HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(contour.morae.enumerated()), id: \.offset) { idx, mora in
                let isHigh = contour.highStates[idx]
                let isDropPoint = (contour.downstep > 0 && idx + 1 == Int(contour.downstep))
                let nextHigh: Bool? = {
                    if idx + 1 < contour.highStates.count {
                        return contour.highStates[idx + 1]
                    } else {
                        // No connector to the trailing particle when it is hidden.
                        return contour.showParticle ? contour.particleHigh : nil
                    }
                }()

                HStack(spacing: 0) {
                    VStack(spacing: 4) {
                        ZStack {
                            Color.clear.frame(width: 24, height: 22)
                            Circle()
                                .fill(isHigh ? Color.accentColor : Color.primary.opacity(0.55))
                                .frame(width: 8, height: 8)
                                .offset(y: isHigh ? -6 : 6)
                        }
                        Text(mora)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 24)
                    }

                    if let nh = nextHigh {
                        PitchConnectorSegment(fromHigh: isHigh, toHigh: nh, isDrop: isDropPoint)
                            .frame(width: 12, height: 38)
                    }
                }
            }

            // Trailing grammatical particle node (が) — rendered for nouns only,
            // since が after a conjugated verb/adjective looks ungrammatical.
            if contour.showParticle {
                VStack(spacing: 4) {
                    ZStack {
                        Color.clear.frame(width: 22, height: 22)
                        Circle()
                            .strokeBorder(contour.particleHigh ? Color.accentColor : Color.primary.opacity(0.45), lineWidth: 1.5)
                            .frame(width: 8, height: 8)
                            .offset(y: contour.particleHigh ? -6 : 6)
                    }
                    Text("が")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )

        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                labelCluster
                diagram
                    .fixedSize()
            }

            VStack(alignment: .leading, spacing: 8) {
                labelCluster
                ScrollView(.horizontal, showsIndicators: false) {
                    diagram
                        .fixedSize()
                }
            }
        }
    }
}

private struct PitchConnectorSegment: View {
    let fromHigh: Bool
    let toHigh: Bool
    let isDrop: Bool

    var body: some View {
        Canvas { ctx, size in
            let y1: CGFloat = fromHigh ? 6 : 18
            let y2: CGFloat = toHigh ? 6 : 18
            var path = Path()
            path.move(to: CGPoint(x: 0, y: y1))
            path.addLine(to: CGPoint(x: size.width, y: y2))
            ctx.stroke(
                path,
                with: .color(isDrop ? Color.orange : Color.accentColor.opacity(0.75)),
                lineWidth: isDrop ? 2.0 : 1.5
            )
        }
    }
}

// MARK: - Interactive Sentence Token Flow

struct SentenceFlowView: View {
    let segments: [SentenceSegment]
    let hideKana: Bool
    let onTapEntry: (UInt32) -> Void

    var body: some View {
        WrappingHStack(alignment: .bottom, horizontalSpacing: 2, verticalSpacing: 6) {
            ForEach(segments) { seg in
                let isInteractive = (seg.entryId != nil && seg.entryId! > 0)
                Button {
                    if let eid = seg.entryId, eid > 0 {
                        onTapEntry(eid)
                    }
                } label: {
                    VStack(spacing: 0) {
                        if let furi = seg.furigana, !furi.isEmpty, !hideKana {
                            Text(furi)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        } else {
                            Text(" ")
                                .font(.system(size: 10))
                                .opacity(0)
                        }
                        Text(seg.text)
                            .font(.title3)
                            .foregroundStyle(isInteractive ? Color.primary : Color.secondary)
                            .underline(isInteractive, color: Color.accentColor.opacity(0.45))
                    }
                }
                .buttonStyle(.plain)
                .disabled(!isInteractive)
            }
        }
    }
}

struct WrappingHStack: Layout {
    var alignment: VerticalAlignment = .center
    var horizontalSpacing: CGFloat = 4
    var verticalSpacing: CGFloat = 6

    private func measureChild(_ sub: LayoutSubview, maxWidth: CGFloat?) -> (size: CGSize, proposal: ProposedViewSize) {
        let unconstrained = sub.sizeThatFits(.unspecified)
        if let maxWidth, maxWidth.isFinite, maxWidth > 0, unconstrained.width > maxWidth {
            let constrainedProp = ProposedViewSize(width: maxWidth, height: nil)
            return (sub.sizeThatFits(constrainedProp), constrainedProp)
        }
        return (unconstrained, .unspecified)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let proposed = proposal.width
        let hasFiniteWidth = proposed != nil && proposed!.isFinite && proposed! > 0
        let effectiveLimit = hasFiniteWidth ? proposed! : 10_000
        let childMaxWidth: CGFloat? = hasFiniteWidth ? effectiveLimit : nil
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for sub in subviews {
            let (size, _) = measureChild(sub, maxWidth: childMaxWidth)
            if currentX + size.width > effectiveLimit && currentX > 0 {
                maxRowWidth = max(maxRowWidth, currentX - horizontalSpacing)
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        if currentX > 0 {
            maxRowWidth = max(maxRowWidth, currentX - horizontalSpacing)
        }
        let finalWidth = hasFiniteWidth ? min(effectiveLimit, maxRowWidth) : maxRowWidth
        return CGSize(width: max(0, finalWidth), height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let hasWidth = bounds.width.isFinite && bounds.width > 0
        let childMaxWidth: CGFloat? = hasWidth ? bounds.width : nil

        struct RowItem {
            let sub: LayoutSubview
            let xOffset: CGFloat
            let size: CGSize
            let proposal: ProposedViewSize
        }

        var rows: [(items: [RowItem], height: CGFloat)] = []
        var currentItems: [RowItem] = []
        var currentX: CGFloat = 0
        var rowHeight: CGFloat = 0

        for sub in subviews {
            let (size, prop) = measureChild(sub, maxWidth: childMaxWidth)
            if hasWidth && currentX + size.width > bounds.width + 0.5 && !currentItems.isEmpty {
                rows.append((currentItems, rowHeight))
                currentItems = []
                currentX = 0
                rowHeight = 0
            }
            currentItems.append(RowItem(sub: sub, xOffset: currentX, size: size, proposal: prop))
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        if !currentItems.isEmpty {
            rows.append((currentItems, rowHeight))
        }

        var currentY = bounds.minY
        for row in rows {
            for item in row.items {
                let yOffset: CGFloat
                switch alignment {
                case .bottom:
                    yOffset = row.height - item.size.height
                case .center:
                    yOffset = (row.height - item.size.height) * 0.5
                default:
                    yOffset = 0
                }
                item.sub.place(
                    at: CGPoint(x: bounds.minX + item.xOffset, y: currentY + yOffset),
                    proposal: item.proposal
                )
            }
            currentY += row.height + verticalSpacing
        }
    }
}

// MARK: - Kanji Detail & Stroke Vector View

struct KanjiDetailView: View {
    @ObservedObject var engine: DaiJishowEngine
    let kanji: KanjiDetail

    @State private var animatedStrokeCount: Int = 999
    @State private var isPlayingStrokes: Bool = false
    @State private var strokeTask: Task<Void, Never>? = nil
    @State private var peekedKana: Bool = false
    @State private var peekedGloss: Bool = false

    private var hideKanaActive: Bool {
        engine.recallMode == .hideKana && !peekedKana
    }

    private var hideGlossActive: Bool {
        engine.recallMode == .hideGloss && !peekedGloss
    }

    private var gradeBadgeText: String? {
        switch kanji.grade {
        case 1...6: return "Grade \(kanji.grade)"
        case 8: return "Secondary Jōyō"
        case 9, 10: return "Jinmeiyō"
        default: return nil
        }
    }

    private var primarySpeakableReading: String {
        if let on = kanji.onReadings.first, !on.isEmpty { return on }
        if let kun = kanji.kunReadings.first, !kun.isEmpty { return kun }
        if let firstEntry = kanji.standaloneEntries.first, !firstEntry.header.kanaHead.isEmpty {
            return firstEntry.header.kanaHead
        }
        return ""
    }

    /// The "Vocabulary & Compounds Containing" list, filtered/ordered by the
    /// user's chosen display mode. `relatedWords` already holds every word
    /// containing the glyph (prevalence-sorted), so this is pure client-side
    /// filtering.
    private var displayRelatedWords: [WordHit] {
        let glyph = kanji.glyph
        switch engine.kanjiRelatedMode {
        case .prevalence:
            return kanji.relatedWords
        case .startsWith:
            return kanji.relatedWords.filter { $0.displayHeadword.hasPrefix(glyph) }
        case .endsWith:
            return kanji.relatedWords.filter { $0.displayHeadword.hasSuffix(glyph) }
        }
    }

    var body: some View {
        GeometryReader { viewportGeo in
            let viewportWidth = max(1, viewportGeo.size.width)
            let viewportHeight = max(1, viewportGeo.size.height)
            let isShortLandscape = viewportWidth > viewportHeight && viewportHeight < 520
            let isDetailCompact = viewportWidth < 600
            let useSideBySideHero = isShortLandscape ? (viewportWidth >= 540) : (viewportWidth >= 760)
            let strokeCanvasSize: CGFloat = isShortLandscape
                ? min(156, max(120, viewportHeight - 130))
                : (isDetailCompact ? min(240, max(180, viewportWidth - 88)) : 240)
            let compactRelated = viewportWidth < 560
            let outerPadding: CGFloat = isShortLandscape ? 12 : (isDetailCompact ? 14 : 28)
            let cardPadding: CGFloat = (isShortLandscape || isDetailCompact) ? 14 : 20

            ScrollView {
                VStack(alignment: .leading, spacing: isShortLandscape ? 14 : 20) {
                    if let title = kanji.specialCaseTitle, let explanation = kanji.specialCaseExplanation {
                        GlassCard(cornerRadius: 18, highlightOpacity: 0.36, surface: .content) {
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: "info.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(title)
                                        .font(.headline.weight(.bold))
                                    Text(explanation)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(18)
                        }
                    }

                    if useSideBySideHero {
                        HStack(alignment: .top, spacing: isShortLandscape ? 14 : 22) {
                            kanjiInfoCard(compactPadding: isShortLandscape || isDetailCompact, compactGlyph: isShortLandscape)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            strokeVectorCard(canvasSize: strokeCanvasSize, compact: isShortLandscape)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 18) {
                            kanjiInfoCard(compactPadding: isDetailCompact, compactGlyph: isDetailCompact)
                            strokeVectorCard(canvasSize: strokeCanvasSize, compact: false)
                                .frame(maxWidth: .infinity)
                        }
                    }

                    if !kanji.idioms.isEmpty {
                        GlassCard(cornerRadius: 20, surface: .content) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Label("Idioms, Yojijukugo & Proverbs", systemImage: "quote.opening")
                                        .font(.headline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                    Spacer(minLength: 4)
                                    Text("\(kanji.idioms.count) expressions")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .fixedSize()
                                }

                                LazyVGrid(
                                    columns: [GridItem(.adaptive(minimum: 220), spacing: 10, alignment: .top)],
                                    alignment: .leading,
                                    spacing: 10
                                ) {
                                    ForEach(kanji.idioms) { idiom in
                                        Button {
                                            engine.openWordEntry(entryId: idiom.entryId)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(spacing: 6) {
                                                    Text(idiom.displayHeadword)
                                                        .font(.headline.weight(.bold))
                                                        .lineLimit(2)
                                                        .minimumScaleFactor(0.85)
                                                    Text(idiom.shortKindLabel)
                                                        .font(.caption2.weight(.bold))
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Capsule().fill(Color.orange.opacity(0.18)))
                                                        .foregroundStyle(.orange)
                                                        .fixedSize()
                                                }
                                                if !hideKanaActive && !idiom.kanaHead.isEmpty {
                                                    Text(idiom.kanaHead)
                                                        .font(.caption)
                                                        .foregroundStyle(Color.accentColor)
                                                        .lineLimit(2)
                                                        .minimumScaleFactor(0.85)
                                                }
                                                if !hideGlossActive && !idiom.figurativeGloss.isEmpty {
                                                    Text(idiom.figurativeGloss)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(3)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                            .padding(12)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(Color.primary.opacity(0.055))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                            .strokeBorder(Color.primary.opacity(0.11), lineWidth: 1)
                                                    )
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(cardPadding)
                        }
                    }

                    if !kanji.standaloneEntries.isEmpty {
                        GlassCard(cornerRadius: 20, surface: .content) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Standalone Dictionary Entries (\(kanji.glyph))")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)

                                ForEach(kanji.standaloneEntries, id: \.header.id) { entry in
                                    VStack(alignment: .leading, spacing: 8) {
                                        WrappingHStack(alignment: .center, horizontalSpacing: 10, verticalSpacing: 6) {
                                            Text(entry.header.displayHeadword)
                                                .font(.title2.weight(.bold))
                                                .fixedSize()
                                            if !entry.header.kanaHead.isEmpty && !hideKanaActive {
                                                Text(entry.header.kanaHead)
                                                    .font(.headline)
                                                    .foregroundStyle(Color.accentColor)
                                                    .fixedSize()
                                            }
                                            if !entry.header.kanaHead.isEmpty {
                                                SpeakerButton(
                                                    text: entry.header.kanaHead,
                                                    variant: .compact,
                                                    extraHelp: "Hear standalone pronunciation of \(entry.header.displayHeadword)"
                                                )
                                                .fixedSize()
                                            }
                                            if entry.header.pitchAccent != 255 && !hideKanaActive {
                                                Text("[\(entry.header.pitchAccent)]")
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                    .fixedSize()
                                            }
                                            Button {
                                                engine.openWordEntry(entryId: entry.header.id)
                                            } label: {
                                                Label("Full Entry", systemImage: "arrow.up.forward.circle.fill")
                                                    .font(.caption.weight(.semibold))
                                                    .fixedSize()
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(Capsule().fill(Color.primary.opacity(0.10)))
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        if !hideGlossActive {
                                            ForEach(entry.senses) { sense in
                                                HStack(alignment: .top, spacing: 8) {
                                                    Text("\(sense.id + 1).")
                                                        .font(.subheadline.monospacedDigit().weight(.bold))
                                                        .foregroundStyle(.secondary)
                                                    Text(sense.enGlosses)
                                                        .font(.body)
                                                        .textSelection(.enabled)
                                                }
                                            }
                                        }
                                    }
                                    if entry.header.id != kanji.standaloneEntries.last?.header.id {
                                        Divider().opacity(0.3)
                                    }
                                }
                            }
                            .padding(cardPadding)
                        }
                    }

                    if !kanji.relatedWords.isEmpty {
                        GlassCard(cornerRadius: 20, surface: .content) {
                            VStack(alignment: .leading, spacing: 12) {
                                VStack(alignment: .leading, spacing: 8) {
                                    WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 4) {
                                        Text("Vocabulary & Compounds Containing \(kanji.glyph)")
                                            .font(.headline)
                                            .foregroundStyle(.secondary)
                                            .help("Every dictionary word that contains this kanji, sorted by how often it appears in the corpus. Switch the view to only show words that start with, or end with, the kanji.")
                                        Text("\(displayRelatedWords.count) of \(kanji.relatedWords.count) words")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .fixedSize()
                                    }

                                    Picker("Display mode", selection: $engine.kanjiRelatedMode) {
                                        ForEach(KanjiRelatedDisplayMode.allCases) { mode in
                                            Text(mode.id).tag(mode)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                    .fixedSize()
                                    .help(engine.kanjiRelatedMode.help)
                                }

                                if displayRelatedWords.isEmpty {
                                    HStack(spacing: 10) {
                                        Image(systemName: "magnifyingglass")
                                            .foregroundStyle(.secondary)
                                        Text("No words \(engine.kanjiRelatedMode == .startsWith ? "start with" : "end with") \(kanji.glyph) in this view.")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                } else {
                                    ForEach(displayRelatedWords) { word in
                                        Button {
                                            engine.openWordEntry(entryId: word.id)
                                        } label: {
                                            Group {
                                                if compactRelated {
                                                    HStack(alignment: .center, spacing: 8) {
                                                        VStack(alignment: .leading, spacing: 3) {
                                                            WrappingHStack(alignment: .firstTextBaseline, horizontalSpacing: 8, verticalSpacing: 2) {
                                                                Text(word.displayHeadword)
                                                                    .font(.headline.weight(.bold))
                                                                if !hideKanaActive && !word.kanaHead.isEmpty {
                                                                    Text(word.kanaHead)
                                                                        .font(.subheadline)
                                                                        .foregroundStyle(Color.accentColor)
                                                                }
                                                                if word.isName {
                                                                    Text("Name")
                                                                        .font(.caption2.weight(.semibold))
                                                                        .fixedSize()
                                                                        .padding(.horizontal, 6)
                                                                        .padding(.vertical, 2)
                                                                        .background(Capsule().fill(Color.purple.opacity(0.22)))
                                                                        .foregroundStyle(.purple)
                                                                }
                                                            }
                                                            if !hideGlossActive && !word.primaryGloss.isEmpty {
                                                                Text(word.primaryGloss)
                                                                    .font(.subheadline)
                                                                    .foregroundStyle(.secondary)
                                                                    .lineLimit(2)
                                                            }
                                                        }
                                                        Spacer(minLength: 4)
                                                        Image(systemName: "chevron.right")
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                } else {
                                                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                                                        Text(word.displayHeadword)
                                                            .font(.headline.weight(.bold))
                                                            .lineLimit(2)
                                                            .frame(minWidth: 96, alignment: .leading)

                                                        if !hideKanaActive {
                                                            Text(word.kanaHead)
                                                                .font(.subheadline)
                                                                .foregroundStyle(Color.accentColor)
                                                                .frame(minWidth: 110, alignment: .leading)
                                                                .lineLimit(2)
                                                        }

                                                        if !hideGlossActive {
                                                            Text(word.primaryGloss)
                                                                .font(.subheadline)
                                                                .foregroundStyle(.secondary)
                                                                .lineLimit(2)
                                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                        } else {
                                                            Spacer(minLength: 4)
                                                        }

                                                        if word.isName {
                                                            Text("Name")
                                                                .font(.caption2.weight(.semibold))
                                                                .fixedSize()
                                                                .padding(.horizontal, 6)
                                                                .padding(.vertical, 2)
                                                                .background(Capsule().fill(Color.purple.opacity(0.22)))
                                                                .foregroundStyle(.purple)
                                                        }

                                                        Image(systemName: "chevron.right")
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                            }
                                            .padding(.vertical, 6)
                                            .padding(.horizontal, 10)
                                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                                        }
                                        .buttonStyle(.plain)
                                        .help("\(word.displayHeadword) — \(word.kanaHead)\n\(word.primaryGloss)")
                                    }
                                }
                            }
                            .padding(cardPadding)
                        }
                    } else if kanji.standaloneEntries.isEmpty {
                        GlassCard(cornerRadius: 18, surface: .content) {
                            HStack(spacing: 12) {
                                Image(systemName: "tray")
                                    .foregroundStyle(.secondary)
                                Text(engine.includeNames
                                     ? "No dictionary entries or proper names containing \(kanji.glyph) were found in the active database."
                                     : "No standard dictionary words found for \(kanji.glyph). Enable \"Names\" in the top bar to search proper names.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(18)
                        }
                    }
                }
                .padding(outerPadding)
                .frame(width: viewportWidth, alignment: .topLeading)
                .textSelection(.enabled)
                .contextMenu {
                    Button {
                        engine.copyText(kanji.copyText)
                    } label: {
                        Label("Copy Kanji", systemImage: "doc.on.doc")
                    }
                    Divider()
                    Button {
                        engine.copyText(kanji.glyph)
                    } label: {
                        Label("Copy Glyph", systemImage: "text.cursor")
                    }
                }
            }
        }
        .onAppear {
            resetStrokePlayback()
        }
        .onChange(of: kanji.codepoint) { _, _ in
            peekedKana = false
            peekedGloss = false
            resetStrokePlayback()
        }
        .onChange(of: engine.recallMode) { _, _ in
            peekedKana = false
            peekedGloss = false
        }
        .onDisappear {
            strokeTask?.cancel()
            strokeTask = nil
            isPlayingStrokes = false
        }
    }

    private func strokeVectorCard(canvasSize: CGFloat, compact: Bool) -> some View {
        let totalStrokes = kanji.strokePolylines.count
        let shownStrokes = min(animatedStrokeCount, totalStrokes)
        let highlightActive = isPlayingStrokes || shownStrokes < totalStrokes
        let btnWidth: CGFloat = compact ? 26 : 30
        let btnHeight: CGFloat = compact ? 25 : 28

        return GlassCard(cornerRadius: compact ? 18 : 24, surface: .content) {
            VStack(spacing: compact ? 8 : 12) {
                if totalStrokes == 0 {
                    VStack(spacing: 8) {
                        Text(kanji.glyph)
                            .font(.system(size: min(120, canvasSize * 0.52), weight: .bold))
                            .foregroundStyle(.primary)
                        Text("No KanjiVG Stroke Data")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: canvasSize, height: canvasSize)
                } else {
                    KanjiVectorDiagram(
                        polylines: kanji.strokePolylines,
                        visibleCount: shownStrokes,
                        highlightLatest: highlightActive
                    )
                    .frame(width: canvasSize, height: canvasSize)

                    VStack(spacing: compact ? 6 : 8) {
                        Text("Stroke \(shownStrokes) / \(totalStrokes)")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: compact ? 5 : 6) {
                            Button {
                                stepStrokeBackward()
                            } label: {
                                Image(systemName: "backward.frame.fill")
                                    .font(compact ? .caption2 : .body)
                                    .frame(width: btnWidth, height: btnHeight)
                            }
                            .buttonStyle(.plain)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                            .disabled(shownStrokes <= 0)
                            .djAccessibleControl(label: "Previous Stroke")
                            .help("Step back one stroke")

                            Button {
                                toggleStrokePlayback()
                            } label: {
                                Label(
                                    isPlayingStrokes ? "Pause" : (shownStrokes >= totalStrokes ? "Replay" : "Play"),
                                    systemImage: isPlayingStrokes ? "pause.fill" : "play.fill"
                                )
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, compact ? 9 : 12)
                                .padding(.vertical, compact ? 5 : 6)
                                .background(Capsule().fill(Color.accentColor.opacity(0.24)))
                            }
                            .buttonStyle(.plain)
                            .help(isPlayingStrokes ? "Pause stroke animation" : "Animate stroke order")

                            Button {
                                stepStrokeForward()
                            } label: {
                                Image(systemName: "forward.frame.fill")
                                    .font(compact ? .caption2 : .body)
                                    .frame(width: btnWidth, height: btnHeight)
                            }
                            .buttonStyle(.plain)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                            .disabled(shownStrokes >= totalStrokes)
                            .djAccessibleControl(label: "Next Stroke")
                            .help("Step forward one stroke")

                            Button {
                                replayStrokesFromStart()
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(compact ? .caption2 : .body)
                                    .frame(width: btnWidth, height: btnHeight)
                            }
                            .buttonStyle(.plain)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                            .djAccessibleControl(label: "Restart Stroke Animation")
                            .help("Restart from stroke 1")
                        }
                    }
                }
            }
            .padding(compact ? 12 : 20)
        }
    }

    private func kanjiInfoCard(compactPadding: Bool, compactGlyph: Bool) -> some View {
        let radicalIds = RadicalCatalog.parseComponentRadicalIds(kanji.componentRadicals)
        let resolvedMeaning = kanji.meanings.isEmpty
            ? (kanji.standaloneEntries.first?.header.primaryGloss ?? kanji.unicodeBlockLabel)
            : kanji.meanings

        return GlassCard(cornerRadius: compactPadding ? 18 : 24, surface: .content) {
            VStack(alignment: .leading, spacing: compactPadding ? 11 : 14) {
                let headerTitleCluster = HStack(alignment: .top, spacing: 12) {
                    Text(kanji.glyph)
                        .font(.system(size: compactGlyph ? 44 : 52, weight: .bold))
                        .fixedSize()

                    VStack(alignment: .leading, spacing: 4) {
                        if hideGlossActive {
                            HStack(spacing: 10) {
                                Text("Meanings hidden")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) { peekedGloss = true }
                                } label: {
                                    Label("Peek Meaning", systemImage: "eye")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(Color.primary.opacity(0.10)))
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            Text(resolvedMeaning)
                                .font(compactGlyph ? .title3.weight(.bold) : .title2.weight(.bold))
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text(kanji.strokes > 0
                             ? "\(kanji.unicodeHex) • \(kanji.strokes) strokes • Radical #\(kanji.radicalId)"
                             : "\(kanji.unicodeHex) • \(kanji.unicodeBlockLabel)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                let headerActionCluster = HStack(spacing: 8) {
                    if !primarySpeakableReading.isEmpty {
                        SpeakerButton(
                            text: primarySpeakableReading,
                            variant: .compact,
                            extraHelp: "Hear primary reading (\(primarySpeakableReading))"
                        )
                    }
                    BookmarkDeckControl(
                        engine: engine,
                        studyStore: engine.studyStore,
                        item: engine.studyItem(for: kanji),
                        compact: false
                    )
                }
                .fixedSize()

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        headerTitleCluster
                        Spacer(minLength: 8)
                        headerActionCluster
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        headerTitleCluster
                        headerActionCluster
                    }
                }

                // Kanji Classification & Indexing Metadata Pills
                WrappingHStack(alignment: .center, horizontalSpacing: 7, verticalSpacing: 7) {
                    if kanji.jlpt > 0 {
                        metadataPill(text: "JLPT N\(kanji.jlpt)", tint: .cyan)
                    }
                    if let gradeText = gradeBadgeText {
                        metadataPill(text: gradeText, tint: .green)
                    }
                    if kanji.freqRank > 0 && kanji.freqRank < 999_999 {
                        metadataPill(text: "Freq #\(kanji.freqRank)", tint: .indigo)
                    }
                    if !kanji.skipCodeLabel.isEmpty {
                        metadataPill(text: "SKIP \(kanji.skipCodeLabel)", tint: .orange)
                            .help("System of Kanji Indexing by Patterns code")
                    }
                    if !kanji.fourCornerLabel.isEmpty {
                        metadataPill(text: "4-Corner \(kanji.fourCornerLabel)", tint: .purple)
                            .help("Four-Corner Method index code")
                    }
                    if let kyujitai = kanji.kyujitaiGlyph,
                       let scalar = kyujitai.unicodeScalars.first {
                        Button {
                            engine.openKanjiDetail(codepoint: scalar.value)
                        } label: {
                            metadataPill(text: "旧字体: \(kyujitai)", tint: .yellow)
                        }
                        .buttonStyle(.plain)
                        .help("Open traditional (kyūjitai) kanji form \(kyujitai)")
                    }
                }

                if hideKanaActive {
                    HStack(spacing: 10) {
                        Text("Readings hidden (Recall Mode)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) { peekedKana = true }
                        } label: {
                            Label("Peek Readings", systemImage: "eye")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.primary.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    if !kanji.onReadings.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Text("On'yomi:")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                            Text(kanji.onReadings.joined(separator: "、"))
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            SpeakerButton(
                                text: kanji.onReadings.first ?? "",
                                variant: .compact,
                                extraHelp: "Hear On'yomi reading (\(kanji.onReadings.first ?? ""))"
                            )
                            .fixedSize()
                        }
                    }
                    if !kanji.kunReadings.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Text("Kun'yomi:")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                            Text(kanji.kunReadings.joined(separator: "、"))
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            SpeakerButton(
                                text: kanji.kunReadings.first ?? "",
                                variant: .compact,
                                extraHelp: "Hear Kun'yomi reading (\(kanji.kunReadings.first ?? ""))"
                            )
                            .fixedSize()
                        }
                    }
                }

                if !radicalIds.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Component Radicals (Tap to Search):")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 8) {
                            ForEach(radicalIds, id: \.self) { radId in
                                let meta = RadicalCatalog.meta(for: radId)
                                Button {
                                    engine.openRadicalBuilder(withRadicals: [radId], targetStrokes: 0)
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(meta.glyph)
                                            .font(.headline.weight(.bold))
                                        Text(meta.name)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else if !kanji.componentRadicals.isEmpty {
                    Text("Components: \(kanji.componentRadicals)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                WrappingHStack(alignment: .center, horizontalSpacing: 10, verticalSpacing: 10) {
                    Button {
                        engine.openFisheye(codepoint: kanji.codepoint)
                    } label: {
                        Label("Explore Compound Graph", systemImage: "circle.hexagongrid.fill")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Color.accentColor))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    if !radicalIds.isEmpty {
                        Button {
                            engine.openRadicalBuilder(withRadicals: radicalIds, targetStrokes: kanji.strokes)
                        } label: {
                            Label("Search by All \(radicalIds.count) Radicals", systemImage: "puzzlepiece.extension.fill")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(Capsule().fill(Color.primary.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(compactPadding ? 16 : 22)
        }
    }

    private func metadataPill(text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(0.16)))
    }

    private func resetStrokePlayback() {
        strokeTask?.cancel()
        strokeTask = nil
        isPlayingStrokes = false
        animatedStrokeCount = kanji.strokePolylines.count
    }

    private func replayStrokesFromStart() {
        strokeTask?.cancel()
        animatedStrokeCount = 0
        startStrokeAnimationLoop()
    }

    private func toggleStrokePlayback() {
        if isPlayingStrokes {
            strokeTask?.cancel()
            strokeTask = nil
            isPlayingStrokes = false
            return
        }
        if animatedStrokeCount >= kanji.strokePolylines.count {
            animatedStrokeCount = 0
        }
        startStrokeAnimationLoop()
    }

    private func stepStrokeBackward() {
        strokeTask?.cancel()
        strokeTask = nil
        isPlayingStrokes = false
        withAnimation(.easeOut(duration: 0.14)) {
            animatedStrokeCount = max(0, min(animatedStrokeCount, kanji.strokePolylines.count) - 1)
        }
    }

    private func stepStrokeForward() {
        strokeTask?.cancel()
        strokeTask = nil
        isPlayingStrokes = false
        withAnimation(.easeOut(duration: 0.14)) {
            animatedStrokeCount = min(kanji.strokePolylines.count, animatedStrokeCount + 1)
        }
    }

    private func startStrokeAnimationLoop() {
        let total = kanji.strokePolylines.count
        guard total > 0 else { return }
        isPlayingStrokes = true
        let startFrom = min(animatedStrokeCount, total)
        strokeTask = Task {
            for nextCount in (startFrom + 1)...total {
                try? await Task.sleep(for: .milliseconds(260))
                if Task.isCancelled { return }
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.18)) {
                        animatedStrokeCount = nextCount
                    }
                }
            }
            if !Task.isCancelled {
                await MainActor.run {
                    isPlayingStrokes = false
                    strokeTask = nil
                }
            }
        }
    }
}

struct KanjiVectorDiagram: View {
    let polylines: [[CGPoint]]
    let visibleCount: Int
    var highlightLatest: Bool = false

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height

            var grid = Path()
            grid.move(to: CGPoint(x: w * 0.5, y: 0))
            grid.addLine(to: CGPoint(x: w * 0.5, y: h))
            grid.move(to: CGPoint(x: 0, y: h * 0.5))
            grid.addLine(to: CGPoint(x: w, y: h * 0.5))
            ctx.stroke(grid, with: .color(.primary.opacity(0.14)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

            let count = min(visibleCount, polylines.count)
            for idx in 0..<count {
                let pts = polylines[idx]
                guard pts.count >= 2 else { continue }
                var path = Path()
                path.move(to: CGPoint(x: pts[0].x * w, y: pts[0].y * h))
                for p in pts.dropFirst() {
                    path.addLine(to: CGPoint(x: p.x * w, y: p.y * h))
                }
                let isLatest = highlightLatest && (idx == count - 1)
                ctx.stroke(
                    path,
                    with: .color(isLatest ? Color.accentColor : Color.primary),
                    style: StrokeStyle(lineWidth: isLatest ? 8.5 : 6.5, lineCap: .round, lineJoin: .round)
                )

                let startPt = CGPoint(x: pts[0].x * w, y: pts[0].y * h)
                if isLatest {
                    let haloRect = CGRect(x: startPt.x - 6, y: startPt.y - 6, width: 12, height: 12)
                    ctx.stroke(Path(ellipseIn: haloRect), with: .color(.orange), lineWidth: 2)
                }
                ctx.draw(
                    Text("\(idx + 1)")
                        .font(.system(size: isLatest ? 11.5 : 10, weight: .bold, design: .rounded))
                        .foregroundColor(isLatest ? .yellow : .orange),
                    at: CGPoint(x: startPt.x - 8, y: startPt.y - 8)
                )
            }
        }
    }
}

// MARK: - Compound Kanji screen (decompose a word into its per-kanji parts)

/// A first-class screen that takes any multi-kanji word and decomposes it into its
/// individual kanji — each inspectable on its own (its readings, meaning, JLPT/grade,
/// and a drill into that kanji's *own* detail page or fisheye). The header surfaces
/// the pedagogically interesting bit: how the compound's reading assembles from the
/// parts, flagging 熟字訓 (jukujikun) when a part uses a meaning-based reading.
///
/// It is a pure-SwiftUI composition over the engine's existing per-kanji `kanjiDNA`
/// (built by `build_per_kanji_ruby`); no new core data is needed. A literal
/// multi-centered "fisheye of fisheyes" for the whole compound is a deliberate later
/// step — each kanji here drills into its *single*-centered fisheye instead.
struct CompoundKanjiView: View {
    @ObservedObject var engine: DaiJishowEngine
    @State private var wordQuery: String = ""
    @FocusState private var isSearchFocused: Bool
    @State private var peekedKana: Bool = false
    @State private var peekedGloss: Bool = false

    /// Canonical multi-kanji compounds for the empty-state chips / on-screen search.
    private let exampleWords = ["漢字", "日本語", "勉強", "日本", "言葉"]

    private var entry: EntryDetail? { engine.compoundEntry }
    private var insights: WordLexicalInsights? { engine.compoundInsights }
    private var parts: [WordKanjiDNA] { engine.compoundInsights?.kanjiDNA ?? [] }

    private var hideKanaActive: Bool {
        engine.recallMode == .hideKana && !peekedKana
    }

    private var hideGlossActive: Bool {
        engine.recallMode == .hideGloss && !peekedGloss
    }

    /// The "Try:" chips: the most frequent compound for each recent kanji first
    /// (personalized to what the user has been studying), padded with the canonical
    /// examples when the ring is sparse, capped so the row stays tidy. Words are
    /// de-duplicated, so `id: \.word` keeps the ForEach happy even for the
    /// canonical fallback chips (which share a zero entry id).
    private var tryChips: [CompoundExample] {
        var seen = Set<String>()
        var chips = engine.recentCompoundExamples.filter { seen.insert($0.word).inserted }
        for w in exampleWords where seen.insert(w).inserted && chips.count < 6 {
            chips.append(CompoundExample(entryId: 0, word: w, kana: "", seedGlyph: ""))
        }
        return Array(chips.prefix(6))
    }

    var body: some View {
        GeometryReader { viewportGeo in
            let viewportWidth = max(1, viewportGeo.size.width)
            let effectiveWidth = min(viewportWidth, 960)
            let compact = effectiveWidth < 600
            let stackActions = effectiveWidth < 560

            ScrollView {
                VStack(spacing: 16) {
                    searchRow(compact: compact)

                    if let notice = engine.compoundSearchNotice {
                        Text(notice)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 4)
                    }

                    if let entry, !parts.isEmpty {
                        headerCard(entry, compact: compact, stackActions: stackActions)
                        readingInsightCard(entry, compact: compact)
                        kanjiCards(compact: compact)
                    } else if let entry {
                        headerCard(entry, compact: compact, stackActions: stackActions)
                        kanaNote
                    } else {
                        emptyState
                    }
                }
                .padding(compact ? 14 : 20)
                .frame(maxWidth: 960)
                .frame(width: viewportWidth, alignment: .top)
                .textSelection(.enabled)
                .contextMenu {
                    copyMenu
                }
            }
        }
        // The field is the primary input on this screen, so grab focus on arrival —
        // this is the screen whose search the user mistook for the top omni-search,
        // so making the field obvious and ready is the whole point.
        .onAppear {
            isSearchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .daiJishowFocusSearch)) { _ in
            isSearchFocused = true
        }
        .onChange(of: entry?.header.id) { _, _ in
            peekedKana = false
            peekedGloss = false
        }
        .onChange(of: engine.recallMode) { _, _ in
            peekedKana = false
            peekedGloss = false
        }
    }

    /// Right-click affordances on the whole screen: speak the headword, copy the
    /// entry, or copy just the headword — mirroring the word-detail context menu so
    /// nothing on the compound screen is un-copyable.
    @ViewBuilder
    private var copyMenu: some View {
        if let entry {
            Button {
                SpeechEngine.shared.speak(entry.header.kanaHead)
            } label: {
                Label("Speak Headword", systemImage: "speaker.wave.2.fill")
            }
            .disabled(!SpeechEngine.shared.japaneseVoiceAvailable
                      || entry.header.kanaHead.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Divider()
            Button {
                engine.copyText(entry.copyText)
            } label: {
                Label("Copy Entry", systemImage: "doc.on.doc")
            }
            Button {
                engine.copyText(entry.header.displayHeadword)
            } label: {
                Label("Copy Headword", systemImage: "text.cursor")
            }
        } else {
            Text("Nothing to copy yet — decompose a word first.")
                .font(.caption)
        }
    }

    // MARK: Search row

    private func searchRow(compact: Bool) -> some View {
        GlassCard(cornerRadius: 16, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "square.split.2x2.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    TextField(compact ? "Decompose a word… (e.g. 漢字)" : "Decompose a word…  (e.g. 漢字, 日本語, 勉強)", text: $wordQuery)
                        .textFieldStyle(.plain)
                        .font(compact ? .callout : .title3)
                        .focused($isSearchFocused)
                        .onSubmit { engine.decomposeWordQuery(wordQuery) }
                    Button("Decompose") {
                        engine.decomposeWordQuery(wordQuery)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(compact ? .small : .regular)
                    .fixedSize()
                    .disabled(wordQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)

                WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 6) {
                    Text("Try:")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                    ForEach(tryChips, id: \.word) { ex in
                        tryChip(ex)
                    }
                }
                .padding(.horizontal, 14)
            }
            .padding(.vertical, 12)
        }
    }

    /// A single "Try:" chip. A personalized chip (seeded from a recent kanji) shows
    /// the compound + kana and names the seed kanji in its tooltip; a canonical
    /// fallback chip just shows the word.
    private func tryChip(_ ex: CompoundExample) -> some View {
        Button {
            engine.decomposeWordQuery(ex.word)
        } label: {
            HStack(spacing: 5) {
                Text(ex.word)
                    .font(.caption.weight(.medium))
                if !ex.kana.isEmpty && !hideKanaActive {
                    Text(ex.kana)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .help(ex.seedGlyph.isEmpty
              ? "Decompose \(ex.word)"
              : "Top compound for recent kanji \(ex.seedGlyph): \(ex.word)\(ex.kana.isEmpty ? "" : " (\(ex.kana))")")
    }

    // MARK: Header — the word with per-kanji ruby

    private func headerCard(_ entry: EntryDetail, compact: Bool, stackActions: Bool) -> some View {
        let pad: CGFloat = compact ? 14 : 18

        let rubySection = Group {
            if entry.rubyCells.isEmpty {
                Text(entry.header.displayHeadword)
                    .font(.system(size: stackActions ? 40 : 52, weight: .bold))
            } else {
                WrappingHStack(alignment: .bottom, horizontalSpacing: 8, verticalSpacing: 6) {
                    ForEach(entry.rubyCells) { cell in
                        VStack(spacing: 2) {
                            Text(hideKanaActive || cell.furigana.isEmpty ? " " : cell.furigana)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .opacity(hideKanaActive || cell.furigana.isEmpty ? 0 : 1)
                                .lineLimit(1)
                                .fixedSize()
                            Text(cell.surface)
                                .font(.system(size: stackActions ? 36 : 46, weight: .bold))
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                }
            }
        }

        let actionsSection = WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 8) {
            if !entry.header.kanaHead.isEmpty {
                SpeakerButton(text: entry.header.kanaHead, variant: .headword)
                    .fixedSize()
                    .help("Hear the headword \(entry.header.displayHeadword)")
            }
            BookmarkDeckControl(
                engine: engine,
                studyStore: engine.studyStore,
                item: engine.studyItem(for: entry, insights: insights),
                compact: false
            )
            .fixedSize()
            Button {
                engine.openWordEntry(entryId: entry.header.id)
            } label: {
                Label("Show in context", systemImage: "text.book.closed.fill")
                    .font(.caption.weight(.semibold))
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .help("Open \(entry.header.displayHeadword)'s full dictionary entry — definitions, examples, and inflections — instead of this decomposition")
        }

        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                if stackActions {
                    VStack(alignment: .leading, spacing: 10) {
                        rubySection
                        actionsSection
                    }
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        rubySection
                        Spacer(minLength: 8)
                        actionsSection
                    }
                }

                WrappingHStack(alignment: .center, horizontalSpacing: 10, verticalSpacing: 6) {
                    if !entry.header.kanaHead.isEmpty {
                        if hideKanaActive {
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) { peekedKana = true }
                            } label: {
                                Label("Peek Reading", systemImage: "eye")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.primary.opacity(0.10)))
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(entry.header.kanaHead)
                                .font(.title3.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !entry.header.primaryGloss.isEmpty {
                        if hideGlossActive {
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) { peekedGloss = true }
                            } label: {
                                Label("Peek Meaning", systemImage: "eye")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.primary.opacity(0.10)))
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(entry.header.primaryGloss)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.tail)
                        }
                    }
                }
            }
            .padding(pad)
        }
    }

    // MARK: Reading insight — how the compound's reading assembles

    private func readingInsightCard(_ entry: EntryDetail, compact: Bool) -> some View {
        // The honest "reading part" of a compound is the *ruby cell*, not a per-kanji
        // on-reading: the corpus bundles multi-kanji subwords (e.g. 日本→にほん) into a
        // single cell, so iterating per-kanji on-readings would misleadingly imply 日本語
        // is read ニチ+ホン+ご. Iterate the cells instead: 日本(にほん) + 語(ご).
        let cells = entry.rubyCells
        let jukujikun = parts.filter { $0.isJukujikun }
        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                Label("How the reading assembles", systemImage: "waveform.path.ecg.rectangle")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .help("Each ruby cell shows the reading it carries *inside this compound*; the compound's reading is assembled from them, but is not always their sum.")

                WrappingHStack(alignment: .center, horizontalSpacing: 10, verticalSpacing: 10) {
                    ForEach(Array(cells.enumerated()), id: \.offset) { idx, cell in
                        VStack(spacing: 4) {
                            Text(hideKanaActive ? "•••" : (cell.furigana.isEmpty ? "—" : cell.furigana))
                                .font(.caption.weight(cell.furigana.isEmpty ? .regular : .medium))
                                .foregroundStyle(hideKanaActive || cell.furigana.isEmpty ? Color.secondary : Color.cyan)
                                .lineLimit(1)
                                .help(cell.furigana.isEmpty
                                      ? "No reading recorded for \(cell.surface) in this compound."
                                      : "\(cell.surface) is read \(cell.furigana) inside this compound.")
                            Text(cell.surface)
                                .font(.system(size: 28, weight: .bold))
                        }
                        if idx < cells.count - 1 {
                            Text("+")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("→")
                        .font(.title3.weight(.bold))
                    VStack(spacing: 4) {
                        Text(entry.header.displayHeadword)
                            .font(.system(size: 28, weight: .bold))
                        Text(hideKanaActive ? "•••" : (entry.header.kanaHead.isEmpty ? "—" : entry.header.kanaHead))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(hideKanaActive ? .secondary : Color.accentColor)
                    }
                }

                if !jukujikun.isEmpty {
                    Text("…uses 熟字訓 (jukujikun): \(jukujikun.map { $0.glyph }.joined(separator: "・")) takes a meaning-based reading here, not one in its own standard on/kun set.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("The compound's reading is assembled from the parts' on readings — not always their literal sum.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(compact ? 14 : 18)
        }
    }

    // MARK: Per-kanji component cards (the core)

    private func kanjiCards(compact: Bool) -> some View {
        GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                Label("Components (\(parts.count))", systemImage: "square.grid.2x2.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .help("Each kanji that makes up this word. Open its detail page, or its own single-kanji fisheye, to inspect it on its own.")

                WrappingHStack(alignment: .top, horizontalSpacing: 12, verticalSpacing: 12) {
                    ForEach(parts) { part in
                        kanjiCard(part, compact: compact)
                    }
                }
            }
            .padding(compact ? 14 : 18)
        }
    }

    private func kanjiCard(_ part: WordKanjiDNA, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Text(part.glyph)
                    .font(.system(size: compact ? 34 : 40, weight: .bold))
                    .frame(width: compact ? 50 : 58, height: compact ? 50 : 58)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(hideGlossActive
                             ? "Hidden"
                             : (part.meanings.split(separator: ";").first.map(String.init) ?? "Kanji"))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(hideGlossActive ? .secondary : .primary)
                            .lineLimit(2)
                        if part.strokes > 0 {
                            Text("\(part.strokes)画")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        if !part.jlptLabel.isEmpty {
                            Text(part.jlptLabel)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.cyan)
                        }
                        if !part.gradeLabel.isEmpty {
                            Text(part.gradeLabel)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        if part.isJukujikun {
                            Text("熟字訓")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange.opacity(0.22)))
                                .foregroundStyle(.orange)
                        }
                    }

                    if !hideKanaActive {
                        if !part.onReadings.isEmpty {
                            readingTokenRow(label: "音", tokens: part.onReadings.prefix(4).map { $0 }, matched: part.matchedReadingNormalized)
                        }
                        if !part.kunReadings.isEmpty {
                            readingTokenRow(label: "訓", tokens: part.kunReadings.prefix(4).map { $0 }, matched: part.matchedReadingNormalized)
                        }
                    }
                }
            }

            WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 6) {
                if let read = part.intermediateReading {
                    SpeakerButton(text: read, variant: .compact)
                        .fixedSize()
                        .help(part.intermediateIsFallback
                              ? "Hear \(part.glyph)'s on-reading \(read)"
                              : "Hear \(part.glyph) read \(read) inside this compound")
                }
                Button {
                    engine.openKanjiDetail(codepoint: part.codepoint)
                } label: {
                    Label("Detail", systemImage: "character.book.closed")
                }
                .controlSize(.small)
                .fixedSize()
                .help("Open \(part.glyph)'s detail page")

                Button {
                    engine.openFisheye(codepoint: part.codepoint)
                } label: {
                    Label("Graph", systemImage: "circle.hexagongrid.fill")
                }
                .controlSize(.small)
                .fixedSize()
                .help("Open \(part.glyph)'s own single-kanji compound graph — the whole compound's multi-centered fisheye is a later step")
            }
        }
        .padding(12)
        .frame(maxWidth: compact ? .infinity : nil, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
        )
    }

    private func readingTokenRow(label: String, tokens: [String], matched: String?) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text(label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 14, alignment: .leading)
                .padding(.top, 2)
            WrappingHStack(alignment: .center, horizontalSpacing: 4, verticalSpacing: 4) {
                ForEach(Array(tokens.enumerated()), id: \.offset) { _, tok in
                    let isMatch = matched != nil && tok == matched
                    Text(tok)
                        .font(.caption2.weight(isMatch ? .bold : .regular))
                        .foregroundStyle(isMatch ? .cyan : .primary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(isMatch ? Color.cyan.opacity(0.18) : Color.primary.opacity(0.06)))
                }
            }
        }
    }

    // MARK: States

    private var kanaNote: some View {
        GlassCard(cornerRadius: 20, surface: .content) {
            VStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.title)
                    .foregroundStyle(.secondary)
                Text("This word has no kanji to decompose — it's written in kana only.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Try a two-kanji word like 漢字 or 勉強.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.split.2x2.fill")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)
            VStack(spacing: 6) {
                Text("Compound Kanji")
                    .font(.title.weight(.bold))
                Text("Decompose any multi-kanji word into its parts — inspect each kanji's readings & meaning, and see how the compound's reading assembles from them.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
            WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(exampleWords, id: \.self) { word in
                    Button(word) {
                        engine.decomposeWordQuery(word)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .help("Decompose \(word)")
                }
            }
            Text("Or type a word above and press Enter.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(40)
    }
}

// MARK: - 7-Slot Multi-Radical Builder View

struct RadicalBuilderView: View {
    @ObservedObject var engine: DaiJishowEngine
    @State private var activeSlot: Int = 0
    @State private var radicalStrokeFilter: Int = 0
    @State private var radicalSearchText: String = ""

    private var filteredCatalog: [RadicalMeta] {
        let q = radicalSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return RadicalCatalog.all.filter { rad in
            if radicalStrokeFilter > 0 && rad.strokes != radicalStrokeFilter {
                return false
            }
            if !q.isEmpty {
                let idStr = String(rad.id)
                let matchText = rad.glyph.contains(q)
                    || rad.name.lowercased().contains(q)
                    || rad.variants.contains(q)
                    || idStr == q
                if !matchText { return false }
            }
            return true
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let compactWidth = w > 0 && w < 600
            let compactHeight = h > 0 && h < 500
            let tileSize: CGFloat = compactHeight ? 50 : (compactWidth ? 56 : 68)
            let horizPad: CGFloat = (compactWidth || compactHeight) ? 12 : 24

            let strokeControls = VStack(alignment: .leading, spacing: compactHeight ? 3 : 6) {
                if !compactHeight {
                    Text("Total Kanji Strokes")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Stepper(
                        engine.radicalTargetStrokes == 0 ? "Any Strokes" : "\(engine.radicalTargetStrokes) strokes",
                        value: $engine.radicalTargetStrokes,
                        in: 0...30
                    )
                    .fixedSize()
                    .onChange(of: engine.radicalTargetStrokes) { _, newVal in
                        engine.searchRadicals(
                            selectedIds: engine.radicalSelectedIds,
                            targetStrokes: Int16(newVal),
                            tolerance: engine.radicalStrokeTolerance
                        )
                    }

                    if engine.radicalTargetStrokes > 0 {
                        VStack(alignment: .leading, spacing: 3) {
                            if !compactHeight {
                                Text("Tolerance")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                            Picker("Stroke Tolerance", selection: $engine.radicalStrokeTolerance) {
                                Text("Exact").tag(Int8(0))
                                Text("±1").tag(Int8(1))
                                Text("±2").tag(Int8(2))
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 112, alignment: .center)
                            .onChange(of: engine.radicalStrokeTolerance) { _, newTol in
                                engine.searchRadicals(
                                    selectedIds: engine.radicalSelectedIds,
                                    targetStrokes: Int16(engine.radicalTargetStrokes),
                                    tolerance: newTol
                                )
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 4)

            let clearButton = Group {
                if !engine.radicalSelectedIds.isEmpty || engine.radicalTargetStrokes > 0 {
                    Button {
                        activeSlot = 0
                        engine.searchRadicals(selectedIds: [], targetStrokes: 0, tolerance: 0)
                    } label: {
                        Label("Clear", systemImage: "xmark.circle.fill")
                            .font(compactHeight ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                            .fixedSize()
                            .padding(.horizontal, compactHeight ? 10 : 12)
                            .padding(.vertical, compactHeight ? 6 : 8)
                            .background(Capsule().fill(Color.primary.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                }
            }

            let topSlotStrip = Group {
                if compactHeight {
                    HStack(spacing: 8) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(0..<7, id: \.self) { slotIdx in
                                    radicalSlotTile(slotIdx, size: tileSize)
                                }
                            }
                        }
                        strokeControls
                        clearButton
                    }
                } else {
                    WrappingHStack(alignment: .center, horizontalSpacing: compactWidth ? 8 : 10, verticalSpacing: 8) {
                        ForEach(0..<7, id: \.self) { slotIdx in
                            radicalSlotTile(slotIdx, size: tileSize)
                        }
                        strokeControls
                        clearButton
                    }
                }
            }
            .padding(.horizontal, horizPad)
            .padding(.top, compactHeight ? 6 : 14)

            if compactWidth {
                ScrollView {
                    VStack(spacing: 12) {
                        topSlotStrip
                        VStack(spacing: 12) {
                            catalogCard
                                .frame(height: 290)
                            matchesCard
                                .frame(minHeight: 240)
                        }
                        .padding(.horizontal, horizPad)
                        .padding(.bottom, 16)
                    }
                }
            } else {
                VStack(spacing: compactHeight ? 8 : 16) {
                    topSlotStrip
                    HStack(alignment: .top, spacing: compactHeight ? 12 : 20) {
                        catalogCard
                            .frame(maxWidth: w < 860 ? 340 : 440)
                        matchesCard
                    }
                    .padding(.horizontal, horizPad)
                    .padding(.bottom, compactHeight ? 8 : 20)
                }
            }
        }
        .onAppear {
            activeSlot = min(6, engine.radicalSelectedIds.count)
        }
    }

    private func radicalSlotTile(_ slotIdx: Int, size: CGFloat) -> some View {
        let isFilled = slotIdx < engine.radicalSelectedIds.count
        let isSelectedSlot = (slotIdx == activeSlot)
        let radId = isFilled ? engine.radicalSelectedIds[slotIdx] : 0
        let meta = isFilled ? RadicalCatalog.meta(for: radId) : nil
        let small = size < 58

        return Button {
            if isFilled {
                var updated = engine.radicalSelectedIds
                updated.remove(at: slotIdx)
                activeSlot = min(slotIdx, updated.count)
                engine.searchRadicals(
                    selectedIds: updated,
                    targetStrokes: Int16(engine.radicalTargetStrokes),
                    tolerance: engine.radicalStrokeTolerance
                )
            } else {
                activeSlot = slotIdx
            }
        } label: {
            VStack(spacing: small ? 1 : 2) {
                Text(isFilled ? (meta?.glyph ?? "?") : "＋")
                    .font(.system(size: small ? 20 : 26, weight: .bold))
                    .foregroundStyle(isFilled ? .primary : .secondary)

                Text(isFilled ? (meta?.name ?? "#\(radId)") : "Slot \(slotIdx + 1)")
                    .font(.system(size: small ? 9 : 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: small ? 12 : 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: small ? 12 : 16, style: .continuous)
                            .strokeBorder(
                                isSelectedSlot ? Color.accentColor : Color.primary.opacity(0.22),
                                lineWidth: isSelectedSlot ? 2.5 : 1
                            )
                    }
            }
        }
        .buttonStyle(.plain)
        .help(isFilled ? "Remove \(meta?.glyph ?? "") (\(meta?.name ?? "")) from slot \(slotIdx + 1)" : "Select slot \(slotIdx + 1)")
    }

    private var catalogCard: some View {
        GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("214 Kangxi Radicals")
                        .font(.headline)
                    Spacer()
                    Text("\(filteredCatalog.count) shown")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Filter radical by name, kanji, or #...", text: $radicalSearchText)
                        .textFieldStyle(.plain)
                    if !radicalSearchText.isEmpty {
                        Button {
                            radicalSearchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .djAccessibleControl(label: "Clear radical filter")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.08)))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        strokeFilterChip(label: "All", strokes: 0)
                        ForEach(1...17, id: \.self) { st in
                            if RadicalCatalog.all.contains(where: { $0.strokes == st }) {
                                strokeFilterChip(label: "\(st)画", strokes: st)
                            }
                        }
                    }
                }

                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 8)], spacing: 8) {
                        ForEach(filteredCatalog) { rad in
                            let isSelected = engine.radicalSelectedIds.contains(rad.id)
                            Button {
                                var updated = engine.radicalSelectedIds
                                if let existingIdx = updated.firstIndex(of: rad.id) {
                                    updated.remove(at: existingIdx)
                                    activeSlot = min(existingIdx, updated.count)
                                } else {
                                    if activeSlot < updated.count {
                                        updated[activeSlot] = rad.id
                                    } else if updated.count < 7 {
                                        updated.append(rad.id)
                                    }
                                    activeSlot = min(6, updated.count)
                                }
                                engine.searchRadicals(
                                    selectedIds: updated,
                                    targetStrokes: Int16(engine.radicalTargetStrokes),
                                    tolerance: engine.radicalStrokeTolerance
                                )
                            } label: {
                                VStack(spacing: 2) {
                                    Text(rad.glyph)
                                        .font(.system(size: 24, weight: .bold))
                                    Text(rad.name)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Text("\(rad.strokes)画")
                                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                                        .foregroundStyle(isSelected ? Color.accentColor : .secondary.opacity(0.85))
                                }
                                .frame(maxWidth: .infinity, minHeight: 62)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(isSelected ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.06))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .help("Radical #\(rad.id): \(rad.glyph) (\(rad.name), \(rad.strokes) strokes)")
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private var matchesCard: some View {
        GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Matching Kanji (\(engine.radicalMatches.count))")
                        .font(.headline)
                    Spacer()
                    if engine.radicalTargetStrokes > 0 {
                        Text("Filtered to \(engine.radicalTargetStrokes)\(engine.radicalStrokeTolerance > 0 ? " ±\(engine.radicalStrokeTolerance)" : "") strokes")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }
                }

                if engine.radicalMatches.isEmpty {
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "character.magnify")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text(engine.radicalSelectedIds.isEmpty && engine.radicalTargetStrokes == 0
                                 ? "Pick one or more radicals, or set a stroke count above."
                                 : "No Kanji match this exact radical + stroke combination.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding()
                        Spacer()
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 8)], spacing: 10) {
                            ForEach(engine.radicalMatches, id: \.self) { cp in
                                let meta = engine.kanjiIndexItem(for: cp)
                                Button {
                                    engine.openKanjiDetail(codepoint: cp)
                                } label: {
                                    VStack(spacing: 2) {
                                        Text(String(UnicodeScalar(cp)!))
                                            .font(.system(size: 30, weight: .bold))
                                        if let st = meta?.strokes, st > 0 {
                                            Text("\(st)画")
                                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 64)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.08)))
                                }
                                .buttonStyle(.plain)
                                .help(meta.map { "\($0.glyph) — \($0.meanings)" } ?? "Open kanji detail")
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func strokeFilterChip(label: String, strokes: Int) -> some View {
        let active = (radicalStrokeFilter == strokes)
        return Button {
            radicalStrokeFilter = strokes
        } label: {
            Text(label)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(active ? Color.accentColor : Color.primary.opacity(0.08)))
                .foregroundStyle(active ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Multi-Mode Kanji Lookup View

struct KanjiLookupView: View {
    @ObservedObject var engine: DaiJishowEngine

    private let skipPatterns: [(id: Int, title: String, subtitle: String, icon: String)] = [
        (1, "Left-Right (⿰)", "e.g. 明, 休, 時", "rectangle.split.2x1"),
        (2, "Top-Bottom (⿱)", "e.g. 花, 男, 字", "rectangle.split.1x2"),
        (3, "Enclosure (⿵/⿷/⿴)", "e.g. 国, 道, 医", "rectangle.inset.filled"),
        (4, "Solid / Single", "e.g. 大, 木, 水", "square.fill")
    ]

    private let gradeOptions: [(id: Int, label: String)] = [
        (1, "Grade 1 (80)"),
        (2, "Grade 2 (160)"),
        (3, "Grade 3 (200)"),
        (4, "Grade 4 (202)"),
        (5, "Grade 5 (193)"),
        (6, "Grade 6 (191)"),
        (8, "Secondary Jōyō"),
        (9, "Jinmeiyō"),
        (-5, "JLPT N5"),
        (-4, "JLPT N4"),
        (-3, "JLPT N3"),
        (-2, "JLPT N2"),
        (-1, "JLPT N1")
    ]

    var body: some View {
        GeometryReader { viewportGeo in
            let viewportWidth = max(1, viewportGeo.size.width)
            let viewportHeight = max(1, viewportGeo.size.height)
            let compactLookup = viewportWidth < 680
            let isShortLandscape = viewportWidth > viewportHeight && viewportHeight < 480

            Group {
                if isShortLandscape {
                    ScrollView {
                        VStack(spacing: 12) {
                            lookupFilterCard(compactLookup: compactLookup)
                                .padding(.horizontal, 12)
                                .padding(.top, 8)
                            lookupResultsCard(compactLookup: compactLookup, scrollableInside: false)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 12)
                        }
                        .frame(width: viewportWidth)
                    }
                } else {
                    VStack(spacing: compactLookup ? 12 : 16) {
                        lookupFilterCard(compactLookup: compactLookup)
                            .padding(.horizontal, compactLookup ? 12 : 24)
                            .padding(.top, compactLookup ? 8 : 14)

                        lookupResultsCard(compactLookup: compactLookup, scrollableInside: true)
                            .padding(.horizontal, compactLookup ? 12 : 24)
                            .padding(.bottom, compactLookup ? 12 : 20)
                    }
                    .frame(width: viewportWidth, height: viewportHeight)
                }
            }
        }
        .onAppear {
            if engine.kanjiLookupResults.isEmpty {
                engine.runKanjiLookup()
            }
        }
    }

    private func lookupFilterCard(compactLookup: Bool) -> some View {
        GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 14) {
                WrappingHStack(alignment: .center, horizontalSpacing: 12, verticalSpacing: 10) {
                    if compactLookup {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(KanjiLookupMode.allCases) { mode in
                                    let active = (engine.kanjiLookupMode == mode)
                                    Button {
                                        engine.kanjiLookupMode = mode
                                        engine.runKanjiLookup()
                                    } label: {
                                        Text(mode.rawValue)
                                            .font(.caption.weight(active ? .bold : .medium))
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(
                                                Capsule().fill(active ? Color.accentColor : Color.primary.opacity(0.08))
                                            )
                                            .foregroundStyle(active ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    } else {
                        Picker("Lookup Mode", selection: $engine.kanjiLookupMode) {
                            ForEach(KanjiLookupMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(minWidth: 340, maxWidth: 540)
                        .onChange(of: engine.kanjiLookupMode) { _, _ in
                            engine.runKanjiLookup()
                        }
                    }

                    Picker("Sort By", selection: $engine.kanjiLookupSort) {
                        ForEach(KanjiSortOrder.allCases) { order in
                            Label(order.rawValue, systemImage: "arrow.up.arrow.down").tag(order)
                        }
                    }
                    .frame(maxWidth: 195)
                    .fixedSize(horizontal: true, vertical: false)
                    .onChange(of: engine.kanjiLookupSort) { _, _ in
                        engine.runKanjiLookup()
                    }
                }

                modeControlsView
            }
            .padding(compactLookup ? 14 : 18)
        }
    }

    private func lookupResultsCard(compactLookup: Bool, scrollableInside: Bool) -> some View {
        let gridContent = LazyVGrid(
            columns: [GridItem(.adaptive(minimum: compactLookup ? 74 : 92), spacing: 10)],
            spacing: 10
        ) {
            ForEach(engine.kanjiLookupResults) { item in
                Button {
                    engine.openKanjiDetail(codepoint: item.codepoint)
                } label: {
                    VStack(spacing: 3) {
                        HStack(spacing: 4) {
                            Text("\(item.strokes)画")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 2)
                            if !item.gradeLabel.isEmpty {
                                Text(item.gradeLabel)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Color.accentColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            } else if !item.jlptLabel.isEmpty {
                                Text(item.jlptLabel)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.green)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                        }
                        .padding(.horizontal, 6)

                        Text(item.glyph)
                            .font(.system(size: compactLookup ? 28 : 34, weight: .bold))
                            .foregroundStyle(.primary)

                        Text(item.primaryReading.isEmpty ? (item.meanings.split(separator: ";").first.map(String.init) ?? "") : item.primaryReading)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 4)
                    }
                    .frame(maxWidth: .infinity, minHeight: compactLookup ? 78 : 88)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                            )
                    )
                }
                .buttonStyle(.plain)
                .help("\(item.glyph) • \(item.meanings)")
            }
        }

        return GlassCard(cornerRadius: 20, surface: .content) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Indexed Kanji Results (\(engine.kanjiLookupResults.count))")
                        .font(.headline)
                    Spacer()
                    if !compactLookup {
                        Text("Tap any kanji (or press Enter) for strokes, readings & compounds")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if engine.kanjiLookupResults.isEmpty {
                    if scrollableInside { Spacer() }
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("No kanji matched the current \(engine.kanjiLookupMode.rawValue) filter.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, scrollableInside ? 0 : 24)
                    if scrollableInside { Spacer() }
                } else if scrollableInside {
                    ScrollView {
                        gridContent
                    }
                } else {
                    gridContent
                }
            }
            .padding(compactLookup ? 14 : 18)
        }
    }

    @ViewBuilder
    private var modeControlsView: some View {
        switch engine.kanjiLookupMode {
        case .strokes:
            VStack(alignment: .leading, spacing: 10) {
                WrappingHStack(alignment: .center, horizontalSpacing: 14, verticalSpacing: 8) {
                    Text("Total Strokes:")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize()
                    Stepper("\(engine.kanjiLookupStrokeCount) strokes", value: $engine.kanjiLookupStrokeCount, in: 1...34)
                        .fixedSize(horizontal: true, vertical: false)
                        .onChange(of: engine.kanjiLookupStrokeCount) { _, _ in
                            engine.runKanjiLookup()
                        }

                    Picker("Tolerance", selection: $engine.kanjiLookupStrokeTolerance) {
                        Text("Exact").tag(0)
                        Text("±1").tag(1)
                        Text("±2").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .frame(minWidth: 140, maxWidth: 170)
                    .onChange(of: engine.kanjiLookupStrokeTolerance) { _, _ in
                        engine.runKanjiLookup()
                    }

                    Picker("Set", selection: $engine.kanjiLookupLevelFilter) {
                        Text("All Kanji").tag(0)
                        Text("Jōyō Only").tag(1)
                        Text("Kyōiku (G1–G6)").tag(2)
                        Text("JLPT Only").tag(3)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .onChange(of: engine.kanjiLookupLevelFilter) { _, _ in
                        engine.runKanjiLookup()
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(1...24, id: \.self) { st in
                            let isSelected = (engine.kanjiLookupStrokeCount == st)
                            Button {
                                engine.kanjiLookupStrokeCount = st
                                engine.runKanjiLookup()
                            } label: {
                                Text("\(st)")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .frame(width: 30, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08)))
                                    .foregroundStyle(isSelected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

        case .reading:
            WrappingHStack(alignment: .center, horizontalSpacing: 12, verticalSpacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "character.ja")
                        .foregroundStyle(.secondary)
                    TextField("Enter On or Kun reading in Romaji, Hiragana, or Katakana (e.g. sei, せい, おお)...", text: $engine.kanjiLookupReadingQuery)
                        .textFieldStyle(.plain)
                        .onChange(of: engine.kanjiLookupReadingQuery) { _, _ in
                            engine.runKanjiLookup()
                        }
                        .onSubmit {
                            if let first = engine.kanjiLookupResults.first {
                                engine.openKanjiDetail(codepoint: first.codepoint)
                            }
                        }
                    if !engine.kanjiLookupReadingQuery.isEmpty {
                        Button {
                            engine.kanjiLookupReadingQuery = ""
                            engine.runKanjiLookup()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .djAccessibleControl(label: "Clear reading search")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.08)))
                .frame(minWidth: 220, maxWidth: 420)

                Picker("Scope", selection: $engine.kanjiLookupReadingScope) {
                    Text("All Readings").tag(0)
                    Text("On'yomi").tag(1)
                    Text("Kun'yomi").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 220, maxWidth: 260)
                .onChange(of: engine.kanjiLookupReadingScope) { _, _ in
                    engine.runKanjiLookup()
                }

                Toggle("Exact", isOn: $engine.kanjiLookupReadingExact)
                    .toggleStyle(.switch)
                    .fixedSize()
                    .onChange(of: engine.kanjiLookupReadingExact) { _, _ in
                        engine.runKanjiLookup()
                    }
            }

        case .skip:
            VStack(alignment: .leading, spacing: 10) {
                WrappingHStack(alignment: .center, horizontalSpacing: 10, verticalSpacing: 8) {
                    ForEach(skipPatterns, id: \.id) { pat in
                        let selected = (engine.kanjiLookupSkipPattern == pat.id)
                        Button {
                            engine.kanjiLookupSkipPattern = pat.id
                            engine.runKanjiLookup()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: pat.icon)
                                    .font(.title3)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(pat.title)
                                        .font(.caption.weight(.bold))
                                    Text(pat.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(selected ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.07))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                WrappingHStack(alignment: .center, horizontalSpacing: 18, verticalSpacing: 8) {
                    Stepper(
                        engine.kanjiLookupSkipPart1 == 0 ? "Part 1 Strokes: Any" : "Part 1: \(engine.kanjiLookupSkipPart1) strokes",
                        value: $engine.kanjiLookupSkipPart1,
                        in: 0...25
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .onChange(of: engine.kanjiLookupSkipPart1) { _, _ in
                        engine.runKanjiLookup()
                    }

                    Stepper(
                        engine.kanjiLookupSkipPart2 == 0 ? "Part 2 Strokes: Any" : "Part 2: \(engine.kanjiLookupSkipPart2) strokes",
                        value: $engine.kanjiLookupSkipPart2,
                        in: 0...25
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .onChange(of: engine.kanjiLookupSkipPart2) { _, _ in
                        engine.runKanjiLookup()
                    }

                    if engine.kanjiLookupSkipPart1 > 0 || engine.kanjiLookupSkipPart2 > 0 {
                        Button("Reset Part Counts") {
                            engine.kanjiLookupSkipPart1 = 0
                            engine.kanjiLookupSkipPart2 = 0
                            engine.runKanjiLookup()
                        }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    }
                }
            }

        case .fourCorner:
            WrappingHStack(alignment: .center, horizontalSpacing: 14, verticalSpacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "number.square")
                        .foregroundStyle(.secondary)
                    TextField("Enter 1 to 4 Four-Corner digits (0–9, e.g. 4003 for 大)...", text: $engine.kanjiLookupFourCorner)
                        .textFieldStyle(.plain)
                        .onChange(of: engine.kanjiLookupFourCorner) { _, _ in
                            engine.runKanjiLookup()
                        }
                        .onSubmit {
                            if let first = engine.kanjiLookupResults.first {
                                engine.openKanjiDetail(codepoint: first.codepoint)
                            }
                        }
                    if !engine.kanjiLookupFourCorner.isEmpty {
                        Button {
                            engine.kanjiLookupFourCorner = ""
                            engine.runKanjiLookup()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .djAccessibleControl(label: "Clear Four-Corner search")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.08)))
                .frame(minWidth: 220, maxWidth: 420)

                Text("0=Lid • 1=Horizontal • 2=Vertical • 3=Dot • 4=Cross • 5=Skewer • 6=Box • 7=Angle • 8=Eight • 9=Small")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .gradeJlpt:
            WrappingHStack(alignment: .center, horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(gradeOptions, id: \.id) { opt in
                    let selected = (engine.kanjiLookupGradeFilter == opt.id)
                    Button {
                        engine.kanjiLookupGradeFilter = opt.id
                        engine.runKanjiLookup()
                    } label: {
                        Text(opt.label)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(selected ? Color.accentColor : Color.primary.opacity(0.08)))
                            .foregroundStyle(selected ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }

        case .meaning:
            HStack(spacing: 8) {
                Image(systemName: "text.magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search English Kanji meaning keywords (e.g. dragon, bridge, harmony, thunder)...", text: $engine.kanjiLookupMeaningQuery)
                    .textFieldStyle(.plain)
                    .onChange(of: engine.kanjiLookupMeaningQuery) { _, _ in
                        engine.runKanjiLookup()
                    }
                    .onSubmit {
                        if let first = engine.kanjiLookupResults.first {
                            engine.openKanjiDetail(codepoint: first.codepoint)
                        }
                    }
                if !engine.kanjiLookupMeaningQuery.isEmpty {
                    Button {
                        engine.kanjiLookupMeaningQuery = ""
                        engine.runKanjiLookup()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(label: "Clear meaning search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.08)))
        }
    }
}
