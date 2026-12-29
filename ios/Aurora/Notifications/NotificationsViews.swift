import SwiftUI
import UserNotifications

/// One notification: a dot when unread, the title, a muted line and a short age. At least
/// 52pt tall.
struct NotificationRow: View {
    let notification: AppNotification
    let filterProfanity: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let text = notification.text(filterProfanity: filterProfanity)
        // At accessibility sizes the age moves under the text, so the title keeps the
        // full width instead of wrapping one word per line beside it.
        let stacked = typeSize.isAccessibilitySize
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(notification.unread ? Theme.accent : .clear)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(text.title)
                    .font(.subheadline.weight(notification.unread ? .semibold : .regular))
                    .foregroundStyle(notification.unread ? Theme.ink : Theme.inkMuted)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let body = text.body {
                    Text(body)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .lineLimit(1)
                }
                if stacked { age }
            }
            if !stacked {
                Spacer(minLength: 8)
                age.padding(.top, 2)
            }
        }
        .frame(minHeight: 52, alignment: .top)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel((notification.unread ? "New: " : "") + text.title + (text.body.map { ". \($0)" } ?? ""))
    }

    private var age: some View {
        Text(notification.age())
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.inkFaint)
    }
}

/// Home's "New for you": unread notifications, newest first. Hidden when nothing is new.
struct NewForYouCard: View {
    @Environment(NotificationsModel.self) private var model
    /// True while Home's cheers line (under the greeting) shows your cheers: the same cheers
    /// aren't listed a second time here. They stay in the bell's list, and reading them there
    /// (or the line's ✕) clears both, as before.
    var skipsCheers = false
    var open: (AppNotification) -> Void
    var seeAll: () -> Void

    var body: some View {
        let unread = NewForYou.items(model.unreadItems, skipsCheers: skipsCheers)
        if !unread.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeaderRow {
                    Text("New for you").font(Theme.display(22)).foregroundStyle(Theme.ink)
                } trailing: {
                    Button(unread.count > 5 ? "\(unread.count) new · see all" : "\(unread.count) new", action: seeAll)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        // Labels on the heading's line stop growing at the first accessibility size.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    Button("Clear all") { Motion.run { model.markAllRead() } }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.leading, 8)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                ForEach(unread.prefix(5)) { n in
                    SwipeToClearRow {
                        open(n)
                    } clear: {
                        Motion.run { model.markRead(n) }
                    } content: {
                        NotificationRow(notification: n, filterProfanity: model.filterProfanity)
                    }
                    .padding(.trailing, 28)
                    // A ✕ you can see, as on the website: the sideways swipe still works, but
                    // nothing on the row says so. VoiceOver has the row's "Mark read" action.
                    // Laid over the row's corner so it adds no height (short rows kept their
                    // spacing), with the mark at the edge, under "Clear all".
                    .overlay(alignment: .topTrailing) {
                        Button {
                            Motion.run { model.markRead(n) }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.inkFaint)
                                // Level with the row's first line.
                                .padding(.top, 5)
                                .frame(width: 44, height: 44, alignment: .topTrailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHidden(true)
                    }
                    // Fades where it is: a row swiped off to the right used to slide back left across
                    // the next row on its way out.
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .glassPanel()
        }
    }
}

enum NewForYou {
    /// What Home's New for you card lists: every unread notification, less cheers when the
    /// cheers line above already shows them.
    static func items(_ unread: [AppNotification], skipsCheers: Bool) -> [AppNotification] {
        skipsCheers ? unread.filter { $0.kind != "cheer" } : unread
    }
}

/// A row you can swipe sideways to mark read (New for you sits in a scroll view, not a List,
/// so it can't use `.swipeActions`). Past a third of the width, or a quick flick, it clears;
/// otherwise it springs back. VoiceOver gets a "Mark read" action instead.
///
/// Not a Button: a Button's tap still fires when a sideways drag ends inside it, so a swipe
/// would open the notification. A tap gesture fails once the finger moves, and is ignored
/// while the row is offset.
private struct SwipeToClearRow<Content: View>: View {
    var open: () -> Void
    var clear: () -> Void
    @ViewBuilder var content: Content
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320

    /// Far enough that letting go marks it read: the check darkens and the phone taps once.
    private var armed: Bool { abs(offset) > width / 3 }

    var body: some View {
        content
            .offset(x: offset)
            .opacity(1 - min(abs(offset) / max(width, 1), 1) * 0.6)
            .background(alignment: offset < 0 ? .trailing : .leading) {
                if offset != 0 {
                    Label("Mark read", systemImage: "checkmark")
                        .labelStyle(.iconOnly)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(armed ? Theme.ink : Theme.inkMuted)
                        .padding(.horizontal, 12)
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .modifier(SidewaysSwipe(changed: dragged, ended: ended))
            .contentShape(Rectangle())
            .onTapGesture { if offset == 0 { open() } }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, open)
            .accessibilityAction(named: "Mark read", clear)
    }

    private func dragged(_ dx: CGFloat) {
        let wasArmed = armed
        offset = dx
        if armed && !wasArmed { Haptics.tap() }
    }

    private func ended(_ dx: CGFloat, predicted: CGFloat) {
        let flick = abs(predicted) > width * 0.6
        if offset != 0 && (armed || flick) {
            // A quick flick never crossed the line, so it has not tapped yet.
            if !armed { Haptics.tap() }
            Motion.run { offset = offset < 0 ? -width : width }
            clear()
        } else {
            Motion.run { offset = 0 }
        }
    }
}

/// A sideways drag that leaves up-and-down drags to the scroll view. A SwiftUI DragGesture on
/// a row (even a simultaneous one) kept the page from scrolling when the drag started on a
/// row, which at accessibility text sizes is nearly the whole screen. From iOS 18 a UIKit pan
/// that refuses to begin unless the finger is moving sideways does it properly. Book rows use
/// it too (`bookSwipeActions`): once the pan begins, the row's own tap is called off.
struct SidewaysSwipe: ViewModifier {
    /// Only a swipe to the left: one to the right stays iOS's way back.
    var leftOnly = false
    var changed: (CGFloat) -> Void
    var ended: (CGFloat, _ predicted: CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(SidewaysPan(leftOnly: leftOnly, changed: changed, ended: ended))
        } else {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        changed(value.translation.width)
                    }
                    .onEnded { value in ended(value.translation.width, value.predictedEndTranslation.width) }
            )
        }
    }
}

@available(iOS 18.0, *)
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let leftOnly: Bool
    var changed: (CGFloat) -> Void
    var ended: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(leftOnly: leftOnly) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let dx = pan.translation(in: pan.view).x
        switch pan.state {
        // The pan only begins once the finger has moved a little. Counting from there, not
        // from where the finger first touched, keeps the row from jumping that distance.
        case .began: pan.setTranslation(.zero, in: pan.view)
        case .changed: changed(dx)
        case .ended, .cancelled, .failed:
            // About where a flick would carry the row (UIScrollView's deceleration, roughly).
            ended(dx, dx + pan.velocity(in: pan.view).x * 0.25)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private let leftOnly: Bool

        init(leftOnly: Bool) { self.leftOnly = leftOnly }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.5 && (!leftOnly || v.x < 0)
        }
    }
}

/// Asks in context, before the system prompt, which iOS shows only once. When and where: PushAsk.
struct PushAskCard: View {
    let place: PushAsk.Place
    /// Home, for someone with friends but no club yet.
    var friendsOnly = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var push = PushRegistration.shared

    init(place: PushAsk.Place, friendsOnly: Bool = false) {
        self.place = place
        self.friendsOnly = friendsOnly
    }

    private var title: String { friendsOnly ? "Know when a friend writes" : "Know when your club votes or posts" }

    private var detail: String {
        // What an alert is for, and no more than is so: a club's chat sends one until it's opened.
        (friendsOnly ? "Messages and friend requests." : "Votes, meetings, replies, and the first new message in the chat.")
            + " You can choose which in Settings."
    }

    var body: some View {
        if push.asks(at: place) {
            VStack(alignment: .leading, spacing: 10) {
                Label(title, systemImage: "bell.badge")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                // At the largest text sizes the two pills side by side squeeze into circles and cut the label.
                AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout())) {
                    // Short, so it's whole beside "Don't ask again" on the folded Duo.
                    Button("Turn on") { Task { await push.request() } }
                        .buttonStyle(PillButtonStyle(fullWidth: typeSize.isAccessibilitySize))
                        .accessibilityLabel("Turn on notifications")
                    // The second time is the last, and its way out says so.
                    Button(push.asksForTheLastTime ? "Don't ask again" : "Not now") { Motion.run { push.notNow() } }
                        .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: typeSize.isAccessibilitySize))
                }
            }
            // Full width with the usual padding, like New for you right under it; it used to
            // hug its text, so on a wide screen it was narrower than the card below.
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
            .onceOnScreen { push.seen(at: place) }
        }
    }
}

/// The same question in a conversation with a friend, as one slim line at its top. It takes room of
/// its own there: the messages start under it, and the box you write in is at the other end.
struct PushAskBanner: View {
    let name: String
    @Environment(\.dynamicTypeSize) private var typeSize
    private var push = PushRegistration.shared

    init(name: String) { self.name = name }

    var body: some View {
        if push.asks(at: .chat) {
            // The words over the button at the largest text sizes, where one line has no room for both.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 10) {
                layout {
                    Label("Know when \(Words.firstName(name)) writes", systemImage: "bell.badge")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Turn on") { Task { await push.request() } }
                        .buttonStyle(.smallPill)
                        .accessibilityLabel("Turn on notifications")
                }
                CardCloseButton(label: push.asksForTheLastTime ? "Don't ask again" : "Not now") { Motion.run { push.notNow() } }
            }
            .padding(.vertical, 8)
            .onAppear { push.seen(at: .chat) }
        }
    }
}

private extension View {
    /// Runs when half of this is in view, not when the page it's far down on is built, so a card
    /// nobody scrolled to isn't counted as one they left alone. iOS 17 can't tell the two apart.
    @ViewBuilder func onceOnScreen(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *) {
            onScrollVisibilityChange(threshold: 0.5) { if $0 { action() } }
        } else {
            onAppear(perform: action)
        }
    }
}

/// The bell with the unread count: in Home's brand bar, and in Library's and Social's toolbars.
struct NotificationBell: View {
    @Environment(NotificationsModel.self) private var model
    /// In a navigation bar the system sizes the button (and adds the glass on iOS 26), so
    /// the icon goes in bare there, like the toolbar buttons beside it.
    var inToolbar = false
    var action: () -> Void
    @Environment(\.iconMetrics) private var metrics

    var body: some View {
        if inToolbar {
            // A system-styled button, like the gear beside it: with `.plain` the bar treats
            // it as a custom view, and on the folded Duo it stayed up by the title instead of
            // moving into the side column with the other buttons.
            Button(action: action) { icon }
                .accessibilityLabel(label)
        } else {
            Button(action: action) { icon }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
        }
    }

    private var label: String {
        model.badges.unread > 0 ? "Notifications, \(model.badges.unread) unread" : "Notifications"
    }

    @ViewBuilder private var icon: some View {
        let image = Image(systemName: model.badges.unread > 0 ? "bell.badge" : "bell")
            .symbolRenderingMode(.palette)
            .foregroundStyle(Theme.accent, Theme.ink)
        if inToolbar {
            image.toolbarGlyph()
        } else {
            image
                .font(.system(size: metrics.inPageGlyph, weight: .medium))
                .frame(width: metrics.inPageTarget, height: metrics.inPageTarget)
                .contentShape(Rectangle())
        }
    }
}

/// Every notification, newest first.
struct NotificationsView: View {
    @Environment(NotificationsModel.self) private var model
    var open: (AppNotification) -> Void

    var body: some View {
        let unread = model.items.filter(\.unread)
        let earlier = model.items.filter { !$0.unread }
        List {
            if model.loaded && model.items.isEmpty {
                ContentUnavailableView(
                    "Nothing yet",
                    systemImage: "bell",
                    description: Text("Replies, club posts you can read without spoilers, meetings, votes and friend requests show up here.").foregroundStyle(Theme.secondaryText)
                )
                .listRowBackground(Color.clear)
            }
            if !unread.isEmpty {
                Section("New") { rows(unread) }
            }
            if !earlier.isEmpty {
                Section("Earlier") { rows(earlier) }
            }
        }
        .scrollContentBackground(.hidden)
        // A pushed page: on iPad the rows ran the whole 13-inch width, unlike every other
        // page's centered column. The background still fills the window.
        .readableColumn()
        .ambientBackground()
        .navigationTitle("Notifications")
        .usageScreen("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !unread.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Mark all read") { model.markAllRead() }
                }
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
    }

    private func rows(_ items: [AppNotification]) -> some View {
        ForEach(items) { n in
            Button { open(n) } label: { NotificationRow(notification: n, filterProfanity: model.filterProfanity) }
                .buttonStyle(.plain)
                .listRowBackground(Theme.surface.onCard())
                .swipeActions {
                    if n.unread {
                        Button("Read") { model.markRead(n) }.tint(Theme.accent)
                    }
                }
        }
    }
}

/// Settings → Notifications: the system permission, then push/email per group.
struct NotificationSettingsSection: View {
    let api: AuroraAPI
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var prefs = NotifyPrefs()
    @State private var loaded = false
    @State private var error: String?
    private var push = PushRegistration.shared

    init(api: AuroraAPI) {
        self.api = api
    }

    var body: some View {
        Section {
            switch push.status {
            case .notDetermined:
                AccentButton("Turn on notifications") { Task { await push.request() } }
            case .denied:
                AccentButton("Allow notifications in iOS Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }
            default:
                EmptyView()
            }
            ForEach(NotifyPrefs.categories, id: \.key) { category in
                VStack(alignment: .leading, spacing: 6) {
                    Text(category.label).foregroundStyle(Theme.ink)
                    Text(category.hint).font(.footnote).foregroundStyle(Theme.inkMuted)
                    // Under each other at the largest text sizes, where the two don't fit side by side.
                    let stacks = typeSize.isAccessibilitySize
                    let row = stacks ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 20))
                    row {
                        Toggle("Push", isOn: binding(category.key, \.push)).fixedSize(horizontal: !stacks, vertical: true)
                        if NotifyPrefs.canEmail(category.key) {
                            Toggle("Email", isOn: binding(category.key, \.email)).fixedSize(horizontal: !stacks, vertical: true)
                        }
                    }
                    .font(.subheadline)
                    .disabled(!loaded)
                    // The switches are taller than the text: without this they touch the caption.
                    .padding(.top, 4)
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Notifications")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Everything shows in the app (New for you on Home, and the bell). Push needs notifications allowed for Book Worms. Club posts never include anything past where you are.")
                if let error { Text(error).foregroundStyle(Theme.danger) }
            }
        }
        .task {
            await push.refreshStatus()
            if let stored = try? await api.notifyPrefs() { prefs = stored }
            loaded = true
        }
    }

    private func binding(_ key: String, _ channel: WritableKeyPath<NotifyPrefs.Channels, Bool>) -> Binding<Bool> {
        Binding {
            prefs.values[key]?[keyPath: channel] ?? false
        } set: { on in
            prefs.values[key]?[keyPath: channel] = on
            let snapshot = prefs
            Task {
                do {
                    try await api.saveNotifyPrefs(snapshot)
                    error = nil
                } catch {
                    self.error = "Couldn't save that. Try again."
                }
            }
        }
    }
}
