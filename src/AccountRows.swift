import SwiftUI

struct RowDrag: Equatable {
    var id: String
    var from: Int
    var count: Int
    var pitch: CGFloat
    var dy: CGFloat = 0

    var to: Int { min(count - 1, max(0, from + Int((dy / pitch).rounded()))) }

    func offset(_ rowId: String, at index: Int) -> CGFloat {
        if rowId == id { return min(CGFloat(count - 1 - from) * pitch, max(-CGFloat(from) * pitch, dy)) }
        if index > from, index <= to { return -pitch }
        if index < from, index >= to { return pitch }
        return 0
    }
}

struct Reorder: ViewModifier {
    @Binding var drag: RowDrag?
    let id: String
    let ids: [String]
    let pitch: CGFloat
    let lift: Color
    let inset: CGFloat
    let onDrop: (String) -> Void
    @GestureState private var pull: CGFloat?

    func body(content: Content) -> some View {
        let index = ids.firstIndex(of: id) ?? 0
        let lifted = drag?.id == id
        content
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(lift).opacity(lifted ? 1 : 0).padding(.horizontal, inset))
            .offset(y: drag?.offset(id, at: index) ?? 0)
            .animation(lifted ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: drag?.to)
            .zIndex(lifted ? 1 : 0)
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .updating($pull) { g, dy, _ in dy = g.translation.height })
            .onChange(of: pull) { old, dy in
                guard let dy else { return drop() }
                if old == nil { drag = RowDrag(id: id, from: index, count: ids.count, pitch: pitch) }
                drag?.dy = dy
            }
    }

    private func drop() {
        guard let d = drag, d.id == id else { return }
        withAnimation(.easeOut(duration: 0.12)) {
            drag?.dy = CGFloat(d.to - d.from) * pitch
        } completion: {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                drag = nil
                if ids.indices.contains(d.to) { onDrop(ids[d.to]) }
            }
        }
    }
}

struct AccountMenu: View {
    let store: Store
    let account: Account
    let list: [Account]
    var onRename: (() -> Void)?

    var body: some View {
        let chips = store.chips(account).filter { !$0.busy && ($0.removes || !$0.active) }
        let i = list.firstIndex { $0.id == account.id } ?? 0
        ForEach(chips) { c in
            Button(c.title) { store.use(c, for: account) }
        }
        if !chips.isEmpty { Divider() }
        Button("Move Up") { store.move(account.id, onto: list[i - 1].id) }.disabled(i == 0)
        Button("Move Down") { store.move(account.id, onto: list[i + 1].id) }.disabled(i >= list.count - 1)
        Divider()
        if let onRename { Button("Rename", action: onRename) }
        Button(account.isHidden ? "Enable \(account.label)" : "Disable \(account.label)") { store.setEnabled(account.id, account.isHidden) }
        if !Store.discovered(account) { Button("Remove \(account.label)") { store.remove(account.id) } }
    }
}
