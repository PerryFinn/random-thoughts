import AppKit

@main
struct RandomThoughtsApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
#if DEBUG
        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
            app.run()
            return
        }
#endif
        let delegate = AppLifecycleDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
