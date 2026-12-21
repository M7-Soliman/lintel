import SwiftUI

struct FocusView: View {
    @EnvironmentObject var timer: FocusTimer

    private var color: Color { timer.phase == .focus ? Palette.focus : Palette.done }

    var body: some View {
        HStack(spacing: 28) {
            ZStack {
                RingProgress(progress: timer.progress, color: color, width: 9)
                VStack(spacing: 2) {
                    Text(timer.clock).font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(timer.phase.rawValue.uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                }
            }
            .frame(width: 150, height: 150)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    circleButton(timer.running ? "pause.fill" : "play.fill", big: true) { timer.toggle() }
                    circleButton("arrow.counterclockwise") { timer.reset() }
                    circleButton("forward.end.fill") { timer.skip() }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(timer.focusMinutes) min focus · \(timer.restMinutes) min break")
                        .font(.system(size: 11)).foregroundStyle(Palette.dim)
                    HStack(spacing: 4) {
                        ForEach(0..<max(4, timer.completedToday), id: \.self) { i in
                            Circle().fill(i < timer.completedToday ? Palette.focus : Palette.faint).frame(width: 8, height: 8)
                        }
                        Text("\(timer.completedToday) today").font(.system(size: 11)).foregroundStyle(Palette.dim).padding(.leading, 4)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func circleButton(_ icon: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: big ? 16 : 12, weight: .bold))
                .frame(width: big ? 46 : 34, height: big ? 46 : 34)
                .background(Circle().fill(big ? color : Color.white.opacity(0.12)))
                .foregroundStyle(big ? Color.black : .white)
        }
        .buttonStyle(.plain)
    }
}
