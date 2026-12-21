import SwiftUI

struct ReviewsView: View {
    @EnvironmentObject var store: ReviewStore
    @Local private var showMine = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                segment("To review", count: store.toReview.count, on: !showMine) { showMine = false }
                segment("Mine", count: store.mine.count, on: showMine) { showMine = true }
                Spacer()
                if let t = store.lastRefresh {
                    Text("Updated \(t.ago)").font(.system(size: 10)).foregroundStyle(Palette.dim)
                }
                Button { store.refresh() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(store.loading ? 360 : 0))
                        .animation(store.loading ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: store.loading)
                }
                .buttonStyle(.plain).foregroundStyle(Palette.dim)
            }

            if let e = store.error {
                Text(e).font(.system(size: 11)).foregroundStyle(Palette.focus)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let items = showMine ? store.mine : store.toReview
                if items.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 22)).foregroundStyle(Palette.done)
                        Text(showMine ? "No open pull requests" : "Nothing waiting on you")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) { ForEach(items) { PRRow(pr: $0) } }
                    }
                }
            }
        }
    }

    private func segment(_ title: String, count: Int, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                Text("\(count)").foregroundStyle(on ? .white : Palette.dim)
                    .padding(.horizontal, 5).background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(on ? Color.white.opacity(0.14) : .clear))
            .foregroundStyle(on ? .white : Palette.dim)
        }
        .buttonStyle(.plain)
    }
}

struct PRRow: View {
    let pr: PullRequest
    @Local private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: pr.isDraft ? "circle.dashed" : "arrow.triangle.pull")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(pr.isDraft ? Palette.dim : Palette.done)
            VStack(alignment: .leading, spacing: 2) {
                Text(pr.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text("\(pr.repo) #\(pr.number) · \(pr.author)")
                    .font(.system(size: 10.5)).foregroundStyle(Palette.dim).lineLimit(1)
            }
            Spacer()
            Text(pr.updated.ago).font(.system(size: 10)).foregroundStyle(Palette.dim)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Color.white.opacity(0.09) : Palette.faint))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { NSWorkspace.shared.open(pr.url) }
    }
}
