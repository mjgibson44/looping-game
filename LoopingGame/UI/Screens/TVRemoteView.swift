import SwiftUI
import UIKit

/// Play on the Apple TV with this phone as the remote. First pick the TV (it shows its code on
/// screen), then hold the phone sideways: the TV says which controls to draw for each game.
struct TVRemoteView: View {
    let onExit: () -> Void

    @State private var client = TVRemoteClient()
    @AppStorage("tvRemote.name") private var name = ""

    var body: some View {
        Group {
            switch client.state {
            case .connected(let player, let colorIndex):
                RemoteControllerView(client: client, player: player, color: PlayerColors.color(colorIndex)) {
                    client.leave()
                }
            default:
                picker
            }
        }
        .onAppear {
            client.startBrowsing()
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            client.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var picker: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Play on TV")
                    .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                Spacer()
                CloseButton(action: onExit)
            }
            Text("Open Two Thumbs Up on the Apple TV. This phone becomes your controller.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .frame(maxWidth: .infinity, alignment: .leading)

            TextField("Your name", text: $name)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
                .onChange(of: name) { _, value in
                    if value.count > 12 { name = String(value.prefix(12)) }
                }

            switch client.state {
            case .connecting(let code):
                status("Joining TV \(code)…", spinner: true)
            case .failed(let message):
                status(message, spinner: false)
            default:
                EmptyView()
            }

            if client.found.isEmpty {
                status("Looking for a TV on this Wi-Fi…", spinner: true)
            } else {
                ForEach(client.found) { tv in
                    MenuRow(symbol: "appletv.fill", title: "TV \(tv.code)") {
                        Haptics.tap()
                        client.join(tv, name: playerName)
                    } trailing: {
                        Text("Join")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            Spacer()
        }
        .padding(24)
    }

    private var playerName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Player" : trimmed
    }

    private func status(_ text: String, spinner: Bool) -> some View {
        HStack(spacing: 10) {
            if spinner { ProgressView() }
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            Spacer()
        }
    }
}

// MARK: - The controller

/// The controller, drawn for a phone held sideways (its top to the left). Touches are read raw from
/// UIKit, so both thumbs work at once and a press goes out the moment a thumb lands.
private struct RemoteControllerView: View {
    let client: TVRemoteClient
    let player: Int
    let color: Color
    let onLeave: () -> Void

    @State private var touches = ControllerTouches()

    var body: some View {
        GeometryReader { proxy in
            let portrait = proxy.size
            let landscape = CGSize(width: portrait.height, height: portrait.width)
            ZStack {
                RemoteFace(layout: client.layout, player: player, color: color, touches: touches)
                    .frame(width: landscape.width, height: landscape.height)
                    .rotationEffect(.degrees(90))
                    .position(x: portrait.width / 2, y: portrait.height / 2)
                ControllerTouchSurface(layout: client.layout, touches: touches, send: client.send, onLeave: onLeave)
            }
        }
        .ignoresSafeArea()
        .background(Theme.background.ignoresSafeArea())
        .persistentSystemOverlays(.hidden)
    }
}

/// What the thumbs are doing now, so the face can show it.
@Observable
private final class ControllerTouches {
    var pressedButtons: Set<Int> = []
    var sticks: [Double] = [0, 0]
    var steerOffset: Double = 0
    var startPressed = false
}

/// The controls, laid out for landscape.
private struct RemoteFace: View {
    let layout: RemoteLayout
    let player: Int
    let color: Color
    let touches: ControllerTouches

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 18, height: 18)
                Text("Player \(player + 1)")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                Spacer()
                if showsLeave {
                    Label("Leave", systemImage: "xmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.mutedInk)
                }
            }
            .frame(height: ControllerGeometry.headerHeight - 12)
            controls
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, ControllerGeometry.inset)
        .padding(.top, 12)
        .padding(.bottom, ControllerGeometry.inset)
    }

    private var showsLeave: Bool {
        switch layout {
        case .message, .start: true
        default: false
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch layout {
        case .message(let text):
            Text(text)
                .font(.system(.title, design: .rounded).weight(.heavy))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.mutedInk)
        case .start(let text):
            VStack(spacing: 16) {
                Text(text)
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .multilineTextAlignment(.center)
                    .frame(maxHeight: .infinity)
                pad(label: Label("Start", systemImage: "play.fill"), pressed: touches.startPressed)
                    .frame(height: 110)
            }
        case .buttons(let faces):
            HStack(spacing: ControllerGeometry.gap) {
                ForEach(Array(faces.enumerated()), id: \.offset) { index, face in
                    pad(label: label(face, large: faces.count == 1), pressed: touches.pressedButtons.contains(index))
                        .opacity(face.isEnabled ? 1 : 0.35)
                }
            }
        case .steer:
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(Theme.surfaceStrong)
                HStack {
                    Image(systemName: "chevron.left")
                    Spacer()
                    Text("Slide")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.system(.title, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.mutedInk)
                .padding(.horizontal, 40)
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 90, height: 90)
                    .offset(x: touches.steerOffset)
            }
        case .twinSliders:
            HStack(spacing: ControllerGeometry.gap) {
                slider(index: 0)
                slider(index: 1)
            }
        case .pointer:
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(Theme.surfaceStrong)
                VStack(spacing: 14) {
                    Image(systemName: "hand.draw.fill")
                        .font(.system(size: 54, weight: .bold))
                    Text("Swipe to move, tap to pick")
                        .font(.system(.title, design: .rounded).weight(.heavy))
                }
                .foregroundStyle(Theme.mutedInk)
            }
        }
    }

    private func label(_ face: RemoteButtonFace, large: Bool) -> some View {
        HStack(spacing: 10) {
            if let symbol = face.systemImage { Image(systemName: symbol) }
            if !face.title.isEmpty { Text(face.title) }
        }
        .font(.system(large ? .largeTitle : .title, design: .rounded).weight(.heavy))
    }

    private func pad(label: some View, pressed: Bool) -> some View {
        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
            .fill(Theme.accent)
            .opacity(pressed ? 0.75 : 1)
            .overlay(label.foregroundStyle(Theme.background))
            .scaleEffect(pressed ? 0.97 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: pressed)
    }

    private func slider(index: Int) -> some View {
        GeometryReader { proxy in
            let travel = proxy.size.height / 2 - 50
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(Theme.surfaceStrong)
                VStack {
                    Image(systemName: "chevron.up")
                    Spacer()
                    Image(systemName: "chevron.down")
                }
                .font(.title.weight(.heavy))
                .foregroundStyle(Theme.mutedInk)
                .padding(.vertical, 16)
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 84, height: 84)
                    .offset(y: -touches.sticks[index] * travel)
            }
        }
    }
}

/// Shared sizes, so the touch surface hits the same places the face draws.
private enum ControllerGeometry {
    static let headerHeight: CGFloat = 56
    static let inset: CGFloat = 20
    static let gap: CGFloat = 14
}

/// A full-screen UIKit view that reads every touch, turns it into landscape coordinates and sends it.
private struct ControllerTouchSurface: UIViewRepresentable {
    let layout: RemoteLayout
    let touches: ControllerTouches
    let send: (RemoteInput) -> Void
    let onLeave: () -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.layout = layout
        view.state = touches
        view.send = send
        view.onLeave = onLeave
    }

    final class TouchView: UIView {
        var layout = RemoteLayout.message("")
        var state: ControllerTouches?
        var send: (RemoteInput) -> Void = { _ in }
        var onLeave: () -> Void = {}

        private enum Role {
            case button(Int)
            case steer(lastX: CGFloat)
            case stick(index: Int, startY: CGFloat)
            /// The swipe pad: where the last step was taken, and whether the thumb has moved at all.
            case pointer(anchor: CGPoint, moved: Bool)
            case start
            case leave
            case none
        }

        private var roles: [ObjectIdentifier: Role] = [:]
        private let impact = UIImpactFeedbackGenerator(style: .medium)

        /// Landscape size and point: the phone is held with its top to the left.
        private var landscapeSize: CGSize { CGSize(width: bounds.height, height: bounds.width) }
        private func landscape(_ point: CGPoint) -> CGPoint { CGPoint(x: point.y, y: bounds.width - point.x) }

        /// The area under the header where the controls are.
        private var controlsRect: CGRect {
            let size = landscapeSize
            let inset = ControllerGeometry.inset
            return CGRect(x: inset, y: 12 + ControllerGeometry.headerHeight,
                          width: size.width - inset * 2, height: size.height - 12 - ControllerGeometry.headerHeight - inset)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                let point = landscape(touch.location(in: self))
                let role = role(at: point)
                roles[ObjectIdentifier(touch)] = role
                began(role)
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                let key = ObjectIdentifier(touch)
                let point = landscape(touch.location(in: self))
                switch roles[key] {
                case .steer(let lastX):
                    let width = max(controlsRect.width * 0.8, 1)
                    send(.steerBy(Double((point.x - lastX) / width)))
                    roles[key] = .steer(lastX: point.x)
                    state?.steerOffset = max(-controlsRect.width / 2 + 45,
                                             min(controlsRect.width / 2 - 45, point.x - controlsRect.midX))
                case .pointer(let anchor, let moved):
                    let dx = point.x - anchor.x, dy = point.y - anchor.y
                    let step: CGFloat = 70
                    if abs(dx) > step, abs(dx) >= abs(dy) {
                        send(.move(dx: dx > 0 ? 1 : -1, dy: 0))
                        impact.impactOccurred(intensity: 0.4)
                        roles[key] = .pointer(anchor: point, moved: true)
                    } else if abs(dy) > step {
                        send(.move(dx: 0, dy: dy > 0 ? 1 : -1))
                        impact.impactOccurred(intensity: 0.4)
                        roles[key] = .pointer(anchor: point, moved: true)
                    } else if !moved, hypot(dx, dy) > 20 {
                        roles[key] = .pointer(anchor: anchor, moved: true)
                    }
                case .stick(let index, let startY):
                    let value = max(-1, min(1, Double((startY - point.y) / (controlsRect.height * 0.4))))
                    send(.stick(index: index, value: value))
                    if state?.sticks.indices.contains(index) == true { state?.sticks[index] = value }
                default:
                    break
                }
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }

        private func finish(_ touches: Set<UITouch>) {
            for touch in touches {
                guard let role = roles.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
                switch role {
                case .button(let index):
                    send(.buttonUp(index))
                    state?.pressedButtons.remove(index)
                case .stick(let index, _):
                    send(.stick(index: index, value: 0))
                    if state?.sticks.indices.contains(index) == true { state?.sticks[index] = 0 }
                case .steer:
                    if !roles.values.contains(where: { if case .steer = $0 { true } else { false } }) {
                        state?.steerOffset = 0
                    }
                case .pointer(_, let moved):
                    if !moved {
                        send(.select)
                        impact.impactOccurred()
                    }
                case .start:
                    state?.startPressed = false
                case .leave, .none:
                    break
                }
            }
        }

        private func began(_ role: Role) {
            switch role {
            case .button(let index):
                send(.buttonDown(index))
                state?.pressedButtons.insert(index)
                impact.impactOccurred()
            case .start:
                send(.start)
                state?.startPressed = true
                impact.impactOccurred()
            case .leave:
                onLeave()
            case .steer, .stick:
                impact.impactOccurred(intensity: 0.5)
            case .pointer:
                break
            case .none:
                break
            }
        }

        private func role(at point: CGPoint) -> Role {
            let rect = controlsRect
            switch layout {
            case .message:
                return point.y < rect.minY && point.x > landscapeSize.width - 160 ? .leave : .none
            case .start:
                if point.y < rect.minY && point.x > landscapeSize.width - 160 { return .leave }
                return point.y > rect.maxY - 110 - 30 ? .start : .none
            case .buttons(let faces):
                guard !faces.isEmpty else { return .none }
                // The whole screen counts, so a thumb that lands a little high or wide still presses.
                let column = Int(point.x / (landscapeSize.width / CGFloat(faces.count)))
                let index = min(max(column, 0), faces.count - 1)
                return faces[index].isEnabled ? .button(index) : .none
            case .steer:
                return .steer(lastX: point.x)
            case .twinSliders:
                return .stick(index: point.x < landscapeSize.width / 2 ? 0 : 1, startY: point.y)
            case .pointer:
                return .pointer(anchor: point, moved: false)
            }
        }
    }
}
