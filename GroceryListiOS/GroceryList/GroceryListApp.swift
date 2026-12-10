import SwiftUI
import SwiftData

@main
struct GroceryListApp: App {
    @State private var containerState = ContainerState()
    @State private var importCoordinator = ImportCoordinator()

    init() {
        AppAppearance.configure()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch containerState.phase {
                case .ready(let container):
                    AppRootView()
                        .environment(importCoordinator)
                        .onAppear {
                            SeedData.bootstrapIfNeeded(context: container.mainContext)
                            PersistenceService.save(
                                context: container.mainContext,
                                operation: "bootstrap seed data"
                            )
                        }
                        .modelContainer(container)

                case .failed(let error):
                    ModelContainerErrorView(
                        error: error,
                        onRetry: { containerState.retry() },
                        onStartFresh: { containerState.moveStoreAsideAndStartFresh() }
                    )
                }
            }
        }
    }
}

@Observable
@MainActor
final class ContainerState {
    enum Phase {
        case ready(ModelContainer)
        case failed(Error)
    }

    private(set) var phase: Phase

    init() {
        phase = Self.loadContainer()
    }

    func retry() {
        phase = Self.loadContainer()
    }

    /// Recovery of last resort, only reachable after an explicit confirmation.
    /// The unreadable database is moved to a recovery folder — never deleted.
    func moveStoreAsideAndStartFresh() {
        do {
            try ModelContainerSetup.moveStoreAside()
            phase = Self.loadContainer()
        } catch {
            phase = .failed(error)
        }
    }

    private static func loadContainer() -> Phase {
        do {
            return .ready(try ModelContainerSetup.makeContainer())
        } catch {
            return .failed(error)
        }
    }
}
