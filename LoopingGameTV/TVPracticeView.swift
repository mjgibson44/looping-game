import SwiftUI

/// Practice: every game a remote can play, each with its High score best.
struct TVPracticeMenuView: View {
    let host: TVHost

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Practice")
                .font(.system(size: 70, weight: .heavy, design: .rounded))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(380), spacing: 36), count: 4), spacing: 36) {
                    ForEach(TVHost.pool, id: \.self) { game in
                        Button { host.pickPractice(game) } label: {
                            HStack(spacing: 20) {
                                Image(systemName: game.symbol)
                                    .font(.system(size: 40, weight: .bold))
                                    .frame(width: 56)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(MiniGameRegistry.descriptor(for: game).title)
                                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                    Text("Best \(PracticeBestStore.best(for: game))")
                                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                                        .opacity(0.75)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 26)
                            .frame(width: 380, height: 120)
                        }
                        .buttonStyle(TVCardButtonStyle())
                    }
                }
                .padding(40)
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 60)
        .padding(.top, 40)
        .onExitCommand { host.show(.home) }
    }
}

/// One game picked: its High score, or the game on its own at a tier.
struct TVPracticePickView: View {
    let host: TVHost

    private var descriptor: MiniGameDescriptor { MiniGameRegistry.descriptor(for: host.practiceGame) }

    var body: some View {
        VStack(spacing: 46) {
            HStack(spacing: 30) {
                Image(systemName: host.practiceGame.symbol)
                    .font(.system(size: 80, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text(descriptor.title)
                    .font(.system(size: 90, weight: .heavy, design: .rounded))
            }
            TVMenuButton(symbol: "trophy.fill", title: "High score",
                         detail: "Best \(PracticeBestStore.best(for: host.practiceGame)) · a tier harder every 3 wins", width: 900) {
                host.startHighScore(host.practiceGame)
            }
            VStack(spacing: 20) {
                Text("Or play it on its own at a tier")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
                HStack(spacing: 22) {
                    ForEach(1...RunLevel.top, id: \.self) { level in
                        Button { host.startPractice(level: level) } label: {
                            Text("\(level)")
                                .font(.system(size: 40, weight: .heavy, design: .rounded))
                                .frame(width: 96, height: 96)
                        }
                        .buttonStyle(TVCardButtonStyle())
                    }
                }
                Text("Past tier 6 the game runs faster.")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .onExitCommand { host.show(.practiceMenu) }
    }
}

/// One game on its own, as many times as you like.
struct TVPracticeOneView: View {
    let host: TVHost

    private var descriptor: MiniGameDescriptor { MiniGameRegistry.descriptor(for: host.practiceGame) }

    var body: some View {
        HStack(spacing: 60) {
            VStack(alignment: .leading, spacing: 24) {
                Text(descriptor.title)
                    .font(.system(size: 54, weight: .heavy, design: .rounded))
                Label("Tier \(host.practiceLevel)", systemImage: "chart.bar.fill")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
                Spacer()
                VStack(alignment: .leading, spacing: 14) {
                    Label("Play/Pause starts again", systemImage: "playpause.fill")
                    Label("After a game: click to go again, up or down for a harder or easier tier",
                          systemImage: "arrow.up.arrow.down")
                    Label("Back for the games", systemImage: "chevron.backward")
                }
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 520, alignment: .leading)

            TVPhoneCanvas {
                ZStack {
                    if let result = host.practiceResult {
                        let level = RunLevel(host.practiceLevel)
                        ResultCard(result: result,
                                   delta: result == .success ? level.reward(descriptor.reward) : -level.failurePenalty,
                                   summary: .init())
                    } else {
                        descriptor.makeView(host.practiceContext)
                            .id(host.practiceAttempt)
                            .environment(\.remotePanel, host.soloPanel)
                            .environment(\.gameSpeed, RunLevel(host.practiceLevel).speed)
                            .allowsHitTesting(false)
                            // Keeps the focus engine off the game's own buttons: the remote reaches them through the panel.
                            .disabled(true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Color.clear.frame(width: 520)
        }
        .padding(.vertical, 24)
        .tvBack { host.show(.practicePick) }
        .onMoveCommand { direction in
            if host.practiceResult != nil {
                if direction == .up { host.practiceStep(1) }
                if direction == .down { host.practiceStep(-1) }
            } else {
                host.remoteCommand(direction)
            }
        }
        .onTapGesture {
            if host.practiceResult != nil {
                if host.noGameControllers { host.practiceAgain() }
            } else {
                host.remoteCommand(nil)
            }
        }
        .onPlayPauseCommand { if host.noGameControllers { host.practiceAgain() } }
    }
}
