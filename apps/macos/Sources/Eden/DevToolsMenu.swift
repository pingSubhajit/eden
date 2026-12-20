import SwiftUI

/// The same choice in Settings and the View menu. The three shortcuts
/// stay on the same commands when their destination changes.
struct DeveloperMenu: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var packages = DevToolsPackages.shared

    var body: some View {
        let eligible = DevToolsPackages.eligiblePage(browser.active) != nil
        let inspector = packages.choice.inspector(for: browser.active)
        let page = browser.active?.isWeb == true
        if eligible, packages.choice.primary == .full {
            InspectorPicker(browser: browser)
        }
        Button(inspector.rawValue) { browser.toggleInspector() }
            .shortcut("view.inspector")
            .disabled(!page)
        Button("JavaScript Console") { browser.showConsole() }
            .shortcut("view.console")
            .disabled(!page)
        Button("Inspect Element") { browser.inspectElement() }
            .shortcut("view.inspect")
            .disabled(!page)
        if inspector == .full {
            Button("Web Inspector") { browser.toggleWebInspector() }.disabled(!page)
        }
        if let package = packages.choice.primary {
            Menu("Developer") {
                if package == .full {
                    Button("Developer Tools") { packages.open("devtools", in: browser) }
                    Button("Console") { packages.open("console", in: browser) }
                    Button("Inspect Element") { packages.open("pick", in: browser) }
                    Divider()
                }
                Button("Lighthouse") { packages.open("lighthouse", in: browser) }
                Button("Recorder") { packages.open("recorder", in: browser) }
                Button("Device Toolbar") { packages.open("device", in: browser) }
            }
            .disabled(!eligible)
        }
    }
}

private struct InspectorPicker: View {
    let browser: Browser
    @ObservedObject private var packages = DevToolsPackages.shared

    var body: some View {
        Picker("Inspect with", selection: Binding(
            get: { packages.choice.useFull },
            set: { packages.setInspector(full: $0, in: browser) }
        )) {
            Text("Web Inspector").tag(false)
            Text(DevToolsPackage.full.title).tag(true)
        }
    }
}

struct DevToolsPackageList: View {
    let browser: Browser
    @ObservedObject private var packages = DevToolsPackages.shared

    var body: some View {
        ForEach(DevToolsPackage.allCases) { package in
            Rule()
            if packages.removed.contains(package) {
                Line(package.title, "Removed. Restart Eden before installing again.") {
                    Pill("Restart") { Updater.shared.relaunch() }
                }
            } else if !package.bundled {
                Line(package.title, "Requires a signed build with developer tools.") { EmptyView() }
            } else {
                Line(package.title, packages.failures[package] ?? package.summary) {
                    if packages.choice.installed.contains(package) {
                        Pill("Remove") { packages.remove(package) }
                    } else {
                        Pill("Install", filled: true) { packages.install(package) }
                    }
                }
            }
        }
        if packages.choice.installed.count > 1 {
            Rule()
            Line("View › Developer uses") {
                Picker("Package", selection: Binding(
                    get: { packages.choice.primary ?? .lite },
                    set: { packages.select($0) }
                )) {
                    ForEach(DevToolsPackage.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().pickerStyle(.menu).fixedSize()
            }
        }
        if packages.choice.primary == .full {
            Rule()
            Line("Inspect with", "Inspector shortcuts and Inspect Element") {
                InspectorPicker(browser: browser).labelsHidden().pickerStyle(.menu).fixedSize()
            }
        }
    }
}
