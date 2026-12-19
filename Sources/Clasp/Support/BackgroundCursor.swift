import AppKit

/// 让本应用在不是前台应用时也能改光标。
///
/// 贴图是不激活应用的浮动面板：鼠标移到它上面时，前台仍然是用户正在用的那个应用，
/// 系统默认只听前台应用的光标设置，文字上的 I 形光标就出不来。
/// 窗口服务器有一个连接属性可以放开这一点（Chromium 等也在用）。它不是公开接口，
/// 所以运行时查符号，查不到就什么都不做，只是光标不变。
enum BackgroundCursor {
    static func enable() {
        typealias Connection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let handle = dlopen(nil, RTLD_NOW),
              let connection = dlsym(handle, "_CGSDefaultConnection"),
              let setProperty = dlsym(handle, "CGSSetConnectionProperty") else { return }
        let id = unsafeBitCast(connection, to: Connection.self)()
        _ = unsafeBitCast(setProperty, to: SetProperty.self)(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}
