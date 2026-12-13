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
                HomeScreen().tabItem { Label("一键", systemImage: "bolt.fill") }.tag(AppTab.home)
                InstallWizardScreen().id(model.installationNavigationID).tabItem { Label("安装配置", systemImage: "square.and.arrow.down") }.tag(AppTab.installation)
                ProfilesScreen().id(model.profilesNavigationID).tabItem { Label("配置目录", systemImage: "square.grid.2x2") }.tag(AppTab.profiles)
                GuideScreen().tabItem { Label("帮助", systemImage: "questionmark.circle") }.tag(AppTab.help)
            }
            .tint(CarrierStyle.accent)
            .environmentObject(model)
            .environmentObject(library)
            .onReceive(model.events) { event in library.record(event) }
        }
    }
}
