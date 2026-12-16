import SwiftUI

// Select the property-wrapper API explicitly; Xcode 27 also exports a State macro.
typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct CarrierSelectorApp: App {
    @UIApplicationDelegateAdaptor(LifecycleDelegate.self) private var lifecycle
    @StateObject private var model = AppModel.shared
    @StateObject private var library = LibraryStore()

    var body: some Scene {
        WindowGroup {
            TabView(selection: $model.selectedTab) {
                Native5GHomeScreen().tabItem { Label("原生5G", systemImage: "antenna.radiowaves.left.and.right") }.tag(AppTab.home)
                Native5GCatalogScreen().id(model.profilesNavigationID).tabItem { Label("原生5G 配置", systemImage: "square.grid.2x2") }.tag(AppTab.profiles)
                Native5GHelpScreen().tabItem { Label("帮助", systemImage: "questionmark.circle") }.tag(AppTab.help)
            }
            .tint(CarrierStyle.accent)
            .environmentObject(model)
            .environmentObject(library)
            .onReceive(model.events) { event in library.record(event) }
        }
    }
}
