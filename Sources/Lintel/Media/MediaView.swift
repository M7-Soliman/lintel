import SwiftUI

struct MediaView: View {
    @EnvironmentObject var media: MediaController

    var body: some View {
        if media.hasTrack {
            HStack(spacing: 18) {
                Artwork(size: 150, corner: 18)
                VStack(alignment: .leading, spacing: 10) {
                    TrackTitle(big: true)
                    MediaProgress()
                    MediaControls(size: 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            .background(ArtworkGlow())
        } else {
            EmptyState(icon: "music.note", tint: Palette.media, title: "Nothing playing",
                       detail: "Play something in Spotify or Music and it shows up here.")
        }
    }
}

struct Artwork: View {
    @EnvironmentObject var media: MediaController
    var size: CGFloat
    var corner: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner).fill(LinearGradient(colors: [Palette.media.opacity(0.5), Palette.info.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "music.note").font(.system(size: size * 0.32)).foregroundStyle(.white.opacity(0.7))
            if let img = media.artwork {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity.combined(with: .scale(scale: 1.05)))
                    .id(media.trackChange)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .scaleEffect(media.playing ? 1 : 0.94)
        .opacity(media.playing ? 1 : 0.8)
        .animation(Motion.bouncy, value: media.playing)
        .animation(.easeInOut(duration: 0.45), value: media.trackChange)
        .onTapGesture { media.openPlayer() }
    }
}

/// Soft colour bleed from the artwork behind the player.
struct ArtworkGlow: View {
    @EnvironmentObject var media: MediaController
    var body: some View {
        GeometryReader { geo in
            if let img = media.artwork {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width * 0.5, height: geo.size.height)
                    .blur(radius: 50).opacity(media.playing ? 0.35 : 0.15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: media.trackChange)
    }
}

struct TrackTitle: View {
    @EnvironmentObject var media: MediaController
    var big = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(media.title).font(.system(size: big ? 16 : 12, weight: .bold)).lineLimit(1)
                if big, let p = media.player {
                    Text(p.rawValue).font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                        .foregroundStyle(Palette.dim)
                }
            }
            Text(media.artist).font(.system(size: big ? 12.5 : 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
        }
        .id(media.trackChange)
        .transition(.push(from: .bottom).combined(with: .opacity))
        .animation(Motion.snappy, value: media.trackChange)
    }
}

struct MediaProgress: View {
    @EnvironmentObject var media: MediaController
    @Local private var dragging: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let elapsed = media.elapsed(at: ctx.date)
            let frac = dragging ?? (media.duration > 0 ? elapsed / media.duration : 0)
            VStack(spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule().fill(Color.white).frame(width: max(4, geo.size.width * frac))
                    }
                    .frame(height: dragging == nil ? 5 : 8)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in withAnimation(Motion.snappy) { dragging = max(0, min(1, v.location.x / geo.size.width)) } }
                        .onEnded { _ in if let d = dragging { media.seek(to: d) }; withAnimation(Motion.snappy) { dragging = nil } })
                }
                .frame(height: 12)
                HStack {
                    Text(Self.fmt(dragging.map { $0 * media.duration } ?? elapsed))
                    Spacer()
                    Text("-" + Self.fmt(max(0, media.duration - (dragging.map { $0 * media.duration } ?? elapsed))))
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(Palette.dim)
            }
        }
    }

    static func fmt(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct MediaControls: View {
    @EnvironmentObject var media: MediaController
    var size: CGFloat

    var body: some View {
        HStack(spacing: 18 * size) {
            control("backward.fill", 15) { media.previous() }
            control(media.playing ? "pause.fill" : "play.fill", 22) { media.playPause() }
            control("forward.fill", 15) { media.next() }
        }
    }

    private func control(_ icon: String, _ pt: CGFloat, action: @escaping () -> Void) -> some View {
        PressButton(action: action) {
            Image(systemName: icon).font(.system(size: pt * size, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 30 * size, height: 30 * size)
        }
    }
}

/// Animated equalizer bars; they settle when playback pauses.
struct EqualizerBars: View {
    var playing: Bool
    var color: Color = Palette.media
    var bars = 4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<bars, id: \.self) { i in
                    let h = playing ? 0.35 + 0.65 * abs(sin(t * (2.2 + Double(i) * 0.7) + Double(i) * 1.3)) : 0.25
                    Capsule().fill(color).frame(width: 2.5, height: 13 * h)
                }
            }
            .frame(height: 13)
            .animation(.easeOut(duration: 0.12), value: playing)
        }
    }
}
