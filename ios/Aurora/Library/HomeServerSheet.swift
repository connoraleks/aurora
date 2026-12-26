import SwiftUI

/// Signs in to the reader's own Audiobookshelf server. The password is used once and not kept; the
/// sign-in it gives is in the Keychain (`PlaceKeychain`).
struct HomeServerSheet: View {
    /// A server whose sign-in ran out: its address and name are filled in.
    let again: HomeServer?

    @Environment(\.dismiss) private var dismiss
    @State private var address: String
    @State private var username: String
    @State private var password = ""
    @State private var isWorking = false
    @State private var error: FormError?
    @FocusState private var focused: Field?
    private let places = BookPlaces.shared

    private enum Field { case address, username, password }

    init(again: HomeServer? = nil) {
        self.again = again
        _address = State(initialValue: again?.typedAddress ?? "")
        _username = State(initialValue: again?.username ?? "")
    }

    private var isReady: Bool {
        !isWorking && [address, username].allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    FormErrorSection(error)
                    Section {
                        TextField("Address, like 192.168.1.20:13378", text: $address)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .focused($focused, equals: .address)
                            .submitLabel(.next)
                            .onSubmit { focused = .username }
                        TextField("Username", text: $username)
                            .textContentType(.username)
                            .focused($focused, equals: .username)
                            .submitLabel(.next)
                            .onSubmit { focused = .password }
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .focused($focused, equals: .password)
                            .submitLabel(.go)
                            .onSubmit(signIn)
                    } header: {
                        Text("Works with Audiobookshelf")
                    } footer: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Use the login you made on your own server. If the address only works on your home Wi-Fi, download books before you go out.")
                            Link("How to set one up", destination: URL(string: "https://www.audiobookshelf.org/docs")!)
                                .accentWords()
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(isWorking)
                }
                .themedRows()
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle("Your home server")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton(isWorking ? "Signing in…" : "Sign in", action: signIn).disabled(!isReady)
                }
            }
        }
        .sheetClose("Cancel")
        .followsAppTheme()
        .onAppear { focused = again == nil ? .address : .password }
    }

    private func signIn() {
        guard isReady else { return }
        isWorking = true
        error = nil
        Task {
            defer { isWorking = false }
            do {
                let server = try await places.servers.connect(address, username: username, password: password)
                Haptics.success()
                dismiss()
                await places.refresh(server.key)
            } catch {
                self.error = FormError(ErrorText.reason(error))
            }
        }
    }
}
