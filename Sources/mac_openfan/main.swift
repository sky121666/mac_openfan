import AppKit

let fanApplicationDelegate = FanApplication()
NSApplication.shared.delegate = fanApplicationDelegate
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
