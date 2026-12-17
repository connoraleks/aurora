import SwiftUI

/// "Bookplate" in Customize your page: make, change or remove your bookplate. `plate` is nil
/// while you have none. The website's section has the same choices in the same order
/// (src/app/(app)/profile/customize/bookplate-editor.tsx).
struct BookplateEditorSection: View {
    @Binding var plate: Bookplate?
    /// Your name, for the initials a new bookplate starts with.
    let name: String

    private static let hint = "A little emblem of your own. It takes your photo's place when you have none, sits beside it when you do, signs your guestbook notes and stamps the pictures you share."

    var body: some View {
        Section {
            if let value = plate {
                editor(value)
            } else {
                start
            }
        } header: {
            Text("Bookplate")
        } footer: {
            Text(Self.hint)
        }
    }

    /// The initials your name suggests.
    private var suggested: String { BookplateRules.initialsFromName(name) }

    /// A new bookplate: the open book in a round oxblood frame, with your initials.
    private var sample: Bookplate {
        var plate = Bookplate.sample
        plate.initials = suggested
        return plate
    }

    private var start: some View {
        HStack(spacing: 8) {
            Group {
                BookplateView(plate: sample, decorative: true)
                BookplateView(plate: Bookplate(frame: .seal, ink: .forest, motif: .worm, initials: sample.initials), decorative: true)
                BookplateView(plate: Bookplate(frame: .plate, ink: .navy, motif: .moon, initials: sample.initials), decorative: true)
            }
            .frame(width: 48, height: 48)
            .opacity(0.7)
            Spacer(minLength: 8)
            Button("Make a bookplate") { plate = sample }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
        }
    }

    @ViewBuilder
    private func editor(_ value: Bookplate) -> some View {
        HStack(alignment: .center, spacing: 16) {
            BookplateView(plate: value).frame(width: 112, height: 112)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    BookplateView(plate: value, decorative: true).frame(width: 56, height: 56)
                    BookplateView(plate: value, decorative: true).frame(width: 36, height: 36)
                    BookplateView(plate: value, decorative: true).frame(width: 24, height: 24)
                }
                Text("How it prints at each size. Small ones show the drawing alone.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .padding(.vertical, 4)
        if let problem = BookplateRules.problem(value) {
            Text(problem).font(.footnote).foregroundStyle(Theme.danger)
        }

        choices("Shape") {
            HStack(spacing: 8) {
                ForEach(Bookplate.Frame.allCases) { frame in
                    pick(frame.label, selected: value.frame == frame) { plate?.frame = frame } label: {
                        VStack(spacing: 4) {
                            BookplateView(plate: Bookplate(frame: frame, ink: value.ink, motif: value.motif, initials: value.initials), decorative: true)
                                .frame(width: 44, height: 44)
                            Text(frame.label).font(.caption).foregroundStyle(value.frame == frame ? Theme.ink : Theme.inkMuted)
                        }
                        .padding(.horizontal, 6)
                    }
                }
            }
        }

        choices("Ink") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 8)], spacing: 8) {
                ForEach(Bookplate.Ink.allCases) { ink in
                    pick(ink.label, selected: value.ink == ink) { plate?.ink = ink } label: {
                        // A dab of ink on the plate's paper, so the dark inks show on a dark page.
                        Circle()
                            .fill(Color(UIColor(hex: ink.hex)))
                            .frame(width: 26, height: 26)
                            .overlay(Circle().stroke(Color(UIColor(hex: Bookplate.paperHex)), lineWidth: 3))
                    }
                }
            }
        }

        choices("Drawing") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 8)], spacing: 8) {
                ForEach(Bookplate.Motif.allCases) { motif in
                    pick(motif.label, selected: value.motif == motif) { plate?.motif = motif } label: {
                        BookplateView(plate: Bookplate(frame: .round, ink: value.ink, motif: motif, initials: ""), decorative: true)
                            .frame(width: 32, height: 32)
                    }
                }
                pick("None, initials only", selected: value.motif == nil) { plate?.motif = nil } label: {
                    Text("None").font(.caption).foregroundStyle(Theme.inkMuted)
                }
            }
        }

        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("Initials") {
                TextField(suggested.isEmpty ? "AB" : suggested, text: initials)
                    .font(Theme.displayFixed(17))
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onChange(of: value.initials) { _, typed in
                        // Capitals and digits only, three at most: anything else typed is dropped.
                        let clean = BookplateRules.cleanInitials(typed)
                        if clean != typed { plate?.initials = clean }
                    }
            }
            Text("Up to \(BookplateRules.initialsMax) letters or numbers. Leave it empty for the drawing alone.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
        }

        Button("Remove bookplate", role: .destructive) { plate = nil }
    }

    private var initials: Binding<String> {
        Binding { plate?.initials ?? "" } set: { plate?.initials = $0 }
    }

    /// A titled group of choices in one row of the form.
    private func choices<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
            content()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    /// One choice: at least 44 points each way, outlined, with a heavier outline when picked.
    private func pick<Content: View>(_ label: String, selected: Bool, action: @escaping () -> Void, @ViewBuilder label content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.ink : Theme.line, lineWidth: selected ? 2 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
