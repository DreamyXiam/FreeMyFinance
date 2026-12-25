# iOS 桌面小组件接入说明（WidgetKit）

本目录已包含完整的 iOS WidgetKit 小组件代码（支持小号 `systemSmall` 与中号 `systemMedium` 两种尺寸）：

- `FinanceWidget.swift`：SwiftUI 小组件界面、时间线刷新与 `freemyfinance://add`、`freemyfinance://scan`、`freemyfinance://home` 快捷跳转
- `Info.plist`：WidgetKit 扩展声明
- `FinanceWidgetExtension.entitlements`：App Group 共享容器权限声明

> GitHub Actions（`.github/workflows/build.yml`）在 `macos-latest` 上构建未签名 `.ipa` 前会自动调用 `ios/scripts/add_widget_extension.rb` 将本目录挂接为 `FinanceWidgetExtension` Target 并打包进 `Runner.app/PlugIns/FinanceWidgetExtension.appex`，同时保持仓库内 `Runner.xcodeproj/project.pbxproj` 干净。

## 在 macOS / Xcode 中启用步骤

1. 使用 Xcode 打开 `ios/Runner.xcworkspace`。
2. 菜单 **File → New → Target → Widget Extension**，命名为 `FinanceWidgetExtension`（取消勾选 Include Configuration Intent），然后用本目录下的 `FinanceWidget.swift`、`Info.plist` 替换生成的文件。
3. 在 `Runner` 与 `FinanceWidgetExtension` 两个 Target 的 **Signing & Capabilities** 中同时添加 **App Groups**，填入：
   `group.org.freemyfinance.free_my_finance`
4. 编译签名并安装到 iPhone 后，长按桌面左上角 `+` 搜索 `FreeMyFinance` 即可添加桌面小组件。
