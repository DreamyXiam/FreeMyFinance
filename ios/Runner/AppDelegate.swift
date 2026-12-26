import Flutter
import UIKit
import UserNotifications
#if canImport(WidgetKit)
import WidgetKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let quickActionChannelName = "org.freemyfinance.free_my_finance/ios_quick_action"
  private let homeWidgetChannelName = "org.freemyfinance.free_my_finance/home_widget"
  private let appIconsChannelName = "org.freemyfinance.free_my_finance/app_icons"
  private let autoCaptureChannelName = "org.freemyfinance.free_my_finance/auto_capture"
  private let appGroupSuiteName = "group.org.freemyfinance.free_my_finance"
  private let sharedImageFileName = "shared_bill_image.jpg"

  private var quickActionChannel: FlutterMethodChannel?
  private var homeWidgetChannel: FlutterMethodChannel?
  private var appIconsChannel: FlutterMethodChannel?
  private var autoCaptureChannel: FlutterMethodChannel?
  private var pendingQuickAction: String?
  private var pendingWidgetAction: String?
  private var pendingSharedImagePath: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }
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

  private func extractSharedImageToTemp(sourceHint: String?) -> String? {
    let fm = FileManager.default
    var imageData: Data?

    if sourceHint != "pasteboard",
       let container = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupSuiteName) {
      let staged = container.appendingPathComponent(sharedImageFileName)
      if let raw = try? Data(contentsOf: staged), !raw.isEmpty {
        imageData = raw
        try? fm.removeItem(at: staged)
      }
    }

    if imageData == nil, let pasted = UIPasteboard.general.image {
      imageData = pasted.jpegData(compressionQuality: 0.9)
    }

    guard let data = imageData, !data.isEmpty else { return nil }
    let fileName = "fmf_shared_\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
    let dest = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fileName)
    do {
      try data.write(to: dest, options: .atomic)
      return dest.path
    } catch {
      return nil
    }
  }

  private func dispatchSharedImage(_ path: String) {
    if let channel = autoCaptureChannel {
      DispatchQueue.main.async {
        channel.invokeMethod("onSharedImage", arguments: path)
      }
    } else {
      pendingSharedImagePath = path
    }
  }

  @discardableResult
  private func handleIncomingUrl(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "freemyfinance" else { return false }
    let action = url.host?.lowercased() ?? "home"
    if action == "share-image" {
      let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
      let sourceHint = comps?.queryItems?.first(where: { $0.name == "source" })?.value
      if let tempPath = extractSharedImageToTemp(sourceHint: sourceHint) {
        dispatchSharedImage(tempPath)
      } else {
        if let channel = quickActionChannel {
          DispatchQueue.main.async {
            channel.invokeMethod("onQuickAction", arguments: "scan")
          }
        } else {
          pendingQuickAction = "scan"
        }
      }
      return true
    }
    if action == "scan" || action == "capture" || action == "quick-scan" {
      if let channel = quickActionChannel {
        DispatchQueue.main.async {
          channel.invokeMethod("onQuickAction", arguments: "scan")
        }
      } else {
        pendingQuickAction = "scan"
      }
      return true
    }
    if action == "add" || action == "home" {
      if let channel = homeWidgetChannel {
        DispatchQueue.main.async {
          channel.invokeMethod("onWidgetAction", arguments: action)
        }
      } else {
        pendingWidgetAction = action
      }
      return true
    }
    return false
  }

  private func saveWidgetSnapshot(_ payload: [String: Any]) {
    let defaults = UserDefaults(suiteName: appGroupSuiteName) ?? UserDefaults.standard
    defaults.set(payload["balanceText"] as? String ?? "¥ --", forKey: "fmw_balanceText")
    defaults.set(payload["monthIncomeText"] as? String ?? "+¥0.00", forKey: "fmw_monthIncomeText")
    defaults.set(payload["monthExpenseText"] as? String ?? "-¥0.00", forKey: "fmw_monthExpenseText")
    defaults.set(payload["todayIncomeText"] as? String ?? "+¥0.00", forKey: "fmw_todayIncomeText")
    defaults.set(payload["todayExpenseText"] as? String ?? "-¥0.00", forKey: "fmw_todayExpenseText")
    defaults.set(payload["todayLabel"] as? String ?? "今日", forKey: "fmw_todayLabel")
    defaults.set(payload["budgetText"] as? String ?? "未设月预算", forKey: "fmw_budgetText")
    defaults.set(payload["budgetOverrun"] as? Bool ?? false, forKey: "fmw_budgetOverrun")
    defaults.set((payload["budgetProgress"] as? NSNumber)?.intValue ?? 0, forKey: "fmw_budgetProgress")
    defaults.set(payload["monthLabel"] as? String ?? "本月", forKey: "fmw_monthLabel")
    defaults.set((payload["bookkeepingDays"] as? NSNumber)?.intValue ?? 0, forKey: "fmw_bookkeepingDays")
    defaults.set((payload["entryCount"] as? NSNumber)?.intValue ?? 0, forKey: "fmw_entryCount")
    defaults.set(payload["updatedAtText"] as? String ?? "", forKey: "fmw_updatedAtText")
    #if canImport(WidgetKit)
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
    #endif
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    let channel = FlutterMethodChannel(
      name: quickActionChannelName,
      binaryMessenger: messenger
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

    let widgetChannel = FlutterMethodChannel(
      name: homeWidgetChannelName,
      binaryMessenger: messenger
    )
    widgetChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "updateSnapshot":
        if let payload = call.arguments as? [String: Any] {
          self.saveWidgetSnapshot(payload)
        }
        result(nil)
      case "consumeLaunchAction":
        let action = self.pendingWidgetAction
        self.pendingWidgetAction = nil
        result(action)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    homeWidgetChannel = widgetChannel

    let iconChannel = FlutterMethodChannel(
      name: appIconsChannelName,
      binaryMessenger: messenger
    )
    iconChannel.setMethodCallHandler { call, result in
      if call.method == "setLauncherIcon" {
        let args = call.arguments as? [String: Any]
        let index = (args?["index"] as? NSNumber)?.intValue ?? 1
        let targetName: String? = (index >= 2 && index <= 4) ? "AppIcon\(index)" : nil
        DispatchQueue.main.async {
          guard UIApplication.shared.supportsAlternateIcons else {
            result(index)
            return
          }
          if UIApplication.shared.alternateIconName == targetName {
            result(index)
            return
          }
          UIApplication.shared.setAlternateIconName(targetName) { error in
            if let error = error {
              result(
                FlutterError(
                  code: "ICON_SWITCH_FAILED",
                  message: error.localizedDescription,
                  details: nil
                )
              )
            } else {
              result(index)
            }
          }
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    appIconsChannel = iconChannel

    let captureChannel = FlutterMethodChannel(
      name: autoCaptureChannelName,
      binaryMessenger: messenger
    )
    captureChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "consumeSharedImage" {
        let path = self.pendingSharedImagePath
        self.pendingSharedImagePath = nil
        result(path)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    autoCaptureChannel = captureChannel
  }
}
