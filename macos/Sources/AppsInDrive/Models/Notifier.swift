import AppKit
import UserNotifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
  var onShow: (() -> Void)?
  private var asked = false

  private var center: UNUserNotificationCenter? {
    Bundle.main.bundleIdentifier == nil ? nil : .current()
  }

  static var appIsInFront: Bool {
    NSApp.isActive && NSApp.windows.contains { $0.isKeyWindow && $0.isVisible && $0.canBecomeMain }
  }

  func askOnce() {
    guard !asked, let center else { return }
    asked = true
    center.delegate = self
    center.requestAuthorization(options: [.alert]) { _, _ in }
  }

  func post(id: String, title: String, body: String) {
    guard let center else { return }
    center.delegate = self
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.threadIdentifier = id
    content.interruptionLevel = .active
    center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    Task { @MainActor in
      NSApp.activate()
      self.onShow?()
    }
    completionHandler()
  }
}
