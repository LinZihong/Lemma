import AppKit

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--render-test") {
    RenderTest.run(Array(args[(i + 1)...]))
}
if let i = args.firstIndex(of: "--inspect"), i + 1 < args.count {
    RenderTest.inspect(args[i + 1])
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
