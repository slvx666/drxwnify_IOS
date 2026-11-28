import Combine

/// Состояние открытого чата: корень скрывает мини-плеер, а модификатор чата прячет системную панель вкладок.
/// Отдельно от `AppEnvironment`, чтобы открытие и закрытие чата не перерисовывали всё приложение.
final class ChromeState: ObservableObject {
    static let shared = ChromeState()

    @Published var chatOpen = false
}
