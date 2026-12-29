import ReaderKit
import SwiftUI

/// What reading along is doing, in a small glass pill at the foot of the page: a word on what
/// to do next while it's starting, then only the buttons the version needs, which for Listening
/// is none (see `ReadAlong.hasPill`).
struct ReadAlongPill: View {
    let readAlong: ReadAlong
    /// Over the bare page, taps on the text pick a line, so the way to the reader's controls is
    /// here. Nil when they're already showing.
    var onShowControls: (() -> Void)?
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 0) { content }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.primary)
            .buttonStyle(.plain)
            .frame(minHeight: Self.height)
            .readerGlass(in: RoundedRectangle(cornerRadius: Self.height / 2, style: .continuous))
            .frame(maxWidth: 330, alignment: .leading)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .transition(.opacity)
    }

    static let height: CGFloat = 32
    /// 44 pt to touch, however slim it looks.
    private static let reach = (height - 44) / 2

    @ViewBuilder private var content: some View {
        if readAlong.isLookingAway {
            textButton("Back to the narration", systemImage: "arrow.uturn.backward") { readAlong.backToNarration() }
            controlsButton
        } else {
            switch readAlong.phase {
            case .off:
                EmptyView()
            case .running where readAlong.version == .listen:
                EmptyView()
            case .needsLine:
                message("Tap the line you hear", systemImage: "hand.tap")
                controlsButton
            case .starting:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(isPacing ? "Getting ready…" : "Getting ready to listen…")
                }
                .padding(.leading, 12)
                iconButton("xmark", label: isPacing ? "Stop" : "Stop listening") { readAlong.stop() }
            case .finding:
                textButton(readAlong.hasHeardWords ? "Finding your place…" : "Play your audiobook", systemImage: "waveform", action: onOpen)
                    .accessibilityHint("Opens Read along")
            case .running where isPacing:
                iconButton("pause.fill", label: "Pause") { readAlong.pause() }
                if onShowControls == nil { slower }
                pace
                if onShowControls == nil { faster }
            case .paused where readAlong.asksStillReading:
                textButton("Still reading?", systemImage: "play.fill") { readAlong.resume() }
                    .accessibilityHint("Carries on from here")
                controlsButton
            case .paused where isPacing:
                iconButton("play.fill", label: "Carry on") { readAlong.resume() }
                slower
                pace
                faster
                controlsButton
            case .running:
                iconButton("pause.fill", label: "Pause reading along") { readAlong.pause() }
                controlsButton
            case .paused:
                iconButton("play.fill", label: "Carry on reading along") { readAlong.resume() }
                controlsButton
            case .stopped(let reason):
                stopped(reason)
            }
        }
    }

    private var isPacing: Bool { readAlong.version == .pace }

    /// The speed. Over the bare page it brings up the controls, where it can be changed.
    private var pace: some View {
        Button(action: onShowControls ?? onOpen) {
            Text("\(readAlong.wordsPerMinute) wpm")
                .monospacedDigit()
                .rollsNumber(readAlong.wordsPerMinute)
                .fixedSize()
                .padding(.trailing, onShowControls != nil && readAlong.phase == .running ? 14 : 0)
                .frame(minWidth: 62, minHeight: Self.height)
                .contentShape(Rectangle().inset(by: Self.reach))
        }
        .accessibilityLabel("\(readAlong.wordsPerMinute) words a minute")
        .accessibilityHint(onShowControls == nil ? "Opens Read along" : "Shows reader controls")
    }

    private var slower: some View {
        iconButton("minus", label: "Slower") { readAlong.choosePace(readAlong.wordsPerMinute - ReadingPacer.step) }
            .disabled(readAlong.wordsPerMinute <= ReadingPacer.speeds.lowerBound)
    }

    private var faster: some View {
        iconButton("plus", label: "Faster") { readAlong.choosePace(readAlong.wordsPerMinute + ReadingPacer.step) }
            .disabled(readAlong.wordsPerMinute >= ReadingPacer.speeds.upperBound)
    }

    @ViewBuilder private var controlsButton: some View {
        if let onShowControls {
            iconButton("ellipsis", label: "Show reader controls", action: onShowControls)
        }
    }

    private func message(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .padding(.leading, 14)
            .padding(.trailing, onShowControls == nil ? 14 : 4)
            .padding(.vertical, 6)
    }

    private func textButton(_ text: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: systemImage)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(minHeight: Self.height)
                .contentShape(Rectangle().inset(by: Self.reach))
        }
    }

    private func iconButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: Self.height)
                .contentShape(Rectangle().inset(by: Self.reach))
        }
        .accessibilityLabel(label)
    }

    private func nextStep(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 10)
                .frame(minHeight: Self.height)
                .contentShape(Rectangle().inset(by: Self.reach))
        }
        .fixedSize()
    }

    private func stopped(_ reason: String) -> some View {
        HStack(alignment: .center, spacing: 0) {
            Text(reason)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 14)
                .padding(.vertical, 6)
            if readAlong.offersListening {
                nextStep("Listen again") { readAlong.start() }
                    .accessibilityHint("iOS asks about sharing your screen first")
            } else if !isPacing {
                nextStep("Follow along") { readAlong.followInstead() }
                    .accessibilityHint("Carries on by the audiobook's times instead of listening")
            }
            iconButton("xmark", label: "Dismiss") { readAlong.stop() }
        }
    }
}

/// Reading along with an audiobook playing in another app, or at a set pace without one: which
/// way, how it works, and its settings.
struct ReadAlongSheet: View {
    let model: ReaderModel
    /// Reading along began: the reader clears the controls off the page.
    let onStart: () -> Void
    @Environment(\.dismiss) private var dismiss
    /// What sharing covers, shown once before iOS first asks.
    @State private var explainsSharing = false

    private var readAlong: ReadAlong { model.readAlong }
    private var isListening: Bool { readAlong.version == .listen }
    private var isPacing: Bool { readAlong.version == .pace }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Version", selection: version) {
                        ForEach(readAlong.versions) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    ForEach(steps, id: \.text) { step in
                        Label(step.text, systemImage: step.systemImage)
                    }
                    if isPacing {
                        Stepper(value: wordsPerMinute, in: ReadingPacer.speeds, step: ReadingPacer.step) {
                            LabeledContent("Words a minute") {
                                Text("\(readAlong.wordsPerMinute)").monospacedDigit().foregroundStyle(Theme.quietInk)
                            }
                        }
                    }
                    if readAlong.isActive {
                        DestructiveButton(isPacing ? "Stop" : "Stop reading along") {
                            readAlong.stop()
                            dismiss()
                        }
                    } else {
                        Button(isListening ? "Start listening" : "Start") { begin() }
                            .fontWeight(.semibold)
                    }
                } footer: {
                    if isListening { Text(Self.listeningNote) } else if isPacing { Text(Self.paceNote) }
                }
                Section {
                    Toggle("Highlight the whole line", isOn: highlightsLine)
                    Toggle("Highlight each word", isOn: highlightsWord)
                    if isListening, isHighlighting {
                        Stepper(value: glowDelay, in: ReadAlong.glowDelays, step: 0.1) {
                            LabeledContent("Highlight timing") {
                                Text(Self.glowLabel(readAlong.glowDelay)).monospacedDigit().foregroundStyle(Theme.quietInk)
                            }
                        }
                    }
                } footer: {
                    if isPacing {
                        Text("With both off, only the mark beside the line moves.")
                    } else if !isListening {
                        Text("The highlight goes by the audiobook's times here, so it can be a few words off. The mark beside the line is always there.")
                    } else if isHighlighting {
                        Text("If the highlight runs ahead of the narrator, make it later. If it lags, make it earlier.")
                    }
                }
                if isPacing { trainingSection }
                if readAlong.version == .follow {
                    Section {
                        Stepper(value: speed, in: NarrationClock.speeds, step: 0.05) {
                            LabeledContent("Audiobook speed") {
                                Text(Self.speedLabel(readAlong.speed)).monospacedDigit().foregroundStyle(Theme.quietInk)
                            }
                        }
                        AccentButton("Start from the top of this page") {
                            begin()
                            model.readAlongFromHere()
                        }
                    } footer: {
                        if let note = timingNote { Text(note) }
                    }
                }
                if !isPacing {
                    Section {
                        Text(Self.independence)
                            .font(.footnote)
                            .foregroundStyle(Theme.quietInk)
                    }
                }
            }
            .themedForm()
            .navigationTitle("Read along")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .navigationDestination(isPresented: $explainsSharing) {
                SharingExplainer {
                    readAlong.sharingExplained()
                    listen()
                }
            }
        }
        .task { await model.checkListening() }
        .sheetClose("Done")
        // Half height hides the start button on the folded Duo and the smallest iPhones.
        .presentationDetents([.height(500), .large])
    }

    /// Practice at reading faster; the pacer itself doesn't need it.
    private var trainingSection: some View {
        Section {
            Toggle("Speed up as I read", isOn: speedsUp)
            if !readAlong.training.recent.isEmpty {
                LabeledContent("Last times") {
                    Text(readAlong.training.recent.map(String.init).joined(separator: ", "))
                        .monospacedDigit()
                        .foregroundStyle(Theme.quietInk)
                }
                .accessibilityHint("Words a minute, the latest last")
            }
        } footer: {
            Text("Adds \(ReadingPacer.step) words a minute for every \(Int(SpeedTraining.interval / 60)) minutes you read. If you start losing the story, slow down.")
        }
    }

    private func begin() {
        if isListening, !readAlong.knowsAboutSharing {
            explainsSharing = true
            return
        }
        readAlong.start()
        dismiss()
        onStart()
    }

    private var version: Binding<ReadAlong.Version> {
        Binding(get: { readAlong.version }, set: { new in
            guard new == .listen, readAlong.isActive else { return readAlong.choose(new) }
            // Already reading along: iOS is about to ask about sharing, over the page.
            if readAlong.knowsAboutSharing { listen() } else { explainsSharing = true }
        })
    }

    /// Starts listening, or takes over from Follow along where it is.
    private func listen() {
        guard readAlong.version == .follow else { return begin() }
        readAlong.choose(.listen)
        dismiss()
        onStart()
    }

    private var wordsPerMinute: Binding<Int> {
        Binding(get: { readAlong.wordsPerMinute }, set: { readAlong.choosePace($0) })
    }

    private var speedsUp: Binding<Bool> {
        Binding(get: { readAlong.training.speedsUp }, set: { readAlong.setSpeedsUp($0) })
    }

    private var speed: Binding<Double> {
        Binding(get: { readAlong.speed }, set: { readAlong.setSpeed($0) })
    }

    private var highlightsWord: Binding<Bool> {
        Binding(get: { readAlong.highlightsWord }, set: { readAlong.setHighlightsWord($0) })
    }

    private var highlightsLine: Binding<Bool> {
        Binding(get: { readAlong.highlightsLine }, set: { readAlong.setHighlightsLine($0) })
    }

    private var isHighlighting: Bool { readAlong.highlightsWord || readAlong.highlightsLine }

    private var glowDelay: Binding<Double> {
        Binding(get: { readAlong.glowDelay }, set: { readAlong.setGlowDelay($0) })
    }

    static func glowLabel(_ delay: Double) -> String {
        guard abs(delay) > 0.04 else { return "Automatic" }
        return abs(delay).formatted(.number.precision(.fractionLength(1))) + (delay > 0 ? " s later" : " s earlier")
    }

    private struct Step {
        var systemImage: String
        var text: String
    }

    private var steps: [Step] {
        if isPacing {
            return [
                Step(systemImage: "text.line.first.and.arrowtriangle.forward", text: "Read with the highlight. The page turns with it."),
                Step(systemImage: "hand.tap", text: "Tap a line to move the highlight there."),
            ]
        }
        return isListening
            ? [
                Step(systemImage: "rectangle.inset.filled.on.rectangle", text: "Share your whole screen when iOS asks. That's how the sound gets here."),
                Step(systemImage: "headphones", text: "Play your audiobook in its own app, then come back to this page."),
                Step(systemImage: "text.line.first.and.arrowtriangle.forward", text: "The page finds the narrator and turns with them."),
            ]
            : [
                Step(systemImage: "headphones", text: "Play your audiobook in its own app, then come back to this page."),
                Step(systemImage: "hand.tap", text: "Tap the line you hear. The page turns by itself from there."),
                Step(systemImage: "arrow.triangle.2.circlepath", text: "If it drifts, tap the line you hear again."),
            ]
    }

    static let paceNote = "Most adults read about 240 to 260 words a minute."

    static let independence = "Works with audiobook apps such as Audible. Book Worms isn't connected with or endorsed by Audible."

    /// The first paragraph is all the folded Duo shows before the panel is pulled up.
    static let listeningNote = "Sound is turned into words on this device, never saved or sent. Listening goes on when you leave this book, until you stop it here.\n\nIt also ends when you open another book, or after \(Int(ReadAlong.quietLimit / 60)) minutes without your audiobook while you're away from this page. Switching to Follow along ends sharing too. iOS asks each time, and shows that sharing is on."

    static func speedLabel(_ speed: Double) -> String {
        speed.formatted(.number.precision(.fractionLength(1 ... 2))) + "×"
    }

    /// What the pace rests on, and how to make it better.
    private var timingNote: String? {
        switch readAlong.timing {
        case nil: nil
        case .chapters: "Timed by this audiobook's chapters."
        case .length: "Timed by the audiobook's length. Its chapters didn't match this book's, so expect to tap again now and then."
        case .estimate: "Timed by a narrator's usual pace. To keep it closer, choose \u{201C}Find audiobook chapter times\u{201D} on this book's page in your library."
        }
    }
}
