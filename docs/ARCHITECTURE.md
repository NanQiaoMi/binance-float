# 系统架构说明（ARCHITECTURE）

## 1. 分层架构与数据流

`binance-float` 采用单进程原生 macOS 架构，由 `AppModel` 作为中心状态协调器，连接交易所只读 API / WebSocket 行情流、本地持久化存储与 `NSPanel` + `SwiftUI` 界面层。

```mermaid
flowchart TD
    subgraph UI["界面与窗口层（AppKit + SwiftUI）"]
        SB["StatusBarController<br/>菜单栏图标与快捷菜单"] --> PC["PanelController<br/>NSPanel 悬浮窗（置顶/透明度/折叠）"]
        PC --> WV["WidgetView<br/>总权益 / 持仓列表 / 隐私模式"]
        WV --> SDV["SymbolDetailView & ChartView<br/>K 线与资产曲线渲染"]
        WV --> SV["SettingsView<br/>多渠道凭据导入与偏好设置"]
    end

    subgraph Core["核心业务与风控层"]
        AM["AppModel<br/>状态聚合与定时轮询调度"] --> RA["RiskAlertEngine & Anomaly<br/>风险率预警与异动检测"]
        AM --> MS["MarketStream<br/>WebSocket 实时行情流"]
    end

    subgraph Data["接口与本地持久化层"]
        BA["BinanceAPI.swift<br/>HMAC-SHA256 只读 REST"] --> AM
        OA["OKXAPI.swift<br/>OKX V5 只读 REST"] --> AM
        CR["Credentials.swift<br/>0600 权限本地凭据存储"] --> BA
        CR --> OA
        HS["HistoryStore & AnomalyHistoryStore<br/>净值曲线与异动历史"] --> AM
        ST["Settings.swift<br/>用户偏好设置"] --> AM
    end

    UI <--> Core
```

## 2. 核心模块说明

- **构建与打包（`build.sh`）**：不依赖 Xcode 工程文件或 Swift Package Manager，直接调用 `swiftc -O` 将 `Sources/*.swift` 编译为针对宿主架构（`arm64-apple-macos13.0` 或 `x86_64-apple-macos13.0`）的原生二进制，组装 `.app` Bundle 并执行临时 `codesign`。
- **只读接口与签名（`BinanceAPI.swift`、`OKXAPI.swift`）**：通过 `CryptoKit` 计算 HMAC-SHA256 请求签名，仅请求账户权益、持仓风险与服务器校时接口；网络层自动跟随 macOS 系统代理（`CFNetwork`）或自定义 HTTP 代理。
- **凭据安全（`Credentials.swift`）**：支持文本文件、剪贴板智能识别与手动输入，区分币安/OKX 及实盘/模拟盘凭据，落盘文件权限严格限制为 `0600`。
- **窗口与渲染（`PanelController.swift`、`WidgetView.swift`、`ChartView.swift`）**：基于 `NSPanel` 实现全屏空间上方悬浮、可调透明度磨砂玻璃质感、紧凑模式切换、逐位数字弹簧动画（`AnimatedNumberText.swift`）与一键隐私模糊模式。
