// Option-drag a checked Rex window from its bottom right corner about its center.
import Cocoa
let args = CommandLine.arguments
let id = CGWindowID(args[1])!
let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
func bounds() -> CGRect? {
    let list = CGWindowListCopyWindowInfo(.optionIncludingWindow,id) as? [[String:Any]]
    guard let row=list?.first, row["kCGWindowOwnerPID"] as? pid_t == pid,
          row["kCGWindowOwnerName"] as? String == "Rex" else {return nil}
    return CGRect(dictionaryRepresentation:row["kCGWindowBounds"] as! CFDictionary)
}
guard let frame=bounds(),frame.width==1280,frame.height==720,AXIsProcessTrusted(),
      let saved=CGEvent(source:nil)?.location else {exit(2)}
let origin=CGPoint(x:frame.maxX-5,y:frame.maxY-5)
let target=frame.insetBy(dx:-320,dy:-180)
var hit:AXUIElement?
guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(),Float(origin.x),Float(origin.y),&hit) == .success,let element=hit else {exit(3)}
var owner:pid_t=0
AXUIElementGetPid(element,&owner)
guard owner==pid else {exit(4)}
func send(_ type:CGEventType,_ p:CGPoint) {
    let e=CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:p,mouseButton:.left)!
    e.flags = .maskAlternate; e.post(tap:.cghidEventTap)
}
func perform() {
    var p=origin
    send(.mouseMoved,p); usleep(40000)
    send(.leftMouseDown,p)
    defer {send(.leftMouseUp,p);usleep(80000);CGWarpMouseCursorPosition(saved)}
    let start=ProcessInfo.processInfo.systemUptime
    for i in 1...90 {
        let f = (1-cos(Double.pi*Double(i)/90))/2
        p=CGPoint(x:origin.x+round(320*f),y:origin.y+round(180*f))
        let delay=start+Double(i)/60-ProcessInfo.processInfo.systemUptime
        if delay>0 {Thread.sleep(forTimeInterval:delay)}
        send(.leftMouseDragged,p)
        if i%15==0 {print(i,bounds() ?? .zero)}
    }
    usleep(120000)
    for _ in 0..<3 {
        guard let live=bounds(),live != target else {break}
        let dx=target.maxX-live.maxX, dy=target.maxY-live.maxY
        guard abs(dx)<16, abs(dy)<16 else {break}
        p.x+=dx; p.y+=dy; send(.leftMouseDragged,p); usleep(70000)
    }
}
perform();usleep(150000)
print("end",bounds() ?? .zero)
guard bounds()==target else {exit(5)}
