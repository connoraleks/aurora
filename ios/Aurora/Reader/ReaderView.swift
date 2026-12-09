import ReadiumShared
import SwiftUI

struct ReaderView: View {
    @State private var model: ReaderModel
    @State private var showsChrome = true
    @State private var showsContents = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    init(book: LocalBook, library: LibraryStore, api: AuroraAPI?) {
        _model = State(initialValue: ReaderModel(book: book, library: library, api: api))
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()

            switch model.loadState {
            case .loading:
                ProgressView()
            case .failed(let message):
                ContentUnavailableView("Can't open this book", systemImage: "book.closed", description: Text(message))
            case .ready(let publication):
                NavigatorContainer(publication: publication, model: model) {
                    withAnimation(.easeInOut(duration: 0.2)) { showsChrome.toggle() }
                }
                .ignoresSafeArea()
            }
        }
        .overlay(alignment: .top) { if showsChrome { topBar } }
        .overlay(alignment: .bottom) { if showsChrome { bottomBar } }
        .statusBarHidden(!showsChrome)
        .task { await model.load() }
        .onAppear { model.setColorScheme(colorScheme == .dark ? .dark : .light) }
        .onChange(of: colorScheme) { _, scheme in model.setColorScheme(scheme == .dark ? .dark : .light) }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.flush() } }
        .onDisappear { model.flush() }
        .sheet(isPresented: $showsContents) { contents }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                model.flush()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Close book")

            VStack(alignment: .leading, spacing: 2) {
                Text(model.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let chapter = model.chapter {
                    Text(chapter).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
            }
            Spacer()
            Menu {
                Button("Larger text", systemImage: "textformat.size.larger") {
                    model.fontScale = min(2.5, model.fontScale + 0.1)
                }
                Button("Smaller text", systemImage: "textformat.size.smaller") {
                    model.fontScale = max(0.7, model.fontScale - 0.1)
                }
                Button("Reset text size", systemImage: "arrow.counterclockwise") {
                    model.fontScale = 1.0
                }
            } label: {
                Image(systemName: "textformat.size").frame(width: 36, height: 36)
            }
            .accessibilityLabel("Text size")
            Button { showsContents = true } label: {
                Image(systemName: "list.bullet").frame(width: 36, height: 36)
            }
            .accessibilityLabel("Contents")
            .disabled(model.tableOfContents.isEmpty)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            AuroraProgressBar(fraction: model.percent / 100)
            HStack {
                Text("\(Int(model.percent.rounded()))%")
                    .monospacedDigit()
                Spacer()
                Label(
                    model.isLinked ? "Syncing to Aurora" : "Not linked to Aurora",
                    systemImage: model.isLinked ? "checkmark.icloud" : "icloud.slash"
                )
            }
            .font(.caption)
            .foregroundStyle(Theme.inkMuted)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var contents: some View {
        NavigationStack {
            List(model.tableOfContents) { item in
                Button {
                    showsContents = false
                    model.go(to: item)
                } label: {
                    Text(item.title)
                        .foregroundStyle(Theme.ink)
                        .padding(.leading, CGFloat(item.depth) * 16)
                }
            }
            .navigationTitle("Contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showsContents = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
