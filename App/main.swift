import AppKit
import CoreGraphics
import AVFoundation

let defaults = UserDefaults.standard
let artNames = ["Cabin", "Aurora", "Twilight"]
let artLabels = ["蓝夜木屋", "极光森林", "暮色灯火"]
let colors: [NSColor] = [.systemYellow, .systemPink, .systemTeal, .systemOrange, .white]
struct Ledge { let id: UInt32; let rect: CGRect }
struct Particle {
    var x: CGFloat
    var y: CGFloat
    var speed: CGFloat
    var radius: CGFloat
    var phase: CGFloat
}
struct Pile { var values: [CGFloat]; var lastSeen: TimeInterval }

final class WinterView: NSView {
    var smokeTestFixture: UInt32?
    var flakes: [Particle] = []
    var clumps: [Particle] = []
    var ledges: [Ledge] = []
    var piles: [UInt32:Pile] = [:]
    var lastGeometry: TimeInterval = 0
    var lastFrame = ProcessInfo.processInfo.systemUptime
    var snow = true
    var lights = true
    var allEdges = false
    var density = 120
    var snowman: UInt32?
    var groundSnowman = false
    var countDown = true
    var tree = true
    override var isOpaque: Bool { false }
    func newFlake(initial: Bool) -> Particle {
        Particle(x: .random(in: 0...max(1, bounds.width)),
                 y: initial ? .random(in: 0...max(1, bounds.height)) : bounds.height + 4,
                 speed: .random(in: 19...88), radius: .random(in: 0.9...3.0),
                 phase: .random(in: 0...6.28))
    }
    func scanLedges() {
        guard let frame = window?.frame, let primary = NSScreen.screens.first else { return }
        let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var seen: [CGRect] = []
        var next: [Ledge] = []
        for record in info {
            guard (record[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = (record[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  ((record[kCGWindowOwnerPID as String] as? NSNumber)?.intValue != ownPID || id == smokeTestFixture),
                  let box = record[kCGWindowBounds as String] as? [String: Any],
                  let cg = CGRect(dictionaryRepresentation: box as CFDictionary),
                  cg.width > 100, cg.height > 65 else { continue }
            let app = CGRect(x: cg.minX - frame.minX, y: primary.frame.maxY - cg.maxY - frame.minY,
                             width: cg.width, height: cg.height)
            defer { seen.append(app) }
            guard app.maxY > 8, app.maxY < bounds.height - 24, app.intersects(bounds),
                  !seen.contains(where: { $0.contains(CGPoint(x: app.midX, y: app.maxY + 2)) }) else { continue }
            next.append(Ledge(id: id, rect: app))
            if next.count >= 12 { break }
        }
        if snow {
            let positions = Dictionary(uniqueKeysWithValues: next.map { ($0.id,$0.rect) })
            for old in ledges {
                let moved = positions[old.id].map { max(hypot($0.minX-old.rect.minX,$0.maxY-old.rect.maxY), abs($0.width-old.rect.width)) > 2 } ?? true
                if moved, let pile=piles.removeValue(forKey:old.id) {
                    for (i,d) in pile.values.enumerated() where d>2 {
                        if clumps.count >= 130 { break }
                        let px=old.rect.minX+old.rect.width*CGFloat(i)/31
                        clumps.append(Particle(x:px,y:old.rect.maxY+d,speed:.random(in:40...95),radius:min(4,d/2),phase:.random(in:0...6.28)))
                    }
                }
            }
        }
        ledges = next
    }
    func step() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = CGFloat(min(max(now - lastFrame, 0), 0.10))
        lastFrame = now
        guard bounds.width > 0, bounds.height > 0 else { return }
        if now - lastGeometry > 0.32 {
            scanLedges()
            lastGeometry = now
            piles = piles.filter { now - $0.value.lastSeen < 12 }
        }
        if snow {
            if flakes.count < density { flakes += (flakes.count..<density).map { _ in newFlake(initial: true) } }
            if flakes.count > density { flakes.removeLast(flakes.count-density) }
            for i in flakes.indices {
                var f = flakes[i]
                let oldY = f.y
                f.x += sin(f.phase + CGFloat(now)*0.75)*11*dt
                f.y -= f.speed*dt
                if f.x < -6 { f.x = bounds.width+5 }
                if f.x > bounds.width+6 { f.x = -5 }
                var hit = false
                for row in ledges {
                    let e = row.rect
                    if f.x > e.minX+3, f.x < e.maxX-3, oldY >= e.maxY, f.y < e.maxY {
                        var p = piles[row.id] ?? Pile(values: Array(repeating: 0, count: 32), lastSeen: now)
                        let b = min(31, max(0, Int((f.x - e.minX)/e.width*32)))
                        p.values[b] = min(13, p.values[b]+0.82)
                        p.lastSeen = now; piles[row.id] = p; hit = true; break
                    }
                }
                flakes[i] = (hit || f.y < -6) ? newFlake(initial: false) : f
            }
        }
        for i in clumps.indices {
            clumps[i].speed += 118*dt
            clumps[i].y -= clumps[i].speed*dt
            clumps[i].x += cos(clumps[i].phase)*24*dt
        }
        clumps.removeAll { $0.y < -6 }
        needsDisplay = true
    }
    func circle(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ c: NSColor) {
        c.setFill(); NSBezierPath(ovalIn: CGRect(x: x-r,y: y-r,width: 2*r,height: 2*r)).fill()
    }
    func drawLights(_ x1: CGFloat,_ y1: CGFloat,_ x2: CGFloat,_ y2: CGFloat) {
        let d = hypot(x2-x1, y2-y1)
        guard d > 6 else { return }
        let line = NSBezierPath()
        line.move(to: CGPoint(x:x1,y:y1)); line.line(to:CGPoint(x:x2,y:y2))
        NSColor(calibratedRed:0.20,green:0.32,blue:0.29,alpha:0.9).setStroke()
        line.lineWidth = 1.5; line.stroke()
        let n = min(90,max(2,Int(d/21)))
        for i in 0...n {
            let f = CGFloat(i)/CGFloat(n)
            let x = x1+(x2-x1)*f; let y = y1+(y2-y1)*f
            let c = colors[i % colors.count]
            let a = CGFloat(0.78 + 0.18 * sin(lastFrame*3 + Double(i)*0.7))
            circle(x,y,6,c.withAlphaComponent(a*0.16)); circle(x,y,2.6,c.withAlphaComponent(a))
        }
    }
    func drawMan(_ x: CGFloat,_ y: CGFloat) {
        let frost = NSColor(calibratedRed:0.92,green:0.97,blue:1,alpha:1)
        circle(x,y+13,13,frost); circle(x,y+31,10,frost); circle(x,y+46,8,frost)
        circle(x-2.5,y+47,1,.black); circle(x+2.5,y+47,1,.black)
        circle(x+1,y+43.5,1.9,.systemOrange)
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect:CGRect(x:x-7,y:y+37,width:15,height:3.6),xRadius:1.2,yRadius:1.2).fill()
        circle(x,y+30,1.6,.darkGray); circle(x,y+23,1.6,.darkGray)
    }
    func drawTree() {
        let x = bounds.maxX-62, y: CGFloat = 58
        NSColor(calibratedRed:0.26,green:0.16,blue:0.16,alpha:0.95).setFill()
        NSBezierPath(rect:CGRect(x:x-4,y:y,width:8,height:17)).fill()
        for (w,h,a) in [(CGFloat(27),CGFloat(38),CGFloat(0.85)),(23,49,0.91),(18,62,1)] {
            let p = NSBezierPath()
            p.move(to: CGPoint(x:x,y:y+h+18));p.line(to: CGPoint(x:x-w,y:y+h-24));p.line(to: CGPoint(x:x+w,y:y+h-24));p.close()
            NSColor(calibratedRed:0.11,green:0.29,blue:0.26,alpha:a).setFill();p.fill()
        }
        for (i,point) in [(x-12,y+28),(x+11,y+28),(x-8,y+43),(x+8,y+46),(x,y+80)].enumerated() {
            circle(point.0,point.1,4,colors[i].withAlphaComponent(0.23))
            circle(point.0,point.1,2,colors[i])
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if snow {
            for f in flakes { circle(f.x,f.y,f.radius,.white.withAlphaComponent(min(0.86,0.32+f.radius/6))) }
            for f in clumps { circle(f.x,f.y,f.radius,.white.withAlphaComponent(0.9)) }
        }
        for row in ledges.reversed() {
            let r=row.rect
            if snow, let p=piles[row.id], p.values.contains(where: { $0 > 0 }) {
                let path=NSBezierPath(); path.move(to: CGPoint(x:r.minX,y:r.maxY-1))
                for i in p.values.indices {
                    path.line(to: CGPoint(x:r.minX+CGFloat(i)*r.width/31,y:r.maxY+p.values[i]))
                }
                path.line(to: CGPoint(x:r.maxX,y:r.maxY-1)); path.close()
                NSColor.white.withAlphaComponent(0.93).setFill();path.fill()
            }
            if lights {
                drawLights(r.minX+4,r.maxY+2,r.maxX-4,r.maxY+2)
                if allEdges {
                    drawLights(r.minX+4,r.minY+2,r.maxX-4,r.minY+2)
                    drawLights(r.minX+4,r.minY+2,r.minX+4,r.maxY+2)
                    drawLights(r.maxX-4,r.minY+2,r.maxX-4,r.maxY+2)
                }
            }
            if snowman == row.id { drawMan(r.midX,r.maxY+3) }
        }
        if groundSnowman || (snowman != nil && !ledges.contains { $0.id == snowman }) { drawMan(70,52) }
        if tree { drawTree() }
        if countDown {
            let title = Season.today().label
            let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
            let attributes: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:NSColor.white]
            let tw = (title as NSString).size(withAttributes:attributes).width
            let box = CGRect(x:bounds.width-tw-36,y:bounds.height-70,width:tw+20,height:26)
            NSColor(calibratedRed:0.06,green:0.11,blue:0.20,alpha:0.79).setFill()
            NSBezierPath(roundedRect:box,xRadius:9,yRadius:9).fill()
            (title as NSString).draw(at: CGPoint(x:box.minX+10,y:box.minY+5),withAttributes:attributes)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem!
    private var windows: [NSWindow] = []
    private var timer: Timer?
    private var snow = true
    private var lights = true
    private var border = false
    private var countdown = true
    private var tree = true
    private var density = 120
    private var player: AVAudioPlayer?
    private var views: [WinterView] { windows.compactMap { $0.contentView as? WinterView } }
    private let wallpaperStore = "wallpaperSnapshots.v1"

    func applicationDidFinishLaunching(_ n: Notification) {
        if defaults.object(forKey:"snow") != nil { snow=defaults.bool(forKey:"snow") }
        if defaults.object(forKey:"lights") != nil { lights=defaults.bool(forKey:"lights") }
        if defaults.object(forKey:"countdown") != nil { countdown=defaults.bool(forKey:"countdown") }
        if defaults.object(forKey:"tree") != nil { tree=defaults.bool(forKey:"tree") }
        border=defaults.bool(forKey:"border")
        let storedDensity=defaults.integer(forKey:"density")
        if [65,120,230].contains(storedDensity) { density=storedDensity }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName:"snowflake", accessibilityDescription:"Annan 雪夜桌面")
        status.button?.toolTip = "Annan 雪夜桌面"
        rebuild()
        NotificationCenter.default.addObserver(self,selector:#selector(screensChanged(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let t=Timer(timeInterval:1.0/24.0,target:self,selector:#selector(tick(_:)),userInfo:nil,repeats:true)
        t.tolerance = 0.006
        RunLoop.main.add(t,forMode:.common); timer=t
        if CommandLine.arguments.contains("--desktop-smoke-test") {
            runDesktopSmokeTest()
        }
    }
    private func runDesktopSmokeTest() {
        func finish(_ error: String? = nil) -> Never {
            if let error { FileHandle.standardError.write(Data(("Desktop smoke failed: " + error + "\n").utf8)) }
            else { print("Desktop smoke passed: visible overlay, click-through flag, menu, snowfall, real window tracking, moved-window snow, artwork and audio.") }
            fflush(stdout)
            exit(error == nil ? 0 : 1)
        }
        guard let view = views.first, let screen = NSScreen.screens.first,
              let overlay=view.window, overlay.isVisible, overlay.ignoresMouseEvents,
              (status.menu?.numberOfItems ?? 0) >= 16 else { finish("overlay or menu unavailable") }
        for name in artNames {
            guard let url = Bundle.main.url(forResource:name,withExtension:"jpg"), NSImage(contentsOf:url)?.isValid == true
            else { finish("missing art: " + name) }
        }
        guard let audio = Bundle.main.url(forResource:"WinterLullaby",withExtension:"wav"),
              let sound = try? AVAudioPlayer(contentsOf:audio), sound.duration > 1
        else { finish("missing audio") }
        let test = NSWindow(contentRect:CGRect(x:screen.frame.midX-130,y:screen.frame.midY-110,width:260,height:220),
                            styleMask:[.titled,.closable],backing:.buffered,defer:false)
        test.title = "WinterDesk test fixture"
        test.orderFrontRegardless()
        let fixture = test.windowNumber
        // The production overlay excludes its own process. In this test only,
        // opt in this single fixture by ID to exercise the same WindowServer scan.
        view.smokeTestFixture = UInt32(fixture)
        view.snow = true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.8) {
            view.scanLedges()
            guard let first = view.ledges.first(where: { $0.id == UInt32(fixture) }),
                  !view.flakes.isEmpty else { finish("real window or snow not detected") }
            view.piles[first.id] = Pile(values:Array(repeating:4,count:32),lastSeen:ProcessInfo.processInfo.systemUptime)
            test.setFrameOrigin(CGPoint(x:test.frame.minX+35,y:test.frame.minY-20))
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
                view.scanLedges()
                guard let moved = view.ledges.first(where: {$0.id == first.id}),
                      abs(moved.rect.minX-first.rect.minX-35) < 2,
                      view.piles[first.id] == nil, !view.clumps.isEmpty else { finish("moved window did not shed snow") }
                test.orderOut(nil)
                finish()
            }
        }
    }
    func applicationWillTerminate(_ n: Notification) { timer?.invalidate() }
    @objc private func screensChanged(_ n: Notification) { rebuild() }
    @objc private func tick(_ t: Timer) { for v in views { v.step() } }
    private func rebuild() {
        for old in windows { old.orderOut(nil) }
        windows = NSScreen.screens.map { screen in
            let w=NSWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false; w.backgroundColor = .clear; w.isOpaque=false
            w.hasShadow=false; w.ignoresMouseEvents=true; w.hidesOnDeactivate=false
            w.level = .floating
            w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
            w.contentView=WinterView(frame:CGRect(origin:.zero,size:screen.frame.size))
            w.setFrame(screen.frame,display:false)
            w.orderFrontRegardless()
            return w
        }
        apply(saveSettings: !CommandLine.arguments.contains("--desktop-smoke-test"))
    }
    private func item(_ title: String,_ sel: Selector, state: Bool = false) -> NSMenuItem {
        let m=NSMenuItem(title:title,action:sel,keyEquivalent:"")
        m.target=self; m.state=state ? .on : .off; return m
    }
    private func apply(saveSettings: Bool = true) {
        for v in views {
            v.snow=snow;v.lights=lights;v.allEdges=border;v.countDown=countdown;v.density=density;v.tree=tree;v.needsDisplay=true
        }
        if saveSettings {
            for (k,v) in ["snow":snow,"lights":lights,"border":border,"countdown":countdown,"tree":tree] { defaults.set(v,forKey:k) }
            defaults.set(density,forKey:"density")
        }
        let m=NSMenu()
        let title=NSMenuItem(title:"Annan 雪夜桌面",action:nil,keyEquivalent:"")
        m.addItem(title);m.addItem(.separator())
        m.addItem(item("桌面飘雪与积雪",#selector(toggleSnow),state:snow))
        m.addItem(item("窗沿彩灯",#selector(toggleLights),state:lights))
        m.addItem(item("彩灯绕窗口四边",#selector(toggleBorder),state:border))
        m.addItem(item("显示圣诞树",#selector(toggleTree),state:tree))
        m.addItem(item("显示圣诞倒数",#selector(toggleCountdown),state:countdown))
        m.addItem(item("切换雪量：\(density == 65 ? "小雪" : density == 120 ? "中雪" : "大雪")",#selector(changeDensity)))
        m.addItem(item("在最前面的窗口堆雪人",#selector(placeMan)))
        m.addItem(item("清除雪人和积雪",#selector(clearScene)))
        m.addItem(.separator())
        for (i,name) in artLabels.enumerated() {
            let w=item("设为桌面壁纸：\(name)",#selector(setWallpaper(_:)));w.tag=i;m.addItem(w)
        }
        m.addItem(item("恢复应用更改前的壁纸",#selector(restoreWallpaper)))
        m.addItem(item("打开圣诞日历",#selector(openCalendar)))
        m.addItem(item("播放原创《冬夜小调》",#selector(toggleMusic),state:player?.isPlaying == true))
        m.addItem(.separator())
        m.addItem(item("退出",#selector(quit)))
        status.menu=m
    }
    @objc private func toggleSnow(){snow.toggle();apply()}
    @objc private func toggleLights(){lights.toggle();apply()}
    @objc private func toggleBorder(){border.toggle();apply()}
    @objc private func toggleTree(){tree.toggle();apply()}
    @objc private func toggleCountdown(){countdown.toggle();apply()}
    @objc private func changeDensity(){density = density == 65 ? 120 : (density == 120 ? 230 : 65);apply()}
    @objc private func placeMan(){
        let p=NSEvent.mouseLocation
        guard let v=views.first(where: { $0.window?.frame.contains(p) == true }) ?? views.first else {return}
        v.scanLedges(); v.snowman=v.ledges.first?.id; v.groundSnowman=v.snowman == nil
    }
    @objc private func clearScene(){ for v in views {v.piles.removeAll();v.clumps.removeAll();v.snowman=nil;v.groundSnowman=false} }
    @objc private func toggleMusic(){
        if player?.isPlaying == true { player?.stop();apply();return }
        guard let url=Bundle.main.url(forResource:"WinterLullaby",withExtension:"wav") else {return}
        do {
            player=try AVAudioPlayer(contentsOf:url)
            player?.numberOfLoops = -1
            player?.volume=0.33
            player?.play()
            apply()
        } catch {message("音频未能打开","检查应用资源是否完整。")}
    }
    @objc private func quit(){NSApp.terminate(nil)}
    private func message(_ title:String,_ body:String) {
        NSApp.activate(ignoringOtherApps:true)
        let a=NSAlert();a.messageText=title;a.informativeText=body;a.runModal()
    }
    private func screenID(_ s:NSScreen) -> String? {
        let desc = NSDeviceDescriptionKey("NSScreenNumber")
        return (s.deviceDescription[desc] as? NSNumber)?.stringValue
    }
    @objc private func setWallpaper(_ sender:NSMenuItem) {
        guard artNames.indices.contains(sender.tag),
              let bundled=Bundle.main.url(forResource:artNames[sender.tag],withExtension:"jpg") else {
            message("找不到壁纸","请确认从完整的 .app 启动。");return
        }
        let fm=FileManager.default
        guard let support=fm.urls(for:.applicationSupportDirectory,in:.userDomainMask).first else {return}
        let folder=support.appendingPathComponent("AnnanWinterDesk/Wallpapers",isDirectory:true)
        let copy=folder.appendingPathComponent(bundled.lastPathComponent)
        do {
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            if !fm.fileExists(atPath:copy.path) {try fm.copyItem(at:bundled,to:copy)}
        } catch {message("壁纸未设置","无法保存壁纸副本。");return}
        var book=defaults.dictionary(forKey:wallpaperStore) as? [String:[String:String]] ?? [:]
        var changed=0
        let space=NSWorkspace.shared
        for s in NSScreen.screens {
            guard let id=screenID(s),let prior=space.desktopImageURL(for:s) else {continue}
            let earlier = book[id]?["applied"] == prior.absoluteString ? book[id]?["original"] : prior.absoluteString
            guard let original=earlier else {continue}
            do {
                try space.setDesktopImageURL(copy,for:s,options:[.imageScaling:NSImageScaling.scaleProportionallyUpOrDown.rawValue,.allowClipping:true])
                book[id]=["original":original,"applied":copy.absoluteString]
                changed += 1
            } catch { continue }
        }
        defaults.set(book,forKey:wallpaperStore)
        if changed != NSScreen.screens.count {message("部分显示器未设置","已设置 \(changed) 台；未替换无法读取原壁纸的显示器。")}
    }
    @objc private func restoreWallpaper() {
        let workspace=NSWorkspace.shared
        var book=defaults.dictionary(forKey:wallpaperStore) as? [String:[String:String]] ?? [:]
        var changed=0
        for s in NSScreen.screens {
            guard let id=screenID(s),let before=book[id],let original=before["original"],let source=URL(string:original),
                  workspace.desktopImageURL(for:s)?.absoluteString == before["applied"] else {continue}
            do {try workspace.setDesktopImageURL(source,for:s,options:[:]);changed += 1;book.removeValue(forKey:id)}
            catch {continue}
        }
        defaults.set(book,forKey:wallpaperStore)
        message("恢复壁纸",changed == 0 ? "没有可安全恢复的壁纸。该操作不会覆盖你后来手动改的背景。" : "已恢复 \(changed) 台显示器的原图片。动态或空间设置可能需要在系统设置中重新选择。")
    }

    @objc private func openCalendar() {
        NSApp.activate(ignoringOtherApps:true)
        let today=Season.today()
        let result=NSTextField(wrappingLabelWithString:today.unlockedDoor==0 ? "每年 12 月 1 日开始开门。" : "已经解锁前 \(today.unlockedDoor) 扇门。")
        result.preferredMaxLayoutWidth=330
        result.lineBreakMode = .byWordWrapping
        let cal=NSStackView();cal.orientation = .vertical;cal.spacing=6;cal.alignment = .leading
        let handler=DoorController(label:result,season:today)
        for row in 0..<5 {
            let g=NSStackView();g.spacing=5
            for col in 1...5 {
                let n=row*5+col
                let b=NSButton(title:String(n),target:handler,action:#selector(DoorController.tap(_:)))
                b.tag=n;b.isEnabled=n<=today.unlockedDoor
                if defaults.bool(forKey:"opened.\(today.year).\(n)") { b.title = "✓ \(n)" }
                b.widthAnchor.constraint(equalToConstant:58).isActive=true
                g.addArrangedSubview(b)
            }
            cal.addArrangedSubview(g)
        }
        cal.addArrangedSubview(result)
        let alert=NSAlert()
        alert.messageText="圣诞倒数 · "+today.label
        alert.informativeText="12 月每天解锁一扇门。已解锁的门可以回看。"
        alert.accessoryView=cal;cal.layoutSubtreeIfNeeded();cal.frame.size=cal.fittingSize
        alert.addButton(withTitle:"关闭")
        withExtendedLifetime(handler) { _ = alert.runModal() }
    }
}
final class DoorController:NSObject {
    let label:NSTextField
    let season:Season
    init(label:NSTextField, season:Season){self.label=label;self.season=season}
    @objc func tap(_ button:NSButton) {
        guard button.tag >= 1, button.tag <= season.unlockedDoor else {return}
        let messages=["雪落在窗沿，今天给自己留一盏暖灯。","停一停，数三片不同方向的雪。","窗外很冷，屋里那束灯光很暖。","给今天的代码留一句好懂的注释。","把一颗想法像礼物一样收藏起来。"]
        let d=button.tag, key="opened.\(season.year).\(d)"
        defaults.set(true,forKey:key)
        label.stringValue=d == 25 ? "25 · 圣诞快乐，愿你等到自己的雪。" : "\(d) · "+messages[(d-1)%messages.count]
        button.title="✓ \(d)"
    }
}

let app=NSApplication.shared
let appController=AppDelegate()
app.delegate=appController
app.setActivationPolicy(.accessory)
app.run()
