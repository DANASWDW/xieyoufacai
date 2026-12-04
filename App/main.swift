import AppKit
import CoreGraphics
import AVFoundation

let defaults = UserDefaults.standard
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
    var intensity = 150
    var salt: Double = 0
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        // Clip even at rounded edges of individual particles.
        NSBezierPath(rect:bounds).addClip()
        let n = max(3, Int(bounds.width/640*Double(intensity)/10))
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
    private var dockWinter = true
    private var dockStage: NSWindow?
    private var dockCheckedAt: Double = -1
    private var lightsMode = 1
    private var sweepTool = 0
    private var selectedWind = 0
    private var lastPointer: CGPoint?
    private let windOptions: [CGFloat] = [-54,-23,0,23,54]
    private var toolControl: NSSegmentedControl?
    private var windControl: NSSegmentedControl?
    private var demoPanelID: UInt32?
    private let launchScene = CommandLine.arguments.contains("--video-scene")
    private var currentSegments: [NSRect] = []
    private var lastLayout: Double = -1
    private var pausedForSession = false
    private var snow = true
    private var density = 150
    private var player: AVAudioPlayer?
    private var panel: NSWindow?
    private var snowButton: NSButton?
    private var sceneButton: NSButton?
    private var dockSnowButton: NSButton?
    private var snowAmount: NSSegmentedControl?
    private var snowScope: NSSegmentedControl?
    private var musicButton: NSButton?
    private let smoke = CommandLine.arguments.contains("--desktop-smoke-test")
    private let startTime = ProcessInfo.processInfo.systemUptime

    func applicationDidFinishLaunching(_ n: Notification) {
        if let url=Bundle.main.url(forResource:"Caishen",withExtension:"icns"),
           let icon=NSImage(contentsOf:url) {
            NSApp.applicationIconImage=icon
        }
        if defaults.object(forKey:"snow") != nil { snow=defaults.bool(forKey:"snow") }
        let saved = defaults.integer(forKey:"menuBarDensity")
        switch saved {
        case 6: density=75
        case 19: density=190
        case 75,150,190: density=saved
        default: density=150
        }
        if defaults.object(forKey:"fullScreenSnow") != nil { immersive=defaults.bool(forKey:"fullScreenSnow") }
        videoScene=defaults.bool(forKey:"videoScene")
        if defaults.object(forKey:"windowLightMode") != nil {
            lightsMode=min(2,max(0,defaults.integer(forKey:"windowLightMode")))
        } else if defaults.bool(forKey:"warmLights") { lightsMode=2 }
        sweepTool=min(2,max(0,defaults.integer(forKey:"sweepTool")))
        selectedWind=min(2,max(-2,defaults.integer(forKey:"selectedWind")))
        if defaults.object(forKey:"dockWinter") != nil { dockWinter=defaults.bool(forKey:"dockWinter") }
        if smoke { snow=true; immersive=true; videoScene=false; density=150; dockWinter=true; sweepTool=0; selectedWind=0 }
        if launchScene { videoScene=true; snow=true; immersive=true; density=150 }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.toolTip = "nanoerDong"
        status.button?.setAccessibilityLabel("nanoerDong")
        status.button?.image = NSImage(systemSymbolName:"snowflake",accessibilityDescription:"nanoerDong")
        NotificationCenter.default.addObserver(self,selector:#selector(layoutChanged(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self,selector:#selector(layoutChanged(_:)),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        workspace.addObserver(self,selector:#selector(applicationWindowChanged(_:)),name:NSWorkspace.didLaunchApplicationNotification,object:nil)
        workspace.addObserver(self,selector:#selector(applicationWindowChanged(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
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
        m.addItem(item("窗沿积雪与雪人",#selector(toggleVideoScene),state:videoScene))
        m.addItem(item("Dock 冬景：雪屋、推雪车、雪橇",#selector(toggleDockWinter),state:dockWinter))
        return m
    }

    @objc private func showControls() {
        if panel == nil {
            let w=NSWindow(contentRect:CGRect(x:0,y:0,width:440,height:530),
                           styleMask:[.titled,.closable,.miniaturizable],
                           backing:.buffered,defer:false)
            w.title="nanoerDong"
            w.isReleasedWhenClosed=false
            let icon=NSImageView(image:NSApp.applicationIconImage)
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.widthAnchor.constraint(equalToConstant:76).isActive=true
            icon.heightAnchor.constraint(equalToConstant:76).isActive=true
            let title=NSTextField(labelWithString:"nanoerDong")
            title.font = .systemFont(ofSize:26,weight:.semibold)
            let subtitle=NSTextField(labelWithString:"从屏幕顶端落下的冬雪。")
            subtitle.textColor = .secondaryLabelColor
            let copy=NSStackView(views:[title,subtitle]); copy.orientation = .vertical; copy.alignment = .leading; copy.spacing=3
            let hero=NSStackView(views:[icon,copy]); hero.spacing=10; hero.alignment = .centerY

            let dockBox=NSButton(checkboxWithTitle:"Dock 冬景：雪屋、推雪车、雪橇",target:self,action:#selector(toggleDockWinter))
            let scene=NSButton(checkboxWithTitle:"窗沿积雪与雪人",target:self,action:#selector(toggleVideoScene))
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
            let tools=NSSegmentedControl(labels:["关闭","手套","雪铲"],trackingMode:.selectOne,target:self,action:#selector(pickTool(_:)))
            tools.setAccessibilityLabel("扫雪工具")
            let toolRow=NSStackView(views:[NSTextField(labelWithString:"扫雪"),tools]);toolRow.spacing=12;toolRow.alignment = .centerY
            let winds=NSSegmentedControl(labels:["←←","←","静","→","→→"],trackingMode:.selectOne,target:self,action:#selector(pickWind(_:)))
            winds.setAccessibilityLabel("风向和风力")
            let windRow=NSStackView(views:[NSTextField(labelWithString:"风向"),winds]);windRow.spacing=12;windRow.alignment = .centerY
            let music=NSButton(checkboxWithTitle:"播放原创音乐",target:self,action:#selector(toggleMusic))
            let calendar=NSButton(title:"打开圣诞日历",target:self,action:#selector(openCalendar))
            let extras=NSStackView(views:[music,calendar]); extras.spacing=20; extras.alignment = .centerY
            let hint=NSTextField(wrappingLabelWithString:"选手套或雪铲后，把鼠标沿窗沿或 Dock 上的雪堆划过。不需要按住鼠标，也不会拦截点击。")
            hint.textColor = .secondaryLabelColor
            hint.maximumNumberOfLines=2
            let stack=NSStackView(views:[hero,dockBox,scene,toggle,scopeRow,amountRow,toolRow,windRow,extras,hint])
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
            panel=w; sceneButton=scene; dockSnowButton=dockBox; snowButton=toggle; snowAmount=amounts; snowScope=scope; musicButton=music; toolControl=tools; windControl=winds
            w.center()
        }
        syncPanel()
        NSApp.activate(ignoringOtherApps:true)
        panel?.deminiaturize(nil)
        panel?.makeKeyAndOrderFront(nil)
    }

    @objc private func pickDensity(_ sender: NSSegmentedControl) {
        let values=[75,150,190]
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

    @objc private func toggleDockWinter(){dockWinter.toggle();apply()}

    @objc private func toggleLights(){lightsMode=(lightsMode+1)%3;apply()}
    @objc private func triggerWindowPlow(){
        if !videoScene { videoScene=true }
        snow=true;immersive=true
        apply()
        let now=ProcessInfo.processInfo.systemUptime-startTime
        for w in fields {
            if let frost=(w.contentView as? SnowfallView)?.frost {
                frost.update(at:now,frame:w.frame)
                if frost.startWindowPlow(at:now) { return }
            }
        }
    }
    @objc private func cycleTool(){sweepTool=(sweepTool+1)%3; lastPointer=nil;apply()}
    @objc private func pickTool(_ sender:NSSegmentedControl){
        guard (0...2).contains(sender.selectedSegment) else { return }
        sweepTool=sender.selectedSegment;lastPointer=nil;apply()
    }
    @objc private func pickWind(_ sender:NSSegmentedControl){
        guard (0...4).contains(sender.selectedSegment) else { return }
        selectedWind=sender.selectedSegment-2
        apply()
    }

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
        dockSnowButton?.state=dockWinter ? .on : .off
        snowButton?.state=snow ? .on : .off
        let index=density == 75 ? 0 : (density == 150 ? 1 : 2)
        snowAmount?.selectedSegment=index
        snowAmount?.isEnabled=snow
        snowScope?.selectedSegment=immersive ? 1 : 0
        snowScope?.isEnabled=snow
        toolControl?.selectedSegment=sweepTool
        toolControl?.isEnabled=snow
        windControl?.selectedSegment=selectedWind+2
        windControl?.isEnabled=snow
        musicButton?.state=player?.isPlaying == true ? .on : .off
    }

    func applicationWillTerminate(_ n: Notification) { timer?.invalidate(); removeEdges(); removeFields(); removeDockStage() }

    private func removeEdges() {
        for w in edges { w.orderOut(nil) }
        edges.removeAll()
        currentSegments.removeAll()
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
        let allowed=snow && (immersive || videoScene) && !pausedForSession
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
            w.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.modalPanelWindow))+1)
            w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
            let view=SnowfallView(frame:CGRect(origin:.zero,size:rect.size))
            w.contentView=view
            w.setFrame(rect,display:true)
            w.orderFrontRegardless()
            if immersive { view.advance(at:ProcessInfo.processInfo.systemUptime-startTime,density:density) }
            fields.append(w)
        }
    }

    @objc private func layoutChanged(_ n: Notification) { updateLayout() }
    @objc private func applicationWindowChanged(_ n: Notification) {
        guard snow,videoScene,!pausedForSession else { return }
        updateSnowFields()
        let now=ProcessInfo.processInfo.systemUptime-startTime
        for w in fields {
            (w.contentView as? SnowfallView)?.frost?.update(at:now,frame:w.frame,force:true)
        }
    }
    @objc private func sessionInactivated(_ n: Notification) { pausedForSession=true; removeEdges(); removeFields(); removeDockStage() }
    @objc private func sessionActivated(_ n: Notification) { pausedForSession=false; updateLayout() }

    private func removeDockStage() { dockStage?.orderOut(nil);dockStage=nil }

    private func updateDockStage() {
        guard snow, dockWinter, !pausedForSession, let frame=DockWinterLayout.frame() else {
            removeDockStage();return
        }
        if let w=dockStage {
            if w.frame != frame { w.setFrame(frame,display:true) }
            return
        }
        let w=TopEdgeWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
        w.isReleasedWhenClosed=false;w.isOpaque=false;w.backgroundColor = .clear
        w.hasShadow=false;w.hidesOnDeactivate=false;w.ignoresMouseEvents=true
        w.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.floatingWindow))+1)
        w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
        w.contentView=DockWinterView(frame:CGRect(origin:.zero,size:frame.size))
        w.setFrame(frame,display:true)
        w.orderFrontRegardless()
        dockStage=w
    }

    private func updateLayout() {
        updateSnowFields()
        for w in fields {
            guard let view=w.contentView as? SnowfallView else { continue }
            view.setFrost(videoScene)
            if !immersive { view.clearFallingParticles() }
        }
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
        if now-dockCheckedAt>1.15 { updateDockStage();dockCheckedAt=now }
        let pointer = sweepTool>0 ? NSEvent.mouseLocation : nil
        let previous=lastPointer
        lastPointer=pointer
        func sweepPoints(for w:NSWindow) -> (CGPoint,CGPoint)? {
            guard let from=previous,let to=pointer,w.frame.insetBy(dx:-12,dy:-5).contains(to),
                  hypot(to.x-from.x,to.y-from.y)<170 else { return nil }
            func local(_ p:CGPoint)->CGPoint { CGPoint(x:p.x-w.frame.minX,y:p.y-w.frame.minY) }
            return (local(from),local(to))
        }
        if let stage=dockStage,let v=stage.contentView as? DockWinterView {
            if let (from,to)=sweepPoints(for:stage) { v.sweep(from:from,to:to,shovel:sweepTool==2) }
            v.advance(at:now,density:density)
        }
        for w in fields {
            guard let snowfield=w.contentView as? SnowfallView else { continue }
            snowfield.userWind=windOptions[selectedWind+2]
            snowfield.frost?.lightsMode=lightsMode
            snowfield.frost?.testWindow = (smoke || panel?.isKeyWindow == true) ? demoPanelID : nil
            snowfield.frost?.update(at:now,frame:w.frame)
            if let (from,to)=sweepPoints(for:w) { snowfield.frost?.sweep(from:from,to:to,shovel:sweepTool==2,at:now) }
            if immersive { snowfield.advance(at:now,density:density) }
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
            else { print("Smoke test passed: full-screen downward snowfall, top-only switch, Dock icon and menu, reopen controls, density, pause/resume, pointer brushing and shovel, rounded full-width Dock snow, slower shared vehicle speed and deep-snow threshold, both sleigh directions, exclusive vehicle lane and two red-hat snowmen, verified small/mid/large ratios, immediate snow on all eligible windows, real window snowman tracking, accumulation and bundled resources.") }
            fflush(stdout)
            exit(error == nil ? 0 : 1)
        }
        let many=(0..<12).map { i in WindowLedges.Window(id:UInt32(500+i),rect:CGRect(x:i*66+4,y:70,width:60,height:44)) }
        let ledges=WindowLedges.project(many,size:CGSize(width:900,height:600))
        let maxed=WindowLedges.project([WindowLedges.Window(id:900,rect:CGRect(x:0,y:0,width:900,height:624))],
                                      size:CGSize(width:900,height:600))
        guard ledges.count==12, maxed.first?.rect.minY==594, WindowLedges.refreshInterval<0.10
        else { finish("small, numerous or maximized windows are missing") }
        guard let dock=dockStage, dock.isVisible, dock.ignoresMouseEvents,
              let dockView=dock.contentView as? DockWinterView,
              dock.frame.height==112, DockWinterLayout.frame()==dock.frame,
              NSScreen.screens.contains(where:{ $0.frame.intersects(dock.frame) && dock.frame.minY + DockWinterLayout.base >= $0.visibleFrame.minY }),
              DockWinterView.houseCount==4,DockWinterView.dogCount==3
        else { finish("Dock winter overlay outside its safe lane") }
        var model=DockWinterModel()
        for _ in 0..<150 {
            model.step(0.02)
            guard model.pass == .gathering else { finish("plow triggered below one-third height") }
        }
        var seeded=DockWinterModel()
        seeded.step(1.1)
        guard seeded.sleighProgress != nil else { finish("sleigh did not enter road") }
        for i in 0..<58 {
            for _ in 0..<18 { seeded.deposit(fraction:(CGFloat(i)+0.5)/58,amount:0.78) }
        }
        seeded.step(0.08)
        guard seeded.maxSnow>DockWinterModel.threshold,seeded.meanSnow>=DockWinterModel.meanThreshold,
              seeded.sleighProgress != nil,!seeded.truckInLane else { finish("plow did not give way to the sleigh") }
        var thin=DockWinterModel()
        for _ in 0..<24 { thin.deposit(fraction:0.5,amount:0.82) }
        thin.step(0.05)
        guard thin.maxSnow>DockWinterModel.threshold,thin.meanSnow<DockWinterModel.meanThreshold,
              !thin.truckInLane else { finish("a single drift started the truck early") }
        let dockDistance=dock.frame.width-108
        thin.step(0.01,pathWidth:dockDistance)
        guard thin.plowDuration>=9.2,thin.sleighDuration>=19.1,
              dockDistance/thin.plowDuration<=WinterMotion.vehicleSpeed+0.01,
              (dockDistance-154)*2/thin.sleighDuration<=WinterMotion.vehicleSpeed+0.01,
              SnowProfile.lowerAtCorner(0,width:dock.frame.width,radius:DockWinterLayout.corner)>12,
              SnowProfile.lowerAtCorner(35,width:dock.frame.width,radius:DockWinterLayout.corner)==0
        else { finish("shared slower speed or rounded Dock corners not applied") }
        var triggered=false, formationSeen=false, outbound=false, inbound=false
        for _ in 0..<6400 {
            let previous=model.pass
            model.step(0.02)
            if let sleigh=model.sleighProgress {
                guard !model.truckInLane else { finish("two vehicles would share the same route") }
                if sleigh<0.5 { outbound=true } else { inbound=true }
            }
            if previous == .gathering && model.pass == .plowing {
                guard model.maxSnow > DockWinterModel.threshold && model.meanSnow>=DockWinterModel.meanThreshold else { finish("early plow") }
                triggered=true
            }
            if model.pass == .forming && model.thrown>0 { formationSeen=true }
            if model.formed.allSatisfy({$0}) { break }
        }
        guard triggered, formationSeen, outbound, inbound, model.formed.allSatisfy({$0}) else { finish("snow was not pushed and formed on both sides") }
        dockView.advance(at:0,density:150)
        guard let rep=dockView.bitmapImageRepForCachingDisplay(in:dockView.bounds) else { finish("Dock winter rendering missing") }
        dockView.cacheDisplay(in:dockView.bounds,to:rep)
        let rows=0..<rep.pixelsHigh, cols=0..<rep.pixelsWide
        guard rows.contains(where: { y in cols.contains(where: { x in (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.4 }) })
        else { finish("Dock scene has no drawn pixels") }
        let ends=[1,rep.pixelsWide-2]
        guard ends.allSatisfy({ x in rows.contains(where:{ y in (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.45 }) })
        else { finish("snow does not meet both Dock edges") }
        toggleDockWinter();guard dockStage==nil else { finish("Dock toggle did not hide the scene") }
        toggleDockWinter();guard dockStage != nil else { finish("Dock toggle did not restore the scene") }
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
        guard Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String == "nanoerDong",
              Bundle.main.object(forInfoDictionaryKey:"CFBundleName") as? String == "nanoerDong",
              Bundle.main.bundleIdentifier == "org.annan.winterdesk",
              NSApp.activationPolicy() == .regular,
              let url=Bundle.main.url(forResource:"Caishen",withExtension:"icns"),
              NSImage(contentsOf:url)?.isValid == true,
              applicationDockMenu(NSApp)?.items.count == 6 else { finish("missing Dock integration") }
        guard !fields.isEmpty, fields.allSatisfy({ $0.isVisible && $0.ignoresMouseEvents && currentFields.contains($0.frame) }),
              let field=fields.first, let snowView=field.contentView as? SnowfallView
        else { finish("full-screen field missing or intercepts input") }
        guard let windField=dockStage?.contentView as? DockWinterView else { finish("dock tools missing") }
        var brushed=windField.model
        for _ in 0..<90 { brushed.step(0.025) }
        guard brushed.sweep(fraction:0.5,direction:1,shovel:true)>0 else { finish("dock shovel did not remove snow") }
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
        guard let live=fields.first?.contentView as? SnowfallView else { finish("snowfall view missing") }
        func amount(_ index: Int) -> Int {
            selector.selectedSegment=index
            pickDensity(selector)
            live.advance(at:ProcessInfo.processInfo.systemUptime-startTime,density:density)
            return live.snapshot().count
        }
        let small=amount(0), medium=amount(1), large=amount(2)
        guard abs(small*2-medium)<=1, abs(Double(large)-Double(medium)*19/15)<2,
              density==190 else { finish("snow density ratios incorrect") }
        _ = amount(1)
        guard density==150 else { finish("default snow density incorrect") }
        switcher.performClick(nil)
        guard !snow, timer == nil, edges.isEmpty, fields.isEmpty, dockStage==nil else { finish("panel toggle failed") }
        switcher.performClick(nil)
        guard snow, !edges.isEmpty, !fields.isEmpty else { finish("panel resume failed") }
        toggleVideoScene()
        guard let frostField=fields.first, let frostView=frostField.contentView as? SnowfallView, let frost=frostView.frost
        else { finish("window decoration not available") }
        guard !NSApp.windows.contains(where: { $0.isVisible && $0.level.rawValue < 0 })
        else { finish("unexpected wallpaper overlay") }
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
            guard frost.hasSnowman, frost.bankDepth(on:id)>=2.7 else { finish("new window lacked instant snow") }
            let previousX=frost.snowmanPosition().x
            let oldDepth=frost.bankDepth(on:id)
            for _ in 0..<15 { _=frost.catchFlake(x:ledge.midX,from:ledge.minY+4,to:ledge.minY-2) }
            guard frost.bankDepth(on:id)>oldDepth else { finish("snow did not accumulate on the ledge") }
            let removed=frost.sweep(from:CGPoint(x:ledge.midX-16,y:ledge.minY+7),
                                    to:CGPoint(x:ledge.midX+11,y:ledge.minY+7),shovel:true,at:t+0.01)
            guard removed>0 else { finish("window shovel did not move snow") }
            guard frost.startWindowPlow(at:t+0.03) else { finish("window plow did not start on selected ledge") }
            let target=fixture.frame.offsetBy(dx:44,dy:-15)
            fixture.setFrame(target,display:true,animate:false)
            fixture.makeKeyAndOrderFront(nil)
            func verifyMoved(_ n: Int) {
                frost.update(at:t+1+Double(n)*0.3,frame:frostField.frame)
                if let updated=frost.tracked(id), updated.minX>ledge.minX+20,
                   abs(frost.snowmanPosition().x-(updated.minX+updated.width*0.64))<2 {
                    fixture.orderOut(nil); self.panel?.orderOut(nil)
                    self.toggleVideoScene()
                    guard frostView.frost==nil else { finish("exiting scene did not clear window effects") }
                    finish()
                }
                if n<6 { DispatchQueue.main.asyncAfter(deadline:.now()+0.19) { verifyMoved(n+1) }; return }
                finish("snowman did not track the moved window: original=\(ledge), moved=\(String(describing:frost.tracked(id))), previousX=\(previousX), currentX=\(frost.snowmanPosition().x), fixture=\(fixture.frame)")
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.22) { verifyMoved(0) }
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
            defaults.set(lightsMode,forKey:"windowLightMode")
            defaults.set(sweepTool,forKey:"sweepTool")
            defaults.set(selectedWind,forKey:"selectedWind")
            defaults.set(dockWinter,forKey:"dockWinter")
        }
        updateDockStage()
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
        let m=NSMenu()
        let title=NSMenuItem(title:"nanoerDong",action:nil,keyEquivalent:"")
        m.addItem(title);m.addItem(.separator())
        m.addItem(item("打开控制面板",#selector(showControls)))
        m.addItem(item("窗沿灯：\(["关闭","彩色闪灯","暖白闪灯"][lightsMode])",#selector(toggleLights)))
        m.addItem(item("派出窗沿推雪车",#selector(triggerWindowPlow)))
        m.addItem(item("扫雪工具：\(["关闭","手套","雪铲"][sweepTool])",#selector(cycleTool)))
        m.addItem(item("窗沿积雪与雪人",#selector(toggleVideoScene),state:videoScene))
        m.addItem(item("Dock 冬景：雪屋、推雪车、雪橇",#selector(toggleDockWinter),state:dockWinter))
        m.addItem(item("开启飘雪",#selector(toggleSnow),state:snow))
        m.addItem(item("全屏飘雪",#selector(toggleScope),state:immersive))
        m.addItem(item("切换雪量：\(density == 75 ? "小雪" : density == 150 ? "中雪" : "大雪")",#selector(changeDensity)))
        m.addItem(.separator())
        m.addItem(item("打开圣诞日历",#selector(openCalendar)))
        m.addItem(item("播放原创《冬夜小调》",#selector(toggleMusic),state:player?.isPlaying == true))
        m.addItem(.separator())
        m.addItem(item("退出",#selector(quit)))
        status.menu=m
        syncPanel()
    }
    @objc private func toggleSnow(){snow.toggle();apply()}
    @objc private func changeDensity(){density = density == 75 ? 150 : (density == 150 ? 190 : 75);apply()}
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
