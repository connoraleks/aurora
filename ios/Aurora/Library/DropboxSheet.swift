import AuthenticationServices
import SwiftUI

/// Says what connecting Dropbox does, then opens Dropbox's own page to sign in. The app never sees
/// the password.
struct DropboxSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var web
    @State private var isWorking = false
    @State private var error: FormError?
    private let places = BookPlaces.shared

    init() {}

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FormErrorSection(error)
                    Section {
                        point("Makes one Book Worms folder in your Dropbox")
                        point("Opens the ebooks, comics and audiobooks you put there")
                        point("Saves a copy on this \(DeviceName.model), so they open offline")
                        point("Can't see anything else in your Dropbox", can: false)
                    } footer: {
                        VStack(alignment: .leading, spacing: 14) {
                            Button(isWorking ? "Connecting…" : "Continue to Dropbox", action: connect)
                                .buttonStyle(.pillWide)
                                .disabled(isWorking)
                            Text("You sign in on Dropbox's own page. Disconnect at any time, and your files stay where they are.")
                        }
                        .padding(.top, 14)
                    }
                }
                .themedRows()
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle("Connect Dropbox")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        .sheetClose("Cancel")
        .followsAppTheme()
    }

    private func point(_ words: String, can: Bool = true) -> some View {
        Label {
            Text(words).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: can ? "checkmark" : "xmark").foregroundStyle(can ? Theme.accent : Theme.inkMuted).accessibilityHidden(true)
        }
    }

    private func connect() {
        guard !isWorking else { return }
        isWorking = true
        error = nil
        Task {
            defer { isWorking = false }
            do {
                guard let place = try await places.dropbox.connect(show: { try await web.authenticate(using: $0.page, callbackURLScheme: $0.scheme) }) else { return }
                Haptics.success()
                dismiss()
                await places.refresh(place.key)
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            } catch {
                self.error = FormError(ErrorText.reason(error))
            }
        }
    }
}
