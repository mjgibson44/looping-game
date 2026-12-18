import SwiftUI

/// The room: the code to join with, how to join, and who's in.
struct TVLobbyView: View {
    let host: TVHost

    var body: some View {
        HStack(alignment: .top, spacing: 80) {
            VStack(alignment: .leading, spacing: 36) {
                BrandMark()
                    .frame(width: 360, height: 220)
                Text("Two Thumbs Up")
                    .font(.system(size: 76, weight: .heavy, design: .rounded))
                VStack(alignment: .leading, spacing: 18) {
                    step("iphone", "On your iPhone, open Two Thumbs Up, then Multiplayer, then Play on TV.")
                    step("appletv.fill", "Pick this TV:")
                    Text(host.code)
                        .font(.system(size: 120, weight: .heavy, design: .rounded))
                        .tracking(16)
                        .foregroundStyle(Theme.accent)
                        .padding(.leading, 64)
                    step("gamecontroller.fill", "Or click the Siri Remote, or press A on a game controller.")
                }
                if let problem = host.listenerProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.failure)
                }
                Spacer()
            }
            .frame(maxWidth: 820, alignment: .leading)

            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 24) {
                    TVSettingButton(title: host.settings.format.title, detail: "Format") { host.cycleFormat() }
                    TVSettingButton(title: host.settings.length.title, detail: lengthDetail) { host.cycleLength() }
                }
                Text(host.players.isEmpty ? "Waiting for players" : "Players")
                    .font(.system(size: 48, weight: .heavy, design: .rounded))
                ForEach(host.players) { player in
                    HStack(spacing: 20) {
                        Circle().fill(player.color).frame(width: 36, height: 36)
                        Text(player.name)
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        if let side = side(of: player) {
                            Text(side)
                                .font(.system(size: 28, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.mutedInk)
                        }
                        Spacer()
                        Image(systemName: player.isPhone ? "iphone" : "gamecontroller.fill")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(Theme.mutedInk)
                    }
                    .padding(.horizontal, 28)
                    .frame(height: 76)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
                }
                Spacer()
                if let problem = host.startProblem {
                    if !host.players.isEmpty {
                        Label(problem, systemImage: "person.badge.plus")
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.mutedInk)
                    }
                } else {
                    Label("Press Play on the remote, or Start on a phone", systemImage: "playpause.fill")
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.accent)
                }
                Text("Back returns to the menu")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.mutedInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 100)
        .padding(.vertical, 70)
    }

    private var lengthDetail: String {
        host.settings.format.isRoyale
            ? "\(RoyaleRules.gamesPerRound(host.settings.length)) games a round"
            : "\(host.settings.length.games) games"
    }

    /// Teams: the player's team. Royale duos: their pair.
    private func side(of player: TVPlayer) -> String? {
        switch host.settings.format {
        case .teams: host.team(of: player).title
        case .royaleDuos: "Duo \(host.pair(of: player) + 1)"
        default: nil
        }
    }

    private func step(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            Image(systemName: symbol)
                .frame(width: 44)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 34, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.ink)
    }
}

/// A lobby setting: click to move to the next choice.
struct TVSettingButton: View {
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(detail)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .opacity(0.75)
                Text(title)
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 30)
            .frame(width: 330, height: 120, alignment: .leading)
        }
        .buttonStyle(TVCardButtonStyle())
    }
}
