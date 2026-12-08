import SwiftUI

/// TEMPORARY, see `PartyLab`: the Game Center test's screen. It runs the test on two phones at once
/// and lists what each request shape came to, for a screenshot.
struct PartyLabView: View {
    let onBack: () -> Void

    @State private var lab = PartyLab()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Theme.surface))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    Text("Game Center test")
                        .font(.system(.title3, design: .rounded).weight(.heavy))
                    Spacer()
                }
                note("Open this on both phones. Make one phone A and the other B, then tap Start on both. "
                     + "Leave both on this screen for \(PartyLab.cycle / 60 + 1) minutes, until every row has a result, "
                     + "then take a screenshot of each phone.")
                Picker("This phone", selection: Binding(get: { lab.role }, set: { lab.role = $0 })) {
                    ForEach(PartyLab.Role.allCases, id: \.self) { role in
                        Text("Phone \(role.rawValue)").tag(role)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(lab.isRunning)
                Button {
                    if lab.isRunning { lab.stop() } else { lab.start() }
                } label: {
                    Text(lab.isRunning ? "Stop" : "Start").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                Text(lab.status)
                    .font(.system(.footnote, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.accent)
                note(lab.facts)
                ForEach(PartyLab.variants) { variant in
                    row(variant)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 16)
        }
        .onDisappear { lab.stop() }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption, design: .rounded).weight(.semibold))
            .foregroundStyle(Theme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ variant: PartyLabVariant) -> some View {
        let results = lab.results[variant.id] ?? []
        return VStack(alignment: .leading, spacing: 1) {
            Text("\(variant.id). \(variant.title)")
                .font(.system(.footnote, design: .rounded).weight(.heavy))
                .foregroundStyle(lab.current == variant.id ? Theme.accent : Theme.ink)
            if results.isEmpty {
                note(lab.current == variant.id ? "Trying now" : "Not tried yet")
            }
            ForEach(Array(results.enumerated()), id: \.offset) { index, words in
                note(results.count > 1 ? "Try \(index + 1): \(words)" : words)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
