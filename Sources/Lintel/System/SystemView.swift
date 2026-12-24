import SwiftUI

struct SystemView: View {
    @EnvironmentObject var stats: SystemStats

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                ChipCard(title: "GPU", load: stats.gpu, history: stats.gpuHistory, celsius: stats.gpuTemp, color: Palette.codex)
                ChipCard(title: "CPU", load: stats.cpu, history: stats.cpuHistory, celsius: stats.cpuTemp, color: Palette.info)
            }
            HStack(spacing: 10) {
                storage("Memory", stats.memoryUsed, stats.memoryTotal, Palette.media)
                storage("Disk", stats.diskUsed, stats.diskTotal, Palette.done)
            }
            .frame(height: 46)
            if stats.thermalState == .serious || stats.thermalState == .critical {
                Label("macOS is slowing this Mac down to cool it", systemImage: "thermometer.high")
                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Palette.focus)
                    .transition(.push(from: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.snappy, value: stats.thermalState)
    }

    private func storage(_ title: String, _ used: Double, _ total: Double, _ color: Color) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(title.uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.dim)
                Spacer()
                Text("\(gb(used)) / \(gb(total))").font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            Bar(fraction: used / max(1, total), color: color).frame(height: 8)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.faint))
    }

    private func gb(_ bytes: Double) -> String {
        let g = bytes / 1_073_741_824
        return g >= 100 ? "\(Int(g)) GB" : String(format: "%.1f GB", g)
    }
}

/// Load and temperature of one processor. Glows once the temperature is critical.
struct ChipCard: View {
    let title: String
    let load: Double?
    let history: [Double]
    let celsius: Double?
    let color: Color

    var body: some View {
        let heat = celsius.map(Heat.init)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.dim)
                Spacer()
                if let heat {
                    Text(heat.label)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(heat.color.opacity(0.18)))
                        .foregroundStyle(heat.color)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(load.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
                    .foregroundStyle(color)
                Spacer()
                if let celsius, let heat {
                    Text("\(Int(celsius.rounded()))°C").foregroundStyle(heat.color)
                }
            }
            .font(.system(size: 21, weight: .semibold, design: .rounded)).monospacedDigit()
            .contentTransition(.numericText())
            Sparkline(values: history, color: color)
            if let celsius {
                HeatScale(celsius: celsius)
            } else {
                Text("No temperature sensor found").font(.system(size: 10)).foregroundStyle(Palette.dim)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(heat == .critical ? Palette.focus.opacity(0.12) : Palette.faint))
        .overlay { if heat == .critical { GlowBorder(color: Palette.focus, corner: 14) } }
        .animation(Motion.snappy, value: heat)
        .animation(Motion.snappy, value: load)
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
