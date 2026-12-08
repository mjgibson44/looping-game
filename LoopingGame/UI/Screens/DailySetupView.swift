import SwiftUI

/// The Daily menu: today's four challenges, each with its score once it's been played.
struct DailySetupView: View {
    let onStart: (DailyChallenge) -> Void

    @State private var height: CGFloat = 360
    private let day = DailyDay.today

    var body: some View {
        VStack(spacing: 12) {
            Text("Today's challenges")
                .font(.system(.title3, design: .rounded).weight(.heavy))
                .padding(.bottom, 4)
            ForEach(DailyKind.allCases) { kind in
                DailyRow(challenge: DailyChallenge(kind: kind, day: day)) { challenge in
                    // The try is used when the run starts, so backing out of it doesn't give it back.
                    guard DailyStore.beginTry(challenge) else { return }
                    onStart(challenge)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("New games in \(Self.countdown(from: context.date))")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 16)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }

    /// The time left until the next day's games, as "5h 12m", or "12m" in the last hour.
    static func countdown(from now: Date) -> String {
        // Round up, so it never reads 0m while there's still time left.
        let minutes = max(1, Int((DailyDay.nextStart(after: now).timeIntervalSince(now) / 60).rounded(.up)))
        let hours = minutes / 60
        return hours > 0 ? "\(hours)h \(minutes % 60)m" : "\(minutes)m"
    }
}

/// One of the day's challenges: what it is, and the score once it's been played (then it's greyed out).
private struct DailyRow: View {
    let challenge: DailyChallenge
    let onPick: (DailyChallenge) -> Void

    var body: some View {
        let today = DailyStore.record(for: challenge)
        let left = DailyStore.triesLeft(challenge)
        Button { onPick(challenge) } label: {
            HStack(spacing: 12) {
                Image(systemName: challenge.kind.symbol)
                    .font(.title3.weight(.bold))
                    .frame(width: 28)
                // The menu is already titled "Today's challenges", so no "Daily" here.
                Text("\(challenge.kind.title) #\(challenge.day.number)")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    // "Brain-Thumb-Connection #7" is too wide for a small phone at full size.
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if today.tries > 0 {
                    Label("\(today.best)", systemImage: "flame.fill")
                        .font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(Theme.highlight)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
            .opacity(left > 0 ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(left == 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(left > 0 ? challenge.title : "\(challenge.title), played, scored \(today.best)")
    }
}
