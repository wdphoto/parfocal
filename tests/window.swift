// Match only the new test session. Never use a global close shortcut.
import Cocoa
let label = CommandLine.arguments[1]
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.superlogical.rex").first,
      AXIsProcessTrusted() else { exit(1) }
func get(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var v: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &v)
    return v
}
let ax = AXUIElementCreateApplication(app.processIdentifier)
let windows = get(ax, "AXWindows") as? [AXUIElement] ?? []
let matches = windows.filter { (get($0, "AXTitle") as? String ?? "").hasSuffix(" - " + label) }
guard matches.count == 1, let window = matches.first else { exit(2) }
let action = CommandLine.arguments[2]
if action == "frame" {
    var point = CGPoint.zero, size = CGSize.zero
    guard let pos = get(window,"AXPosition"), let dim = get(window,"AXSize"),
          AXValueGetValue(pos as! AXValue,.cgPoint,&point), AXValueGetValue(dim as! AXValue,.cgSize,&size) else {exit(5)}
    if CommandLine.arguments.count == 7 {
        let v = CommandLine.arguments.dropFirst(3).map {Double($0)!}
        point = CGPoint(x:v[0],y:v[1]); size = CGSize(width:v[2],height:v[3])
        guard AXUIElementSetAttributeValue(window,"AXSize" as CFString,AXValueCreate(.cgSize,&size)!) == .success,
              AXUIElementSetAttributeValue(window,"AXPosition" as CFString,AXValueCreate(.cgPoint,&point)!) == .success else {exit(5)}
    }
    guard let screen = NSScreen.screens.first(where: {$0.frame.contains(CGPoint(x:point.x+size.width/2,y:NSScreen.screens[0].frame.height-point.y-size.height/2))}) else {exit(6)}
    let f = screen.visibleFrame
    print(Int(point.x),Int(point.y),Int(size.width),Int(size.height),Int(f.midX),Int(NSScreen.screens[0].frame.height-f.midY),Int(f.width),Int(f.height))
} else if action == "720p" {
    var size = CGSize(width:1280, height:720)
    guard AXUIElementSetAttributeValue(window, "AXSize" as CFString, AXValueCreate(.cgSize, &size)!) == .success else { exit(5) }
} else if action == "main" {
    guard (get(window, "AXMain") as? Bool) == true else { exit(4) }
} else if action == "short" || action == "tall" || action == "reset" {
    guard let value = get(window, "AXSize") else { exit(5) }
    var size = CGSize.zero
    guard AXValueGetValue(value as! AXValue, .cgSize, &size) else { exit(5) }
    if action != "reset" {
        print(size.height)
        size.height = action == "short" ? 740 : 1120
    } else {
        size.height = Double(CommandLine.arguments[3])!
    }
    guard AXUIElementSetAttributeValue(window, "AXSize" as CFString, AXValueCreate(.cgSize, &size)!) == .success else { exit(5) }
} else if action == "close" {
    guard let button = get(window, "AXCloseButton"),
          AXUIElementPerformAction(button as! AXUIElement, "AXPress" as CFString) == .success else { exit(3) }
}
