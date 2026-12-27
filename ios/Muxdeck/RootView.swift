import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if model.signedIn { Shell() } else { SignInView() }
        }
    }
}

struct SignInView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 28) {
            Wordmark()
            Button(action: model.startSignIn) {
                Text("sign in with muxdeck cloud")
                    .font(Theme.mono(15, .semibold))
                    .foregroundStyle(Theme.bg)
                    .frame(maxWidth: 420)
                    .padding(.vertical, 14)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 8))
            }
            Text("Your terminals, from the machines you have claimed.")
                .font(Theme.mono(12))
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}

/// One set of parts, two arrangements. Narrow (a phone, a folded phone's
/// outside screen): the machine list and the deck take turns. Wide (an
/// unfolded phone, an iPad): the list docks beside the deck and can be put
/// away. The deck keeps its place in the view tree in both, so folding or
/// unfolding does not reload the terminal.
struct Shell: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var listOpen = true

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 700
            let showList = model.selected == nil || (wide && listOpen)
            HStack(spacing: 0) {
                if showList {
                    MachineList(docked: wide)
                        .frame(width: wide ? 300 : geo.size.width)
                    if wide { Theme.border.frame(width: 1).ignoresSafeArea() }
                }
                if let m = model.selected {
                    DeckPane(machine: m, token: model.token, icon: wide ? "sidebar.left" : "chevron.left") {
                        if wide { withAnimation(.easeOut(duration: 0.18)) { listOpen.toggle() } } else { model.selected = nil }
                    }
                    .id(m.id)
                } else if wide {
                    Text("pick a machine")
                        .font(Theme.mono(13))
                        .foregroundStyle(Theme.dim)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task { await model.refresh() }
        .onChange(of: scenePhase) { _, phase in
            // A machine claimed while the app was in the background shows up on return.
            if phase == .active { Task { await model.refresh() } }
        }
    }
}

struct MachineList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let docked: Bool
    @State private var confirmSignOut = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Wordmark(size: docked ? 17 : 22)
                        .frame(maxWidth: .infinity, alignment: docked ? .leading : .center)
                        .padding(.top, docked ? 14 : 48)
                        .padding(.bottom, docked ? 8 : 24)
                    ForEach(model.machines) { m in
                        Button { model.selected = m } label: { row(m) }
                            .buttonStyle(.plain)
                    }
                    if model.machines.isEmpty {
                        Text(model.loading ? "loading…" : "No machines claimed yet. Run muxdeck on a computer and claim it from your account page.")
                            .font(Theme.mono(12))
                            .foregroundStyle(Theme.dim)
                    }
                    if let p = model.problem {
                        Text(p).font(Theme.mono(12)).foregroundStyle(Theme.danger)
                    }
                }
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, docked ? 14 : 24)
            }
            .refreshable { await model.refresh() }
            footer
        }
        .background(Theme.bg)
    }

    private func row(_ m: Machine) -> some View {
        let on = model.selected?.id == m.id
        return VStack(alignment: .leading, spacing: 4) {
            Text(m.title).font(Theme.mono(15, .semibold)).foregroundStyle(Theme.fg)
            Text([m.host, m.seen].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Theme.mono(11))
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(on ? Theme.hover : Theme.panel, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? Theme.accent : Theme.border))
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Text(model.username).foregroundStyle(Theme.fg).lineLimit(1)
            Spacer(minLength: 0)
            Button("account") { openURL(Cloud.base) }
            Button("sign out") { confirmSignOut = true }
        }
        .font(Theme.mono(12))
        .foregroundStyle(Theme.dim)
        .padding(.horizontal, docked ? 14 : 24)
        .padding(.vertical, 12)
        .frame(maxWidth: docked ? .infinity : 508)
        .confirmationDialog("Sign out of muxdeck cloud on this device?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await model.signOut() } }
        }
    }
}

struct DeckPane: View {
    let machine: Machine
    let token: String?
    let icon: String
    let action: () -> Void
    @State private var failure: String?
    @State private var attempt = 0

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if let url = machine.url {
                DeckView(url: url, token: token, attempt: attempt, failure: $failure)
                    .ignoresSafeArea(.container)
                    .opacity(failure == nil ? 1 : 0)
            }
            if let failure {
                VStack(spacing: 16) {
                    Text(machine.title).font(Theme.mono(17, .semibold)).foregroundStyle(Theme.fg)
                    Text(failure).font(Theme.mono(12)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
                    Button("try again") {
                        self.failure = nil
                        attempt += 1
                    }
                    .font(Theme.mono(14, .semibold))
                    .foregroundStyle(Theme.accent)
                }
                .padding(32)
            }
            FloatingButton(icon: icon, action: action)
        }
    }
}

/// The one piece of app chrome over the deck: back to the machine list
/// (narrow) or show/hide it (wide). It can be dragged out of the way and
/// stays where it was put.
struct FloatingButton: View {
    let icon: String
    let action: () -> Void
    @AppStorage("floatX") private var x = 0.0
    @AppStorage("floatY") private var y = 0.0
    @GestureState private var drag = CGSize.zero

    var body: some View {
        GeometryReader { geo in
            let maxX = max(0, geo.size.width - 36 - 24)
            let maxY = max(0, geo.size.height - 36 - 24)
            // Offsets are from the bottom trailing corner; clamped so a spot chosen
            // on a large screen is still on screen on a small one.
            let dx = min(0, max(-maxX, x + drag.width))
            let dy = min(0, max(-maxY, y + drag.height))
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.fg)
                .frame(width: 36, height: 36)
                .background(Theme.panel.opacity(0.9), in: Circle())
                .overlay(Circle().stroke(Theme.border))
                .opacity(0.85)
                .contentShape(Circle().inset(by: -6))
                .offset(x: dx, y: dy)
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .updating($drag) { v, s, _ in s = v.translation }
                        .onEnded { v in
                            x = min(0, max(-maxX, x + v.translation.width))
                            y = min(0, max(-maxY, y + v.translation.height))
                        }
                )
                .onTapGesture(perform: action)
                .accessibilityLabel(icon == "chevron.left" ? "Machines" : "Show or hide machines")
                .accessibilityAddTraits(.isButton)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(12)
        }
    }
}
