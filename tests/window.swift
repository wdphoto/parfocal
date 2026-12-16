// Match only the new test session. Never use a global close shortcut.
import Cocoa
guard CommandLine.arguments.count >= 3 else { exit(1) }
let label = CommandLine.arguments[1]
let action = CommandLine.arguments[2]
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.superlogical.rex")
guard apps.count == 1, let app = apps.first, AXIsProcessTrusted() else { exit(1) }
// Test-only AX bridge. Refuse to guess by position, title or process alone.
typealias WindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { exit(2) }
let windowID = unsafeBitCast(symbol, to: WindowID.self)
func number(_ window: AXUIElement) -> String {
    var id: CGWindowID = 0
    guard windowID(window, &id) == .success, id != 0 else { exit(2) }
    return String(id)
}
let base = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let inventory = base.appendingPathComponent("original-windows")
let pin = base.appendingPathComponent("fixture-window")
func get(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var v: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &v)
    return v
}
let ax = AXUIElementCreateApplication(app.processIdentifier)
guard let windows = get(ax, "AXWindows") as? [AXUIElement] else { exit(2) }
if action == "inventory" {
    let snapshot = [String(app.processIdentifier)] + windows.map(number)
    try snapshot.joined(separator: "\n").write(to: inventory, atomically: true, encoding: .utf8)
    exit(0)
}
let matches = windows.filter { (get($0, "AXTitle") as? String ?? "").hasSuffix(" - " + label) }
guard matches.count == 1, let window = matches.first else { exit(2) }
let id = number(window)
let identity = "\(app.processIdentifier):\(id):\(label)"
if action == "pin" {
    let old = try String(contentsOf: inventory, encoding: .utf8).components(separatedBy: "\n")
    guard old.first == String(app.processIdentifier), !old.dropFirst().contains(id),
          !FileManager.default.fileExists(atPath: pin.path) else { exit(2) }
    try identity.write(to: pin, atomically: true, encoding: .utf8)
    print(id)
    exit(0)
}
if FileManager.default.fileExists(atPath: inventory.path) {
    guard (try? String(contentsOf: pin, encoding: .utf8)) == identity else { exit(2) }
}
if action == "id" { print(id); exit(0) }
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
} else if action == "preset-fixture-frame" {
    // Read-only: choose a display that fits the larger preset and center a
    // different 1600×900 starting frame there. Output in AX coordinates.
    guard let top = NSScreen.screens.first?.frame.maxY,
          let area = NSScreen.screens.map(\.visibleFrame).first(where: { $0.width >= 1920 && $0.height >= 1080 })
    else { exit(6) }
    print(Int(floor(area.midX-800)), Int(floor(top-area.midY-450)), 1600, 900)
} else if action == "preset-ready" {
    let focused = get(ax, kAXFocusedWindowAttribute).map { CFEqual($0, window) } == true
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    let standard = (get(window, "AXFullScreen") as? Bool) == false &&
        (get(window, kAXSubroleAttribute) as? String) == "AXStandardWindow"
    guard focused, front, standard else {
        FileHandle.standardError.write(Data("Refusing resize test: focused=\(focused) front=\(front) standard=\(standard)\n".utf8))
        exit(7)
    }
} else if action == "preset-palette" {
    guard CommandLine.arguments.count == 4,
          NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
          let raw = get(ax, kAXFocusedWindowAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID()
    else { exit(8) }
    let dialog = raw as! AXUIElement
    func bounds(_ element: AXUIElement) -> CGRect? {
        guard let point = get(element,kAXPositionAttribute), let size = get(element,kAXSizeAttribute) else { return nil }
        var r = CGRect.zero
        guard AXValueGetValue(point as! AXValue,.cgPoint,&r.origin),
              AXValueGetValue(size as! AXValue,.cgSize,&r.size) else { return nil }
        return r
    }
    guard get(dialog,kAXSubroleAttribute) as? String == "AXSystemDialog",
          let pane = bounds(dialog), let workspace = bounds(window),
          workspace.contains(CGPoint(x:pane.midX,y:pane.midY)) else { exit(9) }
    func children(_ e: AXUIElement) -> [AXUIElement] { get(e,kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    let fields = children(dialog).flatMap(children).filter {
        get($0,kAXRoleAttribute) as? String == "AXTextArea" && get($0,kAXDescriptionAttribute) as? String == "Command Palette Search"
    }
    guard fields.count == 1 else { exit(8) }
    let title = CommandLine.arguments[3]
    guard ["Toggle Demo Mode (720p)","Toggle Recording Mode (1080p)"].contains(title) else { exit(8) }
    guard AXUIElementSetAttributeValue(fields[0], kAXValueAttribute as CFString, title as CFString) == .success
    else { exit(10) }
    Thread.sleep(forTimeInterval: 0.23)
    for _ in 0..<20 {
        let lists = children(dialog).flatMap(children).filter { get($0,kAXRoleAttribute) as? String == "AXList" }
        let rows = lists.flatMap(children).filter { get($0,kAXRoleAttribute) as? String == "AXRow" && get($0,kAXDescriptionAttribute) as? String == title }
        if rows.count == 1, let row = bounds(rows[0]), !row.isEmpty {
            let center = CGPoint(x:row.midX,y:row.midY)
            var hit: AXUIElement?
            func within(_ element: AXUIElement?, _ ancestor: AXUIElement, _ remaining: Int) -> Bool {
                guard let element = element, remaining > 0 else { return false }
                if CFEqual(element,ancestor) { return true }
                let parent = get(element,kAXParentAttribute)
                return within(parent.map { $0 as! AXUIElement },ancestor,remaining-1)
            }
            let hitStatus = AXUIElementCopyElementAtPosition(ax,Float(center.x),Float(center.y),&hit)
            guard pane.contains(center), workspace.contains(center), hitStatus == .success,
                  within(hit,rows[0],5),
                  let still = get(ax,kAXFocusedWindowAttribute), CFEqual(still,dialog),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  CGPreflightPostEventAccess(),
                  let move = CGEvent(mouseEventSource:nil,mouseType:.mouseMoved,mouseCursorPosition:center,mouseButton:.left),
                  let down = CGEvent(mouseEventSource:nil,mouseType:.leftMouseDown,mouseCursorPosition:center,mouseButton:.left),
                  let up = CGEvent(mouseEventSource:nil,mouseType:.leftMouseUp,mouseCursorPosition:center,mouseButton:.left)
            else {
                let role = hit.flatMap { get($0,kAXRoleAttribute) as? String } ?? "none"
                FileHandle.standardError.write(Data("Test click refused: hit=\(hitStatus.rawValue)/\(role) row=\(row) pane=\(pane) workspace=\(workspace)\n".utf8))
                exit(11)
            }
            down.setIntegerValueField(.mouseEventClickState,value:1)
            up.setIntegerValueField(.mouseEventClickState,value:1)
            move.post(tap:.cghidEventTap)
            Thread.sleep(forTimeInterval: 0.05)
            guard let again = get(ax,kAXFocusedWindowAttribute), CFEqual(again,dialog),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { exit(11) }
            down.post(tap:.cghidEventTap)
            Thread.sleep(forTimeInterval: 0.05)
            up.post(tap:.cghidEventTap)
            exit(0)
        }
        Thread.sleep(forTimeInterval: 0.05)
    }
    exit(12)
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
} else if action != "verify" {
    exit(2)
}
