import Cocoa

struct Saved: Codable {
    let original: CGRect
    let height: Int
}
func recordingFrame(_ area: CGRect, height: Int = 1080) -> CGRect {
    let unit = floor(min(CGFloat(height) / 9, area.width / 16, area.height / 9))
    return CGRect(x: floor(area.midX - 8 * unit), y: floor(area.midY - 4.5 * unit), width: 16 * unit, height: 9 * unit)
}

struct Failure: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = s } }
func read(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}
func ordinaryWindow(_ w: AXUIElement) -> Bool {
    read(w, kAXRoleAttribute) as? String == "AXWindow" &&
    read(w, kAXSubroleAttribute) as? String == "AXStandardWindow" &&
    read(w, "AXFullScreen") as? Bool == false &&
    read(w, kAXModalAttribute) as? Bool == false &&
    read(w, kAXMinimizedAttribute) as? Bool == false
}

func matchingWindowNumber(_ candidates: [(id: CGWindowID, title: String?)], title: String?) -> CGWindowID? {
    if let title = title, !title.isEmpty {
        let matches = candidates.filter { $0.title == title }
        if matches.count == 1 { return matches[0].id }
    }
    // WindowServer may redact titles. Only use bounds alone when there is no competing window.
    if candidates.count == 1, candidates[0].title == nil { return candidates[0].id }
    return nil
}

func windowNumber(pid: pid_t, frame: CGRect, title: String?) -> CGWindowID? {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    let candidates: [(id: CGWindowID, title: String?)] = (windows as? [[String: Any]] ?? []).compactMap { info in
        guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
              info[kCGWindowLayer as String] as? Int == 0,
              let bounds = info[kCGWindowBounds as String] as? [String: Any],
              CGRect(dictionaryRepresentation: bounds as CFDictionary) == frame,
              let id = info[kCGWindowNumber as String] as? CGWindowID else { return nil }
        return (id, info[kCGWindowName as String] as? String)
    }
    return matchingWindowNumber(candidates, title: title)
}

func frame(_ w: AXUIElement) throws -> CGRect {
    var r = CGRect.zero
    guard let p = read(w, kAXPositionAttribute), let s = read(w, kAXSizeAttribute),
          AXValueGetValue(p as! AXValue, .cgPoint, &r.origin), AXValueGetValue(s as! AXValue, .cgSize, &r.size)
    else { throw Failure("Cannot read window frame") }
    return r
}
func apply(_ rect: CGRect, to w: AXUIElement) throws {
    var r = rect
    for _ in 0..<3 {
        guard AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &r.size)!) == .success,
              AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &r.origin)!) == .success
        else { throw Failure("Window resize refused") }
        Thread.sleep(forTimeInterval: 0.06)
        if try frame(w) == rect { return }
    }
    throw Failure("Rex did not accept the exact frame")
}
func run() throws {
    let args = CommandLine.arguments
    guard AXIsProcessTrusted() else { throw Failure("Recording mode needs macOS Accessibility access") }
    let height = args.count == 4 ? Int(args[3]) ?? 0 : 1080
    guard (3...4).contains(args.count), [720,1080].contains(height), let app = NSWorkspace.shared.frontmostApplication,
          app.bundleIdentifier == "com.superlogical.rex", app.processIdentifier == Int32(args[1]),
          let launch = app.launchDate else { throw Failure("Focus the initiating Rex app") }
    let ax = AXUIElementCreateApplication(app.processIdentifier)
    guard let raw = read(ax, kAXFocusedWindowAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID()
    else { throw Failure("No focused window") }
    let w = raw as! AXUIElement
    guard ordinaryWindow(w) else { throw Failure("Use an ordinary Rex workspace outside full screen") }
    let identifier = read(w, kAXIdentifierAttribute)
    let legacyID = identifier as? String
    if identifier != nil,
       legacyID?.range(of: #"^session-AppWindow-[0-9]+$"#, options: .regularExpression) == nil {
        throw Failure("The focused window is not a Rex workspace")
    }
    // Some ordinary Rex windows no longer expose AXIdentifier. Do not substitute
    // a title, frame, or server tab ID for the native window's identity.
    let title = read(w, kAXTitleAttribute) as? String
    if legacyID == nil {
        guard let title = title, !title.isEmpty, read(w, "AXFullScreenButton") != nil
        else { throw Failure("Cannot identify a resizable Rex workspace") }
    }
    for attribute in [kAXSizeAttribute, kAXPositionAttribute] {
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(w, attribute as CFString, &settable) == .success, settable.boolValue
        else { throw Failure("Rex window frame is not writable") }
    }
    let current = try frame(w)
    guard let top = NSScreen.screens.first?.frame.maxY else { throw Failure("No display") }
    let areas = NSScreen.screens.map { screen -> CGRect in
        var area = screen.visibleFrame; area.origin.y = top - area.maxY; return area
    }
    func overlap(_ a: CGRect) -> CGFloat { let r = a.intersection(current); return r.isEmpty ? 0 : r.width * r.height }
    guard let area = areas.max(by: { overlap($0) < overlap($1) }), overlap(area) > 0 else { throw Failure("No matching display") }
    let stateDir = URL(fileURLWithPath: args[2])
    let prefix = "\(launch.timeIntervalSince1970)-"
    func stateFile(_ id: String) -> URL { stateDir.appendingPathComponent(prefix + id + ".json") }
    let id: String
    // Finish any toggle saved under the old identifier before using the new key.
    if let legacyID = legacyID, FileManager.default.fileExists(atPath: stateFile(legacyID).path) {
        id = legacyID
    } else if let number = windowNumber(pid: app.processIdentifier, frame: current, title: title) {
        id = "cg-window-\(number)"
    } else if let legacyID = legacyID {
        id = legacyID
    } else {
        throw Failure("Could not uniquely match the focused Rex workspace to a native window")
    }
    let file = stateFile(id)
    var saved: Saved?
    if FileManager.default.fileExists(atPath: file.path) {
        let data = try Data(contentsOf: file)
        let decoder = JSONDecoder()
        if let state = try? decoder.decode(Saved.self, from: data) {
            saved = state
        } else {
            // Earlier 1080p-only shortcuts stored just the original frame.
            saved = Saved(original: try decoder.decode(CGRect.self, from: data), height: 1080)
        }
    }
    let restoring = saved?.height == height
    let target = restoring ? saved!.original : recordingFrame(area, height: height)
    print("\(prefix)\(id): \(current) -> \(target)")
    guard areas.contains(where: { $0.intersects(target) }) else { throw Failure("Reconnect original display to restore") }
    guard let still = read(ax, kAXFocusedWindowAttribute), CFEqual(still, w), app.isActive,
          ordinaryWindow(w), try frame(w) == current else { throw Failure("Focus or window frame changed") }
    let next = try JSONEncoder().encode(Saved(original: saved?.original ?? current, height: height))
    if saved == nil { try next.write(to: file, options: .withoutOverwriting) }
    do {
        try apply(target, to: w)
        if restoring { try FileManager.default.removeItem(at: file) }
        else if saved != nil { try next.write(to: file, options: .atomic) }
    } catch {
        try apply(current, to: w)
        if saved == nil { try FileManager.default.removeItem(at: file) }
        throw error
    }
}
if CommandLine.arguments.last == "--test" {
    precondition(recordingFrame(CGRect(x:-2560,y:-565,width:2560,height:1440)) == CGRect(x:-2240,y:-385,width:1920,height:1080))
    precondition(recordingFrame(CGRect(x:0,y:33,width:1512,height:949)).size == CGSize(width:1504,height:846))
    precondition(recordingFrame(CGRect(x:-2560,y:-565,width:2560,height:1440), height:720) == CGRect(x:-1920,y:-205,width:1280,height:720))
    precondition(matchingWindowNumber([(1, ""), (2, "Workspace")], title: "Workspace") == 2)
    precondition(matchingWindowNumber([(1, nil)], title: "Workspace") == 1)
    precondition(matchingWindowNumber([(1, nil), (2, nil)], title: "Workspace") == nil)
    precondition(matchingWindowNumber([(1, "Workspace"), (2, "Workspace")], title: "Workspace") == nil)
    precondition(matchingWindowNumber([(1, "Settings")], title: "Workspace") == nil)
    print("geometry and window matching passed")
} else {
    do { try run() } catch { FileHandle.standardError.write(Data("\(error)\n".utf8)); exit(1) }
}
