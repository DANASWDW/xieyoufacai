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
    private var fields: [NSWindow] = []
    private var currentFields: [NSRect] = []
    private var immersive = true
    private var videoScene = false
    private var warmLights = false
    private var backdrops: [NSWindow] = []
    private var backdropFrames: [NSRect] = []
    private var demoPanelID: UInt32?
    private let launchScene = CommandLine.arguments.contains("--video-scene")
    private var currentSegments: [NSRect] = []
    private var lastLayout: Double = -1
    private var pausedForSession = false
    private var snow = true
    private var density = 10
    private var player: AVAudioPlayer?
    private var panel: NSWindow?
    private var snowButton: NSButton?
    private var sceneButton: NSButton?
    private var snowAmount: NSSegmentedControl?
    private var snowScope: NSSegmentedControl?
    private var musicButton: NSButton?
    private let wallpaperStore = "wallpaperSnapshots.v1"
    private let smoke = CommandLine.arguments.contains("--desktop-smoke-test")
    private let startTime = ProcessInfo.processInfo.systemUptime

    func applicationDidFinishLaunching(_ n: Notification) {
        if defaults.object(forKey:"snow") != nil { snow=defaults.bool(forKey:"snow") }
        let saved = defaults.integer(forKey:"menuBarDensity")
        if [6,10,15,19].contains(saved) { density=min(saved,15) }
        if defaults.object(forKey:"fullScreenSnow") != nil { immersive=defaults.bool(forKey:"fullScreenSnow") }
        videoScene=defaults.bool(forKey:"videoScene")
        warmLights=defaults.bool(forKey:"warmLights")
        if smoke { snow=true; immersive=true; videoScene=false }
        if launchScene { videoScene=true; snow=true; immersive=true; density=15 }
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
        else {
            showControls()
            if launchScene, let n=panel?.windowNumber, n>0 { demoPanelID=UInt32(n) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showControls()
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let m=NSMenu()
        m.addItem(item("打开雪夜控制面板",#selector(showControls)))
        m.addItem(item(snow ? "暂停飘雪" : "恢复飘雪",#selector(toggleSnow)))
        m.addItem(item("切换雪量",#selector(changeDensity)))
        m.addItem(item("全屏飘雪",#selector(toggleScope),state:immersive))
        m.addItem(item("视频场景：蓝夜木屋",#selector(toggleVideoScene),state:videoScene))
        return m
    }

    @objc private func showControls() {
        if panel == nil {
            let w=NSWindow(contentRect:CGRect(x:0,y:0,width:420,height:404),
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
            let subtitle=NSTextField(labelWithString:"从屏幕顶端落下的冬雪。")
            subtitle.textColor = .secondaryLabelColor
            let copy=NSStackView(views:[title,subtitle]); copy.orientation = .vertical; copy.alignment = .leading; copy.spacing=3
            let hero=NSStackView(views:[icon,copy]); hero.spacing=10; hero.alignment = .centerY

            let scene=NSButton(checkboxWithTitle:"视频场景：蓝夜木屋 · 窗沿雪人",target:self,action:#selector(toggleVideoScene))
            let toggle=NSButton(checkboxWithTitle:"开启飘雪",target:self,action:#selector(toggleSnow))
            let amounts=NSSegmentedControl(labels:["小雪","中雪","大雪"],trackingMode:.selectOne,target:self,action:#selector(pickDensity(_:)))
            amounts.setAccessibilityLabel("雪量")
            amounts.controlSize = .large
            let scope=NSSegmentedControl(labels:["仅顶部外沿","全屏飘雪"],trackingMode:.selectOne,target:self,action:#selector(pickScope(_:)))
            scope.setAccessibilityLabel("飘雪范围")
            scope.controlSize = .large
            let scopeLabel=NSTextField(labelWithString:"范围")
            let scopeRow=NSStackView(views:[scopeLabel,scope]); scopeRow.spacing=12; scopeRow.alignment = .centerY
            let densityLabel=NSTextField(labelWithString:"雪量")
            let amountRow=NSStackView(views:[densityLabel,amounts]); amountRow.spacing=12; amountRow.alignment = .centerY
            let music=NSButton(checkboxWithTitle:"播放原创音乐",target:self,action:#selector(toggleMusic))
            let calendar=NSButton(title:"打开圣诞日历",target:self,action:#selector(openCalendar))
            let extras=NSStackView(views:[music,calendar]); extras.spacing=20; extras.alignment = .centerY
            let hint=NSTextField(wrappingLabelWithString:"全屏模式避开状态图标，雪花不会拦截点击。关闭面板后动画继续运行。")
            hint.textColor = .secondaryLabelColor
            hint.maximumNumberOfLines=2
            let stack=NSStackView(views:[hero,scene,toggle,scopeRow,amountRow,extras,hint])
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
            panel=w; sceneButton=scene; snowButton=toggle; snowAmount=amounts; snowScope=scope; musicButton=music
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

    @objc private func pickScope(_ sender: NSSegmentedControl) {
        guard sender.selectedSegment == 0 || sender.selectedSegment == 1 else { return }
        immersive=sender.selectedSegment == 1
        apply()
    }
    @objc private func toggleScope(){immersive.toggle();apply()}

    @objc private func toggleLights(){warmLights.toggle();apply()}

    @objc private func toggleVideoScene() {
        videoScene.toggle()
        if videoScene {
            snow=true
            immersive=true
            if let n=panel?.windowNumber,n>0, panel?.isVisible == true { demoPanelID=UInt32(n) }
        } else { demoPanelID=nil }
        apply()
    }

    private func syncPanel() {
        sceneButton?.state=videoScene ? .on : .off
        snowButton?.state=snow ? .on : .off
        let index=density == 6 ? 0 : (density == 10 ? 1 : 2)
        snowAmount?.selectedSegment=index
        snowAmount?.isEnabled=snow
        snowScope?.selectedSegment=immersive ? 1 : 0
        snowScope?.isEnabled=snow
        musicButton?.state=player?.isPlaying == true ? .on : .off
    }

    func applicationWillTerminate(_ n: Notification) { timer?.invalidate(); removeEdges(); removeFields(); removeBackdrops() }

    private func removeEdges() {
        for w in edges { w.orderOut(nil) }
        edges.removeAll()
        currentSegments.removeAll()
    }

    private func removeBackdrops() {
        for w in backdrops { w.orderOut(nil) }
        backdrops.removeAll()
        backdropFrames.removeAll()
    }

    private func updateBackdrops() {
        let positions=videoScene && !pausedForSession ? NSScreen.screens.map(\.frame) : []
        guard positions != backdropFrames else { return }
        removeBackdrops()
        guard !positions.isEmpty, let url=Bundle.main.url(forResource:"Cabin",withExtension:"jpg"),
              let art=NSImage(contentsOf:url),art.isValid else { return }
        backdropFrames=positions
        for rect in positions {
            let w=TopEdgeWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false;w.hidesOnDeactivate=false
            w.isOpaque=true;w.hasShadow=false;w.ignoresMouseEvents=true
            w.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopIconWindow))-1)
            w.collectionBehavior=[.canJoinAllSpaces,.ignoresCycle,.stationary]
            w.contentView=CabinBackdropView(frame:CGRect(origin:.zero,size:rect.size),image:art)
            w.setFrame(rect,display:true)
            w.orderFrontRegardless()
            backdrops.append(w)
        }
    }

    private func removeFields() {
        for w in fields { w.orderOut(nil) }
        fields.removeAll()
        currentFields.removeAll()
    }

    private func fieldRect(on screen: NSScreen) -> NSRect {
        // Keep the real status bar, clock and camera notch clear at all times.
        let bounds=screen.frame
        let reserve=max(27,screen.safeAreaInsets.top,bounds.maxY-screen.visibleFrame.maxY)
        return CGRect(x:bounds.minX,y:bounds.minY,width:bounds.width,height:max(0,bounds.height-reserve-1))
    }

    private func updateSnowFields() {
        let allowed=snow && immersive && !pausedForSession
        let next=allowed ? NSScreen.screens.map(fieldRect(on:)).filter { $0.height > 40 } : []
        guard next != currentFields else { return }
        removeFields()
        currentFields=next
        for rect in next {
            let w=TopEdgeWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false
            w.isOpaque=false
            w.backgroundColor = .clear
            w.hasShadow=false
            w.hidesOnDeactivate=false
            w.ignoresMouseEvents=true
            // Below the Dock, menus, dialogs and the optional top-edge strip.
            w.level = .floating
            w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
            let view=SnowfallView(frame:CGRect(origin:.zero,size:rect.size))
            w.contentView=view
            w.setFrame(rect,display:true)
            w.orderFrontRegardless()
            view.advance(at:ProcessInfo.processInfo.systemUptime-startTime,density:density)
            fields.append(w)
        }
    }

    @objc private func layoutChanged(_ n: Notification) { updateLayout() }
    @objc private func sessionInactivated(_ n: Notification) { pausedForSession=true; removeEdges(); removeFields(); removeBackdrops() }
    @objc private func sessionActivated(_ n: Notification) { pausedForSession=false; updateLayout() }

    private func updateLayout() {
        updateBackdrops()
        updateSnowFields()
        for w in fields { (w.contentView as? SnowfallView)?.setFrost(videoScene) }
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
        for w in fields {
            guard let snowfield=w.contentView as? SnowfallView else { continue }
            snowfield.frost?.lightsEnabled=warmLights
            snowfield.frost?.testWindow = (smoke || panel?.isKeyWindow == true) ? demoPanelID : nil
            snowfield.frost?.update(at:now,frame:w.frame)
            snowfield.advance(at:now,density:density)
        }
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
            else { print("Smoke test passed: full-screen downward snowfall, top-only switch, Dock icon and menu, reopen controls, density, pause/resume, temporary scene art, real window snowman tracking, accumulation and bundled resources.") }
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
              applicationDockMenu(NSApp)?.items.count == 5 else { finish("missing Dock integration") }
        guard !fields.isEmpty, fields.allSatisfy({ $0.isVisible && $0.ignoresMouseEvents && currentFields.contains($0.frame) }),
              let field=fields.first, let snowView=field.contentView as? SnowfallView
        else { finish("full-screen field missing or intercepts input") }
        let before=snowView.snapshot()
        let now=ProcessInfo.processInfo.systemUptime-startTime
        snowView.advance(at:now+0.04,density:density)
        let after=snowView.snapshot()
        let down=zip(before,after).filter { $0.position.y > $1.position.y }.count
        let quarters=Set(before.map { min(3,max(0,Int($0.position.y/max(1,field.frame.height)*4))) })
        guard before.count >= 40, quarters.count == 4, down >= before.count*9/10,
              before.contains(where:{$0.size>10}), before.contains(where:{$0.size<5})
        else { finish("snow does not cover the screen or fall downward in layers") }
        _ = applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
        guard panel?.isVisible == true, let selector=snowAmount, let switcher=snowButton, let scope=snowScope else { finish("Dock reopen did not show controls") }
        scope.selectedSegment=0
        pickScope(scope)
        guard fields.isEmpty, !edges.isEmpty else { finish("top-only mode did not hide the full field") }
        scope.selectedSegment=1
        pickScope(scope)
        guard !fields.isEmpty else { finish("full scope did not restore the field") }
        selector.selectedSegment=2
        pickDensity(selector)
        guard density == 15 else { finish("panel snow density not applied") }
        switcher.performClick(nil)
        guard !snow, timer == nil, edges.isEmpty, fields.isEmpty else { finish("panel toggle failed") }
        switcher.performClick(nil)
        guard snow, !edges.isEmpty, !fields.isEmpty else { finish("panel resume failed") }
        toggleVideoScene()
        guard let frostField=fields.first, let frostView=frostField.contentView as? SnowfallView, let frost=frostView.frost,
              !backdrops.isEmpty, backdrops.allSatisfy({ $0.isVisible && $0.ignoresMouseEvents && $0.level.rawValue < Int(CGWindowLevelForKey(.desktopIconWindow)) })
        else { finish("video scene art or window decor not available") }
        guard let screen=NSScreen.screens.first else { finish("test screen missing") }
        let fixture=NSWindow(contentRect:CGRect(x:screen.frame.midX-190,y:screen.frame.midY-130,width:380,height:195),
                             styleMask:[.titled,.closable],backing:.buffered,defer:false)
        panel?.orderOut(nil)
        NSApp.activate(ignoringOtherApps:true)
        fixture.makeKeyAndOrderFront(nil)
        fixture.orderFrontRegardless()
        let id=UInt32(fixture.windowNumber)
        demoPanelID=id;frost.testWindow=id
        func runFrostCheck(_ attempt: Int) {
            let t=Double(attempt)+30
            frost.update(at:t,frame:frostField.frame)
            guard let ledge=frost.tracked(id) else {
                if attempt<4 { DispatchQueue.main.asyncAfter(deadline:.now()+0.18) { runFrostCheck(attempt+1) }; return }
                let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
                let os=list.first { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }
                finish("window geometry not detected: status=\(fixture.isVisible) layer=\(String(describing:os?[kCGWindowLayer as String])) bounds=\(String(describing:os?[kCGWindowBounds as String])) snowField=\(frostField.frame)")
            }
            guard frost.hasSnowman else { finish("snowman not displayed") }
            let previousX=frost.snowmanPosition().x
            let oldDepth=frost.bankDepth(on:id)
            for _ in 0..<15 { _=frost.catchFlake(x:ledge.midX,from:ledge.minY+4,to:ledge.minY-2) }
            guard frost.bankDepth(on:id)>oldDepth else { finish("snow did not accumulate on the ledge") }
            let target=fixture.frame.offsetBy(dx:44,dy:-15)
            fixture.setFrame(target,display:true,animate:false)
            fixture.makeKeyAndOrderFront(nil)
            func verifyMoved(_ n: Int) {
                frost.update(at:t+1+Double(n)*0.3,frame:frostField.frame)
                if let updated=frost.tracked(id), updated.minX>ledge.minX+20,
                   abs(frost.snowmanPosition().x-(updated.minX+updated.width*0.64))<2 {
                    fixture.orderOut(nil); self.panel?.orderOut(nil)
                    self.toggleVideoScene()
                    guard self.backdrops.isEmpty, frostView.frost==nil else { finish("exiting video scene did not clear transient art") }
                    finish()
                }
                if n<6 { DispatchQueue.main.asyncAfter(deadline:.now()+0.19) { verifyMoved(n+1) }; return }
                finish("snowman did not track the moved window: original=\(ledge), moved=\(String(describing:frost.tracked(id))), previousX=\(previousX), currentX=\(frost.snowmanPosition().x), fixture=\(fixture.frame)")
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.22) { verifyMoved(0) }
        }
        for name in artNames {
            guard let url = Bundle.main.url(forResource:name,withExtension:"jpg"), NSImage(contentsOf:url)?.isValid == true
            else { finish("missing art: " + name) }
        }
        guard let url = Bundle.main.url(forResource:"WinterLullaby",withExtension:"wav"),
              let audio = try? AVAudioPlayer(contentsOf:url), audio.duration > 1 else { finish("missing audio") }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) { runFrostCheck(0) }
    }

    private func item(_ title: String,_ sel: Selector, state: Bool = false) -> NSMenuItem {
        let m=NSMenuItem(title:title,action:sel,keyEquivalent:"")
        m.target=self; m.state=state ? .on : .off; return m
    }
    private func apply() {
        if !smoke {
            defaults.set(snow,forKey:"snow")
            defaults.set(density,forKey:"menuBarDensity")
            defaults.set(immersive,forKey:"fullScreenSnow")
            defaults.set(videoScene,forKey:"videoScene")
            defaults.set(warmLights,forKey:"warmLights")
        }
        if snow {
            updateLayout()
            if timer == nil {
                let t=Timer(timeInterval:1.0/30.0,target:self,selector:#selector(tick(_:)),userInfo:nil,repeats:true)
                t.tolerance=0.004
                RunLoop.main.add(t,forMode:.common)
                timer=t
            }
        } else {
            timer?.invalidate()
            timer=nil
            removeEdges()
            removeFields()
        }
        updateBackdrops()
        let m=NSMenu()
        let title=NSMenuItem(title:"Annan 雪夜桌面",action:nil,keyEquivalent:"")
        m.addItem(title);m.addItem(.separator())
        m.addItem(item("打开控制面板",#selector(showControls)))
        m.addItem(item("窗沿暖色彩灯（视频场景）",#selector(toggleLights),state:warmLights))
        m.addItem(item("视频场景：蓝夜木屋",#selector(toggleVideoScene),state:videoScene))
        m.addItem(item("开启飘雪",#selector(toggleSnow),state:snow))
        m.addItem(item("全屏飘雪",#selector(toggleScope),state:immersive))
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
