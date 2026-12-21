import AppKit

struct PullRequest: Identifiable, Hashable {
    let id: String
    let number: Int
    let title: String
    let repo: String
    let author: String
    let url: URL
    let updated: Date
    let isDraft: Bool
    let mine: Bool
}

/// Pull requests waiting on your review (and optionally your own), via the GitHub CLI.
@MainActor
final class ReviewStore: ObservableObject {
    static let shared = ReviewStore()

    @Published private(set) var toReview: [PullRequest] = []
    @Published private(set) var mine: [PullRequest] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false
    @Published private(set) var lastRefresh: Date?

    private var timer: Timer?

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !loading else { return }
        guard let gh = Paths.tool("gh") else {
            error = "Install the GitHub CLI (brew install gh) and run gh auth login."
            return
        }
        loading = true
        let includeMine = UserDefaults.standard.object(forKey: "reviews.includeMine") as? Bool ?? true
        Task.detached {
            let fields = "number,title,repository,author,url,updatedAt,isDraft"
            let review = Self.run(gh, ["search", "prs", "--review-requested=@me", "--state=open", "--limit=30", "--json", fields])
            let own = includeMine
                ? Self.run(gh, ["search", "prs", "--author=@me", "--state=open", "--limit=30", "--json", fields])
                : .success(Data("[]".utf8))
            await MainActor.run {
                self.loading = false
                self.lastRefresh = Date()
                switch (review, own) {
                case let (.success(a), .success(b)):
                    self.error = nil
                    self.toReview = Self.parse(a, mine: false)
                    self.mine = Self.parse(b, mine: true)
                case let (.failure(e), _), let (_, .failure(e)):
                    self.error = e.message
                }
            }
        }
    }

    struct GHError: Error { let message: String }

    nonisolated static func run(_ gh: String, _ args: [String]) -> Result<Data, GHError> {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: gh)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["GH_PROMPT_DISABLED"] = "1"
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return .failure(GHError(message: error.localizedDescription)) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let msg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(GHError(message: msg?.isEmpty == false ? msg! : "gh failed"))
        }
        return .success(data)
    }

    nonisolated static func parse(_ data: Data, mine: Bool) -> [PullRequest] {
        guard let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        let iso = ISO8601DateFormatter()
        return arr.compactMap { o in
            guard let n = o["number"] as? Int, let t = o["title"] as? String,
                  let u = (o["url"] as? String).flatMap(URL.init(string:)) else { return nil }
            let repo = (o["repository"] as? [String: Any])?["nameWithOwner"] as? String ?? ""
            let author = (o["author"] as? [String: Any])?["login"] as? String ?? ""
            let date = (o["updatedAt"] as? String).flatMap(iso.date(from:)) ?? .distantPast
            return PullRequest(id: u.absoluteString, number: n, title: t, repo: repo, author: author,
                               url: u, updated: date, isDraft: o["isDraft"] as? Bool ?? false, mine: mine)
        }.sorted { $0.updated > $1.updated }
    }
}
