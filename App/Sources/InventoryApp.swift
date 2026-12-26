import SwiftUI
import UIKit
import InventoryCore
import UserNotifications

@main
struct InventoryApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()
    @StateObject private var ui = UIState()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(ui)
                .onOpenURL { ui.incoming($0, store: store) }
                // A tap that started the app waits in `ReminderTap` until this screen is there.
                .onReceive(ReminderTap.shared.$waiting.receive(on: DispatchQueue.main)) { waiting in
                    guard waiting else { return }
                    ReminderTap.shared.waiting = false
                    ui.tab = .lookAfter
                }
                .onChange(of: phase) { _, p in
                    if p == .active { store.load(); Reminders.plan(store); HandoffInbox.check(store: store, ui: ui); Task { await RatesWatch.sweep() }; Snapshots.yearly(store) }
                    if p == .background { Reminders.plan(store) }
                }
                .task {
                    Reminders.plan(store); HandoffInbox.check(store: store, ui: ui); await RatesWatch.sweep()
                    try? await Task.sleep(nanoseconds: 4_000_000_000); Snapshots.yearly(store)
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    // 🚨 Keep the forms WITH a completion handler, answered on the screen's thread: the `async` forms may answer from
    // another thread, and iOS stops the app for that.
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        DispatchQueue.main.async { completionHandler([.banner, .sound]) }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            ReminderTap.shared.waiting = true
            completionHandler()
        }
    }
}

/// What the screens share: the tab, the thing being made or changed, the toast.
@MainActor
final class UIState: ObservableObject {
    enum Tab: Hashable { case inventory, rooms, lookAfter, settings }
    @Published var tab: Tab = .inventory
    /// A thing open on its page (new or changed).
    @Published var editing: ThingDraft?
    /// The Order Journey hand-over waiting for its thing to be saved; cleared only after Save, so Cancel loses nothing.
    var handoffBoard: String?
    func handoffSaved() {
        guard let name = handoffBoard else { return }
        UIPasteboard(name: UIPasteboard.Name(name), create: false)?.items = []
        handoffBoard = nil
    }
    @Published var toast: Toast?
    @Published var scanning = false
    @Published var walking = false
    /// A backup file opened with the app, waiting in Settings.
    @Published var pendingFile: URL?

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var colour: Color = Theme.rooms
        var undo: (() -> Void)?
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }
    func say(_ text: String, colour: Color = Theme.rooms, undo: (() -> Void)? = nil) {
        let t = Toast(text: text, colour: colour, undo: undo)
        toast = t
        Task { try? await Task.sleep(nanoseconds: 5_000_000_000); if toast?.id == t.id { toast = nil } }
    }

    /// Opens a thing he has.
    func open(_ id: String, store: Store) {
        guard let t = store.thing(id) else { return }
        editing = ThingDraft(thing: t, isNew: false)
    }
    /// Starts a new thing, already filled in (by the camera, a receipt, Order Journey).
    func startNew(_ t: Thing, files: [NewFile] = [], store: Store) {
        for f in files { store.writeFile(f) }
        editing = ThingDraft(thing: t, isNew: true)
    }

    /// A label link, a hand-over from Order Journey, or a file opened with the app.
    func incoming(_ url: URL, store: Store) {
        if let code = Labels.code(from: url) {
            if let t = store.data.liveThings.first(where: { $0.labelCode.uppercased() == code }) { tab = .inventory; open(t.id, store: store) }
            else { say("No thing has the label \(code).", colour: Theme.warn) }
            return
        }
        if url.scheme?.lowercased() == Labels.scheme, url.host?.lowercased() == "add-thing" { HandoffInbox.check(store: store, ui: self, asked: true); return }
        if url.isFileURL { pendingFile = url; tab = .settings }
    }
}

/// A thing on its page: changed on a copy, saved with Save.
struct ThingDraft: Identifiable {
    var id: String { thing.id }
    var thing: Thing
    var isNew: Bool
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ui: UIState

    var body: some View {
        TabView(selection: $ui.tab) {
            Tab("Inventory", systemImage: "list.bullet.rectangle.fill", value: UIState.Tab.inventory) { InventoryScreen() }
                .accessibilityIdentifier("tab-inventory")
            Tab("Rooms", systemImage: "house.fill", value: UIState.Tab.rooms) { RoomsScreen() }
                .accessibilityIdentifier("tab-rooms")
            Tab("Look after", systemImage: "wrench.and.screwdriver.fill", value: UIState.Tab.lookAfter) { LookAfterScreen() }
                .badge(LookAfter.items(store.data, days: 0).count)
                .accessibilityIdentifier("tab-lookafter")
            Tab("Settings", systemImage: "gearshape.fill", value: UIState.Tab.settings) { SettingsScreen() }
                .accessibilityIdentifier("tab-settings")
        }
        .tint(Theme.tint(tabColour))
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 60) }
        .sheet(item: $ui.editing) { d in ThingPage(draft: d) }
        .fullScreenCover(isPresented: $ui.scanning) { ScanScreen() }
        .fullScreenCover(isPresented: $ui.walking) { RoomWalkScreen() }
    }
    private var tabColour: Color {
        switch ui.tab { case .inventory: Theme.inventory; case .rooms: Theme.rooms; case .lookAfter: Theme.lookAfter; case .settings: Theme.settingsMain }
    }
}

/// A short message at the bottom, with Undo when a change can be taken back.
struct ToastView: View {
    @EnvironmentObject var ui: UIState
    var body: some View {
        if let t = ui.toast {
            HStack(spacing: 10) {
                Text(t.text).font(.subheadline.weight(.semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                if let undo = t.undo {
                    Button("Undo") { undo(); ui.toast = nil }.font(.subheadline.bold()).foregroundStyle(.white).accessibilityIdentifier("toast-undo")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(t.colour, in: Capsule())
            .padding(.horizontal, 16)
            .accessibilityIdentifier("toast")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
