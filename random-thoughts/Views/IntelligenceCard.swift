import SwiftUI

struct IntelligenceCard: View {
    static let minimumHeight: CGFloat = 88

    let point: IntelligencePoint
    let modelName: String
    let effortLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(effortLabel)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .lineLimit(1)
                    .help(effortLabel)

                Spacer(minLength: 4)

                Text("综合分")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Text(point.overallScoreText)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(.tint)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            HStack(spacing: 6) {
                ForEach(IntelligenceAxis.allCases) { axis in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(axis.shortTitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Text(point.scoreText(for: axis))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: Self.minimumHeight)
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        let axes = IntelligenceAxis.allCases.map { axis in
            "\(axis.title) \(point.scoreAccessibilityText(for: axis))"
        }
        return ([modelName, effortLabel, "综合分 \(point.overallScoreAccessibilityText)"] + axes).joined(separator: "，")
    }
}
