import AppKit
import AppsInDriveCore
import UserNotifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
  var onShow: (() -> Void)?
  var onAction: ((NotificationAction, UUID) -> Void)?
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
    center.setNotificationCategories(
      Set(NotificationActions.all.map { category in
        UNNotificationCategory(
          identifier: category.id,
          actions: category.actions.map { UNNotificationAction(identifier: $0.rawValue, title: $0.title, options: [.foreground]) },
          intentIdentifiers: [])
      }))
    center.requestAuthorization(options: [.alert]) { _, _ in }
  }

  func post(id: String, title: String, body: String, taskID: UUID? = nil, category: NotificationCategory? = nil) {
    guard let center else { return }
    center.delegate = self
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.threadIdentifier = id
    if let category { content.categoryIdentifier = category.id }
    if let taskID { content.userInfo = ["task": taskID.uuidString] }
    content.interruptionLevel = .active
    center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let action = NotificationAction(rawValue: response.actionIdentifier)
    let taskID = (response.notification.request.content.userInfo["task"] as? String).flatMap(UUID.init(uuidString:))
    Task { @MainActor in
      NSApp.activate()
      if let action, let taskID { self.onAction?(action, taskID) } else { self.onShow?() }
    }
    completionHandler()
  }
}
