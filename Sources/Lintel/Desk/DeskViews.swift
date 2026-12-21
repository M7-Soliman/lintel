import SwiftUI
import Translation

// MARK: Tasks

struct TasksView: View {
    @EnvironmentObject var store: TaskStore
    @EnvironmentObject var model: NotchModel
    @Local private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Palette.done)
                TextField("Add a task and press Return", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { withAnimation(Motion.snappy) { store.add(draft) }; draft = "" }
                if store.items.contains(where: \.done) {
                    Button("Clear done") { withAnimation(Motion.snappy) { store.clearDone() } }
                        .buttonStyle(.plain).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Palette.dim)
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.faint))
            .onChange(of: focused) { _, f in model.editing = f }

            if store.items.isEmpty {
                EmptyState(icon: "checklist", tint: Palette.done, title: "What's first today?",
                           detail: "Tasks stay on this Mac.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(Array(store.items.enumerated()), id: \.element.id) { i, item in
                            TaskRow(item: item).appearIn(order: i)
                        }
                    }
                }
            }
        }
    }
}

struct TaskRow: View {
    let item: TaskItem
    @EnvironmentObject var store: TaskStore
    @Local private var hover = false

    var body: some View {
        HStack(spacing: 9) {
            Button { withAnimation(Motion.bouncy) { store.toggle(item) } } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(item.done ? Palette.done : Palette.dim)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            Text(item.title)
                .font(.system(size: 12))
                .strikethrough(item.done, color: Palette.dim)
                .foregroundStyle(item.done ? Palette.dim : .white)
                .lineLimit(2)
            Spacer()
            if hover {
                Button { withAnimation(Motion.snappy) { store.remove(item) } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.plain).foregroundStyle(Palette.dim)
                .transition(.opacity.combined(with: .scale))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9).fill(hover ? Palette.faint : .clear))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

// MARK: Notes (+ translation)

struct NotesView: View {
    @AppStorage("note") private var note = ""
    @EnvironmentObject var model: NotchModel
    @Local private var translating = false
    @Local private var copied = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $note)
                .font(.system(size: 12.5))
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 12).fill(Palette.faint))
                .overlay(alignment: .topLeading) {
                    if note.isEmpty {
                        Text("Jot something down…").font(.system(size: 12.5)).foregroundStyle(Palette.dim)
                            .padding(.horizontal, 13).padding(.vertical, 8).allowsHitTesting(false)
                    }
                }
                .onChange(of: focused) { _, f in model.editing = f }
            HStack(spacing: 8) {
                Text("\(note.split { $0.isWhitespace }.count) words")
                    .font(.system(size: 10.5)).foregroundStyle(Palette.dim)
                    .contentTransition(.numericText())
                    .animation(Motion.snappy, value: note.count)
                Spacer()
                Button {
                    model.editing = true
                    translating = true
                } label: { Label("Translate", systemImage: "translate") }
                    .buttonStyle(PillButton(color: Palette.info))
                    .disabled(note.isEmpty)
                    .translationPresentation(isPresented: $translating, text: note) { note = $0 }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(note, forType: .string)
                    withAnimation(Motion.snappy) { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { withAnimation { copied = false } }
                } label: { Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") }
                    .buttonStyle(PillButton(color: .white))
                    .disabled(note.isEmpty)
            }
        }
    }
}

// MARK: Shelf

struct ShelfView: View {
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        if shelf.files.isEmpty {
            EmptyState(icon: "tray.and.arrow.down.fill", tint: Palette.info, title: "Drop files on the notch",
                       detail: "Park them here, then drag them out into any app. Or drop on AirDrop.")
        } else {
            VStack(spacing: 8) {
                HStack {
                    Text("\(shelf.files.count) item\(shelf.files.count == 1 ? "" : "s")")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.dim)
                    Spacer()
                    Button { ShelfStore.airDrop(shelf.files) } label: { Label("AirDrop all", systemImage: "dot.radiowaves.left.and.right") }
                        .buttonStyle(PillButton(color: Palette.info))
                    Button("Clear") { withAnimation(Motion.snappy) { shelf.clear() } }
                        .buttonStyle(PillButton(color: .white))
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(shelf.files.enumerated()), id: \.element) { i, url in
                            ShelfItem(url: url).appearIn(order: i)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

struct ShelfItem: View {
    let url: URL
    @EnvironmentObject var shelf: ShelfStore
    @Local private var hover = false

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().frame(width: 52, height: 52)
                .scaleEffect(hover ? 1.08 : 1)
            Text(url.lastPathComponent)
                .font(.system(size: 10.5)).lineLimit(2).multilineTextAlignment(.center)
                .frame(width: 92)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(hover ? Color.white.opacity(0.1) : Palette.faint))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button { withAnimation(Motion.snappy) { shelf.remove(url) } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13))
                        .symbolRenderingMode(.hierarchical)
                }
                .buttonStyle(.plain).padding(4).transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { h in withAnimation(Motion.snappy) { hover = h } }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("AirDrop") { ShelfStore.airDrop([url]) }
            Divider()
            Button("Remove from Shelf") { shelf.remove(url) }
        }
        .help("Drag out, or double-click to open")
    }
}

// MARK: Shared

struct EmptyState: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String
    @Local private var bob = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 24)).foregroundStyle(tint)
                .offset(y: bob ? -2 : 2)
                .onAppear { withAnimation(.easeInOut(duration: 1.6).repeatForever()) { bob = true } }
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(Palette.dim).multilineTextAlignment(.center)
        }
        .frame(maxWidth: 380)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
