import SwiftUI
import DaiJishowCore
import DaiJishowMorph
#if canImport(UIKit)
import UIKit
#endif

extension Notification.Name {
    static let daiJishowOpenSettings = Notification.Name("DaiJishowOpenSettings")
}

@main
struct DaiJishowIOSApp: App {
    @StateObject private var engine: DaiJishowEngine

    init() {
        let resolvedPath = DatabaseLocator.locateDatabasePath()
        _engine = StateObject(wrappedValue: DaiJishowEngine(dbPath: resolvedPath))
    }

    var body: some Scene {
        WindowGroup {
            IOSWorkspaceView(engine: engine)
                .preferredColorScheme(engine.appearanceMode.colorScheme)
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("About Dai-Jishow") {
                    engine.showAbout = true
                }
                Button("Settings…") {
                    NotificationCenter.default.post(name: .daiJishowOpenSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: [.command])
            }

            CommandGroup(after: .pasteboard) {
                Button("Copy Entry") {
                    engine.copyActiveEntry()
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(engine.activeEntry == nil && engine.activeKanji == nil)
            }

            CommandGroup(after: .textEditing) {
                Divider()
                Button("Focus Search") {
                    NotificationCenter.default.post(name: .daiJishowFocusSearch, object: nil)
                }
                .keyboardShortcut("f", modifiers: [.command])
            }

            CommandGroup(after: .toolbar) {
                Button("Toggle Detailed / Reader Mode") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        engine.isWordCockpitExpanded.toggle()
                    }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(engine.activeScreen != .wordEntry)

                Button("Toggle Bookmark") {
                    engine.toggleSaveCurrentScreen()
                }
                .keyboardShortcut("b", modifiers: [.command])
                .disabled(engine.activeScreen != .wordEntry && engine.activeScreen != .kanjiDetail && engine.activeScreen != .fisheye)

                Divider()

                Button("Recall Mode: Full") {
                    engine.recallMode = .full
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button("Recall Mode: Hide Kana") {
                    engine.recallMode = .hideKana
                }
                .keyboardShortcut("2", modifiers: [.command])

                Button("Recall Mode: Hide Defn.") {
                    engine.recallMode = .hideGloss
                }
                .keyboardShortcut("3", modifiers: [.command])
            }

            CommandMenu("Navigate") {
                Button("Navigate Back") {
                    engine.goBack()
                }
                .keyboardShortcut("[", modifiers: [.command])
                .disabled(!engine.canGoBack)

                Button("Navigate Forward") {
                    engine.goForward()
                }
                .keyboardShortcut("]", modifiers: [.command])
                .disabled(!engine.canGoForward)

                Button("Open Navigation Deck (Z-Stack)") {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                        if engine.isZStackOpen {
                            engine.isZStackOpen = false
                        } else {
                            engine.openHistoryStack()
                        }
                    }
                }
                .keyboardShortcut("\\", modifiers: [.command])

                Divider()

                Button("Kanji Fisheye") {
                    let cp = engine.activeKanji?.codepoint ?? engine.recentKanji.first ?? 0x5927
                    engine.openFisheye(codepoint: cp)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Kanji Index") {
                    engine.openKanjiLookup()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button("7-Slot Radical Builder") {
                    engine.openRadicalBuilder()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Word Cloud") {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                        engine.openWordCosmos()
                    }
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])

                Button("Compounds") {
                    engine.openCompoundKanji()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("Saved Decks") {
                    engine.openStudyLibrary()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .help) {
                Button("Dai-Jishow Help & Shortcuts") {
                    engine.showHelp = true
                }
                .keyboardShortcut("/", modifiers: [.command])
            }
        }
    }
}

// MARK: - Unified iPhone & iPad Workspace

struct IOSWorkspaceView: View {
    @ObservedObject var engine: DaiJishowEngine
    @FocusState private var isRegularSearchFocused: Bool
    @FocusState private var isCompactSearchFieldFocused: Bool

    @State private var workspaceWidth: CGFloat = 0
    @State private var workspaceHeight: CGFloat = 0
    @State private var showSettings = false
    @State private var isCompactSearchPresented = false

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private var isShortLandscape: Bool {
        workspaceWidth > workspaceHeight && (verticalSizeClass == .compact || (workspaceHeight > 0 && workspaceHeight < 560))
    }

    private var isCompactWorkspace: Bool {
        horizontalSizeClass == .compact || isShortLandscape || (workspaceWidth > 0 && workspaceWidth < 680)
    }

    private var isPortraitWorkspace: Bool {
        workspaceHeight > workspaceWidth
    }

    private var isRegularSearchDropdownOpen: Bool {
        !isCompactWorkspace
            && (!engine.searchResults.isEmpty || !engine.englishMatches.isEmpty || engine.nameNudge != nil)
            && !engine.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        let highContrast = (contrast == .increased)

        GeometryReader { rootGeo in
            let currentWidth = rootGeo.size.width
            let hideWorkspaceChrome = (engine.activeScreen == .fisheye && engine.isFisheyeChromeHidden)

            ZStack {
                DJTheme.workspaceBackground(
                    for: colorScheme,
                    reduceTransparency: reduceTransparency,
                    highContrast: highContrast
                )
                .ignoresSafeArea()

                ZStack {
                    if !engine.isReady {
                        databaseMissingBanner
                    } else {
                        switch engine.activeScreen {
                        case .fisheye:
                            FisheyeGraphView(engine: engine)
                        case .wordEntry:
                            if let entry = engine.activeEntry {
                                WordEntryView(engine: engine, entry: entry)
                            }
                        case .kanjiDetail:
                            if let kanji = engine.activeKanji {
                                KanjiDetailView(engine: engine, kanji: kanji)
                            }
                        case .radicalBuilder:
                            RadicalBuilderView(engine: engine)
                        case .kanjiLookup:
                            KanjiLookupView(engine: engine)
                        case .wordCosmos:
                            WordCosmosView(engine: engine)
                        case .compoundKanji:
                            CompoundKanjiView(engine: engine)
                        case .studyLibrary:
                            StudyLibraryView(engine: engine, studyStore: engine.studyStore)
                        }
                    }

                    if isRegularSearchDropdownOpen && !hideWorkspaceChrome {
                        Color.black.opacity(colorScheme == .dark ? 0.24 : 0.10)
                            .ignoresSafeArea()
                            .contentShape(Rectangle())
                            .onTapGesture {
                                dismissRegularSearchDropdown()
                            }

                        regularSearchDropdown(availableWidth: currentWidth)
                    }
                }
                .frame(width: max(1, currentWidth))
                .frame(maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !hideWorkspaceChrome {
                        if isCompactWorkspace {
                            compactTopBar(highContrast: highContrast)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        } else {
                            regularTopBar(availableWidth: currentWidth, highContrast: highContrast)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !hideWorkspaceChrome {
                        if isCompactWorkspace {
                            compactBottomArea(availableWidth: currentWidth, highContrast: highContrast)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        } else if !engine.history.isEmpty {
                            regularBreadcrumbViewer
                                .padding(.horizontal, 20)
                                .padding(.top, 4)
                                .padding(.bottom, 10)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: hideWorkspaceChrome)

                if isCompactSearchPresented {
                    compactSearchOverlay(highContrast: highContrast)
                        .zIndex(40)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                        .task {
                            await ensureCompactSearchFieldFocused()
                        }
                }

                if engine.isZStackOpen {
                    ZStackHistoryOverlay(engine: engine)
                        .ignoresSafeArea()
                        .zIndex(50)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .onAppear {
                workspaceWidth = currentWidth
                workspaceHeight = rootGeo.size.height
            }
            .onChange(of: currentWidth) { _, newWidth in
                workspaceWidth = newWidth
            }
            .onChange(of: rootGeo.size.height) { _, newHeight in
                workspaceHeight = newHeight
            }
        }
        .preferredColorScheme(engine.appearanceMode.colorScheme)
        .sheet(isPresented: $showSettings) {
            SettingsView(engine: engine)
                .preferredColorScheme(engine.appearanceMode.colorScheme)
        }
        .sheet(isPresented: $engine.showAbout) {
            AboutView(engine: engine)
                .preferredColorScheme(engine.appearanceMode.colorScheme)
        }
        .sheet(isPresented: $engine.showHelp) {
            HelpSheetView()
                .preferredColorScheme(engine.appearanceMode.colorScheme)
        }
        .onChange(of: engine.includeNames) { _, _ in
            engine.performSearch()
            engine.invalidateFisheyeSnapshots()
            if engine.activeScreen == .fisheye, let cp = engine.activeKanji?.codepoint {
                engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: 1.85)
            } else if engine.activeScreen == .kanjiDetail {
                engine.refreshActiveKanjiDetail()
            } else if engine.activeScreen == .wordCosmos {
                engine.sampleWordCosmos(includeNames: engine.includeNames)
            }
        }
        .onChange(of: engine.isZStackOpen) { _, isOpen in
            if isOpen {
                isRegularSearchFocused = false
                isCompactSearchFieldFocused = false
                isCompactSearchPresented = false
            }
        }
        .onChange(of: isRegularSearchFocused) { _, focused in
            if focused && !engine.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
                && engine.searchResults.isEmpty && engine.englishMatches.isEmpty {
                engine.performSearch()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .daiJishowFocusSearch)) { _ in
            if isCompactWorkspace {
                openCompactSearch()
            } else if engine.activeScreen != .compoundKanji {
                focusRegularSearchField()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .daiJishowOpenSettings)) { _ in
            showSettings = true
        }
        .onKeyPress(.escape) {
            if engine.isZStackOpen {
                djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.86)) {
                    engine.isZStackOpen = false
                }
                return .handled
            }
            if isCompactSearchPresented {
                closeCompactSearch()
                return .handled
            }
            if isRegularSearchDropdownOpen {
                dismissRegularSearchDropdown()
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.downArrow) {
            if (isRegularSearchDropdownOpen || isCompactSearchPresented) && !engine.isZStackOpen {
                engine.moveSearchSelection(by: 1)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.upArrow) {
            if (isRegularSearchDropdownOpen || isCompactSearchPresented) && !engine.isZStackOpen {
                engine.moveSearchSelection(by: -1)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.leftArrow) {
            if engine.isZStackOpen {
                djWithAnimation(reduceMotion, .interactiveSpring(response: 0.26, dampingFraction: 0.82)) {
                    engine.stepZStack(by: -1)
                }
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.rightArrow) {
            if engine.isZStackOpen {
                djWithAnimation(reduceMotion, .interactiveSpring(response: 0.26, dampingFraction: 0.82)) {
                    engine.stepZStack(by: 1)
                }
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.return) {
            if engine.isZStackOpen {
                djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.85)) {
                    engine.jumpToHistory(index: engine.zStackFocusedIndex)
                }
                return .handled
            }
            return .ignored
        }
    }

    // MARK: - iPad / Regular Workspace Top Bar

    @ViewBuilder
    private func regularTopBar(availableWidth: CGFloat, highContrast: Bool) -> some View {
        let navCompact = availableWidth < 1100
        let hideNamesLabel = availableWidth < 800
        let showRecallSegmented = availableWidth >= 1420
        let maxRecentKanji = availableWidth >= 1340 ? 4 : (availableWidth >= 1160 ? 3 : (availableWidth >= 960 ? 2 : 0))
        let showSearchPrefixBadge = availableWidth >= 980 || !engine.searchQuery.isEmpty
        let searchPlaceholder = availableWidth >= 1280
            ? "Search Kanji, Kana, Romaji…"
            : "Search…"
        let pillFill = Color.primary.opacity(colorScheme == .dark ? 0.085 : 0.065)
        let pillBorder = DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.14, highContrast: highContrast)

        VStack(spacing: 0) {
            DJGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    // Back / Forward / Z-Stack history pill
                    HStack(spacing: 2) {
                        Button {
                            engine.goBack()
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.semibold))
                                .frame(width: 26, height: 28)
                                .contentShape(Rectangle())
                        }
                        .disabled(!engine.canGoBack)
                        .djAccessibleControl(label: "Back", hint: "Go back to the previous lookup")

                        Button {
                            engine.goForward()
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .frame(width: 26, height: 28)
                                .contentShape(Rectangle())
                        }
                        .disabled(!engine.canGoForward)
                        .djAccessibleControl(label: "Forward", hint: "Go forward in your lookup history")

                        Button {
                            djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.85)) {
                                if engine.isZStackOpen {
                                    engine.isZStackOpen = false
                                } else {
                                    engine.openHistoryStack()
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "square.stack.3d.down.right")
                                    .font(.caption.weight(.semibold))
                                if !engine.history.isEmpty {
                                    Text("\(engine.history.count)")
                                        .font(.caption2.monospacedDigit().weight(.bold))
                                }
                            }
                            .padding(.horizontal, 6)
                            .frame(height: 28)
                            .contentShape(Rectangle())
                        }
                        .djAccessibleControl(
                            label: "Navigation Deck",
                            hint: "Open visual history snapshots",
                            value: engine.history.isEmpty ? "Empty" : "\(engine.history.count) items",
                            selected: engine.isZStackOpen
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                    .frame(height: 32)
                    .background(Capsule().fill(pillFill))
                    .overlay(Capsule().strokeBorder(pillBorder, lineWidth: highContrast ? 1.25 : 1))
                    .fixedSize()

                    // Omni-search (hidden on Compound Kanji, which owns its own search bar)
                    if engine.activeScreen != .compoundKanji {
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    focusRegularSearchField()
                                }
                                .accessibilityHidden(true)

                            TextField(searchPlaceholder, text: $engine.searchQuery)
                                .font(.callout)
                                .textFieldStyle(.plain)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .focused($isRegularSearchFocused)
                                .onChange(of: engine.searchQuery) { _, _ in
                                    engine.performSearch()
                                }
                                .onSubmit {
                                    engine.submitSearchQuery()
                                    isRegularSearchFocused = false
                                }

                            if showSearchPrefixBadge {
                                Button {
                                    engine.searchContainsMode.toggle()
                                } label: {
                                    Text(engine.searchContainsMode ? "Contains" : "Prefix")
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize()
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(
                                            Capsule().fill(
                                                engine.searchContainsMode
                                                    ? Color.accentColor.opacity(0.24)
                                                    : Color.primary.opacity(0.08)
                                            )
                                        )
                                        .foregroundStyle(engine.searchContainsMode ? Color.accentColor : .secondary)
                                }
                                .buttonStyle(.plain)
                                .djAccessibleControl(
                                    label: "Search match mode",
                                    hint: "Switch between Prefix and Contains search ranking",
                                    value: engine.searchContainsMode ? "Contains" : "Prefix",
                                    selected: engine.searchContainsMode
                                )
                            }

                            if !engine.searchQuery.isEmpty {
                                Button {
                                    engine.searchQuery = ""
                                    engine.searchResults = []
                                    engine.englishMatches = []
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .djAccessibleControl(label: "Clear search")
                            }
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 32)
                        .frame(
                            minWidth: hideNamesLabel ? 96 : 112,
                            idealWidth: availableWidth >= 1280 ? 185 : 150,
                            maxWidth: availableWidth >= 1280 ? 220 : 170
                        )
                        .background(
                            Capsule(style: .continuous)
                                .fill(pillFill)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            DJTheme.hairlineColor(
                                                for: colorScheme,
                                                baseOpacity: isRegularSearchFocused ? 0.42 : 0.16,
                                                highContrast: highContrast
                                            ),
                                            lineWidth: isRegularSearchFocused ? 1.25 : 1
                                        )
                                )
                        )
                        .layoutPriority(0)
                    }

                    // Screen switcher pills (scrolls gracefully under large Dynamic Type so trailing controls never clip)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3) {
                            navScreenButton(
                                title: "Fisheye",
                                systemImage: "circle.hexagongrid.fill",
                                isActive: engine.activeScreen == .fisheye,
                                compact: navCompact,
                                highContrast: highContrast
                            ) {
                                let cp = engine.activeKanji?.codepoint ?? engine.recentKanji.first ?? 0x5927
                                engine.openFisheye(codepoint: cp)
                            }

                            navScreenButton(
                                title: "Kanji Index",
                                systemImage: "character.book.closed.fill",
                                isActive: engine.activeScreen == .kanjiLookup,
                                compact: navCompact,
                                highContrast: highContrast
                            ) {
                                engine.openKanjiLookup()
                            }

                            navScreenButton(
                                title: "Radicals",
                                systemImage: "puzzlepiece.extension.fill",
                                isActive: engine.activeScreen == .radicalBuilder,
                                compact: navCompact,
                                highContrast: highContrast
                            ) {
                                engine.openRadicalBuilder()
                            }

                            navScreenButton(
                                title: "Word Cloud",
                                systemImage: "sparkles",
                                isActive: engine.activeScreen == .wordCosmos,
                                compact: navCompact,
                                highContrast: highContrast
                            ) {
                                engine.openWordCosmos()
                            }

                            navScreenButton(
                                title: "Compounds",
                                systemImage: "square.split.2x2.fill",
                                isActive: engine.activeScreen == .compoundKanji,
                                compact: navCompact,
                                highContrast: highContrast
                            ) {
                                engine.openCompoundKanji()
                            }

                            Button {
                                engine.openStudyLibrary()
                            } label: {
                                let isActive = engine.activeScreen == .studyLibrary
                                HStack(spacing: 4) {
                                    Image(systemName: "star.square.on.square.fill")
                                    if !navCompact {
                                        Text("Decks")
                                    }
                                    if engine.studyStore.totalSavedCount > 0 {
                                        Text("\(engine.studyStore.totalSavedCount)")
                                            .font(.caption2.monospacedDigit().weight(.bold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(
                                                Capsule().fill(
                                                    isActive ? Color.white.opacity(0.25) : Color.primary.opacity(0.14)
                                                )
                                            )
                                    }
                                }
                                .font(.caption.weight(isActive ? .semibold : .medium))
                                .lineLimit(1)
                                .foregroundStyle(isActive ? .white : .primary)
                                .padding(.horizontal, navCompact ? 8 : 9)
                                .frame(height: 32)
                                .background(Capsule().fill(isActive ? Color.accentColor : pillFill))
                                .overlay(
                                    Capsule().strokeBorder(
                                        isActive ? Color.accentColor.opacity(0.45) : pillBorder,
                                        lineWidth: highContrast ? 1.25 : 1
                                    )
                                )
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .djAccessibleControl(
                                label: "Study Decks",
                                hint: "Open Saved Study Decks & Flashcard Export",
                                value: "\(engine.studyStore.totalSavedCount) saved",
                                selected: engine.activeScreen == .studyLibrary
                            )
                        }
                        .fixedSize()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Proper Names toggle pill (compact capsule button rather than oversized iOS switch)
                    Button {
                        engine.setNamesIncluded(!engine.includeNames, userInitiated: true)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: engine.includeNames ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                                .font(.caption)
                            if !hideNamesLabel {
                                Text("Names")
                                    .font(.caption.weight(.medium))
                            }
                        }
                        .foregroundStyle(engine.includeNames ? Color.accentColor : .primary)
                        .padding(.horizontal, hideNamesLabel ? 8 : 9)
                        .frame(height: 32)
                        .background(
                            Capsule().fill(
                                engine.namesToggleFlash
                                    ? Color.accentColor.opacity(0.28)
                                    : (engine.includeNames ? Color.accentColor.opacity(0.15) : pillFill)
                            )
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                engine.includeNames ? Color.accentColor.opacity(0.45) : pillBorder,
                                lineWidth: highContrast ? 1.25 : 1
                            )
                        )
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: engine.namesToggleFlash)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .djAccessibleControl(
                        label: "Include Proper Names",
                        hint: "Include proper names in search and related-word lists",
                        value: engine.includeNames ? "On" : "Off",
                        selected: engine.includeNames
                    )

                    // Recall mode picker
                    if showRecallSegmented {
                        Picker("Recall", selection: $engine.recallMode) {
                            ForEach(RecallMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .fixedSize()
                        .djAccessibleControl(label: "Recall Mode", value: engine.recallMode.rawValue)
                    } else {
                        Menu {
                            ForEach(RecallMode.allCases) { mode in
                                Button {
                                    engine.recallMode = mode
                                } label: {
                                    Label(mode.rawValue, systemImage: engine.recallMode == mode ? "checkmark" : "circle")
                                }
                            }
                        } label: {
                            Label(engine.recallMode.rawValue, systemImage: "eye")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 9)
                                .frame(height: 32)
                                .background(Capsule().fill(pillFill))
                                .overlay(Capsule().strokeBorder(pillBorder, lineWidth: highContrast ? 1.25 : 1))
                        }
                        .fixedSize()
                        .djAccessibleControl(label: "Recall Mode", value: engine.recallMode.rawValue)
                    }

                    // Recent kanji chips
                    if maxRecentKanji > 0 && !engine.recentKanji.isEmpty {
                        HStack(spacing: 3) {
                            ForEach(Array(engine.recentKanji.prefix(maxRecentKanji)), id: \.self) { cp in
                                if let scalar = UnicodeScalar(cp) {
                                    let glyph = String(scalar)
                                    Button {
                                        engine.openFisheye(codepoint: cp)
                                    } label: {
                                        Text(glyph)
                                            .font(.callout.weight(.bold))
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(pillFill))
                                            .overlay(Circle().strokeBorder(pillBorder, lineWidth: highContrast ? 1.25 : 1))
                                            .contentShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .djAccessibleControl(
                                        label: "Recent kanji \(glyph)",
                                        hint: "Open \(glyph) in Kanji Fisheye"
                                    )
                                }
                            }
                        }
                        .fixedSize()
                    }

                    // Settings / Help / About menu — always pinned on the trailing edge
                    Menu {
                        if maxRecentKanji == 0 && !engine.recentKanji.isEmpty {
                            Menu("Recent Kanji") {
                                ForEach(Array(engine.recentKanji.prefix(8)), id: \.self) { cp in
                                    if let scalar = UnicodeScalar(cp) {
                                        let glyph = String(scalar)
                                        Button("Open \(glyph) in Fisheye") {
                                            engine.openFisheye(codepoint: cp)
                                        }
                                    }
                                }
                            }
                            Divider()
                        }
                        Button {
                            showSettings = true
                        } label: {
                            Label("Settings…", systemImage: "gearshape")
                        }
                        Button {
                            engine.showHelp = true
                        } label: {
                            Label("Shortcuts & Guide", systemImage: "questionmark.circle")
                        }
                        Button {
                            engine.showAbout = true
                        } label: {
                            Label("About Dai-Jishow", systemImage: "info.circle")
                        }
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.callout.weight(.medium))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(pillFill))
                            .overlay(Circle().strokeBorder(pillBorder, lineWidth: highContrast ? 1.25 : 1))
                            .contentShape(Circle())
                    }
                    .fixedSize()
                    .layoutPriority(2)
                    .djAccessibleControl(label: "Settings and Help")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.18, highContrast: highContrast))
                .frame(height: 1)
        }
        .background {
            if reduceTransparency {
                DJTheme.solidGlassFallbackFill(for: colorScheme)
                    .ignoresSafeArea(edges: .top)
            } else {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay(DJTheme.topBarFrostTint(for: colorScheme))
                    .ignoresSafeArea(edges: .top)
            }
        }
    }

    @ViewBuilder
    private func navScreenButton(
        title: String,
        systemImage: String,
        isActive: Bool,
        compact: Bool,
        highContrast: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let pillFill = Color.primary.opacity(colorScheme == .dark ? 0.085 : 0.065)
        let pillBorder = DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.14, highContrast: highContrast)
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                if !compact {
                    Text(title)
                }
            }
            .font(.caption.weight(isActive ? .semibold : .medium))
            .lineLimit(1)
            .foregroundStyle(isActive ? .white : .primary)
            .padding(.horizontal, compact ? 9 : 10)
            .frame(height: 32)
            .background(Capsule().fill(isActive ? Color.accentColor : pillFill))
            .overlay(
                Capsule().strokeBorder(
                    isActive ? Color.accentColor.opacity(0.45) : pillBorder,
                    lineWidth: highContrast ? 1.25 : 1
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .djAccessibleControl(label: title, selected: isActive)
    }

    // MARK: - iPhone / Compact Top Bar & Bottom Dock

    @ViewBuilder
    private func compactTopBar(highContrast: Bool) -> some View {
        if isShortLandscape {
            compactLandscapeTopBar(highContrast: highContrast)
        } else {
            compactPortraitTopBar(highContrast: highContrast)
        }
    }

    private func compactPortraitTopBar(highContrast: Bool) -> some View {
        DJGlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                // History pill: Back / Forward / Z-Stack
                HStack(spacing: 2) {
                    Button {
                        engine.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 30, height: 34)
                            .contentShape(Rectangle())
                    }
                    .disabled(!engine.canGoBack)
                    .djAccessibleControl(label: "Back")

                    Button {
                        engine.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 30, height: 34)
                            .contentShape(Rectangle())
                    }
                    .disabled(!engine.canGoForward)
                    .djAccessibleControl(label: "Forward")

                    Button {
                        djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.85)) {
                            if engine.isZStackOpen {
                                engine.isZStackOpen = false
                            } else {
                                engine.openHistoryStack()
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "square.stack.3d.down.right")
                                .font(.caption.weight(.semibold))
                            if !engine.history.isEmpty {
                                Text("\(engine.history.count)")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                            }
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 34)
                        .contentShape(Rectangle())
                    }
                    .djAccessibleControl(
                        label: "Navigation Deck",
                        value: engine.history.isEmpty ? "Empty" : "\(engine.history.count) items",
                        selected: engine.isZStackOpen
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 4)
                .frame(height: 38)
                .djGlassCapsule(interactive: true)

                // Tappable Omni-Search trigger capsule (inner Clear button stays independent)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    let hasQuery = !engine.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
                    Text(hasQuery ? engine.searchQuery : "Search kanji, kana…")
                        .font(.subheadline)
                        .foregroundStyle(hasQuery ? .primary : .secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !engine.searchQuery.isEmpty {
                        Button {
                            engine.searchQuery = ""
                            engine.searchResults = []
                            engine.englishMatches = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .djAccessibleControl(label: "Clear search")
                    }
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .contentShape(Capsule())
                .onTapGesture {
                    openCompactSearch()
                }
                .djGlassCapsule(interactive: true)
                .accessibilityElement(children: .contain)
                .djAccessibleControl(label: "Omni-Search", hint: "Open full-screen dictionary search", isButton: true)

                // Tools / Recall / Names / Recent / Settings Menu
                let toolsHighlighted = engine.recallMode != .full || engine.includeNames || engine.namesToggleFlash
                Menu {
                    Picker("Recall Mode", selection: $engine.recallMode) {
                        ForEach(RecallMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    Button {
                        engine.setNamesIncluded(!engine.includeNames, userInitiated: true)
                    } label: {
                        Label(
                            engine.includeNames ? "Proper Names (人名): On" : "Proper Names (人名): Off",
                            systemImage: engine.includeNames ? "checkmark.circle.fill" : "person.crop.circle"
                        )
                    }

                    if !engine.recentKanji.isEmpty {
                        Menu("Recent Kanji") {
                            ForEach(Array(engine.recentKanji.prefix(8)), id: \.self) { cp in
                                if let scalar = UnicodeScalar(cp) {
                                    let glyph = String(scalar)
                                    Button("Open \(glyph) in Fisheye") {
                                        engine.openFisheye(codepoint: cp)
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings…", systemImage: "gearshape")
                    }

                    Button {
                        engine.showHelp = true
                    } label: {
                        Label("Shortcuts & Guide", systemImage: "questionmark.circle")
                    }

                    Button {
                        engine.showAbout = true
                    } label: {
                        Label("About Dai-Jishow", systemImage: "info.circle")
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(toolsHighlighted ? Color.accentColor : .primary)
                        .frame(width: 38, height: 38)
                        .contentShape(Circle())
                }
                .djGlassCapsule(
                    interactive: true,
                    tint: engine.namesToggleFlash ? .accentColor : nil
                )
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: engine.namesToggleFlash)
                .djAccessibleControl(label: "Study tools and settings")
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 6)
        }
    }

    private func compactLandscapeTopBar(highContrast: Bool) -> some View {
        let isFisheye = engine.activeScreen == .fisheye
        let showLegendPills = isFisheye && workspaceWidth >= 700
        let showInlineBookmark = isFisheye && workspaceWidth >= 810
        let toolsHighlighted = engine.recallMode != .full || engine.includeNames || engine.namesToggleFlash

        return DJGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                // Compact Back / Forward / Deck capsule
                HStack(spacing: 1) {
                    Button {
                        engine.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .frame(width: 24, height: 30)
                            .contentShape(Rectangle())
                    }
                    .disabled(!engine.canGoBack)
                    .djAccessibleControl(label: "Back")

                    Button {
                        engine.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .frame(width: 24, height: 30)
                            .contentShape(Rectangle())
                    }
                    .disabled(!engine.canGoForward)
                    .djAccessibleControl(label: "Forward")

                    Button {
                        djWithAnimation(reduceMotion, .spring(response: 0.30, dampingFraction: 0.85)) {
                            if engine.isZStackOpen {
                                engine.isZStackOpen = false
                            } else {
                                engine.openHistoryStack()
                            }
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "square.stack.3d.down.right")
                                .font(.caption2.weight(.semibold))
                            if !engine.history.isEmpty {
                                Text("\(engine.history.count)")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                            }
                        }
                        .padding(.horizontal, 5)
                        .frame(height: 30)
                        .contentShape(Rectangle())
                    }
                    .djAccessibleControl(
                        label: "Navigation Deck",
                        value: engine.history.isEmpty ? "Empty" : "\(engine.history.count) items",
                        selected: engine.isZStackOpen
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 3)
                .frame(height: 32)
                .djGlassCapsule(interactive: true)
                .fixedSize()

                // Compact Search capsule (inner Clear button stays independent)
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    let hasQuery = !engine.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
                    Text(hasQuery ? engine.searchQuery : "Search kanji, kana…")
                        .font(.caption)
                        .foregroundStyle(hasQuery ? .primary : .secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !engine.searchQuery.isEmpty {
                        Button {
                            engine.searchQuery = ""
                            engine.searchResults = []
                            engine.englishMatches = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .djAccessibleControl(label: "Clear search")
                    }
                }
                .padding(.horizontal, 10)
                .frame(
                    minWidth: isFisheye ? 98 : 180,
                    idealWidth: isFisheye ? 148 : 300,
                    maxWidth: isFisheye ? 172 : .infinity
                )
                .frame(height: 32)
                .contentShape(Capsule())
                .onTapGesture {
                    openCompactSearch()
                }
                .djGlassCapsule(interactive: true)
                .accessibilityElement(children: .contain)
                .djAccessibleControl(label: "Omni-Search", hint: "Open full-screen dictionary search", isButton: true)

                if isFisheye {
                    Spacer(minLength: 0)

                    // Merged Fisheye Mode Segmented Picker
                    Picker("Graph Mode", selection: $engine.fisheyeMode) {
                        Text("Compounds").tag(DJ_EDGE_COMPOUNDS)
                        Text("Yojijukugo").tag(DJ_EDGE_YOJIJUKUGO)
                        Text("Components").tag(DJ_EDGE_COMPONENTS)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                    .accessibilityLabel("Graph Mode")
                    .onChange(of: engine.fisheyeMode) { _, _ in
                        if engine.activeScreen == .fisheye, let cp = engine.activeKanji?.codepoint {
                            let ratio = Float(max(0.5, workspaceWidth / max(1.0, workspaceHeight - 80)))
                            engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: ratio)
                        }
                    }

                    Spacer(minLength: 0)

                    if showLegendPills {
                        HStack(spacing: 8) {
                            compactLandscapeLegendDot(color: Color(red: 0.22, green: 0.74, blue: 0.97), label: "Core")
                            compactLandscapeLegendDot(color: Color(red: 0.20, green: 0.83, blue: 0.60), label: "Jōyō")
                            compactLandscapeLegendDot(color: Color(red: 0.98, green: 0.75, blue: 0.14), label: "Literary")
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 30)
                        .djGlassCapsule()
                        .fixedSize()
                    }

                    if showInlineBookmark, let kanji = engine.activeKanji {
                        BookmarkDeckControl(
                            engine: engine,
                            studyStore: engine.studyStore,
                            item: engine.studyItem(for: kanji),
                            compact: true
                        )
                    }
                } else {
                    Spacer(minLength: 0)
                }

                // Unified Options, Fisheye Settings & Study Tools Menu
                Menu {
                    if isFisheye {
                        if !showInlineBookmark, let kanji = engine.activeKanji {
                            let item = engine.studyItem(for: kanji)
                            let isSaved = !engine.studyStore.deckIds(containingItemId: item.id).isEmpty
                            Button {
                                engine.studyStore.toggleStar(item)
                            } label: {
                                Label(
                                    isSaved ? "Saved in Decks" : "Save \(kanji.glyph) to Favorites",
                                    systemImage: isSaved ? "star.fill" : "star"
                                )
                            }
                            Divider()
                        }

                        Section("Fisheye Graph") {
                            let effectiveCount = (6...8).contains(engine.maxFisheyePerSide) ? engine.maxFisheyePerSide : 7
                            ForEach([6, 7, 8], id: \.self) { count in
                                Button {
                                    engine.maxFisheyePerSide = count
                                    if let cp = engine.activeKanji?.codepoint {
                                        let ratio = Float(max(0.5, workspaceWidth / max(1.0, workspaceHeight - 80)))
                                        engine.solveFisheye(center: cp, hasFocus: false, focusX: 0, focusY: 0, aspectRatio: ratio)
                                    }
                                } label: {
                                    Label(
                                        count == 7 ? "Top 7 per side (Compact)" : "Top \(count) per side",
                                        systemImage: effectiveCount == count ? "checkmark" : "circle"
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

                            Menu {
                                Picker("Overflow Style", selection: $engine.fisheyeOverflowBehavior) {
                                    ForEach(FisheyeOverflowBehavior.allCases) { behavior in
                                        Label(behavior.label, systemImage: behavior.symbolName).tag(behavior)
                                    }
                                }
                            } label: {
                                Label(
                                    "Overflow: \(engine.fisheyeOverflowBehavior.label)",
                                    systemImage: engine.fisheyeOverflowBehavior.symbolName
                                )
                            }
                        }

                        Section("Kanji Tier Legend") {
                            Label("Core (Rank ≤ 2,500)", systemImage: "circle.fill")
                                .tint(Color(red: 0.22, green: 0.74, blue: 0.97))
                            Label("Jōyō (Rank ≤ 12,000)", systemImage: "circle.fill")
                                .tint(Color(red: 0.20, green: 0.83, blue: 0.60))
                            Label("Literary (Rank > 12,000)", systemImage: "circle.fill")
                                .tint(Color(red: 0.98, green: 0.75, blue: 0.14))
                            Label("Kyūjitai / Legacy", systemImage: "circle.fill")
                                .tint(Color(red: 0.65, green: 0.55, blue: 0.98))
                        }

                        Divider()
                    }

                    Picker("Recall Mode", selection: $engine.recallMode) {
                        ForEach(RecallMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    Button {
                        engine.setNamesIncluded(!engine.includeNames, userInitiated: true)
                    } label: {
                        Label(
                            engine.includeNames ? "Proper Names (人名): On" : "Proper Names (人名): Off",
                            systemImage: engine.includeNames ? "checkmark.circle.fill" : "person.crop.circle"
                        )
                    }

                    if !engine.recentKanji.isEmpty {
                        Menu("Recent Kanji") {
                            ForEach(Array(engine.recentKanji.prefix(8)), id: \.self) { cp in
                                if let scalar = UnicodeScalar(cp) {
                                    let glyph = String(scalar)
                                    Button("Open \(glyph) in Fisheye") {
                                        engine.openFisheye(codepoint: cp)
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings…", systemImage: "gearshape")
                    }

                    Button {
                        engine.showHelp = true
                    } label: {
                        Label("Shortcuts & Guide", systemImage: "questionmark.circle")
                    }

                    Button {
                        engine.showAbout = true
                    } label: {
                        Label("About Dai-Jishow", systemImage: "info.circle")
                    }
                } label: {
                    Image(systemName: isFisheye ? "line.3.horizontal.decrease.circle" : "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(toolsHighlighted ? Color.accentColor : .primary)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .djGlassCapsule(
                    interactive: true,
                    tint: engine.namesToggleFlash ? .accentColor : nil
                )
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: engine.namesToggleFlash)
                .fixedSize()
                .djAccessibleControl(label: "Fisheye options and study tools")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
    }

    private func compactLandscapeLegendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func compactBottomArea(availableWidth: CGFloat, highContrast: Bool) -> some View {
        if isShortLandscape {
            compactLandscapeBottomBar(highContrast: highContrast)
        } else {
            let scrimBase: Color = colorScheme == .dark
                ? Color(red: 0.07, green: 0.09, blue: 0.14)
                : Color(red: 0.77, green: 0.80, blue: 0.85)
            VStack(spacing: 6) {
                if !engine.history.isEmpty && !(isPortraitWorkspace && engine.activeScreen == .fisheye) {
                    compactBreadcrumbStrip(highContrast: highContrast)
                }

                compactScreenDock(availableWidth: availableWidth, highContrast: highContrast)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .background {
                LinearGradient(
                    colors: [
                        scrimBase.opacity(0.0),
                        scrimBase.opacity(reduceTransparency ? 0.96 : 0.70),
                        scrimBase.opacity(reduceTransparency ? 1.0 : 0.92)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            }
        }
    }

    private func compactLandscapeBottomBar(highContrast: Bool) -> some View {
        let idx = min(max(0, engine.historyIndex), max(0, engine.history.count - 1))
        let indexLabel = workspaceWidth >= 780 ? "Kanji Index" : "Index"

        return HStack(spacing: 6) {
            if !engine.history.isEmpty {
                let currentCrumb = engine.history[idx]
                HStack(spacing: 4) {
                    if engine.history.count > 1 {
                        Menu {
                            ForEach(Array(engine.history.enumerated()), id: \.element.id) { itemIdx, crumb in
                                Button {
                                    engine.jumpToHistory(index: itemIdx)
                                } label: {
                                    if itemIdx == idx {
                                        Label("\(itemIdx + 1). \(crumb.label)", systemImage: "checkmark")
                                    } else {
                                        Text("\(itemIdx + 1). \(crumb.label)")
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "ellipsis")
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .frame(height: 22)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                        }
                        .fixedSize()
                        .djAccessibleControl(label: "History trail (\(engine.history.count) steps)")

                        Image(systemName: "chevron.right")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                    }

                    Button {
                        engine.jumpToHistory(index: idx)
                    } label: {
                        Text(currentCrumb.label)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: workspaceWidth < 740 ? 64 : 88, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .fixedSize()

                Divider()
                    .frame(height: 18)
                    .opacity(0.22)
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        compactDockButton(
                            id: ActiveScreenKind.fisheye,
                            title: "Fisheye",
                            systemImage: "circle.hexagongrid.fill",
                            isActive: engine.activeScreen == .fisheye,
                            slim: true
                        ) {
                            let cp = engine.activeKanji?.codepoint ?? engine.recentKanji.first ?? 0x5927
                            engine.openFisheye(codepoint: cp)
                        }

                        compactDockButton(
                            id: ActiveScreenKind.kanjiLookup,
                            title: indexLabel,
                            systemImage: "character.book.closed.fill",
                            isActive: engine.activeScreen == .kanjiLookup,
                            slim: true
                        ) {
                            engine.openKanjiLookup()
                        }

                        compactDockButton(
                            id: ActiveScreenKind.radicalBuilder,
                            title: "Radicals",
                            systemImage: "puzzlepiece.extension.fill",
                            isActive: engine.activeScreen == .radicalBuilder,
                            slim: true
                        ) {
                            engine.openRadicalBuilder()
                        }

                        compactDockButton(
                            id: ActiveScreenKind.wordCosmos,
                            title: "Cloud",
                            systemImage: "sparkles",
                            isActive: engine.activeScreen == .wordCosmos,
                            slim: true
                        ) {
                            engine.openWordCosmos()
                        }

                        compactDockButton(
                            id: ActiveScreenKind.compoundKanji,
                            title: "Compounds",
                            systemImage: "square.split.2x2.fill",
                            isActive: engine.activeScreen == .compoundKanji,
                            slim: true
                        ) {
                            engine.openCompoundKanji()
                        }

                        compactDockButton(
                            id: ActiveScreenKind.studyLibrary,
                            title: "Decks",
                            systemImage: "star.square.on.square.fill",
                            badgeCount: engine.studyStore.totalSavedCount,
                            isActive: engine.activeScreen == .studyLibrary,
                            slim: true
                        ) {
                            engine.openStudyLibrary()
                        }
                    }
                }
                .layoutPriority(1)
                .onChange(of: engine.activeScreen) { _, newScreen in
                    djWithAnimation(reduceMotion, .easeOut(duration: 0.2)) {
                        proxy.scrollTo(newScreen, anchor: .center)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .djGlassCapsule(interactive: true)
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.12), radius: 8, x: 0, y: 3)
        .padding(.horizontal, 8)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private func compactBreadcrumbStrip(highContrast: Bool) -> some View {
        HStack(spacing: 6) {
            if engine.history.count > 4 {
                Menu {
                    ForEach(Array(engine.history.enumerated()), id: \.element.id) { idx, crumb in
                        Button("\(idx + 1). \(crumb.label)") {
                            engine.jumpToHistory(index: idx)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .djAccessibleControl(label: "History trail menu")
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(engine.history.enumerated()), id: \.element.id) { idx, crumb in
                            if idx > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.tertiary)
                            }
                            Button {
                                engine.jumpToHistory(index: idx)
                            } label: {
                                Text(crumb.label)
                                    .font(.caption2.weight(idx == engine.historyIndex ? .bold : .medium))
                                    .foregroundStyle(idx == engine.historyIndex ? Color.accentColor : .primary.opacity(0.85))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(
                                            idx == engine.historyIndex
                                                ? Color.accentColor.opacity(0.20)
                                                : Color.primary.opacity(0.08)
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                            .fixedSize()
                            .id(idx)
                        }
                    }
                }
                .onChange(of: engine.historyIndex) { _, newIdx in
                    djWithAnimation(reduceMotion, .easeOut(duration: 0.2)) {
                        proxy.scrollTo(newIdx, anchor: .trailing)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .djGlassCapsule()
    }

    @ViewBuilder
    private func compactScreenDock(availableWidth: CGFloat, highContrast: Bool) -> some View {
        let effectiveWidth = availableWidth > 0 ? availableWidth : workspaceWidth
        let useEqualWidthTabs = effectiveWidth > 0 && effectiveWidth < 520

        Group {
            if useEqualWidthTabs {
                HStack(spacing: 2) {
                    compactPortraitTabItem(
                        title: "Fisheye",
                        systemImage: "circle.hexagongrid.fill",
                        isActive: engine.activeScreen == .fisheye
                    ) {
                        let cp = engine.activeKanji?.codepoint ?? engine.recentKanji.first ?? 0x5927
                        engine.openFisheye(codepoint: cp)
                    }

                    compactPortraitTabItem(
                        title: "Index",
                        systemImage: "character.book.closed.fill",
                        isActive: engine.activeScreen == .kanjiLookup
                    ) {
                        engine.openKanjiLookup()
                    }

                    compactPortraitTabItem(
                        title: "Radicals",
                        systemImage: "puzzlepiece.extension.fill",
                        isActive: engine.activeScreen == .radicalBuilder
                    ) {
                        engine.openRadicalBuilder()
                    }

                    compactPortraitTabItem(
                        title: "Cloud",
                        systemImage: "sparkles",
                        isActive: engine.activeScreen == .wordCosmos
                    ) {
                        engine.openWordCosmos()
                    }

                    compactPortraitTabItem(
                        title: "Compounds",
                        systemImage: "square.split.2x2.fill",
                        isActive: engine.activeScreen == .compoundKanji
                    ) {
                        engine.openCompoundKanji()
                    }

                    compactPortraitTabItem(
                        title: "Decks",
                        systemImage: "star.square.on.square.fill",
                        badgeCount: engine.studyStore.totalSavedCount,
                        isActive: engine.activeScreen == .studyLibrary
                    ) {
                        engine.openStudyLibrary()
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            compactDockButton(
                                id: ActiveScreenKind.fisheye,
                                title: "Fisheye",
                                systemImage: "circle.hexagongrid.fill",
                                isActive: engine.activeScreen == .fisheye
                            ) {
                                let cp = engine.activeKanji?.codepoint ?? engine.recentKanji.first ?? 0x5927
                                engine.openFisheye(codepoint: cp)
                            }

                            compactDockButton(
                                id: ActiveScreenKind.kanjiLookup,
                                title: "Index",
                                systemImage: "character.book.closed.fill",
                                isActive: engine.activeScreen == .kanjiLookup
                            ) {
                                engine.openKanjiLookup()
                            }

                            compactDockButton(
                                id: ActiveScreenKind.radicalBuilder,
                                title: "Radicals",
                                systemImage: "puzzlepiece.extension.fill",
                                isActive: engine.activeScreen == .radicalBuilder
                            ) {
                                engine.openRadicalBuilder()
                            }

                            compactDockButton(
                                id: ActiveScreenKind.wordCosmos,
                                title: "Cloud",
                                systemImage: "sparkles",
                                isActive: engine.activeScreen == .wordCosmos
                            ) {
                                engine.openWordCosmos()
                            }

                            compactDockButton(
                                id: ActiveScreenKind.compoundKanji,
                                title: "Compounds",
                                systemImage: "square.split.2x2.fill",
                                isActive: engine.activeScreen == .compoundKanji
                            ) {
                                engine.openCompoundKanji()
                            }

                            compactDockButton(
                                id: ActiveScreenKind.studyLibrary,
                                title: "Decks",
                                systemImage: "star.square.on.square.fill",
                                badgeCount: engine.studyStore.totalSavedCount,
                                isActive: engine.activeScreen == .studyLibrary
                            ) {
                                engine.openStudyLibrary()
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                    }
                    .onChange(of: engine.activeScreen) { _, newScreen in
                        djWithAnimation(reduceMotion, .easeOut(duration: 0.2)) {
                            proxy.scrollTo(newScreen, anchor: .center)
                        }
                    }
                }
            }
        }
        .djGlassCapsule(interactive: true)
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.14), radius: 10, x: 0, y: 4)
    }

    private func compactPortraitTabItem(
        title: String,
        systemImage: String,
        badgeCount: Int = 0,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: systemImage)
                        .font(.system(size: 13.5, weight: isActive ? .semibold : .medium))
                        .frame(height: 16)

                    if badgeCount > 0 {
                        Text(badgeCount > 99 ? "99+" : "\(badgeCount)")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.5)
                            .background(
                                Capsule().fill(isActive ? Color.white : Color.accentColor)
                            )
                            .foregroundStyle(isActive ? Color.accentColor : Color.white)
                            .offset(x: 11, y: -4)
                    }
                }
                Text(title)
                    .font(.system(size: 9.5, weight: isActive ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(isActive ? .white : .primary)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(
                Capsule().fill(isActive ? Color.accentColor : Color.clear)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .djAccessibleControl(
            label: title,
            value: badgeCount > 0 ? "\(badgeCount) saved" : nil,
            selected: isActive
        )
    }

    private func compactDockButton(
        id: ActiveScreenKind,
        title: String,
        systemImage: String,
        badgeCount: Int = 0,
        isActive: Bool,
        slim: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: slim ? 3 : 5) {
                Image(systemName: systemImage)
                    .font(slim ? .system(size: 11, weight: .semibold) : .caption.weight(.semibold))
                Text(title)
                    .font(slim ? .system(size: 11.5, weight: isActive ? .semibold : .medium) : .caption.weight(isActive ? .semibold : .medium))
                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .padding(.horizontal, slim ? 4 : 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(
                                isActive ? Color.white.opacity(0.25) : Color.primary.opacity(0.14)
                            )
                        )
                }
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isActive ? .white : .primary)
            .padding(.horizontal, slim ? 7 : 11)
            .frame(height: slim ? 27 : 34)
            .background(
                Capsule().fill(isActive ? Color.accentColor : Color.clear)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .id(id)
        .djAccessibleControl(label: title, selected: isActive)
    }

    // MARK: - iPhone / Compact Omni-Search Overlay

    private func focusRegularSearchField() {
        #if canImport(UIKit)
        if isRegularSearchFocused && !djActiveWindowHasFirstResponderTextField() {
            isRegularSearchFocused = false
            DispatchQueue.main.async {
                isRegularSearchFocused = true
            }
            return
        }
        #endif
        isRegularSearchFocused = true
    }

    private func focusCompactSearchField() {
        #if canImport(UIKit)
        if isCompactSearchFieldFocused && !djActiveWindowHasFirstResponderTextField() {
            isCompactSearchFieldFocused = false
            DispatchQueue.main.async {
                if isCompactSearchPresented {
                    isCompactSearchFieldFocused = true
                }
            }
            return
        }
        #endif
        isCompactSearchFieldFocused = true
    }

    @MainActor
    private func ensureCompactSearchFieldFocused() async {
        // Yield briefly so the inserted TextField is attached to the UIKit window hierarchy.
        try? await Task.sleep(for: .milliseconds(30))
        guard isCompactSearchPresented, !Task.isCancelled else { return }
        focusCompactSearchField()

        // Re-verify once the overlay entrance spring animation completes (~0.28s).
        try? await Task.sleep(for: .milliseconds(280))
        guard isCompactSearchPresented, !Task.isCancelled else { return }
        #if canImport(UIKit)
        if !djActiveWindowHasFirstResponderTextField() {
            isCompactSearchFieldFocused = false
            await Task.yield()
            guard isCompactSearchPresented, !Task.isCancelled else { return }
            isCompactSearchFieldFocused = true
        }
        #else
        if !isCompactSearchFieldFocused {
            isCompactSearchFieldFocused = true
        }
        #endif
    }

    private func openCompactSearch() {
        if !engine.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            engine.performSearch()
        }
        isCompactSearchFieldFocused = false
        djWithAnimation(reduceMotion, .spring(response: 0.28, dampingFraction: 0.88)) {
            isCompactSearchPresented = true
        }
    }

    private func closeCompactSearch() {
        isCompactSearchFieldFocused = false
        djWithAnimation(reduceMotion, .spring(response: 0.25, dampingFraction: 0.90)) {
            isCompactSearchPresented = false
        }
    }

    private func compactSearchOverlay(highContrast: Bool) -> some View {
        let pillFill = Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07)
        let pillBorder = DJTheme.hairlineColor(for: colorScheme, baseOpacity: 0.16, highContrast: highContrast)

        return ZStack {
            DJTheme.workspaceBackground(
                for: colorScheme,
                reduceTransparency: reduceTransparency,
                highContrast: highContrast
            )
            .opacity(reduceTransparency ? 1.0 : 0.94)
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Header search bar + Cancel
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                focusCompactSearchField()
                            }

                        TextField("Kanji, kana, romaji, English…", text: $engine.searchQuery)
                            .font(.body)
                            .textFieldStyle(.plain)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .focused($isCompactSearchFieldFocused)
                            .onChange(of: engine.searchQuery) { _, _ in
                                engine.performSearch()
                            }
                            .onSubmit {
                                engine.submitSearchQuery()
                                closeCompactSearch()
                            }

                        Button {
                            engine.searchContainsMode.toggle()
                        } label: {
                            Text(engine.searchContainsMode ? "Contains" : "Prefix")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule().fill(
                                        engine.searchContainsMode
                                            ? Color.accentColor.opacity(0.24)
                                            : Color.primary.opacity(0.08)
                                    )
                                )
                                .foregroundStyle(engine.searchContainsMode ? Color.accentColor : .secondary)
                        }
                        .buttonStyle(.plain)

                        if !engine.searchQuery.isEmpty {
                            Button {
                                engine.searchQuery = ""
                                engine.searchResults = []
                                engine.englishMatches = []
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .djGlassCapsule()

                    Button("Cancel") {
                        closeCompactSearch()
                    }
                    .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 8)

                // Quick controls: Names toggle + Recent Kanji chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button {
                            engine.setNamesIncluded(!engine.includeNames, userInitiated: true)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: engine.includeNames ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                                    .font(.caption)
                                Text(engine.includeNames ? "Names On" : "Names Off")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(engine.includeNames ? Color.accentColor : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(engine.includeNames ? Color.accentColor.opacity(0.18) : pillFill)
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    engine.includeNames ? Color.accentColor.opacity(0.45) : pillBorder,
                                    lineWidth: 1
                                )
                            )
                        }
                        .buttonStyle(.plain)

                        if !engine.recentKanji.isEmpty {
                            Divider().frame(height: 18)
                            ForEach(Array(engine.recentKanji.prefix(8)), id: \.self) { cp in
                                if let scalar = UnicodeScalar(cp) {
                                    let glyph = String(scalar)
                                    Button {
                                        engine.openFisheye(codepoint: cp)
                                        closeCompactSearch()
                                    } label: {
                                        Text(glyph)
                                            .font(.subheadline.weight(.bold))
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(pillFill))
                                            .overlay(Circle().strokeBorder(pillBorder, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                }

                // Horizontally scrollable filter chips so results remain roomy above the keyboard
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if !engine.searchFilters.isEmpty {
                            Button {
                                engine.searchFilters = []
                            } label: {
                                Label("Clear", systemImage: "xmark.circle.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(pillFill))
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(SearchFilter.allCases) { filter in
                            filterChipButton(for: filter)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }

                Divider().opacity(0.4)

                // Results list
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if engine.nameNudge != nil {
                            nameNudgeBanner(compact: true)
                                .padding(.bottom, 4)
                        }

                        let hasQuery = !engine.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
                        if !hasQuery {
                            compactSearchEmptyPrompt
                        } else {
                            let filtered = engine.filteredSearchResults
                            if filtered.isEmpty && engine.englishMatches.isEmpty {
                                if engine.searchResults.isEmpty {
                                    VStack(spacing: 6) {
                                        Image(systemName: "magnifyingglass")
                                            .font(.title3)
                                            .foregroundStyle(.secondary)
                                        Text("No entries matched \"\(engine.searchQuery)\".")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 36)
                                } else {
                                    noFilterMatchRow
                                }
                            } else {
                                if !filtered.isEmpty {
                                    ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, hit in
                                        compactSearchResultRow(
                                            for: hit,
                                            isSelected: engine.selectedSearchIndex == idx
                                        )
                                    }
                                } else if !engine.searchResults.isEmpty {
                                    noFilterMatchRow
                                }

                                if !engine.englishMatches.isEmpty {
                                    englishMatchesHeader
                                        .padding(.top, 6)
                                    let baseIdx = engine.searchFilters.isEmpty ? filtered.count : Int.max
                                    ForEach(Array(engine.englishMatches.enumerated()), id: \.element.id) { offset, hit in
                                        compactSearchResultRow(
                                            for: hit,
                                            isSelected: engine.selectedSearchIndex == (baseIdx == Int.max ? -1 : baseIdx + offset)
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private var compactSearchEmptyPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Type kanji, hiragana, katakana, romaji, or an English meaning.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("Tap Prefix / Contains to switch between prefix ranking and substring search, or filter by JLPT level and part of speech above.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .djGlassRect(cornerRadius: 16)
        .padding(.top, 8)
    }

    private func compactSearchResultRow(for hit: WordHit, isSelected: Bool) -> some View {
        Button {
            engine.openWordEntry(entryId: hit.id)
            engine.searchResults = []
            engine.englishMatches = []
            closeCompactSearch()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hit.displayHeadword)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)

                    if engine.recallMode != .hideKana && !hit.kanaHead.isEmpty && hit.kanaHead != hit.displayHeadword {
                        Text(hit.kanaHead)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }

                    Spacer(minLength: 4)

                    if engine.studyStore.isWordSaved(hit.id) {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }

                    if hit.isName {
                        Text("Name")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.purple.opacity(0.25)))
                            .foregroundStyle(.purple)
                    }
                }

                if engine.recallMode != .hideGloss {
                    Text(hit.primaryGloss)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.045))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Copy") {
                engine.copyText("\(hit.displayHeadword)  \(hit.kanaHead)  \(hit.primaryGloss)")
            }
            Button(engine.studyStore.isWordSaved(hit.id) ? "Remove Bookmark" : "Save to Favorites") {
                engine.toggleSaveWordHit(hit)
            }
        }
    }

    // MARK: - iPad / Regular Floating Search Dropdown

    private func dismissRegularSearchDropdown() {
        engine.searchResults = []
        engine.englishMatches = []
        isRegularSearchFocused = false
    }

    private func regularSearchDropdown(availableWidth: CGFloat) -> some View {
        let leadingPad: CGFloat = availableWidth < 900 ? 16 : 132
        return VStack {
            HStack {
                GlassCard(cornerRadius: 18, highlightOpacity: 0.35) {
                    VStack(spacing: 0) {
                        if engine.nameNudge != nil {
                            nameNudgeBanner(compact: false)
                            Divider().opacity(0.4)
                        }
                        filterChipRow
                        Divider().opacity(0.4)
                        resultsBody(availableWidth: availableWidth)
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: engine.nameNudge?.id)
                }
                .padding(.leading, leadingPad)
                .padding(.trailing, 20)
                Spacer(minLength: 0)
            }
            Spacer()
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private func nameNudgeBanner(compact: Bool) -> some View {
        if let nudge = engine.nameNudge {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: nudge.autoEnabled
                          ? "person.crop.circle.badge.plus"
                          : "questionmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        if nudge.autoEnabled {
                            Text("Found the name \(nudge.hit.displayHeadword)")
                                .font(.subheadline.weight(.semibold))
                            Text("\(nudge.hit.kanaHead)  ·  \(nudge.hit.primaryGloss)  ·  Names turned on")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("Names are off — \(nudge.hit.displayHeadword) looks like what you meant")
                                .font(.subheadline.weight(.semibold))
                            Text("\(nudge.hit.kanaHead)  ·  \(nudge.hit.primaryGloss)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    if !compact {
                        nameNudgeActionButton(nudge: nudge)
                    }

                    Button {
                        engine.dismissNameNudge()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .djAccessibleControl(label: "Dismiss name suggestion")
                }

                if compact {
                    nameNudgeActionButton(nudge: nudge)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.accentColor.opacity(0.10))
            )
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    @ViewBuilder
    private func nameNudgeActionButton(nudge: NameNudge) -> some View {
        if nudge.autoEnabled {
            Button("Undo") {
                engine.undoNamesAutoEnable()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        } else {
            Button("Turn on Names") {
                engine.turnOnNamesFromNudge()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func resultsBody(availableWidth: CGFloat) -> some View {
        if engine.englishMatches.isEmpty {
            mainResultsColumn
                .frame(maxWidth: 640, maxHeight: 420)
        } else if availableWidth >= 820 {
            HStack(alignment: .top, spacing: 0) {
                mainResultsColumn
                    .frame(maxWidth: .infinity, maxHeight: 420)
                Divider().opacity(0.5)
                englishResultsColumn
                    .frame(maxWidth: 300, maxHeight: 420)
            }
            .frame(maxWidth: 920, maxHeight: 420)
        } else {
            VStack(spacing: 0) {
                mainResultsColumn
                    .frame(maxWidth: 640, maxHeight: 260)
                Divider().opacity(0.5)
                englishResultsColumn
                    .frame(maxWidth: 640, maxHeight: 190)
            }
            .frame(maxWidth: 640)
        }
    }

    @ViewBuilder
    private var mainResultsColumn: some View {
        let filtered = engine.filteredSearchResults
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if filtered.isEmpty {
                        noFilterMatchRow
                    } else {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, hit in
                            regularSearchResultRow(for: hit, isSelected: engine.selectedSearchIndex == idx)
                                .id(idx)
                        }
                    }
                }
                .padding(8)
            }
            .onChange(of: engine.selectedSearchIndex) { _, newIdx in
                if newIdx < filtered.count {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(newIdx)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var englishResultsColumn: some View {
        let baseIdx = engine.searchFilters.isEmpty ? engine.filteredSearchResults.count : Int.max
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    englishMatchesHeader
                    ForEach(Array(engine.englishMatches.enumerated()), id: \.element.id) { offset, hit in
                        let combinedIdx = baseIdx + offset
                        regularSearchResultRow(for: hit, isSelected: engine.selectedSearchIndex == combinedIdx)
                            .id(combinedIdx)
                    }
                }
                .padding(8)
            }
            .onChange(of: engine.selectedSearchIndex) { _, newIdx in
                if newIdx >= baseIdx {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(newIdx)
                    }
                }
            }
        }
    }

    private func regularSearchResultRow(for hit: WordHit, isSelected: Bool = false) -> some View {
        Button {
            engine.openWordEntry(entryId: hit.id)
            dismissRegularSearchDropdown()
        } label: {
            HStack(spacing: 12) {
                Text(hit.displayHeadword)
                    .font(.title3.weight(.bold))
                    .frame(minWidth: 74, alignment: .leading)

                if engine.recallMode != .hideKana {
                    Text(hit.kanaHead)
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                        .frame(minWidth: 86, alignment: .leading)
                }

                if engine.recallMode != .hideGloss {
                    Text(hit.primaryGloss)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if hit.isName {
                    Text("Name")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.purple.opacity(0.25)))
                        .foregroundStyle(.purple)
                }

                if isSelected {
                    Image(systemName: "return")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .djAccessibleControl(
            label: "\(hit.displayHeadword), \(hit.kanaHead)",
            hint: "Open dictionary entry",
            value: hit.primaryGloss,
            selected: isSelected
        )
        .contextMenu {
            Button("Copy") {
                engine.copyText("\(hit.displayHeadword)  \(hit.kanaHead)  \(hit.primaryGloss)")
            }
            Button(engine.studyStore.isWordSaved(hit.id) ? "Remove Bookmark" : "Save to Favorites") {
                engine.toggleSaveWordHit(hit)
            }
        }
    }

    // MARK: - Shared Search Filter Chips & Banners

    private func filterChipButton(for filter: SearchFilter) -> some View {
        let active = engine.searchFilters.contains(filter)
        let tint = filter.tint
        return Button {
            engine.toggleSearchFilter(filter)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(tint)
                    .frame(width: 7, height: 7)
                Text(filter.rawValue)
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(active ? tint : tint.opacity(0.13))
            )
            .overlay(
                Capsule()
                    .strokeBorder(tint.opacity(active ? 0.55 : 0.28), lineWidth: 1)
            )
            .foregroundStyle(active ? .white : tint)
        }
        .buttonStyle(.plain)
        .djAccessibleControl(
            label: "Filter: \(filter.rawValue)",
            hint: searchFilterTooltip(for: filter),
            selected: active
        )
    }

    private var filterChipRow: some View {
        WrappingHStack(alignment: .top, horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(SearchFilter.allCases) { filter in
                filterChipButton(for: filter)
            }
            if !engine.searchFilters.isEmpty {
                Button {
                    engine.searchFilters = []
                } label: {
                    Label("Clear", systemImage: "xmark.circle")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .djAccessibleControl(label: "Clear all search filters")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var noFilterMatchRow: some View {
        VStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("No results match these filters.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Try removing a chip, or clear filters.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private var englishMatchesHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "character.bubble")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("Also in English glosses")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
    }

    private func searchFilterTooltip(for filter: SearchFilter) -> String {
        switch filter {
        case .common:       return "Common only — overall frequency rank ≤ 12,000 (Jōyō-grade words)."
        case .nouns:        return "Nouns."
        case .verbs:        return "Verbs — ichidan, godan, and other verb forms."
        case .adjectives:   return "Adjectives — i- (keiyoushi) and na- (keiyogo / adjectival nouns)."
        case .adverbs:      return "Adverbs."
        case .particles:    return "Particles."
        case .onomatopoeia: return "Onomatopoeia & mimetic expressions (擬音語・擬態語)."
        case .yojijukugo:   return "Yojijukugo — four-character idiomatic compounds (四字熟語)."
        case .idioms:       return "Idiomatic expressions (慣用句)."
        case .proverbs:     return "Proverbs & sayings (諺)."
        case .keigo:        return "Honorific, humble, and polite language (敬語)."
        case .colloquial:   return "Colloquial and slang expressions."
        case .jlpt5:        return "JLPT N5 — \(DaiJishowEngine.jlptLevelDescription(5))"
        case .jlpt4:        return "JLPT N4 — \(DaiJishowEngine.jlptLevelDescription(4))"
        case .jlpt3:        return "JLPT N3 — \(DaiJishowEngine.jlptLevelDescription(3))"
        case .jlpt2:        return "JLPT N2 — \(DaiJishowEngine.jlptLevelDescription(2))"
        case .jlpt1:        return "JLPT N1 — \(DaiJishowEngine.jlptLevelDescription(1))"
        case .grade1:       return "Grade 1 kanji compounds (小学 1年生)."
        case .grade2:       return "Grade 2 kanji compounds (小学 2年生)."
        case .grade3:       return "Grade 3 kanji compounds (小学 3年生)."
        }
    }

    private var regularBreadcrumbViewer: some View {
        HStack(spacing: 8) {
            if engine.history.count > 6 {
                Menu {
                    ForEach(Array(engine.history.enumerated()), id: \.element.id) { idx, crumb in
                        Button("\(idx + 1). \(crumb.label)") {
                            engine.jumpToHistory(index: idx)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle.fill")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .fixedSize()
                .djAccessibleControl(label: "History trail menu", value: "\(engine.history.count) steps")
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(engine.history.enumerated()), id: \.element.id) { idx, crumb in
                            if idx > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color.primary.opacity(0.38))
                                    .accessibilityHidden(true)
                            }

                            Button {
                                engine.jumpToHistory(index: idx)
                            } label: {
                                Text(crumb.label)
                                    .font(.caption.weight(idx == engine.historyIndex ? .bold : .medium))
                                    .foregroundStyle(idx == engine.historyIndex ? Color.accentColor : Color.primary.opacity(0.85))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule().fill(idx == engine.historyIndex ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.08))
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(idx == engine.historyIndex ? Color.accentColor.opacity(0.65) : Color.clear, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .fixedSize()
                            .id(idx)
                            .djAccessibleControl(
                                label: crumb.label,
                                hint: "Jump to step \(idx + 1) in navigation history",
                                selected: idx == engine.historyIndex
                            )
                        }
                    }
                }
                .onChange(of: engine.historyIndex) { _, newIdx in
                    djWithAnimation(reduceMotion, .easeOut(duration: 0.2)) {
                        proxy.scrollTo(newIdx, anchor: .trailing)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .djGlassCapsule()
        .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 4)
    }

    private var databaseMissingBanner: some View {
        VStack(spacing: 16) {
            Image(systemName: "cylinder.split.1x2.fill")
                .font(.system(size: 54))
                .foregroundStyle(.secondary)
            Text("daijishow.db Not Found")
                .font(.title2.weight(.bold))
            Text("Build daijishow.db with tools/corpus-builder/build_corpus.py and bundle it with the app target.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(28)
        .djGlassRect(cornerRadius: 22)
        .padding()
    }
}
#if canImport(UIKit)
private extension UIView {
    func djFindFirstResponder() -> UIView? {
        if isFirstResponder { return self }
        for subview in subviews {
            if let found = subview.djFindFirstResponder() {
                return found
            }
        }
        return nil
    }
}

@MainActor
private func djActiveWindowHasFirstResponderTextField() -> Bool {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    for scene in scenes where scene.activationState == .foregroundActive {
        for window in scene.windows where window.isKeyWindow {
            if window.djFindFirstResponder() is UITextField {
                return true
            }
        }
    }
    return false
}
#endif

