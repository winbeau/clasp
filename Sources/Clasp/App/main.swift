import AppKit

// 文字识别的辅助进程：只识别一张图就退出，不启动界面（原因见 TextRecognizer）。
let arguments = CommandLine.arguments
if let flag = arguments.firstIndex(of: TextRecognizer.helperFlag), arguments.count > flag + 1 {
    exit(TextRecognizer.runHelper(imagePath: arguments[flag + 1]))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
