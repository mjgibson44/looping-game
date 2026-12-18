import SwiftUI

// The cards a run shows between games, shared by the iPhone's run screen and the Apple TV's.

/// Shown over the game during its Ready beat: which game is up.
struct ReadyBadge: View {
    let game: MiniGameDescriptor

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: game.id.symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.background)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Theme.ink))
            VStack(alignment: .leading, spacing: 0) {
                Text(game.title)
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                Text("Ready…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 20)
        .padding(.vertical, 8)
        .background(Capsule().fill(Theme.surface))
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }
}

/// Shown for a couple of seconds when the streak reaches a new tier, or past tier 6 a new level.
struct TierUpCard: View {
    let level: RunLevel

    var body: some View {
        VStack(spacing: 6) {
            Text("Tier \(level.number)")
                .font(.system(size: 76, weight: .heavy, design: .rounded))
            Text(level.over > 0 ? "Getting faster" : "Getting harder")
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.mutedInk)
            // The brand bar, one segment per tier.
            HStack(spacing: 6) {
                ForEach(Tier.allCases) { step in
                    Capsule()
                        .fill(step <= level.tier ? Theme.highlight : Theme.surfaceStrong)
                        .frame(width: 36, height: 12)
                }
            }
            .padding(.top, 8)
            // And one per step past tier 6.
            if level.over > 0 {
                HStack(spacing: 6) {
                    ForEach(1...(RunLevel.top - Tier.six.rawValue), id: \.self) { step in
                        Capsule()
                            .fill(step <= level.over ? Theme.ink : Theme.surfaceStrong)
                            .frame(width: 36, height: 12)
                    }
                }
            }
        }
    }
}

struct ResultCard: View {
    let result: MiniGameResult
    let delta: TimeInterval
    var summary = RunSession.RoundSummary()
    /// Wins in a row after this game; nil hides the streak pips (Practice).
    var winsInARow: Int?
    var streakEvery = 5
    /// A sudden death win adds no time, so the card says "Sudden death" instead of "+0s".
    var isSuddenDeath = false
    /// Lives style: lives left after this game, shown as hearts instead of the time change.
    var lives: Int?
    var maxLives = 3

    @State private var appeared = false

    private var color: Color { result == .success ? Theme.success : Theme.failure }

    var body: some View {
        VStack(spacing: 14) {
            // The logo's hands fly in: thumbs up for a win, thumbs down for a loss.
            BrandMark(animatesEntrance: true, thumbsDown: result == .failure, replays: true)
                .frame(maxWidth: .infinity)
                .frame(height: 180)
                .allowsHitTesting(false)
                .padding(.bottom, 56)
            if let lives {
                if result == .failure {
                    Text("−1 life")
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(color)
                }
                hearts(lives)
            } else {
                Text(isSuddenDeath ? "Sudden death" : String(format: "%+.0fs", delta))
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(isSuddenDeath ? Theme.failure : color)
            }
            if summary.gameBonus > 0 {
                bonusLine("Bonus \(seconds(summary.gameBonus))", symbol: "star.fill")
            }
            if let step = summary.streakStep {
                if lives == nil {
                    bonusLine("\(step) in a row \(seconds(summary.streakBonus))", symbol: "flame.fill")
                } else {
                    bonusLine(summary.gainedLife ? "\(step) in a row +1 life" : "\(step) in a row",
                              symbol: summary.gainedLife ? "heart.fill" : "flame.fill")
                }
            }
            // In the Lives style the pips count towards a life back, so they show only when one is lost.
            if let winsInARow, result == .success, summary.streakStep == nil, winsInARow > 0,
               (lives ?? 0) < maxLives {
                streakPips(winsInARow % streakEvery)
            }
        }
        // Sit in the upper part of the screen, with room to breathe below.
        .frame(maxHeight: .infinity)
        .padding(.bottom, 160)
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { appeared = true }
        }
    }

    private func seconds(_ seconds: TimeInterval) -> String { String(format: "%+.0fs", seconds) }

    private func hearts(_ lives: Int) -> some View {
        HStack(spacing: 10) {
            ForEach(0..<maxLives, id: \.self) { index in
                Image(systemName: index < lives ? "heart.fill" : "heart")
                    .foregroundStyle(index < lives ? Theme.ink : Theme.mutedInk.opacity(0.5))
            }
        }
        .font(.system(size: 34, weight: .bold))
        .accessibilityElement()
        .accessibilityLabel("\(lives) of \(maxLives) lives left")
    }

    private func bonusLine(_ title: String, symbol: String) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.system(.title3, design: .rounded).weight(.heavy))
        .foregroundStyle(Theme.highlight)
        .scaleEffect(appeared ? 1 : 0.6)
    }

    /// Progress towards the next streak bonus: one pip per win in a row.
    private func streakPips(_ filled: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<streakEvery, id: \.self) { index in
                Capsule()
                    .fill(index < filled ? Theme.highlight : Theme.surfaceStrong)
                    .frame(width: streakEvery > 5 ? 18 : 26, height: 10)
            }
        }
        .accessibilityLabel("\(filled) of \(streakEvery) in a row")
    }
}
