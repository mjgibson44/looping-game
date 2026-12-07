import SwiftUI

/// The Daily menu: today's two challenges, each with the tries left and the best so far.
struct DailySetupView: View {
    let onStart: (DailyChallenge) -> Void

    @State private var height: CGFloat = 360
    private let day = DailyDay.today

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("Today's challenges")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                Text("The same games in the same order for everyone. \(DailyChallenge.triesPerDay) tries each, your best one counts.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 4)
            ForEach(DailyKind.allCases) { kind in
                DailyRow(challenge: DailyChallenge(kind: kind, day: day)) { challenge in
                    // The try is used when the run starts, so backing out of it doesn't give it back.
                    guard DailyStore.beginTry(challenge) else { return }
                    onStart(challenge)
                }
            }
            Text("New games at midnight")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 16)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }
}

/// One of the day's challenges: what it is, a pip for each try left, and the best score today.
private struct DailyRow: View {
    let challenge: DailyChallenge
    let onPick: (DailyChallenge) -> Void

    var body: some View {
        let record = DailyStore.record(for: challenge)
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
                    if record.tries > 0 {
                        Label("\(record.best)", systemImage: "flame.fill")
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
        .accessibilityLabel("\(challenge.title), \(left) of \(DailyChallenge.triesPerDay) tries left, best today \(record.best)")
    }
}
