import SwiftUI

struct SystemView: View {
    @EnvironmentObject var stats: SystemStats

    var body: some View {
        HStack(spacing: 12) {
            tile(title: "CPU", value: percent(stats.cpu), color: Palette.agent) {
                Sparkline(values: stats.cpuHistory, color: Palette.agent)
            }
            tile(title: "Memory", value: "\(gb(stats.memoryUsed)) / \(gb(stats.memoryTotal))", color: Palette.info) {
                Bar(fraction: stats.memoryUsed / max(1, stats.memoryTotal), color: Palette.info)
            }
            tile(title: "Disk", value: "\(gb(stats.diskUsed)) / \(gb(stats.diskTotal))", color: Palette.done) {
                Bar(fraction: stats.diskUsed / max(1, stats.diskTotal), color: Palette.done)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func tile<C: View>(title: String, value: String, color: Color, @ViewBuilder chart: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.dim)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            chart().frame(height: 46)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.faint))
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func gb(_ bytes: Double) -> String {
        let g = bytes / 1_073_741_824
        return g >= 100 ? "\(Int(g)) GB" : String(format: "%.1f GB", g)
    }
}

struct Sparkline: View {
    let values: [Double]
    let color: Color
    var body: some View {
        GeometryReader { geo in
            let step = geo.size.width / CGFloat(max(1, values.count - 1))
            let pts = values.enumerated().map { CGPoint(x: CGFloat($0.offset) * step, y: geo.size.height * (1 - CGFloat(min(1, $0.element)))) }
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height))
                    pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in p.addLines(pts) }.stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
    }
}

struct Bar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        VStack {
            Spacer()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.16))
                    Capsule().fill(color).frame(width: geo.size.width * CGFloat(min(1, max(0, fraction))))
                }
            }
            .frame(height: 8)
            .animation(.easeOut(duration: 0.4), value: fraction)
        }
    }
}
