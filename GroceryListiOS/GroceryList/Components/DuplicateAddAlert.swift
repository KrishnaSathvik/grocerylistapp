import SwiftUI

/// Asks what to do when a quick add repeats items that are still on the list.
struct DuplicateAddAlert: ViewModifier {
    @Binding var pending: PendingDuplicateAdd?
    let onAddAll: (PendingDuplicateAdd) -> Void
    let onAddNewOnly: (PendingDuplicateAdd) -> Void

    func body(content: Content) -> some View {
        content.alert(
            pending?.title ?? "",
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ),
            presenting: pending
        ) { request in
            if request.allAreDuplicates {
                Button("Add Again") { onAddAll(request) }
            } else {
                Button("Add Only New Items") { onAddNewOnly(request) }
                Button("Add All") { onAddAll(request) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
    }
}

extension View {
    func duplicateAddAlert(
        pending: Binding<PendingDuplicateAdd?>,
        onAddAll: @escaping (PendingDuplicateAdd) -> Void,
        onAddNewOnly: @escaping (PendingDuplicateAdd) -> Void
    ) -> some View {
        modifier(DuplicateAddAlert(pending: pending, onAddAll: onAddAll, onAddNewOnly: onAddNewOnly))
    }
}
