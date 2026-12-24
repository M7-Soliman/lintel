import SwiftUI

/// How hot a chip reading is. Apple publishes no limits, so these are practical
/// bands for Apple silicon, which protects itself by slowing down at around 105 °C.
enum Heat: Int, CaseIterable {
    case normal, warm, hot, critical

    static let scale: ClosedRange<Double> = 30...115
    static let criticalAt = Heat.critical.start

    init(_ celsius: Double) {
        self = Heat.allCases.last { celsius >= $0.start } ?? .normal
    }

    var start: Double {
        switch self {
        case .normal: Heat.scale.lowerBound
        case .warm: 80
        case .hot: 95
        case .critical: 105
        }
    }

    var end: Double { Heat(rawValue: rawValue + 1)?.start ?? Heat.scale.upperBound }

    var label: String {
        switch self {
        case .normal: "Normal"
        case .warm: "Warm"
        case .hot: "Hot"
        case .critical: "Critical"
        }
    }

    var color: Color {
        switch self {
        case .normal: Palette.done
        case .warm: Color(red: 1.0, green: 0.80, blue: 0.30)
        case .hot: Palette.agent
        case .critical: Palette.focus
        }
    }

    static func position(_ celsius: Double) -> CGFloat {
        let t = (celsius - scale.lowerBound) / (scale.upperBound - scale.lowerBound)
        return CGFloat(min(1, max(0, t)))
    }
}

/// A thermometer laid flat: colored zones, a marker at the current temperature,
/// and (with `labels`) the critical line called out.
struct HeatScale: View {
    let celsius: Double
    var labels = true

    var body: some View {
        let heat = Heat(celsius)
        VStack(spacing: 3) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    ForEach(Heat.allCases, id: \.rawValue) { zone in
                        let x = Heat.position(zone.start) * w
                        RoundedRectangle(cornerRadius: 2)
                            .fill(zone.color.opacity(zone == heat ? 0.95 : 0.3))
                            .frame(width: max(0, Heat.position(zone.end) * w - x - 1.5), height: 6)
                            .offset(x: x)
                    }
                    Capsule().fill(.white)
                        .frame(width: 3.5, height: 14)
                        .shadow(color: heat.color, radius: 4)
                        .offset(x: Heat.position(celsius) * (w - 3.5))
                }
                .frame(height: 14)
            }
            .frame(height: 14)
            if labels {
                GeometryReader { geo in
                    Text("critical \(Int(Heat.criticalAt))°")
                        .font(.system(size: 9, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(Heat.critical.color.opacity(heat == .critical ? 1 : 0.8))
                        .frame(width: geo.size.width, alignment: .trailing)
                }
                .frame(height: 11)
            }
        }
        .animation(Motion.snappy, value: celsius)
        .accessibilityElement()
        .accessibilityLabel("Temperature")
        .accessibilityValue("\(Int(celsius.rounded())) degrees, \(heat.label). Critical from \(Int(Heat.criticalAt)).")
    }
}
