import AppKit
import CoreGraphics
import AVFoundation

let defaults = UserDefaults.standard
let artNames = ["Cabin", "Aurora", "Twilight"]
let artLabels = ["蓝夜木屋", "极光森林", "暮色灯火"]
// Only the outermost four points of the menu-bar reservation are drawn.
private enum TopEdge {
    static let height: CGFloat = 4

    static func segments(on screen: NSScreen) -> [NSRect] {
        let frame = screen.frame
        guard frame.maxY - screen.visibleFrame.maxY >= 18 else { return [] }
        let spans: [NSRect]
        if screen.safeAreaInsets.top > 0 {
            spans = [screen.auxiliaryTopLeftArea,screen.auxiliaryTopRightArea].compactMap { $0 }
        } else {
            spans = [frame]
        }
        return spans.compactMap { span in
            let left = ceil(max(span.minX+3, frame.minX+6))
            let right = floor(min(span.maxX-3, frame.maxX-6))
            guard right-left > 12 else { return nil }
            return CGRect(x:left,y:frame.maxY-height,width:right-left,height:height)
        }
    }
}

private final class TopEdgeWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class TopEdgeSnowView: NSView {
    var frameTime: Double = 0
    var intensity = 10
    var salt: Double = 0
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        // Clip even at rounded edges of individual particles.
        NSBezierPath(rect:bounds).addClip()
        let n = max(3, Int(bounds.width/640*Double(intensity)))
        for i in 0..<n {
            let seed = Double(i) + salt
            let speed = 2.0 + Double(i%6)*0.47
            let travel = (frameTime*speed + Double((i*83)%301)*0.12).truncatingRemainder(dividingBy:6)
            let position = sin(seed*138.417)*43758.5453
            let x = 2 + (position-floor(position))*max(1,bounds.width-4) + sin(frameTime*0.83+seed)*1.15
            let y = 5-travel
            let opacity = max(0,min(1,min(y/0.8,(4-y)/0.8)))
            guard opacity > 0 else { continue }
            let radius = i%4 == 0 ? 0.94 : 0.60
            NSColor.black.withAlphaComponent(0.33*opacity).setFill()
            NSBezierPath(ovalIn:CGRect(x:x-radius-0.5,y:y-radius-0.5,width:radius*2+1,height:radius*2+1)).fill()
            NSColor.white.withAlphaComponent(0.94*opacity).setFill()
            NSBezierPath(ovalIn:CGRect(x:x-radius,y:y-radius,width:radius*2,height:radius*2)).fill()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem!
    private var timer: Timer?
    private var edges: [NSWindow] = []
    private var currentSegments: [NSRect] = []
    private var lastLayout: Double = -1
    private var pausedForSession = false
    private var snow = true
    private var density = 10
    private var player: AVAudioPlayer?
    private var panel: NSWindow?
    private var snowButton: NSButton?
    private var snowAmount: NSSegmentedControl?
    private var musicButton: NSButton?
    private let wallpaperStore = "wallpaperSnapshots.v1"
    private let smoke = CommandLine.arguments.contains("--desktop-smoke-test")
    private let startTime = ProcessInfo.processInfo.systemUptime

    func applicationDidFinishLaunching(_ n: Notification) {
        if defaults.object(forKey:"snow") != nil { snow=defaults.bool(forKey:"snow") }
        let saved = defaults.integer(forKey:"menuBarDensity")
        if [6,10,15].contains(saved) { density=saved }
        if smoke { snow = true }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.toolTip = "Annan 雪夜桌面"
        status.button?.setAccessibilityLabel("Annan 雪夜桌面")
        status.button?.image = NSImage(systemSymbolName:"snowflake",accessibilityDescription:"Annan 雪夜桌面")
        NotificationCenter.default.addObserver(self,selector:#selector(layoutChanged(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self,selector:#selector(layoutChanged(_:)),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        workspace.addObserver(self,selector:#selector(sessionInactivated(_:)),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        workspace.addObserver(self,selector:#selector(sessionActivated(_:)),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        apply()
        if smoke { runTopEdgeSmokeTest() }
        else { showControls() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControls()
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let m=NSMenu()
        m.addItem(item("打开雪夜控制面板",#selector(showControls)))
        m.addItem(item(snow ? "暂停顶部飘雪" : "恢复顶部飘雪",#selector(toggleSnow)))
        m.addItem(item("切换雪量",#selector(changeDensity)))
        return m
    }

    @objc private func showControls() {
        if panel == nil {
            let w=NSWindow(contentRect:CGRect(x:0,y:0,width:398,height:310),
                           styleMask:[.titled,.closable,.miniaturizable],
                           backing:.buffered,defer:false)
            w.title="Annan 雪夜桌面"
            w.isReleasedWhenClosed=false
            let icon=NSImageView(image:NSApp.applicationIconImage)
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.widthAnchor.constraint(equalToConstant:76).isActive=true
            icon.heightAnchor.constraint(equalToConstant:76).isActive=true
            let title=NSTextField(labelWithString:"雪夜桌面")
            title.font = .systemFont(ofSize:26,weight:.semibold)
            let subtitle=NSTextField(labelWithString:"让雪落在屏幕最顶端。")
            subtitle.textColor = .secondaryLabelColor
            let copy=NSStackView(views:[title,subtitle]); copy.orientation = .vertical; copy.alignment = .leading; copy.spacing=3
            let hero=NSStackView(views:[icon,copy]); hero.spacing=10; hero.alignment = .centerY

            let toggle=NSButton(checkboxWithTitle:"顶部外沿飘雪",target:self,action:#selector(toggleSnow))
            let amounts=NSSegmentedControl(labels:["小雪","中雪","大雪"],trackingMode:.selectOne,target:self,action:#selector(pickDensity(_:)))
            amounts.setAccessibilityLabel("雪量")
            amounts.controlSize = .large
            let densityLabel=NSTextField(labelWithString:"雪量")
            let amountRow=NSStackView(views:[densityLabel,amounts]); amountRow.spacing=12; amountRow.alignment = .centerY
            let music=NSButton(checkboxWithTitle:"播放原创音乐",target:self,action:#selector(toggleMusic))
            let calendar=NSButton(title:"打开圣诞日历",target:self,action:#selector(openCalendar))
            let extras=NSStackView(views:[music,calendar]); extras.spacing=20; extras.alignment = .centerY
            let hint=NSTextField(wrappingLabelWithString:"雪花不会进入应用窗口，也不会影响状态图标。关闭面板后动画继续运行。")
            hint.textColor = .secondaryLabelColor
            hint.maximumNumberOfLines=2
            let stack=NSStackView(views:[hero,toggle,amountRow,extras,hint])
            stack.orientation = .vertical; stack.alignment = .leading; stack.spacing=14
            stack.translatesAutoresizingMaskIntoConstraints=false
            guard let root=w.contentView else { return }
            root.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:25),
                stack.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-25),
                stack.centerYAnchor.constraint(equalTo:root.centerYAnchor),
                hint.widthAnchor.constraint(lessThanOrEqualToConstant:348)
            ])
            panel=w; snowButton=toggle; snowAmount=amounts; musicButton=music
            w.center()
        }
        syncPanel()
        NSApp.activate(ignoringOtherApps:true)
        panel?.deminiaturize(nil)
        panel?.makeKeyAndOrderFront(nil)
    }

    @objc private func pickDensity(_ sender: NSSegmentedControl) {
        let values=[6,10,15]
        guard values.indices.contains(sender.selectedSegment) else { return }
        density=values[sender.selectedSegment]
        apply()
    }

    private func syncPanel() {
        snowButton?.state=snow ? .on : .off
        let index=density == 6 ? 0 : (density == 10 ? 1 : 2)
        snowAmount?.selectedSegment=index
        snowAmount?.isEnabled=snow
        musicButton?.state=player?.isPlaying == true ? .on : .off
    }

    func applicationWillTerminate(_ n: Notification) { timer?.invalidate(); removeEdges() }

    private func removeEdges() {
        for w in edges { w.orderOut(nil) }
        edges.removeAll()
        currentSegments.removeAll()
    }

    @objc private func layoutChanged(_ n: Notification) { updateLayout() }
    @objc private func sessionInactivated(_ n: Notification) { pausedForSession=true; removeEdges() }
    @objc private func sessionActivated(_ n: Notification) { pausedForSession=false; updateLayout() }

    private func updateLayout() {
        let next = (snow && !pausedForSession) ? NSScreen.screens.flatMap(TopEdge.segments(on:)) : []
        guard next != currentSegments else { return }
        removeEdges()
        currentSegments=next
        for (i,rect) in next.enumerated() {
            let w=TopEdgeWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false
            w.animationBehavior = .none
            w.isOpaque=false; w.backgroundColor = .clear
            w.hasShadow=false; w.ignoresMouseEvents=true; w.hidesOnDeactivate=false
            w.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.mainMenuWindow))+1)
            w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
            let canvas=TopEdgeSnowView(frame:CGRect(origin:.zero,size:rect.size))
            canvas.salt=Double(i)*191.1
            canvas.intensity=density
            w.contentView=canvas
            w.setFrame(rect,display:true)
            w.orderFrontRegardless()
            edges.append(w)
        }
    }

    @objc private func tick(_ t: Timer) {
        guard snow, !pausedForSession else { return }
        let now=ProcessInfo.processInfo.systemUptime-startTime
        if now-lastLayout > 0.5 { updateLayout(); lastLayout=now }
        for w in edges {
            guard let canvas=w.contentView as? TopEdgeSnowView else { continue }
            canvas.frameTime=now
            canvas.intensity=density
            canvas.needsDisplay=true
        }
    }

    private func runTopEdgeSmokeTest() {
        func finish(_ error: String? = nil) -> Never {
            if let error { FileHandle.standardError.write(Data(("Top-edge test failed: " + error + "\n").utf8)) }
            else { print("Smoke test passed: top-edge snow, Dock icon and menu, reopen controls, density, pause/resume, and bundled resources.") }
            fflush(stdout)
            exit(error == nil ? 0 : 1)
        }
        guard status.button != nil, status.length == NSStatusItem.squareLength, !edges.isEmpty else { finish("menu-bar edge unavailable") }
        guard edges.allSatisfy({ w in
            let valid = NSScreen.screens.contains { screen in
                TopEdge.segments(on:screen).contains(w.frame) &&
                abs(w.frame.maxY - screen.frame.maxY) < 0.2 &&
                w.frame.minY >= screen.visibleFrame.maxY
            }
            return valid && w.isVisible && w.ignoresMouseEvents && w.frame.height == TopEdge.height
        }) else { finish("invalid edge frames: " + edges.map { "\($0.frame) visible=\($0.isVisible)" }.joined(separator:", ") + " expected " + String(describing:currentSegments)) }
        guard let view=edges.first?.contentView as? TopEdgeSnowView else { finish("snow canvas missing") }
        func bitmap(at time: Double) -> NSBitmapImageRep? {
            view.frameTime=time
            guard let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds) else { return nil }
            view.cacheDisplay(in:view.bounds,to:rep)
            return rep
        }
        guard let a=bitmap(at:0), let b=bitmap(at:0.46), a.tiffRepresentation != b.tiffRepresentation,
              (0..<a.pixelsWide).contains(where: { x in
                  (0..<a.pixelsHigh).contains(where: { y in (a.colorAt(x:x,y:y)?.alphaComponent ?? 0) > 0.2 })
              }) else { finish("edge snow frames not rendered") }
        toggleSnow()
        guard timer == nil, edges.isEmpty, status.button?.image != nil else { finish("pause did not clear edge") }
        toggleSnow()
        guard timer?.isValid == true, !edges.isEmpty else { finish("resume did not restore edge") }
        guard NSApp.activationPolicy() == .regular,
              let url=Bundle.main.url(forResource:"WinterDesk",withExtension:"icns"),
              NSImage(contentsOf:url)?.isValid == true,
              applicationDockMenu(NSApp)?.items.count == 3 else { finish("missing Dock integration") }
        _ = applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
        guard panel?.isVisible == true, let selector=snowAmount, let switcher=snowButton else { finish("Dock reopen did not show controls") }
        selector.selectedSegment=2
        pickDensity(selector)
        guard density == 15 else { finish("panel snow density not applied") }
        switcher.performClick(nil)
        guard !snow, timer == nil, edges.isEmpty else { finish("panel toggle failed") }
        switcher.performClick(nil)
        guard snow, !edges.isEmpty else { finish("panel resume failed") }
        panel?.orderOut(nil)
        for name in artNames {
            guard let url = Bundle.main.url(forResource:name,withExtension:"jpg"), NSImage(contentsOf:url)?.isValid == true
            else { finish("missing art: " + name) }
        }
        guard let url = Bundle.main.url(forResource:"WinterLullaby",withExtension:"wav"),
              let audio = try? AVAudioPlayer(contentsOf:url), audio.duration > 1 else { finish("missing audio") }
        finish()
    }

    private func item(_ title: String,_ sel: Selector, state: Bool = false) -> NSMenuItem {
        let m=NSMenuItem(title:title,action:sel,keyEquivalent:"")
        m.target=self; m.state=state ? .on : .off; return m
    }
    private func apply() {
        if !smoke {
            defaults.set(snow,forKey:"snow")
            defaults.set(density,forKey:"menuBarDensity")
        }
        if snow {
            updateLayout()
            if timer == nil {
                let t=Timer(timeInterval:1.0/16.0,target:self,selector:#selector(tick(_:)),userInfo:nil,repeats:true)
                t.tolerance=0.012
                RunLoop.main.add(t,forMode:.common)
                timer=t
            }
        } else {
            timer?.invalidate()
            timer=nil
            removeEdges()
        }
        let m=NSMenu()
        let title=NSMenuItem(title:"Annan 雪夜桌面",action:nil,keyEquivalent:"")
        m.addItem(title);m.addItem(.separator())
        m.addItem(item("打开控制面板",#selector(showControls)))
        m.addItem(item("顶部外沿飘雪",#selector(toggleSnow),state:snow))
        m.addItem(item("切换雪量：\(density == 6 ? "小雪" : density == 10 ? "中雪" : "大雪")",#selector(changeDensity)))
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
        syncPanel()
    }
    @objc private func toggleSnow(){snow.toggle();apply()}
    @objc private func changeDensity(){density = density == 6 ? 10 : (density == 10 ? 15 : 6);apply()}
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
app.setActivationPolicy(.regular)
app.run()
