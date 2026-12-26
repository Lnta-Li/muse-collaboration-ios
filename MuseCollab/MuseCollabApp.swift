import SwiftUI

@main
struct MuseCollabApp: App {
    @StateObject private var store = AccountStore()
    @StateObject private var webViews = WebViewManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(webViews)
        }
    }
}
