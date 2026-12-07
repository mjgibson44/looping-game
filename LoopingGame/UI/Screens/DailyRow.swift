import SwiftUI

/// One of the day's challenges: what it is, a pip for each try left, and the best score today.
/// Shared with the Play menu.
struct DailyRow: View {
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(challenge.title)
                        .font(.system(.title3, design: .rounded).weight(.heavy))
                    Text(challenge.kind.detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedInk)
                        .multilineTextAlignment(.leading)
                }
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
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
            .opacity(left > 0 ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(left == 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(challenge.title), \(left) of \(DailyChallenge.triesPerDay) tries left, best today \(today.best)")
    }
}
