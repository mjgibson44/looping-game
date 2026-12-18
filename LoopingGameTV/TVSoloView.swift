import SwiftUI

/// A solo run on the TV: the phone's run screen (time bar, game, result cards) drawn at phone
/// proportions in the middle, with the mode and best score beside it.
struct TVSoloView: View {
    let host: TVHost

    var body: some View {
        if let session = host.solo {
            if session.phase == .over {
                TVSoloOverView(host: host, session: session)
            } else {
                running(session)
                    .tvBack {
                        // Back pauses; Back again while paused leaves for the modes.
                        if session.isPaused { host.show(host.soloMenu) } else { session.pause() }
                    }
                    .onMoveCommand { host.remoteCommand($0) }
                    .onTapGesture { host.remoteCommand(nil) }
                    .onPlayPauseCommand { if host.noGameControllers { host.startPressed() } }
            }
        }
    }

    private func running(_ session: RunSession) -> some View {
        HStack(spacing: 60) {
            VStack(alignment: .leading, spacing: 24) {
                Text(host.soloTitle)
                    .font(.system(size: 54, weight: .heavy, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Label("Best \(host.soloBest)", systemImage: "trophy.fill")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
                Label("Tier \(session.level.number)", systemImage: "chart.bar.fill")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
                Spacer()
                Label("Play/Pause pauses. Back twice to quit.", systemImage: "playpause.fill")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
            }
            .frame(width: 520, alignment: .leading)

            TVPhoneCanvas {
                TVRunScreen(session: session, panel: host.soloPanel)
            }

            Color.clear.frame(width: 520)
        }
        .padding(.vertical, 24)
    }
}

/// The game area of a run, as `RunView` draws it on the iPhone, without its pause button.
private struct TVRunScreen: View {
    let session: RunSession
    let panel: RemotePanel

    private var clockHidden: Bool {
        guard session.current.hidesClock else { return false }
        return switch session.phase {
        case .ready, .playing: true
        default: false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            RunHUD(
                timeRemaining: session.isSuddenDeath ? session.suddenDeathTimeLeft : session.timeRemaining,
                score: session.score,
                flash: session.flash,
                fullScale: session.isSuddenDeath ? session.suddenDeathLimit : session.config.maxBank,
                isSuddenDeath: session.isSuddenDeath,
                clockHidden: clockHidden,
                lives: session.usesLives ? session.lives : nil,
                maxLives: session.config.startingLives
            )
            ZStack {
                switch session.phase {
                case .ready, .playing:
                    let isReady = session.phase == .ready
                    session.current.makeView(session.context())
                        .id(session.round)
                        .environment(\.remotePanel, panel)
                        .environment(\.gameLoopPaused, isReady || session.isPaused)
                        .environment(\.gameSpeed, session.level.speed)
                        .allowsHitTesting(false)
                        // Keeps the focus engine off the game's own buttons: the remote reaches them through the panel.
                        .disabled(true)
                        .overlay {
                            if isReady { ReadyBadge(game: session.current) }
                        }
                case .result(let result, let delta):
                    ResultCard(result: result, delta: delta, summary: session.lastRound,
                               winsInARow: session.isSuddenDeath ? nil : session.winsInARow,
                               streakEvery: session.usesLives ? session.config.lifeBackEvery : session.config.streakBonusEvery,
                               isSuddenDeath: session.isSuddenDeath,
                               lives: session.usesLives ? session.lives : nil,
                               maxLives: session.config.startingLives)
                case .tierUp:
                    TierUpCard(level: session.level)
                case .over:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: session.phase)
            .overlay {
                if session.isPaused {
                    VStack(spacing: 20) {
                        Text("Paused")
                            .font(.system(size: 60, weight: .heavy, design: .rounded))
                        Label("Play/Pause to carry on", systemImage: "playpause.fill")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.mutedInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
                }
            }
        }
        .onChange(of: session.phase) { _, phase in
            switch phase {
            case .result(.success, _): Haptics.success()
            case .result(.failure, _): Haptics.failure()
            case .over: Haptics.failure(.gameOver)
            case .tierUp: Haptics.success(.tierUp)
            case .ready, .playing: break
            }
        }
    }
}

/// The end of a solo run: the score, the best, and go again.
private struct TVSoloOverView: View {
    let host: TVHost
    let session: RunSession

    var body: some View {
        VStack(spacing: 36) {
            BrandMark(animatesEntrance: true, thumbsDown: !session.isNewBest)
                .frame(width: 360, height: 210)
            Text(host.soloTitle)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
            Text("\(session.score)")
                .font(.system(size: 180, weight: .heavy, design: .rounded))
                .monospacedDigit()
            Text(session.isNewBest ? "New best!" : "Best \(host.soloBest)")
                .font(.system(size: 48, weight: .heavy, design: .rounded))
                .foregroundStyle(session.isNewBest ? Theme.highlight : Theme.mutedInk)
            HStack(spacing: 50) {
                TVMenuButton(symbol: "arrow.counterclockwise", title: "Play again", detail: "Or press Play/Pause") {
                    host.restartSolo()
                }
                TVMenuButton(symbol: "list.bullet", title: "Back", detail: "Pick another") {
                    host.show(host.soloMenu)
                }
            }
        }
        .onExitCommand { host.show(host.soloMenu) }
    }
}

/// Lays a phone-shaped screen out at a fixed size and scales it to fit the space, so the iPhone's
/// layouts work on the TV.
struct TVPhoneCanvas<Content: View>: View {
    static var size: CGSize { CGSize(width: 560, height: 1040) }
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / Self.size.width, proxy.size.height / Self.size.height)
            content
                .frame(width: Self.size.width, height: Self.size.height)
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
    }
}
