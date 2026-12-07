import SwiftUI

/// The Daily menu: today's two challenges, each with the tries left and the best so far.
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

    /// The time left until the next day's games (local midnight), as "5h 12m", or "12m" in the last hour.
    static func countdown(from now: Date, calendar: Calendar = .current) -> String {
        let midnight = calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 0),
                                         matchingPolicy: .nextTime) ?? now.addingTimeInterval(86_400)
        // Round up, so it never reads 0m while there's still time left.
        let minutes = max(1, Int((midnight.timeIntervalSince(now) / 60).rounded(.up)))
        let hours = minutes / 60
        return hours > 0 ? "\(hours)h \(minutes % 60)m" : "\(minutes)m"
    }
}

/// One of the day's challenges: what it is, a pip for each try left, and the best score today.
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
                Text(challenge.title)
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 6) {
                    if today.tries > 0 {
                        Label("\(today.best)", systemImage: "flame.fill")
                            .font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.highlight)
                    }
                    HStack(spacing: 4) {
                        ForEach(0..<DailyChallenge.triesPerDay, id: \.self) { index in
                            Circle()
                                .fill(index < left ? Theme.ink : Theme.surfaceStrong)
                                .frame(width: 8, height: 8)
                        }
                    }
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
        .accessibilityLabel("\(challenge.title), \(left) of \(DailyChallenge.triesPerDay) tries left, best today \(today.best)")
    }
}
