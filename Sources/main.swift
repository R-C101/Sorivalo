import Cocoa

if CommandLine.arguments.contains("--icon") {
    try writeIcon()
    try LaunchCue.wave().write(to: URL(fileURLWithPath: ".build/Launch.wav"))
    exit(0)
}

if CommandLine.arguments.contains("--render") {
    try styleSheet()
    exportSample(to: "Preview.png", overlay: false, width: 1320, height: 780)
    exportSample(to: ".build/overlay.png", overlay: true, width: 1280, height: 800)
    exit(0)
}
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = Rimlight()
    app.setActivationPolicy(.regular)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
