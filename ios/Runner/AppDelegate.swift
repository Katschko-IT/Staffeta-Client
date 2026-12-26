import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  // Push direkt über APNs, Gegenstück zu mobile_push_service.dart (docs/PUSH.md).
  private var pushChannel: FlutterMethodChannel?
  private var tokenRequests: [FlutterResult] = []
  private var pushToken: String?
  // Wie ACTIVE in Push.kt: bleibt über einen Neustart erhalten, damit eine
  // Meldung direkt nach dem Start nicht verloren geht.
  private let pushStateKey = "staffeta_push_state"
  private let pushStateOff = 0
  private let pushStateActive = 1
  /// Dart hat die Startadresse abgeholt; ab dann gehen Tipps direkt an Dart.
  private var pushStarted = false
  private var initialUrl: String?
  private var openConversation: String?

  private var pushState: Int {
    get { UserDefaults.standard.integer(forKey: pushStateKey) }
    set { UserDefaults.standard.set(newValue, forKey: pushStateKey) }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Erinnerung „Einwirkzeit abgelaufen“ auch bei geöffneter App anzeigen
    // (flutter_local_notifications, iOS-Einrichtung).
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "de.katschko.staffeta/push",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handlePush(call, result: result)
    }
    pushChannel = channel
    ChatMedia.register(with: engineBridge.applicationRegistrar.messenger())
    ChatBiometrics.register(with: engineBridge.applicationRegistrar.messenger())
  }

  private func handlePush(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getToken":
      pushState = pushStateActive
      tokenRequests.append(result)
      UIApplication.shared.registerForRemoteNotifications()
    case "deleteToken":
      pushState = pushStateOff
      UIApplication.shared.unregisterForRemoteNotifications()
      pushToken = nil
      answerTokenRequests(nil)
      removeDeliveredPushNotifications()
      result(nil)
    case "getInitialNotificationUrl":
      pushStarted = true
      result(initialUrl)
      initialUrl = nil
    case "setOpenConversation":
      openConversation = call.arguments as? String
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Nur bereits angezeigte Push-Meldungen entfernen; lokale Erinnerungen
  /// gehören flutter_local_notifications und bleiben stehen.
  private func removeDeliveredPushNotifications() {
    let center = UNUserNotificationCenter.current()
    center.getDeliveredNotifications { notifications in
      let identifiers = notifications
        .filter { $0.request.trigger is UNPushNotificationTrigger }
        .map { $0.request.identifier }
      if !identifiers.isEmpty {
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
      }
    }
  }

  private func answerTokenRequests(_ token: String?) {
    let requests = tokenRequests
    tokenRequests = []
    requests.forEach { $0(token) }
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    let changed = token != pushToken
    pushToken = token
    answerTokenRequests(token)
    if changed { pushChannel?.invokeMethod("onTokenRefresh", arguments: token) }
    super.application(
      application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  // Auch ohne Push-Berechtigung im Profil (Build ohne Signatur): dann kein Push.
  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    answerTokenRequests(nil)
    super.application(
      application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  // Nur Push behandeln; lokale Meldungen gehören flutter_local_notifications.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    guard notification.request.trigger is UNPushNotificationTrigger else {
      super.userNotificationCenter(
        center, willPresent: notification, withCompletionHandler: completionHandler)
      return
    }
    guard pushState == pushStateActive else {
      completionHandler([])
      return
    }
    let url = notification.request.content.userInfo["url"] as? String
    if let url = url, url == openConversation {
      completionHandler([])
    } else if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    guard response.notification.request.trigger is UNPushNotificationTrigger else {
      super.userNotificationCenter(
        center, didReceive: response, withCompletionHandler: completionHandler)
      return
    }
    // Dart öffnet damit nur Ziele aus resolveRoute.
    if let url = response.notification.request.content.userInfo["url"] as? String {
      if pushStarted {
        pushChannel?.invokeMethod("onNotificationUrl", arguments: url)
      } else {
        initialUrl = url
      }
    }
    completionHandler()
  }
}
