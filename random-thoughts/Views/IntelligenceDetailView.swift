import SwiftUI

struct IntelligenceDetailView: View {
    static let panelHeight: CGFloat = 352

    let store: IntelligenceStore
    let point: IntelligencePoint
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            header

            ScrollView(.vertical) {
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 10) {
                        overallScore
                        axisScores
                    }
                    .padding(1)
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            footer
        }
        .padding(14)
        .frame(height: Self.panelHeight)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Label("返回", systemImage: "chevron.left")
            }
            .buttonStyle(.borderless)
            .pointerStyle(.link)
            .keyboardShortcut(.cancelAction)

            Divider()
                .frame(height: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(store.modelName(for: point.model))
                    .font(.headline)
                    .lineLimit(1)
                    .help(point.model)

                Text("\(store.effortName(for: point)) · \(point.connection)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
    }

    private var overallScore: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("综合分")
                .font(.headline)

            Spacer()

            Text(point.overallScoreText)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(.tint)
                .monospacedDigit()
                .accessibilityLabel(point.overallScoreAccessibilityText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var axisScores: some View {
        VStack(spacing: 7) {
            ForEach(IntelligenceAxis.allCases) { axis in
                HStack(spacing: 8) {
                    Text(axis.title)

                    if let weight = store.weight(for: axis) {
                        Text("\(weight)%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("权重 \(weight)%")
                    }

                    Spacer()

                    Text(point.scoreText(for: axis))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .accessibilityLabel(point.scoreAccessibilityText(for: axis))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Link("ModelDial", destination: IntelligenceService.radarURL)
                    .pointerStyle(.link)

                Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                    .pointerStyle(.link)

                Spacer()

                if let publishedAt = store.sourceUpdatedAt {
                    Text("发布于 \(publishedAt.formatted(date: .numeric, time: .shortened))")
                }
            }

            if let batchID = store.batchID {
                Text(batchID)
                    .font(.caption2.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .accessibilityLabel("发布批次 \(batchID)")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
