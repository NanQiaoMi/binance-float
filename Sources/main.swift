import AppKit
import Darwin

// Development flags are mapped to environment variables before AppModel is created.
let arguments = CommandLine.arguments
if arguments.contains("--testnet") { setenv("BNF_TESTNET", "1", 1) }
if arguments.contains("--compact") { setenv("BNF_COMPACT", "1", 1) }
if arguments.contains("--privacy") { setenv("BNF_PRIVACY", "1", 1) }
if arguments.contains("--expand") { setenv("BNF_EXPAND", "1", 1) }

if arguments.contains("--login-on") {
    let ok = LoginItem.setEnabled(true)
    print(ok ? "开机自启已开启：\(LoginItem.plistURL.path)" : "开机自启写入失败：\(LoginItem.plistURL.path)")
    exit(ok ? 0 : 1)
}
if arguments.contains("--login-off") {
    let ok = LoginItem.setEnabled(false)
    print(ok ? "开机自启已关闭" : "开机自启关闭失败")
    exit(ok ? 0 : 1)
}

if arguments.contains("--selftest") {
    final class ResultBox {
        var code: Int32 = 1
    }
    let box = ResultBox()
    let semaphore = DispatchSemaphore(value: 0)
    Task.detached {
        box.code = await SelfTest.run()
        semaphore.signal()
    }
    semaphore.wait()
    exit(box.code)
}

// Single-instance guard: the second launch just asks the running widget to show itself.
let instanceLockPath = "/tmp/com.mimi.binancefloat-\(getuid()).lock"
let instanceLockFD: Int32 = open(instanceLockPath, O_CREAT | O_RDWR, 0o600)

if instanceLockFD >= 0 && flock(instanceLockFD, LOCK_EX | LOCK_NB) != 0 {
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("com.mimi.binancefloat.activate"),
        object: nil,
        userInfo: ["settings": arguments.contains("--settings")],
        deliverImmediately: true
    )
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
