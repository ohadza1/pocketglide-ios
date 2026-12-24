#!/bin/bash
# Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 6 -emit-module -emit-library -module-name CellUse Sources/CellUse/*.swift -o "$tmp/libCellUse.dylib" -emit-module-path "$tmp/CellUse.swiftmodule"
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
import CoreGraphics
import CellUse
precondition(AgentReply(["type":"computer.ink","tool":"text1","text":"  Hello  world  "]) == .say("Hello world"))
precondition(AgentReply(["type":"computer.text","text":"typed input"]) == nil)
precondition(AgentReply(["type":"computer.ink","tool":"pen","text":"ignore"]) == nil)
precondition(AgentReply(["type":"computer.ink","tool":"text1","text":" "]) == nil)
precondition(AgentReply(["type":"computer.ink","tool":"text1","text":String(repeating:"a",count:2049)]) == nil)
precondition(AgentReply(["type":"annotations.clear"]) == .clear)
var replies = ReplyHistory()
precondition(replies.accept(.say("שלום"),arrival:1))
precondition(!replies.accept(.say("שלום"),arrival:2))
precondition(replies.accept(.clear,arrival:3))
precondition(replies.current == nil && replies.entries.count == 1)
precondition(replies.accept(.say("שלום"),arrival:6))
for i in 1...30 { _ = replies.accept(.say("Item \(i)"),arrival:Double(i+10)) }
precondition(replies.entries.count == 24 && replies.entries.last?.text == "Item 30")
var labels = ReplyHistory()
for i in 1...60 {
    let line = "Reply " + String(i / 2)
    precondition(labels.accept(.say(line),arrival:Double(i)/10,textOnly:true))
    precondition(!labels.accept(.clear,arrival:Double(i)/10,textOnly:true))
    precondition(labels.current == line)
}
precondition(labels.entries.count == 24)
precondition(labels.accept(.clear,arrival:0) && labels.current == nil)
print("Reply recognition, canvas clears, repeated text, privacy, pause and history limits passed")
var cursor = GlideCursor(width:720,height:1500)
@MainActor func check(_ json:String, _ expected:PhoneAction?) throws {
    let command = try JSONSerialization.jsonObject(with:Data(json.utf8)) as! [String:Any]
    let result = try cursor.decode(command)
    precondition(result == expected)
}
@MainActor func rejected(_ body:[String:Any]) {
    do { _ = try cursor.decode(body); fatalError("Unexpectedly accepted command") } catch {}
}
rejected(["type":"computer.click"])
try check(#"{"type":"computer.move","x":{"absolute":340},"y":750}"#,nil)
try check(#"{"type":"computer.click","x":{"relative":20}}"#,.tap(x:0.5,y:0.5))
try check(#"{"type":"computer.text","text":"hello"}"#,.typeText("hello"))
try check(#"{"type":"computer.scroll","dy":-5}"#,.swipe(fromX:0.5,fromY:0.55,toX:0.5,toY:1.0-0.55,duration:0.35))
for delta in [1.0, 5.0, 100.0, -100.0] {
    guard case let .swipe(_, start, _, end, _) = try cursor.decode(["type":"computer.scroll","dy":delta]) else { fatalError() }
    precondition((end > start) == (delta > 0))
    precondition(abs(abs(end-start) - (abs(delta) == 1 ? 0.08 : abs(delta) == 5 ? 0.10 : 0.32)) < 0.0001)
}
rejected(["type":"computer.click","x":900.0,"y":750.0])
rejected(["type":"computer.text","text":"hello\n"])
rejected(["type":"computer.confirm"])
rejected(["type":"computer.press","key":"return"])
rejected(["type":"computer.click","button":"right"])
func state(_ background:Bool, _ input:Bool, _ frame:Bool, device:Bool = true, channel:Bool = true) -> GlideControlState {
    GlideControlState.evaluate(sameDevice:device,channelOpen:channel,background:background,inputReady:input,freshFrame:frame)
}
precondition(state(false,true,true) == .paused)
precondition(state(true,false,true) == .paused)
precondition(state(true,true,false) == .paused)
precondition(state(true,true,true) == .ready)
precondition(state(true,true,true,device:false) == .disconnected)
precondition(state(true,true,true,channel:false) == .disconnected)
precondition(GlideCursor.requestsHome(["type":"computer.press","key":"home"]))
precondition(!GlideCursor.requestsHome(["type":"computer.press","key":"power"]))
precondition(!GlideCursor.requestsHome(["type":"computer.press","key":"home","modifiers":["cmd"]]))
try check(#"{"type":"computer.drag","from":{"x":360,"y":300},"to":{"x":360,"y":1200}}"#,.swipe(fromX:0.5,fromY:0.2,toX:0.5,toY:0.8,duration:0.35))
try check(#"{"type":"computer.hold","key":"left"}"#,nil)
try check(#"{"type":"computer.move","x":144}"#,nil)
try check(#"{"type":"computer.release"}"#,.swipe(fromX:0.5,fromY:0.8,toX:0.2,toY:0.8,duration:0.35))
try check(#"{"type":"computer.scroll","dx":20,"dy":0}"#,.swipe(fromX:0.2,fromY:0.5,toX:0.8,toY:0.5,duration:0.35))
rejected(["type":"computer.drag","to":["x":100.0,"y":0.0]])
precondition(GlideCursor.requestsHome(["type":"computer.hotkey","name":"show_desktop"]))
precondition(GlideCursor.requestsHome(["type":"computer.press","key":"Home"]))
precondition(!GlideCursor.requestsHome(["type":"computer.hotkey","keys":["cmd","home"]]))
try check(#"{"type":"computer.hotkey","name":"spotlight"}"#,.swipe(fromX:0.5,fromY:0.3,toX:0.5,toY:0.77,duration:0.3))
try check(#"{"type":"computer.text","text":"Spotify"}"#,.typeText("Spotify"))
try check(#"{"type":"computer.press","character":"a"}"#,.typeText("a"))
rejected(["type":"computer.press","character":"\n"])
rejected(["type":"computer.hotkey","name":"lock"])
for type in ["click","drag","scroll","text","press","move"] {
    let body = ["type":"computer." + type]
    precondition(!GlideCursor.permitsCommand(body,outsideApp:false))
    precondition(GlideCursor.permitsCommand(body,outsideApp:true))
}
precondition(GlideCursor.permitsCommand(["type":"computer.press","key":"home"],outsideApp:false))
precondition(GlideCursor.permitsCommand(["type":"computer.inspect"],outsideApp:false))
precondition(!GlideCursor.permitsCommand(["type":"computer.hotkey","name":"spotlight"],outsideApp:false))
var held = GlideCursor(width:720,height:1500)
_ = try held.decode(["type":"computer.move","x":360.0,"y":750.0])
for _ in 0..<2 {
    let down = try held.contact(["type":"computer.drag"])
    precondition(down == [.touch(x:0.5,y:0.5,phase:.began)])
    let wait = try held.contact(["type":"computer.sleep","duration":1.2])
    precondition(wait == nil && held.dragStart != nil)
    let up = try held.contact(["type":"computer.release"])
    precondition(up == [.touch(x:0.5,y:0.5,phase:.ended)] && held.dragStart == nil)
}
_ = try held.contact(["type":"computer.drag"])
let moves = try held.contact(["type":"computer.move","x":540.0,"y":1200.0])!
precondition(moves.count > 1 && moves.last == .touch(x:0.75,y:0.8,phase:.moved))
precondition(held.isVerticalDrag)
guard case let .touch(_, penultimate, _) = moves[moves.count-2] else { fatalError() }
precondition(penultimate > 0.79 && penultimate < 0.8)
let drop = try held.contact(["type":"computer.release"])
precondition(!held.isVerticalDrag)
precondition(drop == [.touch(x:0.75,y:0.8,phase:.ended)])
do { _ = try held.contact(["type":"computer.release"]); fatalError() } catch {}
let raw = #"{"rate_limit":{"primary_window":{"used_percent":30,"limit_window_seconds":18000,"reset_at":12345}}}"#
let baseline = try JSONDecoder().decode(AccountUsage.self,from:Data(raw.utf8))
let usage = try JSONDecoder().decode(AccountUsage.self,from:Data(raw.replacingOccurrences(of:"30",with:"32").utf8))
precondition(usage.changes(since:baseline).first?.points == 2)
let reset = try JSONDecoder().decode(AccountUsage.self,from:Data(raw.replacingOccurrences(of:"12345",with:"56789").utf8))
precondition(usage.changes(since:reset).isEmpty)
var swipeCursor = GlideCursor(width:720,height:1500)
_ = try swipeCursor.decode(["type":"computer.move","x":36.0,"y":150.0])
_ = try swipeCursor.contact(["type":"computer.drag"])
let swipeMove = try swipeCursor.contact(["type":"computer.move","x":684.0,"y":1350.0])!
precondition(swipeMove.count == 12)
let swipeEnd = try swipeCursor.contact(["type":"computer.release"])
precondition(swipeEnd == [.touch(x:0.95,y:0.9,phase:.ended)])
var feedback = NavigationFeedback()
let lift = Date(timeIntervalSinceReferenceDate:100)
precondition(feedback.accepts(arrival:0,kind:"computer.click"))
feedback.began(at:lift)
precondition(!feedback.ready(previous:lift-0.1,frame:lift+0.7))
precondition(!feedback.ready(previous:lift+0.1,frame:lift+0.25))
precondition(!feedback.accepts(arrival:3,kind:"computer.drag"))
precondition(feedback.accepts(arrival:3,kind:"computer.inspect"))
precondition(feedback.ready(previous:lift+0.3,frame:lift+0.7))
feedback.published(at:4)
precondition(!feedback.accepts(arrival:3.9,kind:"computer.click"))
precondition(feedback.accepts(arrival:4.1,kind:"computer.drag"))
feedback.began(at:lift+2)
precondition(!feedback.accepts(arrival:6,kind:"computer.hotkey"))
feedback.began(at:lift+3,tap:true)
precondition(!feedback.ready(previous:lift+2.99,frame:lift+3.2))
precondition(!feedback.ready(previous:lift+3.01,frame:lift+3.09))
precondition(feedback.ready(previous:lift+3.01,frame:lift+3.15))
precondition(!feedback.accepts(arrival:8,kind:"computer.click"))
feedback.published(at:8.1)
precondition(!feedback.accepts(arrival:8,kind:"computer.click"))
precondition(feedback.accepts(arrival:8.2,kind:"computer.click"))
precondition(!feedback.accepts(arrival:8,kind:"computer.text"))
feedback.began(at:lift,typing:true)
precondition(!feedback.ready(previous:lift+0.5,frame:lift+0.7))
precondition(feedback.ready(previous:lift+0.9,frame:lift+1))
feedback.published(at:9)
precondition(!feedback.accepts(arrival:8.9,kind:"computer.click"))
precondition(feedback.accepts(arrival:9.2,kind:"computer.text"))
// Simulated live channel. No browser, microphone, networking or Send button.
let rules = GlideAccount.browsingAndMessages
for clause in ["open articles", "follow web results", "NEW spoken answer", "ask_send_he", "Never handle credentials", "Never retry a send"] {
    precondition(rules.contains(clause))
}
func command93(_ text:String) -> [String:Any] { ["type":"computer.text","text":text] }
let ask = command93("[[skydive:ask_send]]")
let askHE = command93("[[skydive:ask_send_he]]")
let confirm = command93("[[skydive:send_at:631,843]]")
let cancel = command93("[[skydive:cancel_send]]")
typealias SendCommand = MessageConfirmation.Command
precondition(SendCommand.parse(ask) == .ask(hebrew:false))
precondition(SendCommand.parse(askHE) == .ask(hebrew:true))
precondition(SendCommand.parse(confirm) == .send(x:631,y:843))
precondition(SendCommand.parse(cancel) == .cancel)
for body in [ask,askHE,confirm,cancel] {
    precondition(!GlideCursor.permitsCommand(body,outsideApp:false))
    precondition(!TypingRecovery.isEdit(body))
    rejected(body)
}
for invalid in ["[[skydive:send_at:1,]]","[[skydive:send_at:010,0.5]]","[[skydive:send_at:-2,28]]","[[skydive:send_at:6,7,8]]","do [[skydive:ask_send]]"] {
    precondition(SendCommand.parse(command93(invalid)) == nil)
    rejected(command93(invalid))
}
func screen93(_ changed:CGRect? = nil) -> MessageConfirmation.ViewSample {
    let ctx = CGContext(data:nil,width:480,height:960,bitsPerComponent:8,bytesPerRow:480,
        space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)!
    ctx.setFillColor(gray:1,alpha:1)
    ctx.fill(CGRect(x:0,y:0,width:480,height:960))
    ctx.setFillColor(gray:0,alpha:1)
    ctx.fill(CGRect(x:46,y:225,width:210,height:18))
    if let changed { ctx.fill(changed) }
    return MessageConfirmation.ViewSample(ctx.makeImage()!)!
}
let screen = screen93()
let changed = screen93(CGRect(x:259,y:225,width:18,height:18))
let switched = screen93(CGRect(x:64,y:854,width:80,height:12))
let caret = screen93(CGRect(x:260,y:224,width:2,height:20))
let clockOnly = screen93(CGRect(x:0,y:930,width:90,height:20))
precondition(screen.matches(caret) && screen.matches(clockOnly))
precondition(!screen.matches(changed) && !screen.matches(switched))
let click93:[String:Any] = ["type":"computer.click","x":631.0,"y":843.0]
var approval = MessageConfirmation()
precondition(approval.permits(click93))
precondition(!approval.consume(arrival:1,now:1,speaking:false,screen:screen))
let englishQuestion = approval.ask(hebrew:false,now:2,screen:screen)
precondition(englishQuestion.hasSuffix("?") && !approval.permits(click93) && !approval.permits(command93("other")))
precondition(approval.permits(cancel) && approval.permits(confirm))
precondition(approval.consume(arrival:6,now:6,speaking:false,screen:caret))
precondition(!approval.consume(arrival:7,now:7,speaking:false,screen:screen))
for (when,speaking,view) in [(10.0,false,screen),(11.1,true,screen),(16.0,false,changed),(18.0,false,switched),(56.0,false,screen)] {
    let question = approval.ask(hebrew:true,now:10,screen:screen)
    precondition(question.contains("לשלוח"))
    precondition(!approval.consume(arrival:when,now:when,speaking:speaking,screen:view))
    precondition(!approval.pending)
}
_ = approval.ask(hebrew:false,now:80,screen:screen)
approval.cancel()
precondition(!approval.consume(arrival:83,now:83,speaking:false,screen:screen))
_ = approval.ask(hebrew:false,now:90,screen:screen)
approval.expire(now:135)
precondition(!approval.pending)
print("Browser rules, English and Hebrew confirmation, draft changes, expiry, cancellation and replay checks passed")

let ncToken = ["type":"computer.text","text":"[[skydive:notification_center]]"]
precondition(!TypingRecovery.isEdit(ncToken))
precondition(!GlideCursor.permitsCommand(ncToken,outsideApp:false))
try check(#"{"type":"computer.text","text":"[[skydive:notification_center]]"}"#,SystemGesture.notificationCenter.action)
try check(#"{"type":"computer.press","key":"notification_center"}"#,SystemGesture.notificationCenter.action)
try check(#"{"type":"computer.drag","from":{"x":122,"y":4},"to":{"x":138,"y":810}}"#,SystemGesture.notificationCenter.action)
rejected(["type":"computer.text","text":"[[skydive:notification_center]]","modifiers":["cmd"]])
rejected(["type":"computer.click","x":122.0,"y":4.0])
rejected(["type":"computer.drag","from":["x":122.0,"y":4.0],"to":["x":322.0,"y":810.0]])
rejected(["type":"computer.drag","from":["x":122.0,"y":4.0],"to":["x":122.0,"y":110.0]])
func stagedPull(_ moves: [[String:Any]]) throws -> PhoneAction? {
    var c = GlideCursor(width:720,height:1500)
    _ = try c.decode(["type":"computer.move","x":164.0,"y":5.0])
    for event in [["type":"computer.drag"]] + moves {
        let pending = try c.normalizeNotificationPull(event)
        precondition(pending["type"] as? String == "computer.inspect")
    }
    let lift = try c.normalizeNotificationPull(["type":"computer.release"])
    precondition(c.dragStart == nil)
    return try c.decode(lift)
}
let down:[String:Any] = ["type":"computer.move","y":800.0]
let completePull = try stagedPull([["type":"computer.move","y":120.0],down])
precondition(completePull == SystemGesture.notificationCenter.action)
for invalidPull in [[],[["type":"computer.move","x":540.0,"y":800.0]],[down,["type":"computer.move","y":700.0]],[["type":"computer.click"]],[["type":"computer.move","y":1400.0]]] as [[[String:Any]]] {
    do { _ = try stagedPull(invalidPull); fatalError("Unsafe edge pull") } catch {}
}
try check(#"{"type":"computer.text","text":"[[skydive:control_center]]"}"#,SystemGesture.controlCenter.action)
try check(#"{"type":"computer.hotkey","name":"app_switcher"}"#,SystemGesture.appSwitcher.action)
try check(#"{"type":"computer.drag","from":{"x":690,"y":4},"to":{"x":675,"y":810}}"#,SystemGesture.controlCenter.action)
try check(#"{"type":"computer.drag","from":{"x":360,"y":1498},"to":{"x":360,"y":800}}"#,SystemGesture.appSwitcher.action)
rejected(["type":"computer.drag","from":["x":10.0,"y":2.0],"to":["x":10.0,"y":800.0]])
rejected(["type":"computer.text","text":"[[skydive:unknown]]"])
rejected(["type":"computer.text","text":"[[skydive:control_center]]","modifiers":["cmd"]])
rejected(["type":"computer.hotkey","name":"app_switcher","keys":["cmd","tab"]])
try check(#"{"type":"computer.press","key":"space"}"#,.typeText(" "))
try check(#"{"type":"computer.press","key":"a"}"#,.typeText("a"))
precondition(GlideCursor.requestsBackspace(["type":"computer.press","key":"backspace"]))
precondition(!GlideCursor.requestsBackspace(["type":"computer.press","key":"backspace","modifiers":["cmd"]]))
var burstEvents = [PhoneInputEvent]()
var burstAge = 1.24
var burstWaits = [Double]()
try await KeyboardInput.typeDirect("calculator", active:{ true }, frameAge:{ burstAge },
    send:{burstEvents.append($0)}, sleep:{ delay in
        burstWaits.append(delay)
        if delay == 0.035 { precondition(burstEvents.isEmpty); burstAge=0.1 }
        else { burstAge+=delay }
    })
precondition(burstEvents == "calculator".map(PhoneInputEvent.character))
precondition(burstWaits.prefix(2) == [0.035,0.39])
burstEvents = []
var burstActive=true
do {
    try await KeyboardInput.typeDirect("calculator", active:{burstActive},frameAge:{0.18},
        send:{burstEvents.append($0);if burstEvents.count == 3 {burstActive=false}},sleep:{ _ in })
    fatalError("Typed after losing the session")
} catch PhoneInputDelivery.Failure.contextChanged {}
precondition(burstEvents == [.character("c"),.character("a"),.character("l"),.releaseAll])
burstEvents=[]
do {
    try await KeyboardInput.typeDirect("helloשלום",active:{true},frameAge:{0},
        send:{burstEvents.append($0)},sleep:{_ in})
    fatalError("Mixed script reached direct typing")
} catch PhoneInputDelivery.Failure.invalidAction {}
precondition(burstEvents.isEmpty)
burstAge=0.1
let longPhrase="this is a longer example"
try await KeyboardInput.typeDirect(longPhrase,active:{true},frameAge:{burstAge},
    send:{burstEvents.append($0)},sleep:{delay in
        if delay == 0.035 {burstAge=0.05} else {burstAge+=delay}
    })
precondition(burstEvents == longPhrase.map(PhoneInputEvent.character))
print("Direct typing, stale first frame, long input, interruption and no replay passed")
let hebrew = ["type":"computer.text","text":"שלום עולם"]
precondition(KeyboardInput.letters(hebrew) == "שלום עולם")
precondition(KeyboardInput.layout("אבגדהוזחטיכלמנסעפצקרשתךםןףץ") == .hebrew)
precondition(KeyboardInput.layout("test A") == .latin)
precondition(KeyboardInput.layout("שלום 12") == nil)
precondition(KeyboardInput.layout("English שלום") == nil && KeyboardInput.layout("a\n") == nil)
precondition(KeyboardInput.layout(String(repeating:"א",count:33)) == nil)
precondition(KeyboardInput.layout("א\u{200F}") == nil)
rejected(hebrew) // never fall back to physical US keys
let globeCursor = GlideCursor(width:720,height:1500)
let globePoint = CGPoint(x:0.1,y:0.96)
precondition(globeCursor.targetsGlobe(["type":"computer.click","x":72.0,"y":1445.0],globe:globePoint))
precondition(!globeCursor.targetsGlobe(["type":"computer.click","x":360.0,"y":1445.0],globe:globePoint))
precondition(!globeCursor.targetsGlobe(["type":"computer.click","x":72.0,"y":1445.0,"count":2],globe:globePoint))
let cycle = ["type":"computer.text","text":"[[skydive:next_keyboard]]"]
precondition(KeyboardInput.nextLayout(cycle) && !GlideCursor.permitsCommand(cycle,outsideApp:false))
precondition(KeyboardInput.nextLayout(["type":"computer.hotkey","keys":["ctrl","space"]]))
precondition(KeyboardInput.nextLayout(["type":"computer.press","key":"globe"]))
precondition(KeyboardInput.nextLayout(["type":"computer.press","key":"space","modifiers":["control"]]))
precondition(!KeyboardInput.nextLayout(["type":"computer.press","key":"space","modifiers":["cmd"]]))
precondition(!KeyboardInput.nextLayout(["type":"computer.hotkey","keys":["ctrl","space","a"]]))
precondition(!KeyboardInput.nextLayout(["type":"computer.text","text":"[[skydive:next_keyboard]]","modifiers":["cmd"]]))
precondition(KeyboardInput.run(cycle) == nil)
precondition(KeyboardInput.run(["type":"computer.press","key":"backspace"]) == .erase)
precondition(KeyboardInput.run(["type":"computer.press","character":"ש"]) == .hebrew)
precondition(KeyboardInput.run(["type":"computer.press","character":"a"]) == .latin)
let latin = ScreenKeyboard(layout:.latin,globe:globePoint,scale:1,offset:117,aspect:1020,shifted:false)
let he = ScreenKeyboard(layout:.hebrew,globe:globePoint,scale:1,offset:117,aspect:1020,shifted:false)
let letters = Array("אבגדהוזחטיכלמנסעפצקרשתךםןףץ")
let hits = letters.compactMap { he.key($0) }
precondition(hits.count == 27 && hits.allSatisfy { $0.y > 0.60 && $0.y < 0.9 && $0 != he.delete })
precondition(he.key("a") == nil && latin.key("ת") == nil)
var board:ScreenKeyboard? = latin
var touches = [CGPoint]()
try await ScreenKeyboard.perform(.text("שלום"),read:{ board },tap:{ point in
    touches.append(point)
    if point == globePoint { board = he }
})
precondition(touches == [globePoint] + "שלום".compactMap { he.key($0) })
touches = []
do {
    try await ScreenKeyboard.perform(.text("שלום"),read:{ board },tap:{ point in
        touches.append(point)
        board = nil
    })
    fatalError("Must stop on loss of layout")
} catch ScreenKeyboard.Failure.unavailable {}
precondition(touches.count == 1)
board=he
var misses=0
touches=[]
try await ScreenKeyboard.perform(.text("test"),read:{
    if misses>0 {misses-=1;return nil}
    return board
},tap:{point in
    touches.append(point)
    if point == globePoint {board=latin}
    misses=1
})
precondition(touches == [globePoint] + "test".compactMap { latin.key($0) })
do {
    try await ScreenKeyboard.perform(.cycle,read:{ nil },tap:{ _ in fatalError("No keyboard") })
    fatalError("Missing keyboard accepted")
} catch ScreenKeyboard.Failure.unavailable {}
do {
    try await ScreenKeyboard.perform(.text("hello שלום"),read:{ latin },tap:{ _ in fatalError("Mixed layout") })
    fatalError("Mixed layout accepted")
} catch ScreenKeyboard.Failure.unsupported {}
board=he
touches=[]
try await ScreenKeyboard.perform(.selectLatin,read:{board},tap:{point in
    touches.append(point)
    board=latin
})
precondition(touches == [globePoint])
try await ScreenKeyboard.perform(.selectLatin,read:{board},tap:{_ in fatalError("Redundant layout tap")})
// One false frame during keyboard restoration must not trigger a globe tap.
// Reading the same image twice does not confirm a layout.
var sequence = 0
let simulated = [he,he,latin,latin]
try await ScreenKeyboard.perform(.selectLatin,read:{
    defer {sequence += 1}
    return simulated[min(3,sequence)]
},frameTime:{Date(timeIntervalSinceReferenceDate:Double(max(1,sequence-1)))},
tap:{_ in fatalError("Switched based on a transient frame")})
precondition(sequence == 4)
print("Hebrew text, script boundaries and controlled language switching passed")
// Repeatable edits with simulated capture timing. The destination here is
// an in-memory field. The device test separately checks UIKit's field value.
for action in FieldEdit.allCases {
    let token = "[[skydive:\(action.rawValue)]]"
    let cmd:[String:Any] = ["type":"computer.text","text":token]
    precondition(FieldEdit.match(cmd)==action)
    precondition(!KeyboardInput.printable(token))
    precondition(FieldEdit.match(["type":"computer.text","text":token+"x"]) == nil)
    precondition(FieldEdit.match(["type":"computer.text","text":token,"modifiers":["control"]]) == nil)
}
precondition(FieldEdit.match(["type":"computer.text","text":"[[skydive:paste]]"]) == nil)
for iteration in 0..<200 {
    var field=""
    var calls=0
    var active=true
    var frameAge=0.02
    var recovery=TypingRecovery()
    let size=1+(iteration*29)%96
    let sample=String(String(repeating:"Open sky 123! ",count:10).prefix(size))
    let body:[String:Any]=["type":"computer.text","text":sample]
    @MainActor func emit(_ event:PhoneInputEvent) {
        if case let .character(c)=event {field.append(c);calls+=1}
    }
    @MainActor func advance(_ delay:Double) {
        frameAge = delay == 0.035 ? 0.03 : frameAge+delay
    }
    switch iteration % 8 {
    case 0:
        try await KeyboardInput.typeDirect(sample,active:{true},frameAge:{frameAge},send:{emit($0)},sleep:{advance($0)})
        precondition(field==sample)
    case 1:
        let long=String(String(repeating:"the sun is up ",count:40).prefix(500))
        for start in stride(from:0,to:long.count,by:64) {
            frameAge=Double(10+iteration)
            let part=String(long.dropFirst(start).prefix(64))
            try await KeyboardInput.typeDirect(part,active:{true},frameAge:{frameAge},send:{emit($0)},sleep:{advance($0)})
        }
        precondition(field==long)
    case 2:
        let cut=1+(iteration/8)%8
        do {
            try await KeyboardInput.typeDirect("calculator",active:{active},frameAge:{0.12},send:{event in
                emit(event)
                if calls==cut {active=false}
            },sleep:{ _ in })
            fatalError("Interrupted edit reported success")
        } catch PhoneInputDelivery.Failure.contextChanged {}
        let original:[String:Any]=["type":"computer.text","text":"calculator"]
        precondition(field==String("calculator".prefix(cut)))
        recovery.failed(original,partialInput:true,now:2)
        precondition(!recovery.permits(original,now:3))
        let suffix=String("calculator".dropFirst(cut))
        precondition(recovery.permits(["text":suffix],now:4))
        try await KeyboardInput.typeDirect(suffix,active:{true},frameAge:{0.04},send:{emit($0)},sleep:{ _ in })
        precondition(field=="calculator")
    case 3:
        for at in [0.0,1.0,2.0] {recovery.failed(body,partialInput:false,now:at)}
        precondition(recovery.takeNotice(now:2) && !recovery.takeNotice(now:3))
        precondition(!recovery.permits(body,now:4) && recovery.permits(body,now:11))
    case 4:
        recovery.failed(body,partialInput:false,now:2)
        precondition(!recovery.takeNotice(now:9.9))
        if iteration % 16 == 4 {recovery.answered()} else {recovery.edited()}
        precondition(!recovery.takeNotice(now:11))
        recovery.failed(body,partialInput:false,now:50)
        precondition(recovery.takeNotice(now:58) && !recovery.takeNotice(now:59))
    case 5:
        let hebrewWord=iteration % 16 == 5 ? "שלום עולם":"בדיקה"
        var visible=latin
        var typed=[CGPoint]()
        try await ScreenKeyboard.perform(.text(hebrewWord),read:{visible},tap:{point in
            if point == globePoint {visible=he} else {typed.append(point)}
        })
        precondition(typed==hebrewWord.compactMap{he.key($0)})
        try await ScreenKeyboard.perform(.selectLatin,read:{visible},tap:{point in
            precondition(point==globePoint);visible=latin
        })
        precondition(visible.layout == .latin)
    case 6:
        for board in [latin,he] {
            try await ScreenKeyboard.perform(.erase,read:{board},tap:{key in
                precondition(key==board.delete);calls+=1
            })
        }
        precondition(calls==2)
    default:
        let invalid=[sample+"\n","aשלום",String(repeating:"x",count:97),"[[skydive:unknown]]"]
        for value in invalid {
            do {
                try await KeyboardInput.typeDirect(value,active:{true},frameAge:{0},send:{emit($0)},sleep:{_ in })
                fatalError("Unvalidated input")
            } catch PhoneInputDelivery.Failure.invalidAction {}
        }
        precondition(calls==0)
    }
}
print("200 simulated typing, layout, delay, correction and failure cases passed")


let fallback = ["type":"computer.text","text":"[[skydive:double_home]]"]
precondition(GlideCursor.requestsDoubleHome(fallback))
precondition(!GlideCursor.permitsCommand(fallback,outsideApp:false))
precondition(!GlideCursor.requestsDoubleHome(["type":"computer.text","text":"[[skydive:double_home]]","modifiers":["cmd"]]))
for gesture in SystemGesture.allCases {
    let body = ["type":"computer.text","text":"[[skydive:\(gesture.rawValue)]]"]
    precondition(!GlideCursor.permitsCommand(body,outsideApp:false))
    precondition(gesture.action.inputValidationError == nil)
    var touches = [PhoneInputEvent](), delays = [Double]()
    try await PhoneInputDelivery.deliver(gesture.action,holdForAppSwitcher:gesture == .appSwitcher,
        contextIsValid:{ true },send:{touches.append($0)},sleep:{delays.append($0)})
    if gesture == .appSwitcher {
        precondition(touches.first == .touch(x:0.5,y:0.999,phase:.began))
        precondition(delays.last == 0.4 && touches.last == .touch(x:0.5,y:0.55,phase:.ended))
    } else {
        let x = gesture == .controlCenter ? 0.82 : 0.18
        precondition(touches.first == .touch(x:x,y:0.001,phase:.began) && delays.count == 12)
        precondition(touches.last == .touch(x:x,y:0.55,phase:.ended))
    }
}
print("System gestures, edge restrictions, key input and keyboard settling passed")
print("Post-tap frame and stale click rejection passed")
print("In-flight capture, page settling, queued gesture and fresh navigation checks passed")
print("Touch delivery and account window checks passed")
print("Command, handoff and listening screen checks passed")
SWIFT
swiftc -swift-version 6 -I "$tmp" -L "$tmp" -lCellUse -Xlinker -rpath -Xlinker "$tmp" Examples/CellUseDemo/{GlideAccount,AccountUsage,GlideCommands,BrowserLogin,ScreenKeyboard}.swift "$tmp/main.swift" -o "$tmp/check"
"$tmp/check"
