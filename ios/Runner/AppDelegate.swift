import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let quickActionChannelName = "org.freemyfinance.free_my_finance/ios_quick_action"
  private var quickActionChannel: FlutterMethodChannel?
  private var pendingQuickAction: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL {
      handleIncomingUrl(url)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if handleIncomingUrl(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  @discardableResult
  private func handleIncomingUrl(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "freemyfinance" else { return false }
    let action = url.host?.lowercased() ?? "scan"
    if action == "scan" || action == "capture" {
      if let channel = quickActionChannel {
        DispatchQueue.main.async {
          channel.invokeMethod("onQuickAction", arguments: "scan")
        }
      } else {
        pendingQuickAction = "scan"
      }
      return true
    }
    return false
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: quickActionChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "consumePendingAction" {
        let action = self.pendingQuickAction
        self.pendingQuickAction = nil
        result(action)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    quickActionChannel = channel
  }
}
