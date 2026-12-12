import AppKit

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--render-test") {
    RenderTest.run(Array(args[(i + 1)...]))
}
if let i = args.firstIndex(of: "--font-sheet"), i + 1 < args.count {
    RenderTest.fontSheet(args[i + 1])
}
if let i = args.firstIndex(of: "--ref-test"), i + 1 < args.count {
    RefTest.run(args[i + 1])
}
if let i = args.firstIndex(of: "--inspect"), i + 1 < args.count {
    RenderTest.inspect(args[i + 1])
}

// Self-test aid: report Objective-C exceptions (with the throwing stack) before AppKit swallows them.
if ProcessInfo.processInfo.environment["LEMMA_SELFTEST"] != nil,
   let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_setExceptionPreprocessor") {
    typealias Pre = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    typealias Set = @convention(c) (Pre) -> Pre?
    let set = unsafeBitCast(sym, to: Set.self)
    _ = set { raw in
        if let raw {
            let e = Unmanaged<NSException>.fromOpaque(raw).takeUnretainedValue()
            FileHandle.standardError.write("EXCEPTION \(e.name.rawValue): \(e.reason ?? "") \(e.userInfo ?? [:])\n\(Thread.callStackSymbols.prefix(60).joined(separator: "\n"))\n".data(using: .utf8)!)
        }
        return raw
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
