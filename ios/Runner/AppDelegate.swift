import Flutter
import UIKit
#if canImport(WidgetKit)
import WidgetKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let quickActionChannelName = "org.freemyfinance.free_my_finance/ios_quick_action"
  private let homeWidgetChannelName = "org.freemyfinance.free_my_finance/home_widget"
  private let appGroupSuiteName = "group.org.freemyfinance.free_my_finance"
  private var quickActionChannel: FlutterMethodChannel?
  private var homeWidgetChannel: FlutterMethodChannel?
  private var pendingQuickAction: String?
  private var pendingWidgetAction: String?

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
    let action = url.host?.lowercased() ?? "home"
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
  }
}
