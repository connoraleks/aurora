import PhotosUI
import SwiftUI

/// The one place to choose your picture: a photo, a ready-made drawing in a color, or your
/// bookplate. Opened from Settings, the Make it yours walkthrough and signing up. Matches the website's
/// PicturePicker (src/components/picture-picker.tsx).
struct ProfilePictureSheet: View {
    let api: AuroraAPI
    let name: String
    /// Your picture now, or nil for none.
    let url: String?
    /// The drawing a new member is about to start with (signing up): the sheet opens on it.
    var starter: ProfilePicture?
    /// Called with the new picture's address once it is saved.
    let onSaved: (String?) -> Void

    /// What Save would make your picture; `asIs` until you choose something.
    private enum Choice: Equatable {
        case asIs
        case photo(UIImage, jpeg: Data)
        case bookplate
        case ready(ProfilePicture.Drawing)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var choice: Choice
    @State private var tint: ProfilePicture.Tint
    /// Your bookplate, once it has loaded; the button waits for it.
    @State private var plate: Bookplate?
    @State private var photoItem: PhotosPickerItem?
    @State private var isReadingPhoto = false
    @State private var isSaving = false
    @State private var error: String?
    @State private var width: CGFloat = 0

    /// `first`: the drawing somebody just tapped to get here (Make it yours), picked already for
    /// them to save.
    init(api: AuroraAPI, name: String, url: String?, starter: ProfilePicture? = nil, first: ProfilePicture? = nil, plate: Bookplate? = nil, onSaved: @escaping (String?) -> Void) {
        self.api = api
        self.name = name
        self.url = url
        self.starter = starter
        self.onSaved = onSaved
        let opened = Self.opened(url: url, starter: starter)
        _choice = State(initialValue: (first ?? opened).map { Choice.ready($0.drawing) } ?? Choice.asIs)
        _tint = State(initialValue: (first ?? opened)?.tint ?? .plum)
        _plate = State(initialValue: plate)
    }

    /// The ready-made picture the sheet opens on, if yours is one.
    private static func opened(url: String?, starter: ProfilePicture?) -> ProfilePicture? {
        switch ProfilePicture.kind(of: url) {
        case .ready(let picture): picture
        case .none: starter
        case .photo, .bookplate: nil
        }
    }

    private var changed: Bool {
        switch choice {
        case .asIs: false
        case .photo: true
        case .bookplate: ProfilePicture.kind(of: url) != .bookplate
        case .ready(let drawing): ProfilePicture(drawing: drawing, tint: tint) != Self.opened(url: url, starter: starter)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    top
                    if let error { Text(error).font(.callout).foregroundStyle(Theme.danger) }
                    colors
                    pictures
                }
                .padding(20)
                .readableColumn(560)
            }
            .ambientBackground()
            .navigationTitle("Profile picture")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton(isSaving ? "Saving…" : "Save", action: save)
                        .disabled(!changed || isSaving || isReadingPhoto)
                }
            }
        }
        .sheetClose("Cancel", disabled: isSaving)
        .interactiveDismissDisabled(isSaving)
        .presentationDetents([.large])
        .task { await load() }
        .onChange(of: photoItem) { _, item in if let item { read(item) } }
    }

    // MARK: Pieces

    private var top: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        return layout {
            preview.frame(width: 104, height: 104)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ways }
                VStack(alignment: .leading, spacing: 8) { ways }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        switch choice {
        case .ready(let drawing):
            ProfilePictureView(picture: ProfilePicture(drawing: drawing, tint: tint)).pictureCircle()
        case .photo(let photo, _):
            Image(uiImage: photo).resizable().scaledToFill().pictureCircle().accessibilityLabel("Your photo")
        case .bookplate where plate != nil:
            BookplatePictureView(plate: plate!).pictureCircle()
        case .bookplate, .asIs:
            AvatarImage(url: url, name: name).accessibilityElement().accessibilityLabel("Your picture now")
        }
    }

    /// Small enough that the longer button fits beside the picture on the folded Duo. At the
    /// pill's own size it shrank there, and the two buttons' words came out different sizes.
    private static let wayFont = Font.subheadline.weight(.semibold)

    @ViewBuilder private var ways: some View {
        PhotosPicker(selection: $photoItem, matching: .images) {
            Label(isReadingPhoto ? "Opening…" : "Upload a photo", systemImage: "camera")
                .font(Self.wayFont)
                .frame(minHeight: 22) // as tall as the bookplate beside it
        }
        .buttonStyle(.pillSecondary)
        .disabled(isSaving || isReadingPhoto)
        if let plate {
            Button { choice = .bookplate } label: {
                HStack(spacing: 8) {
                    BookplateView(plate: plate, decorative: true).frame(width: 22, height: 22)
                    Text("Use my bookplate")
                }
                .font(Self.wayFont)
            }
            .buttonStyle(.pillSecondary)
            .overlay { if choice == .bookplate { Capsule().strokeBorder(Theme.ink, lineWidth: 2) } }
            .accessibilityAddTraits(choice == .bookplate ? .isSelected : [])
            .disabled(isSaving)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
    }

    private var colors: some View {
        VStack(alignment: .leading, spacing: 4) {
            heading("Color")
            HStack(spacing: 0) {
                ForEach(ProfilePicture.Tint.allCases) { option in
                    Button { tint = option } label: {
                        Circle()
                            .fill(Color(UIColor(hex: option.backHex)))
                            .overlay(Circle().strokeBorder(Theme.line))
                            .frame(width: 28, height: 28)
                            .modifier(PickedRing(picked: tint == option))
                            // The dot sits 8 in from its tap area's start however wide that is,
                            // so the row lines up with the words above it.
                            .padding(.leading, 8)
                            .frame(maxWidth: 54, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(tint == option ? .isSelected : [])
                }
            }
            .padding(.horizontal, -8)
            .disabled(isSaving)
        }
    }

    private var pictures: some View {
        // Twelve pictures in even rows: four across on a phone, six where there's room.
        let columns = width >= 480 ? 6 : 4
        return VStack(alignment: .leading, spacing: 12) {
            heading("Pictures")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns), spacing: 14) {
                ForEach(ProfilePicture.Drawing.allCases) { drawing in
                    let picked = choice == .ready(drawing)
                    Button { choice = .ready(drawing) } label: {
                        ProfilePictureView(picture: ProfilePicture(drawing: drawing, tint: tint), decorative: true)
                            .pictureCircle()
                            .modifier(PickedRing(picked: picked))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(drawing.label)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            .disabled(isSaving)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
    }

    /// The ring round what's picked, a little way out from it.
    private struct PickedRing: ViewModifier {
        let picked: Bool
        func body(content: Content) -> some View {
            content.overlay { if picked { Circle().stroke(Theme.ink, lineWidth: 2.5).padding(-4.5) } }
        }
    }

    // MARK: Work

    private func load() async {
        let shown = tint
        guard let me = try? await api.currentUserId() else { return }
        // Nothing picked yet: the color your own starter would have, not the same one for all.
        if choice == .asIs, tint == shown { tint = ProfilePicture.starter(userId: me.uuidString).tint }
        guard plate == nil, let mine = try? await api.bookplate(userId: me) else { return }
        plate = mine
        if choice == .asIs, ProfilePicture.kind(of: url) == .bookplate { choice = .bookplate }
    }

    private func read(_ item: PhotosPickerItem) {
        isReadingPhoto = true
        error = nil
        Task {
            defer { isReadingPhoto = false; photoItem = nil }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let jpeg = AvatarImage.squareJPEG(from: data), let photo = UIImage(data: jpeg)
            else {
                error = "Couldn't open that photo. Try another one."
                return
            }
            choice = .photo(photo, jpeg: jpeg)
        }
    }

    private func save() {
        guard changed, !isSaving else { return }
        let file: PictureFile? = switch choice {
        case .asIs: nil
        case .photo(_, let jpeg): PictureFile.photo(jpeg: jpeg)
        case .bookplate: plate.flatMap { PictureFile.bookplate($0) }
        case .ready(let drawing): PictureFile.ready(ProfilePicture(drawing: drawing, tint: tint))
        }
        guard let file else {
            error = "Couldn't save your picture. Try again."
            return
        }
        isSaving = true
        error = nil
        Task {
            do {
                let saved = try await api.setAvatar(file)
                Haptics.success()
                onSaved(saved)
                dismiss()
            } catch {
                self.error = "Couldn't save your picture. \(ErrorText.reason(error))"
            }
            isSaving = false
        }
    }
}
