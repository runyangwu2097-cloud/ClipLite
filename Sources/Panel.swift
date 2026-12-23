import AppKit
final class Panel:NSPanel,NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate {
 override var canBecomeKey:Bool {true}
 let search=NSSearchField(),table=NSTableView(),scroll=NSScrollView()
 let empty=NSTextField(labelWithString:"")
 var items=[Entry](),offset=0,ticket=0
 var target:NSRunningApplication?
 func present(){
    target=NSWorkspace.shared.frontmostApplication
    isReleasedWhenClosed=false;level = .floating;hasShadow=true;isOpaque=false;backgroundColor = .clear
    collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
    let box=NSVisualEffectView(frame:NSMakeRect(0,0,560,440))
    box.material = .popover;box.state = .active;box.wantsLayer=true;box.layer?.cornerRadius=17;box.layer?.masksToBounds=true
    contentView=box
    search.frame=NSMakeRect(18,389,524,32);search.controlSize = .large;search.font = .systemFont(ofSize:17)
    search.placeholderString="搜索剪贴板";search.delegate=self;box.addSubview(search)
    scroll.frame=NSMakeRect(8,40,544,336);scroll.hasVerticalScroller=true;scroll.drawsBackground=false
    let col=NSTableColumn(identifier:.init("item"));col.width=540;table.addTableColumn(col)
    table.headerView=nil;table.rowHeight=40;table.backgroundColor = .clear;table.style = .inset
    table.delegate=self;table.dataSource=self;table.target=self;table.action=#selector(clickRow)
    scroll.documentView=table;box.addSubview(scroll)
    empty.frame=NSMakeRect(0,202,560,30);empty.alignment = .center;empty.textColor = .secondaryLabelColor;box.addSubview(empty)
    let hint=NSTextField(labelWithString:"↑ ↓ 选择      ↩ 粘贴      ⌘P 固定      ⌘⌫ 删除      ⌘1–9 快选")
    hint.textColor = .secondaryLabelColor;hint.frame=NSMakeRect(22,10,516,20);box.addSubview(hint)
    if let f=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)})?.visibleFrame {
        setFrameOrigin(NSMakePoint(f.midX-280,f.midY-220))
    }
    NSApp.activate(ignoringOtherApps:true);makeKeyAndOrderFront(nil);makeFirstResponder(search);reload()
 }
 override func resignKey(){super.resignKey();if app.panel===self{dismiss()}}
 func dismiss(){pending?.cancel();previews.purge();ticket+=1;app.panel=nil;orderOut(nil);items=[];table.reloadData()}
 func controlTextDidChange(_ obj:Notification){offset=0;reload()}
 var pending:DispatchWorkItem?
 func reload(){
    ticket+=1;let t=ticket,q=search.stringValue,o=offset
    pending?.cancel()
    let task=DispatchWorkItem{[weak self] in
        let rows=try? store.page(q,o)
        DispatchQueue.main.async{[weak self] in
            guard let self,self.ticket==t else{return}
            if rows?.isEmpty==true && o>0 {self.offset-=20;self.reload();return}
            self.items=rows ?? [];self.table.reloadData();self.select(0)
            self.empty.stringValue=rows==nil ? "读取失败":q.isEmpty ? "还没有复制记录":"没有匹配的记录"
            self.empty.isHidden = !self.items.isEmpty
        }
    }
    pending=task;worker.async(execute:task)
 }
 func select(_ n:Int){
    guard items.indices.contains(n) else{return}
    table.selectRowIndexes(IndexSet(integer:n),byExtendingSelection:false);table.scrollRowToVisible(n)
 }
 func numberOfRows(in tableView:NSTableView)->Int{items.count}
 func tableView(_ tv:NSTableView,viewFor col:NSTableColumn?,row:Int)->NSView?{
    let key=NSUserInterfaceItemIdentifier("cell")
    let cell=tv.makeView(withIdentifier:key,owner:self) as? NSTableCellView ?? NSTableCellView()
    if cell.identifier==nil{
        cell.identifier=key
        let icon=NSImageView(frame:NSMakeRect(6,5,32,30));cell.addSubview(icon);cell.imageView=icon
        let title=NSTextField(labelWithString:"");title.frame=NSMakeRect(50,9,376,22);title.font = .systemFont(ofSize:15);title.lineBreakMode = .byTruncatingTail;cell.addSubview(title);cell.textField=title
        let time=NSTextField(labelWithString:"");time.frame=NSMakeRect(430,10,82,19);time.alignment = .right;time.textColor = .secondaryLabelColor;time.tag=8;cell.addSubview(time)
    }
    let item=items[row],link=item.title.hasPrefix("http")
    cell.textField?.stringValue=(item.pinned ? "📌 ":"")+item.title
    cell.imageView?.image=NSImage(systemSymbolName:link ? "link":"text.alignleft",accessibilityDescription:nil)
    cell.imageView?.identifier=nil
    if item.kind != "text",let icon=cell.imageView{icon.image=NSImage(systemSymbolName:"photo",accessibilityDescription:nil);previews.load(item.id,icon)}
    let age=max(0,Int(Date().timeIntervalSince1970-item.time))
    (cell.viewWithTag(8) as? NSTextField)?.stringValue=age<60 ? "刚刚":age<3600 ? "\(age/60) 分钟前":age<86400 ? "\(age/3600) 小时前":"\(age/86400) 天前"
    return cell
 }
 @objc func clickRow(){choose(table.clickedRow)}
 func choose(_ n:Int){guard items.indices.contains(n) else{return};let item=items[n];dismiss();app.clip.paste(item,target:target)}
 override func sendEvent(_ e:NSEvent){
    guard e.type == .keyDown,(search.currentEditor() as? NSTextView)?.hasMarkedText() != true else{super.sendEvent(e);return}
    let n=table.selectedRow
    if e.modifierFlags.contains(.command){
        if let i=Int(e.charactersIgnoringModifiers ?? ""),(1...9).contains(i){choose(i-1);return}
        if [35,51].contains(e.keyCode),items.indices.contains(n){
            let id=items[n].id,query=e.keyCode==35 ? "UPDATE items SET pin=1-pin WHERE id=?":"DELETE FROM items WHERE id=?"
            worker.async{do{try store.sql(query,[id]);try store.clean()}catch{DispatchQueue.main.async{app.notice("操作失败")}}};reload();return
        }
    }
    switch e.keyCode{
    case 53:dismiss()
    case 36,76:choose(n)
    case 125:if n==19 {offset+=20;reload()}else{select(n+1)}
    case 126:if n==0 && offset>0 {offset-=20;reload()}else{select(n-1)}
    default:super.sendEvent(e)
    }
 }
 override func scrollWheel(with e:NSEvent){
    if e.scrollingDeltaY<0 && scroll.contentView.bounds.maxY>=table.bounds.maxY && items.count==20 {offset+=20;reload()}
    else if e.scrollingDeltaY>0 && scroll.contentView.bounds.minY<=0 && offset>0{offset-=20;reload()}
 }
}
