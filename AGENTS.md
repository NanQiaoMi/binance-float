# AGENTS.md — binance-float

## 项目定位

`binance-float`（币安 & OKX 仓位悬浮窗）是一个基于原生 macOS（SwiftUI + AppKit + CryptoKit + Combine）开发的桌面级加密货币合约持仓与浮动盈亏监控悬浮窗应用，支持币安 USDⓈ-M 合约与 OKX 永续合约的只读轮询、实时行情流、K 线/资产曲线渲染与异动提醒。

## 技术栈与约束

- **语言与平台**：Swift（`swiftc` 直接编译，最低目标 `macOS 13.0`），依赖系统框架 `AppKit`、`SwiftUI`、`Combine`、`CryptoKit`、`CFNetwork`、`UserNotifications`
- **第三方依赖**：**零第三方 Swift 包依赖**，通过 `./build.sh` 直接构建自包含 `.app` Bundle
- **安全与权限边界**：仅调用交易所只读接口（`GET`），严禁任何下单、划转或提币接口；API 凭据以 `0600` 权限保存在本机 Application Support 目录

## 目录结构

```text
binance-float/
├── build.sh                        # swiftc 编译、组装 .app Bundle 与临时签名脚本
├── Resources/                      # Info.plist、AppIcon.icns 等打包资源
├── Sources/                        # 核心 Swift 源码（flat 编译）
│   ├── main.swift                  # 进程入口与命令行自检参数分发
│   ├── AppDelegate.swift           # 应用生命周期与窗口/菜单栏初始化
│   ├── AppModel.swift              # 核心状态机、轮询调度与数据聚合
│   ├── BinanceAPI.swift            # 币安 USDⓈ-M 只读接口与 HMAC-SHA256 签名
│   ├── OKXAPI.swift                # OKX V5 只读接口与 HMAC-SHA256 签名
│   ├── MarketStream.swift          # WebSocket 实时行情流与断线重连
│   ├── Credentials.swift           # 密钥解析（文本/剪贴板/JSON）与 0600 加密存储
│   ├── Settings.swift              # 偏好设置持久化模型
│   ├── HistoryStore.swift          # 本地权益/净值历史曲线存储
│   ├── Anomaly.swift               # 异动检测模型与阈值判定
│   ├── AnomalyHistoryStore.swift   # 本地异动历史持久化
│   ├── RiskAlertEngine.swift       # 强平/风险率预警引擎
│   ├── PanelController.swift       # NSPanel 悬浮窗控制（置顶/透明度/收起）
│   ├── StatusBarController.swift   # 顶部菜单栏图标与快捷菜单
│   ├── WidgetView.swift            # 主悬浮窗界面
│   ├── SymbolDetailView.swift      # 标的行情与 K 线详情页
│   ├── ChartView.swift             # 平滑曲线与 Canvas 渲染组件
│   ├── SettingsView.swift          # 设置与凭据导入向导界面
│   ├── AnimatedNumberText.swift    # 逐位数字弹簧动画组件
│   ├── Theme.swift                 # 磨砂玻璃主题与配色规范
│   ├── Models.swift                # 持仓、账户、行情与错误类型定义
│   ├── LoginItem.swift             # macOS 开机自启（SMAppService）
│   └── SelfTest.swift              # 内置自检入口
├── Tools/                          # 独立辅助 Swift 脚本（截图预览/异动校验/图标生成等）
└── docs/                           # 视觉与功能设计文档、界面截图
```

## 常用命令

```bash
# 编译并打包 dist/币安仓位悬浮窗.app（自动识别 arm64 / x86_64）
./build.sh
```

## 项目禁忌与安全红线

1. **严禁引入交易/提币接口**：`BinanceAPI.swift` 与 `OKXAPI.swift` 仅允许使用只读查询接口，不得添加下单、撤单、划转或提币逻辑。
2. **严禁泄露真实凭据或个人资产数据**：禁止将 `config.json`、`bitance.txt` 或真实 API Key/Secret 提交至仓库；公开截图前需开启隐私模式或脱敏。
3. **文档同步更新**：新增模块、构建参数或变更目录职责时，必须在同一个 PR 内同步更新 `AGENTS.md` 与 `docs/ARCHITECTURE.md`。
