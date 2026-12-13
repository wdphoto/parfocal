// Capture exactly one verified demo window, not a screen rectangle. macOS 15+.
import Cocoa
import ScreenCaptureKit
import AVFoundation

func get(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
    var v: CFTypeRef?
    AXUIElementCopyAttributeValue(e, key as CFString, &v)
    return v
}
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8)); exit(1)
}
func button(_ e: AXUIElement, _ depth: Int = 0) -> AXUIElement? {
    if depth > 4 { return nil }
    if get(e,"AXRole") as? String == "AXButton",
       let d = get(e,"AXDescription") as? String, ["Hide Sidebar","Show Sidebar"].contains(d) { return e }
    for child in get(e,"AXChildren") as? [AXUIElement] ?? [] {
        if let found = button(child,depth+1) { return found }
    }
    return nil
}
final class Output: NSObject, SCRecordingOutputDelegate {
    func recordingOutputDidStartRecording(_ output: SCRecordingOutput) { print("recording"); fflush(stdout) }
    func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) { exit(0) }
    func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: Error) { fail(error.localizedDescription) }
}
@main struct Recorder {
    static func main() async throws {
        _ = NSApplication.shared
        let args = CommandLine.arguments
        guard args.count==3, !args[1].isEmpty, AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier:"com.superlogical.rex").first else { fail("Need Rex, Accessibility and screen recording access") }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        let windows = (get(ax,"AXWindows") as? [AXUIElement] ?? []).filter { (get($0,"AXTitle") as? String ?? "").hasSuffix(" - " + args[1]) }
        guard windows.count==1, let win=windows.first, let title=get(win,"AXTitle") as? String else { fail("No unique demo window") }
        if args[2]=="sidebar" || args[2]=="restore" {
            guard let b=button(win), let d=get(b,"AXDescription") as? String else {fail("Unknown sidebar state")}
            if d == (args[2]=="sidebar" ? "Hide Sidebar" : "Show Sidebar") {
                guard AXUIElementPerformAction(b,"AXPress" as CFString) == .success else {fail("Sidebar action failed")}
                print("changed")
            } else { print("unchanged") }
            return
        }
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        let matches = content.windows.filter {
            let same = ProcessInfo.processInfo.environment["PARFOCAL_WINDOW"] == String($0.windowID)
            return $0.owningApplication?.processID==app.processIdentifier && (ProcessInfo.processInfo.environment["PARFOCAL_WINDOW"] == nil ? $0.title==title : same) && $0.windowLayer==0
        }
        guard matches.count==1, let target=matches.first else {fail("Cannot identify demo by exact title")}
        if args[2] == "id" { print(target.windowID); return }
        if let expected = ProcessInfo.processInfo.environment["PARFOCAL_WINDOW"], expected != String(target.windowID) { fail("Physical window changed") }
        let filter = SCContentFilter(desktopIndependentWindow:target)
        let config = SCStreamConfiguration()
        config.width=Int(filter.contentRect.width)*2; config.height=Int(filter.contentRect.height)*2
        if ProcessInfo.processInfo.environment["PARFOCAL_DRAG"] == "1" {
            config.scalesToFit=true; config.preservesAspectRatio=false
        }
        config.showsCursor=false; config.capturesAudio=false; config.captureMicrophone=false
        config.ignoreShadowsSingleWindow=true; config.minimumFrameInterval=CMTime(value:1,timescale:60)
        let stream = SCStream(filter:filter,configuration:config,delegate:nil)
        let options = SCRecordingOutputConfiguration()
        options.outputURL=URL(fileURLWithPath:args[2]); options.outputFileType = .mov
        let delegate=Output()
        let output=SCRecordingOutput(configuration:options,delegate:delegate)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        _ = await Task.detached { readLine() }.value
        try await stream.stopCapture()
        withExtendedLifetime(delegate) { RunLoop.current.run(until:Date(timeIntervalSinceNow:4)) }
    }
}
