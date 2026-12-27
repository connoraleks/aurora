import SwiftUI

/// The open-source libraries, fonts, drawings and definitions inside the app, each with its license notice.
/// Read from Resources/Acknowledgements.json, which `npm run notices` writes from Xcode's
/// Package.resolved; the website shows the same list at bookworms.live/acknowledgements.
struct Acknowledgements: Decodable, Equatable {
    struct Entry: Decodable, Equatable, Identifiable {
        let name: String
        let license: String
        let url: String
        /// The license notice, word for word from the project.
        let text: String
        var id: String { name }
    }

    let libraries: [Entry]
    let fonts: [Entry]

    static func bundled(in bundle: Bundle = .main) -> Acknowledgements? {
        guard let url = bundle.url(forResource: "Acknowledgements", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Acknowledgements.self, from: data)
    }
}

/// Settings → About → Acknowledgements.
struct AcknowledgementsView: View {
    private let notices = Acknowledgements.bundled()

    var body: some View {
        List {
            Group {
                if let notices {
                    Section {
                        ForEach(notices.libraries) { row($0) }
                    } header: {
                        Text("Libraries")
                    } footer: {
                        Text("Book Worms is built with open-source software that other people made and shared. Tap one to read its license.")
                    }
                    if !notices.fonts.isEmpty {
                        Section("Fonts, drawings and definitions") {
                            ForEach(notices.fonts) { row($0) }
                        }
                    }
                }
                Section {
                    Link("Libraries the website uses", destination: AppConfig.webURL.appending(path: "acknowledgements")).accentWords()
                }
            }
            .themedRows()
        }
        .scrollContentBackground(.hidden)
        .background(AmbientBackground())
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
        .usageScreen("Acknowledgements")
    }

    private func row(_ entry: Acknowledgements.Entry) -> some View {
        NavigationLink {
            LicenseNoticeView(entry: entry)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).foregroundStyle(Theme.ink)
                Text(entry.license).font(.caption).foregroundStyle(Theme.inkMuted)
            }
        }
    }
}

/// One library's license notice, in full.
private struct LicenseNoticeView: View {
    let entry: Acknowledgements.Entry

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(entry.license).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                if let url = URL(string: entry.url) {
                    Link("Project page", destination: url).accentWords().font(.subheadline)
                }
                Text(entry.text)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(20)
        }
        .background(AmbientBackground())
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
