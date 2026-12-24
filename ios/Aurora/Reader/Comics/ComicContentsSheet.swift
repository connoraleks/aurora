import SwiftUI

/// Every page as a thumbnail, and the bookmarked ones, in a sheet laid out like the book
/// reader's contents (ReaderContentsSheet): a switch at the top, Done to close.
struct ComicContentsSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case pages = "Pages"
        case bookmarks = "Bookmarks"
        var id: String { rawValue }
    }

    let model: ComicReaderModel
    @Binding var isPresented: Bool
    @State private var tab: Tab = .pages

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case .pages: pages
                case .bookmarks: bookmarks
                }
            }
            .themedForm()
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                Picker("Show", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .themedBar()
            }
            .sheetCloseToolbarItem(placement: .confirmationAction)
        }
        .sheetClose("Done") { isPresented = false }
        .presentationDetents([.medium, .large])
    }

    private func go(to page: Int) {
        isPresented = false
        model.jump(toPage: page)
    }

    // MARK: - Pages

    @ViewBuilder private var pages: some View {
        if let thumbs = model.thumbnailCache {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 12)], spacing: 14) {
                        ForEach(0 ..< model.pageCount, id: \.self) { page in
                            let marked = model.bookmarks.contains(page)
                            Button { go(to: page) } label: {
                                ComicThumbnail(cache: thumbs, page: page, isCurrent: model.isShowing(page), width: 84)
                                    .overlay(alignment: .topTrailing) {
                                        if marked {
                                            Image(systemName: "bookmark.fill")
                                                .font(.system(size: 15))
                                                .foregroundStyle(Theme.accent)
                                                .shadow(color: .black.opacity(0.5), radius: 2)
                                                .padding(.trailing, 6)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .id(page)
                            .accessibilityLabel(marked ? "Page \(page + 1), bookmarked" : "Page \(page + 1)")
                            .accessibilityAddTraits(model.isShowing(page) ? .isSelected : [])
                        }
                    }
                    .padding(16)
                }
                .onAppear { proxy.scrollTo(model.shownPage, anchor: .center) }
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Bookmarks

    @ViewBuilder private var bookmarks: some View {
        if model.bookmarks.isEmpty {
            ContentUnavailableView(
                "No bookmarks",
                systemImage: "bookmark",
                description: Text("Tap the bookmark button while reading to mark a page.")
            )
            .themedInk()
        } else {
            List {
                ForEach(model.bookmarks, id: \.self) { page in
                    Button { go(to: page) } label: {
                        HStack(spacing: 14) {
                            if let thumbs = model.thumbnailCache {
                                ComicThumbnail(cache: thumbs, page: page, isCurrent: model.isShowing(page), width: 40)
                                    .accessibilityHidden(true)
                            }
                            Text("Page \(page + 1)")
                                .font(.body.weight(model.isShowing(page) ? .semibold : .regular))
                            Spacer(minLength: 0)
                            if model.isShowing(page) {
                                Text("You're here")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.quietInk)
                            }
                        }
                        .themedInk()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .themedRows(edgeToEdge: true)
                    .swipeActions {
                        Button("Remove", role: .destructive) { model.removeBookmark(page) }
                    }
                }
            }
            .themedList()
        }
    }
}
