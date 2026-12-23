import AppKit
import Carbon

let isolated = CommandLine.arguments.contains("--check")
let root = isolated ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) :
 FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ClipLite")
let worker = DispatchQueue(label:"history")
let store = Store()
final class Panel:NSPanel {
 override var canBecomeKey:Bool { true }
}
final class App:NSObject,NSApplicationDelegate {
 let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
 var panel:Panel?
 var hot:EventHotKeyRef?
 func register(_ key:Int)->Bool {
    var next:EventHotKeyRef?
    guard RegisterEventHotKey(UInt32(key),UInt32(cmdKey | shiftKey),EventHotKeyID(signature:0x434c4950,id:UInt32(key)),GetApplicationEventTarget(),0,&next)==noErr else{return false}
    if let hot { UnregisterEventHotKey(hot) }
    hot=next
    return true
 }
 func applicationDidFinishLaunching(_ notification:Notification){
    status.button?.image=NSImage(systemSymbolName:"clipboard",accessibilityDescription:"ClipLite")
    let menu=NSMenu()
    status.menu=menu
    menu.addItem(withTitle:"剪贴板历史",action:#selector(toggle),keyEquivalent:"").target=self
    menu.addItem(withTitle:"退出 ClipLite",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
    var spec=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(),{_,_,_ in app.toggle();return noErr},1,&spec,nil,nil)
    if !isolated && !register(kVK_ANSI_C){ status.button?.title="!" }
    worker.async {
        do { try store.open()
            DispatchQueue.main.async { if isolated { self.toggle();self.toggle();print("OK");exit(0) } }
        } catch { DispatchQueue.main.async { self.alert(); if isolated {exit(1)} } }
    }
 }
 func alert(_ message:String="无法访问历史记录，请检查磁盘与访问权限"){
    let a=NSAlert();a.messageText=message;a.runModal()
 }
 @objc func toggle(){
    if let panel {panel.orderOut(nil);self.panel=nil;return}
    let p=Panel(contentRect:NSMakeRect(0,0,560,400),styleMask:[.borderless],backing:.buffered,defer:false)
    panel=p;p.isReleasedWhenClosed=false;p.level = .floating;p.center()
    p.contentView=NSSearchField()
    NSApp.activate(ignoringOtherApps:true);p.makeKeyAndOrderFront(nil)
 }
}
let application=NSApplication.shared
application.setActivationPolicy(.accessory)
let app=App()
application.delegate=app
application.run()
