import SwiftUI

/// "Set up your profile": the first screen after signing up, like the website's Welcome page.
/// New accounts start with a name and username taken from the email address; this asks for
/// real ones and marks setup done, which also lets friends find you in Find people.
struct WelcomeView: View {
    let api: AuroraAPI
    let onDone: () -> Void
    /// The drawing to start with when there is no account to follow from (the layout harness).
    var sampleStarter: ProfilePicture? = nil
    @Environment(AuthModel.self) private var auth

    @State private var displayName = ""
    @State private var username = ""
    @State private var loaded = false
    @State private var isSaving = false
    @State private var error: String?
    @State private var heardFrom: HeardFrom?
    /// Your picture, once one is saved. Until then the drawing you start with shows.
    @State private var pictureURL: String?
    @State private var starter: ProfilePicture?
    @State private var choosingPicture = false
    /// The club a waiting invite link is joining (the join sheet opens after this screen).
    @State private var invite: AuroraAPI.InvitePreview?
    @FocusState private var focus: Field?

    private enum Field { case name, username }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    Circle().fill(Theme.brandAurora).frame(width: 18, height: 18)
                    Text("Book Worms").font(Theme.display(20, upTo: .extraExtraExtraLarge))
                }
                .foregroundStyle(Theme.ink)
                .padding(.bottom, 12)

                Text("Set up your profile").font(Theme.display(34)).foregroundStyle(Theme.ink)
                Text("This is how your friends and clubs will see you, and how they find you.")
                    .foregroundStyle(Theme.inkMuted)
                // Came from an invite link: the club's join screen opens right after this.
                if let invite {
                    PendingInviteCard(preview: invite, detail: "Next you'll see the club and join.")
                }

                pictureRow

                VStack(alignment: .leading, spacing: 6) {
                    Text("Your name").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                    TextField("First and last name", text: $displayName)
                        .textContentType(.name)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .username }
                        .glassField()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Username").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                    HStack(spacing: 2) {
                        Text("@").foregroundStyle(Theme.inkFaint)
                        TextField("username", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)
                            .focused($focus, equals: .username)
                            .submitLabel(.done)
                            .onSubmit(save)
                    }
                    .glassField()
                    Text(WelcomeRules.usernameHint).font(.caption).foregroundStyle(Theme.inkFaint)
                }

                heardFromPicker

                if let error {
                    Text(error).font(.callout).foregroundStyle(Theme.danger)
                }

                Button(action: save) {
                    if isSaving { ProgressView().tint(Theme.primaryInk) } else { Text("Continue") }
                }
                .buttonStyle(.pillWide)
                .disabled(isSaving || !loaded)
                .padding(.top, 6)

                Button("Sign out") { Task { await auth.signOut() } }
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: .infinity)
            }
            .padding(24)
            .padding(.top, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .ambientBackground()
        .usageScreen("Welcome")
        .pendingInvitePreview(api: api, preview: $invite)
        .scrollDismissesKeyboard(.interactively)
        .task { await load() }
        .sheet(isPresented: $choosingPicture) {
            ProfilePictureSheet(api: api, name: displayName, url: pictureURL, starter: starter) { pictureURL = $0 }
        }
    }

    /// A new member starts with a drawing, already chosen for them: Continue keeps it, and
    /// "Change picture" opens the same sheet Settings has, which saves what they pick right away.
    private var pictureRow: some View {
        HStack(spacing: 16) {
            Group {
                if let starter, pictureURL == nil {
                    ProfilePictureView(picture: starter).pictureCircle()
                } else {
                    AvatarImage(url: pictureURL, name: displayName)
                }
            }
            .frame(width: 80, height: 80)
            VStack(alignment: .leading, spacing: 8) {
                Text("Your picture").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                Button("Change picture") {
                    focus = nil
                    choosingPicture = true
                }
                .buttonStyle(.pillSecondary)
                .disabled(isSaving || !loaded)
            }
        }
    }

    /// "How did you hear about Book Worms?": one tap, fine to skip. Tapping the chosen one
    /// again clears it.
    private var heardFromPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How did you hear about Book Worms?")
                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
            Text("Optional. It helps us find more readers like you.")
                .font(.caption).foregroundStyle(Theme.inkFaint)
            FlowLayout(spacing: 8) {
                ForEach(HeardFrom.allCases) { choice in
                    let picked = heardFrom == choice
                    Button {
                        heardFrom = picked ? nil : choice
                    } label: {
                        Text(choice.label)
                            .font(.subheadline)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .foregroundStyle(picked ? Theme.primaryInk : Theme.inkMuted)
                            .background(Capsule().fill(picked ? Theme.primary : Color.clear))
                            .overlay(Capsule().strokeBorder(picked ? Color.clear : Theme.fieldEdge))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
        }
        .padding(.top, 4)
    }

    private func load() async {
        starter = (try? await api.currentUserId()).map { ProfilePicture.starter(userId: $0.uuidString) } ?? sampleStarter
        if let me = try? await api.myProfile() {
            pictureURL = me.avatarUrl
            username = me.username
            // A name copied from the email address ("jane.doe92") isn't one; leave the box empty.
            displayName = WelcomeRules.looksLikeEmailName(me.displayName, email: email) ? "" : me.displayName
        }
        loaded = true
        focus = displayName.isEmpty ? .name : .username
    }

    private var email: String? {
        if case .signedIn(_, let email) = auth.state { return email }
        return nil
    }

    private func save() {
        guard !isSaving else { return }
        error = nil
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let handle = username.trimmingCharacters(in: .whitespaces).lowercased()
        if let problem = WelcomeRules.problem(name: name, username: handle) {
            error = problem
            return
        }
        isSaving = true
        Task {
            do {
                try await api.completeProfile(username: handle, displayName: name)
                // Whoever didn't pick a picture keeps the drawing this screen showed them. Both of
                // these are optional: a failed save never holds anyone up.
                if pictureURL == nil, let starter, let file = PictureFile.ready(starter) { _ = try? await api.setAvatar(file) }
                if let heardFrom { try? await api.saveHeardFrom(heardFrom) }
                onDone()
            } catch {
                self.error = error is AccountError ? error.localizedDescription : "Couldn't save your profile. Try again."
            }
            isSaving = false
        }
    }
}

/// The website's rules for names and usernames (src/domain/usernames.ts).
enum WelcomeRules {
    static let usernameHint = "3 to 24 lowercase letters, numbers or underscores."

    static func problem(name: String, username: String) -> String? {
        if name.isEmpty { return "Add a name." }
        if name.count > 60 { return "Keep your name under 60 characters." }
        if username.range(of: "^[a-z0-9_]{3,24}$", options: .regularExpression) == nil {
            return "Use 3 to 24 lowercase letters, numbers or underscores for your username."
        }
        return nil
    }

    /// New accounts get the part of the email before the @ as their name.
    static func looksLikeEmailName(_ name: String, email: String?) -> Bool {
        guard let local = email?.split(separator: "@").first else { return false }
        return name.caseInsensitiveCompare(String(local)) == .orderedSame
    }
}
