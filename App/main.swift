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
    var linkedFlakes:[(point:CGPoint,radius:CGFloat)]?
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        // Clip even at rounded edges of individual particles.
        NSBezierPath(rect:bounds).addClip()
        if let flakes=linkedFlakes {
            for flake in flakes {
                let x=flake.point.x,y=flake.point.y,r=flake.radius
                NSColor.black.withAlphaComponent(0.28).setFill()
                NSBezierPath(ovalIn:CGRect(x:x-r-0.45,y:y-r-0.45,width:r*2+0.9,height:r*2+0.9)).fill()
                NSColor.white.withAlphaComponent(0.96).setFill()
                NSBezierPath(ovalIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)).fill()
            }
            return
        }
        let n = max(3, Int(bounds.width/640*Double(intensity)/10))
        for i in 0..<n {
            let seed = Double(i) + salt
            let speed = 2.0 + Double(i%6)*0.47
            let travel = (frameTime*speed + Double((i*83)%301)*0.12).truncatingRemainder(dividingBy:6)
            let position = sin(seed*138.417)*43758.5453
            let x = 2 + (position-floor(position))*max(1,bounds.width-4) + sin(frameTime*0.83+seed)*1.15
            let y = 5-travel
            let opacity = max(0,min(1,(y+0.2)/0.8))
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
    private let driver = SceneDriver()
    private var edges: [NSWindow] = []
    private var fields: [NSWindow] = []
    private var currentFields: [NSRect] = []
    private var frostFields: [NSWindow] = []
    private var currentFrostFields: [NSRect] = []
    private var protectedWindows: [CGRect] = []
    private var sceneWindows: [WindowLedges.Window] = []
    private var protectionCadence = SceneCadence(interval: WindowLedges.refreshInterval)
    private var immersive = true
    private var videoScene = true
    private var dockWinter = true
    private var dockStage: NSWindow?
    private var giftTowerWindow:NSWindow?
    private var dockCadence = SceneCadence(interval: 1.15)
    private var dockFrame = DockFrameTracker()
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
    private var layoutCadence = SceneCadence(interval: 0.5)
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
    private var versionLabel:NSTextField?
    private var versionReminder:NSTextField?
    private var smokeSeenVersion:String?
    private let installedVersion=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String
    private let smoke = CommandLine.arguments.contains("--desktop-smoke-test")
    private let startTime = ProcessInfo.processInfo.systemUptime
    private let appName = Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? ProjectRuntime.displayName

    private var language = ProjectLocale.preferred(Locale.preferredLanguages)
    private var fontFamily: String?
    private func tr(_ en: String,_ hant: String,_ hans: String) -> String {
        language.text(en,hant,hans)
    }
    private var densities: [String] { [tr("Light","小雪","小雪"),tr("Medium","中雪","中雪"),tr("Heavy","大雪","大雪")] }
    private var tools: [String] { [tr("Off","關閉","关闭"),tr("Mitten","手套","手套"),tr("Shovel","雪鏟","雪铲")] }

    func applicationDidFinishLaunching(_ n: Notification) {
        if let saved=defaults.string(forKey:"projectLanguage"),let choice=ProjectLocale(rawValue:saved) { language=choice }
        fontFamily=defaults.string(forKey:"projectFontFamily")
        if defaults.object(forKey:"snow") != nil { snow=defaults.bool(forKey:"snow") }
        let saved = defaults.integer(forKey:"menuBarDensity")
        switch saved {
        case 6: density=75
        case 19: density=190
        case 75,150,190: density=saved
        default: density=150
        }
        if defaults.object(forKey:"fullScreenSnow") != nil { immersive=defaults.bool(forKey:"fullScreenSnow") }
        if defaults.object(forKey:"videoScene") != nil { videoScene=defaults.bool(forKey:"videoScene") }
        if defaults.object(forKey:"windowLightMode") != nil {
            lightsMode=min(2,max(0,defaults.integer(forKey:"windowLightMode")))
        } else if defaults.bool(forKey:"warmLights") { lightsMode=2 }
        sweepTool=min(2,max(0,defaults.integer(forKey:"sweepTool")))
        selectedWind=min(2,max(-2,defaults.integer(forKey:"selectedWind")))
        if defaults.object(forKey:"dockWinter") != nil { dockWinter=defaults.bool(forKey:"dockWinter") }
        if smoke { snow=true; immersive=true; videoScene=false; density=150; dockWinter=true; sweepTool=0; selectedWind=0 }
        if launchScene { videoScene=true; snow=true; immersive=true; density=150 }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.toolTip = appName
        status.button?.setAccessibilityLabel(appName)
        status.button?.image = NSImage(systemSymbolName:"snowflake",accessibilityDescription:appName)
        NotificationCenter.default.addObserver(self,selector:#selector(layoutChanged(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self,selector:#selector(layoutChanged(_:)),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        workspace.addObserver(self,selector:#selector(applicationWindowChanged(_:)),name:NSWorkspace.didLaunchApplicationNotification,object:nil)
        workspace.addObserver(self,selector:#selector(applicationWindowChanged(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        workspace.addObserver(self,selector:#selector(sessionInactivated(_:)),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        workspace.addObserver(self,selector:#selector(sessionActivated(_:)),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        apply()
        if smoke { runTopEdgeSmokeTest() }
        else if launchScene || !CommandLine.arguments.contains("--start-quietly") {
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
        m.addItem(item(tr("Open Controls","開啟控制面板","打开雪夜控制面板"),#selector(showControls)))
        m.addItem(item(snow ? tr("Pause Snow","暫停飄雪","暂停飘雪") : tr("Resume Snow","恢復飄雪","恢复飘雪"),#selector(toggleSnow)))
        m.addItem(item(tr("Snow Amount","切換雪量","切换雪量"),#selector(changeDensity)))
        m.addItem(item(tr("Desktop Snow","全螢幕飄雪","全屏飘雪"),#selector(toggleScope),state:immersive))
        m.addItem(item(tr("Window Ledge Snow and Snowmen","窗沿積雪與雪人","窗沿积雪与雪人"),#selector(toggleVideoScene),state:videoScene))
        m.addItem(item(tr("Dock Winter Scene","Dock 冬景：雪屋、推雪車、雪橇","Dock 冬景：雪屋、推雪车、雪橇"),#selector(toggleDockWinter),state:dockWinter))
        return m
    }

    @objc private func showControls() {
        if panel == nil {
            let w=NSWindow(contentRect:CGRect(x:0,y:0,width:485,height:620),
                           styleMask:[.titled,.closable,.miniaturizable],
                           backing:.buffered,defer:false)
            w.title=appName
            w.isReleasedWhenClosed=false
            let icon=NSImageView(image:NSApp.applicationIconImage)
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.widthAnchor.constraint(equalToConstant:76).isActive=true
            icon.heightAnchor.constraint(equalToConstant:76).isActive=true
            let title=NSTextField(labelWithString:appName)
            title.font = .systemFont(ofSize:26,weight:.semibold)
            let subtitle=NSTextField(labelWithString:tr("Winter snow falling from the top of your screen.","從螢幕頂端落下的冬雪。","从屏幕顶端落下的冬雪。"))
            subtitle.textColor = .secondaryLabelColor
            let copy=NSStackView(views:[title,subtitle]); copy.orientation = .vertical; copy.alignment = .leading; copy.spacing=3
            let hero=NSStackView(views:[icon,copy]); hero.spacing=10; hero.alignment = .centerY

            let dockBox=NSButton(checkboxWithTitle:tr("Dock Winter Scene","Dock 冬景：雪屋、推雪車、雪橇","Dock 冬景：雪屋、推雪车、雪橇"),target:self,action:#selector(toggleDockWinter))
            let scene=NSButton(checkboxWithTitle:tr("Window Ledge Snow and Snowmen","窗沿積雪與雪人","窗沿积雪与雪人"),target:self,action:#selector(toggleVideoScene))
            let toggle=NSButton(checkboxWithTitle:tr("Enable Snow","開啟飄雪","开启飘雪"),target:self,action:#selector(toggleSnow))
            let amounts=NSSegmentedControl(labels:densities,trackingMode:.selectOne,target:self,action:#selector(pickDensity(_:)))
            amounts.setAccessibilityLabel(tr("Snow Amount","雪量","雪量"))
            amounts.controlSize = .large
            let scope=NSSegmentedControl(labels:[tr("Top Edge Only","僅頂部外沿","仅顶部外沿"),tr("Desktop Snow","全螢幕飄雪","全屏飘雪")],trackingMode:.selectOne,target:self,action:#selector(pickScope(_:)))
            scope.setAccessibilityLabel(tr("Snow Coverage","飄雪範圍","飘雪范围"))
            scope.controlSize = .large
            let scopeLabel=NSTextField(labelWithString:tr("Coverage","範圍","范围"))
            let scopeRow=NSStackView(views:[scopeLabel,scope]); scopeRow.spacing=12; scopeRow.alignment = .centerY
            let densityLabel=NSTextField(labelWithString:tr("Snow Amount","雪量","雪量"))
            let amountRow=NSStackView(views:[densityLabel,amounts]); amountRow.spacing=12; amountRow.alignment = .centerY
            let tools=NSSegmentedControl(labels:self.tools,trackingMode:.selectOne,target:self,action:#selector(pickTool(_:)))
            tools.setAccessibilityLabel(tr("Snow Tools","清雪工具","扫雪工具"))
            let toolRow=NSStackView(views:[NSTextField(labelWithString:tr("Tools","清雪","扫雪")),tools]);toolRow.spacing=12;toolRow.alignment = .centerY
            let winds=NSSegmentedControl(labels:["←←","←",tr("Still","靜","静"),"→","→→"],trackingMode:.selectOne,target:self,action:#selector(pickWind(_:)))
            winds.setAccessibilityLabel(tr("Wind Direction and Strength","風向與風力","风向和风力"))
            let windRow=NSStackView(views:[NSTextField(labelWithString:tr("Wind","風向","风向")),winds]);windRow.spacing=12;windRow.alignment = .centerY
            let music=NSButton(checkboxWithTitle:tr("Play Original Music","播放原創音樂","播放原创音乐"),target:self,action:#selector(toggleMusic))
            let calendar=NSButton(title:tr("Open Advent Calendar","開啟聖誕日曆","打开圣诞日历"),target:self,action:#selector(openCalendar))
            let extras=NSStackView(views:[music,calendar]); extras.spacing=20; extras.alignment = .centerY
            let hint=NSTextField(wrappingLabelWithString:tr("Select the mitten or shovel, then move across the snow on a ledge or the Dock. No clicking needed.","選擇手套或雪鏟，再將滑鼠移過窗沿或 Dock 上的積雪，不必按住滑鼠。","选手套或雪铲后，把鼠标沿窗沿或 Dock 上的雪堆划过。不需要按住鼠标，也不会拦截点击。"))
            hint.textColor = .secondaryLabelColor
            hint.maximumNumberOfLines=2
            let languagePicker=NSPopUpButton(frame:.zero,pullsDown:false)
            languagePicker.addItems(withTitles:ProjectLocale.allCases.map(\.nativeName))
            languagePicker.selectItem(at:ProjectLocale.allCases.firstIndex(of:language) ?? 0)
            languagePicker.target=self
            languagePicker.action=#selector(pickLanguage(_:))
            languagePicker.setAccessibilityLabel(tr("Language","語言","语言"))
            let languageRow=NSStackView(views:[NSTextField(labelWithString:tr("🌐 Language","🌐 語言","🌐 语言")),languagePicker])
            languageRow.spacing=12
            let fontButton=NSButton(title:tr("Choose Font…","選擇字體…","选择字体…"),target:self,action:#selector(chooseFont))
            let resetFont=NSButton(title:tr("System Font","系統字體","系统字体"),target:self,action:#selector(useSystemFont))
            let fontRow=NSStackView(views:[fontButton,resetFont])
            fontRow.spacing=12
            let versionText=installedVersion.map {
                tr("Version v\($0)","目前版本 v\($0)","当前版本 v\($0)")
            } ?? ""
            let version=NSTextField(labelWithString:versionText)
            version.font = .monospacedDigitSystemFont(ofSize:11,weight:.regular)
            version.textColor = .secondaryLabelColor
            version.identifier=NSUserInterfaceItemIdentifier("installedVersion")
            version.isSelectable=true
            let reminder=NSTextField(labelWithString:tr("New version installed","已更新至新版本","已更新到新版本"))
            reminder.font = .systemFont(ofSize:11,weight:.semibold)
            reminder.textColor = .systemGreen
            reminder.identifier=NSUserInterfaceItemIdentifier("newVersionReminder")
            reminder.isHidden=true
            let versionRow=NSStackView(views:[version,reminder])
            versionRow.spacing=10;versionRow.alignment = .firstBaseline
            versionRow.isHidden=installedVersion==nil
            let stack=NSStackView(views:[hero,languageRow,fontRow,dockBox,scene,toggle,scopeRow,amountRow,toolRow,windRow,extras,hint,versionRow])
            stack.orientation = .vertical; stack.alignment = .leading; stack.spacing=14
            stack.translatesAutoresizingMaskIntoConstraints=false
            applyPanelFont(to:stack)
            guard let root=w.contentView else { return }
            root.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:25),
                stack.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-25),
                stack.centerYAnchor.constraint(equalTo:root.centerYAnchor),
                hint.widthAnchor.constraint(lessThanOrEqualToConstant:348)
            ])
            panel=w; sceneButton=scene; dockSnowButton=dockBox; snowButton=toggle; snowAmount=amounts; snowScope=scope; musicButton=music; toolControl=tools; windControl=winds
            versionLabel=version;versionReminder=reminder
            w.center()
        }
        guard let panel else {return}
        if !panel.isVisible,let version=installedVersion {
            let seen=smoke ? smokeSeenVersion : defaults.string(forKey:"lastAcknowledgedAppVersion")
            versionReminder?.isHidden = (seen==version)
        }
        syncPanel()
        NSApp.activate(ignoringOtherApps:true)
        panel.deminiaturize(nil)
        panel.makeKeyAndOrderFront(nil)
        if panel.isVisible,let version=installedVersion,versionReminder?.isHidden==false {
            if smoke {smokeSeenVersion=version}
            else {defaults.set(version,forKey:"lastAcknowledgedAppVersion")}
        }
    }

    private func applyPanelFont(to view:NSView) {
        if let family=fontFamily {
            if let label=view as? NSTextField,let old=label.font,
               let font=NSFontManager.shared.font(withFamily:family,traits:[],weight:5,size:old.pointSize) {
                label.font=font
            }
            if let button=view as? NSButton,let old=button.font,
               let font=NSFontManager.shared.font(withFamily:family,traits:[],weight:5,size:old.pointSize) {
                button.font=font
            }
        }
        for child in view.subviews { applyPanelFont(to:child) }
    }

    private func reloadControlPanel() {
        panel?.orderOut(nil)
        panel=nil
        apply()
        showControls()
    }

    private func selectLanguage(at n:Int) {
        guard ProjectLocale.allCases.indices.contains(n) else { return }
        let choice=ProjectLocale.allCases[n]
        guard choice != language else { return }
        language=choice
        if !smoke { defaults.set(language.rawValue,forKey:"projectLanguage") }
        reloadControlPanel()
    }

    @objc private func pickLanguage(_ sender:NSPopUpButton) { selectLanguage(at:sender.indexOfSelectedItem) }
    @objc private func pickMenuLanguage(_ sender:NSMenuItem) { selectLanguage(at:sender.tag) }

    private func languageMenu() -> NSMenuItem {
        let title=tr("🌐 Language","🌐 語言","🌐 语言")
        let entry=NSMenuItem(title:title,action:nil,keyEquivalent:"")
        let submenu=NSMenu(title:title)
        for (index,choice) in ProjectLocale.allCases.enumerated() {
            let option=item(choice.nativeName,#selector(pickMenuLanguage(_:)),state:choice==language)
            option.tag=index
            submenu.addItem(option)
        }
        entry.submenu=submenu
        return entry
    }

    @objc private func chooseFont() {
        // System font picker lists installed families and supports search.
        let manager=NSFontManager.shared
        manager.target=self
        manager.action=#selector(changeFont(_:))
        let base=fontFamily.flatMap { manager.font(withFamily:$0,traits:[],weight:5,size:13) } ?? .systemFont(ofSize:13)
        manager.setSelectedFont(base,isMultiple:false)
        manager.orderFrontFontPanel(nil)
    }

    @objc func changeFont(_ sender:NSFontManager) {
        guard let family=sender.convert(.systemFont(ofSize:13)).familyName else { return }
        fontFamily=family
        if !smoke { defaults.set(family,forKey:"projectFontFamily") }
        if let root=panel?.contentView { applyPanelFont(to:root) }
    }

    @objc private func useSystemFont() {
        fontFamily=nil
        if !smoke { defaults.removeObject(forKey:"projectFontFamily") }
        reloadControlPanel()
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
        for w in frostFields {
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

    func applicationWillTerminate(_ n: Notification) { driver.setRunning(false); removeEdges(); removeFields(); removeDockStage() }

    private func removeEdges() {
        for w in edges { w.orderOut(nil) }
        edges.removeAll()
        currentSegments.removeAll()
    }

    private func removeFields() {
        for w in fields { w.orderOut(nil) }
        fields.removeAll()
        currentFields.removeAll()
        for w in frostFields { w.orderOut(nil) }
        frostFields.removeAll()
        currentFrostFields.removeAll()
        protectedWindows.removeAll()
        sceneWindows.removeAll()
        protectionCadence.reset()
    }

    private func fieldRect(on screen: NSScreen) -> NSRect {
        // Keep the real status bar, clock and camera notch clear at all times.
        let bounds=screen.frame
        let reserve=max(27,screen.safeAreaInsets.top,bounds.maxY-screen.visibleFrame.maxY)
        return CGRect(x:bounds.minX,y:bounds.minY,width:bounds.width,height:max(0,bounds.height-reserve-1))
    }

    private func updateSnowFields() {
        let screenRects=snow && !pausedForSession ? NSScreen.screens.map(fieldRect(on:)).filter { $0.height>40 } : []
        let background=immersive && snow && !pausedForSession
            ? NSScreen.screens.map(\.frame).filter { $0.height>40 } : []
        let foreground=videoScene ? screenRects : []
        func overlay(in rect: CGRect, frost: Bool) -> NSWindow {
            let w=TopEdgeWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false
            w.isOpaque=false
            w.backgroundColor = .clear
            w.hasShadow=false
            w.hidesOnDeactivate=false
            w.ignoresMouseEvents=true
            // Airborne flakes are below application windows and above the actual desktop.
            // Only the window ledge artwork goes on top.
            let level=frost ? Int(CGWindowLevelForKey(.modalPanelWindow))+1
                            : Int(CGWindowLevelForKey(.normalWindow))-1
            w.level=NSWindow.Level(rawValue:level)
            w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
            let view=SnowfallView(frame:CGRect(origin:.zero,size:rect.size))
            if frost { view.setFrost(true) }
            else {
                if let screen=NSScreen.screens.first(where:{$0.frame==rect}) {
                    view.hiddenTopInset=rect.maxY-fieldRect(on:screen).maxY
                }
                view.protectWindows(protectedWindows,frame:rect)
                view.advance(at:ProcessInfo.processInfo.systemUptime-startTime,density:density)
            }
            w.contentView=view
            w.setFrame(rect,display:true)
            w.orderFrontRegardless()
            return w
        }
        if foreground != currentFrostFields {
            for w in frostFields { w.orderOut(nil) }
            currentFrostFields=foreground
            frostFields=foreground.map { overlay(in:$0,frost:true) }
        }
        if background != currentFields {
            for w in fields { w.orderOut(nil) }
            currentFields=background
            refreshAirborneProtection(at:ProcessInfo.processInfo.systemUptime-startTime,force:true)
            fields=background.map { overlay(in:$0,frost:false) }
        }
    }

    private func refreshAirborneProtection(at now: Double, force: Bool=false) {
        guard protectionCadence.take(at: now, force: force) else { return }
        sceneWindows=WindowLedges.screenWindows(in:.zero,testWindow:demoPanelID)
        protectedWindows=sceneWindows.map(\.rect)
        for w in fields { (w.contentView as? SnowfallView)?.protectWindows(protectedWindows,frame:w.frame) }
        if let stage=dockStage { (stage.contentView as? DockWinterView)?.protectWindows(protectedWindows,frame:stage.frame) }
    }

    @objc private func layoutChanged(_ n: Notification) { updateLayout() }
    @objc private func applicationWindowChanged(_ n: Notification) {
        guard snow,!pausedForSession else { return }
        updateSnowFields()
        let now=ProcessInfo.processInfo.systemUptime-startTime
        refreshAirborneProtection(at:now,force:true)
        for w in frostFields {
            (w.contentView as? SnowfallView)?.frost?.update(at:now,frame:w.frame,force:true,desktopWindows:sceneWindows)
        }
    }
    @objc private func sessionInactivated(_ n: Notification) {
        pausedForSession = true
        reconcileScene()
    }

    @objc private func sessionActivated(_ n: Notification) {
        pausedForSession = false
        reconcileScene()
    }

    private func removeDockStage() {
        giftTowerWindow?.orderOut(nil)
        giftTowerWindow=nil
        dockStage?.orderOut(nil)
        dockStage = nil
        dockFrame.reset()
        dockCadence.reset()
    }

    private func updateGiftTower(_ view:DockWinterView,on stage:NSWindow) {
        let deck=stage.frame
        let desktopTop=stage.screen?.visibleFrame.maxY ?? deck.maxY
        let top=min(desktopTop,deck.minY+ceil(view.giftUpperTop))
        guard top>deck.maxY else {
            giftTowerWindow?.orderOut(nil)
            giftTowerWindow=nil
            return
        }
        let frame=CGRect(x:deck.minX,y:deck.maxY,width:deck.width,height:top-deck.maxY)
        let window:NSWindow
        if let existing=giftTowerWindow {
            window=existing
        } else {
            window=TopEdgeWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false;window.isOpaque=false;window.backgroundColor = .clear
            window.hasShadow=false;window.hidesOnDeactivate=false;window.ignoresMouseEvents=true
            window.animationBehavior = .none
            window.level=stage.level
            window.collectionBehavior=stage.collectionBehavior
            window.contentView=DockGiftTowerView(frame:CGRect(origin:.zero,size:frame.size))
            giftTowerWindow=window
        }
        guard let tower=window.contentView as? DockGiftTowerView else {return}
        tower.scene=view;tower.sceneOffset=deck.height
        if window.frame != frame {window.setFrame(frame,display:false)}
        tower.protect(protectedWindows,frame:frame)
        tower.needsDisplay=true
        if !window.isVisible {window.orderFrontRegardless()}
    }

    private func updateDockStage() {
        guard snow, dockWinter, !pausedForSession else {
            removeDockStage()
            return
        }
        guard let frame = dockFrame.accept(DockWinterLayout.frame()) else { return }
        if let w=dockStage {
            if w.frame != frame { w.setFrame(frame,display:true,animate:false) }
            (w.contentView as? DockWinterView)?.setRelayFrame(frame)
            return
        }
        let w=TopEdgeWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
        w.isReleasedWhenClosed=false;w.isOpaque=false;w.backgroundColor = .clear
        w.hasShadow=false;w.hidesOnDeactivate=false;w.ignoresMouseEvents=true
        w.animationBehavior = .none
        w.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.floatingWindow))+1)
        w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
        let view=DockWinterView(frame:CGRect(origin:.zero,size:frame.size))
        view.protectWindows(protectedWindows,frame:frame)
        view.setRelayFrame(frame)
        w.contentView=view
        w.setFrame(frame,display:true)
        w.orderFrontRegardless()
        dockStage=w
    }

    private func updateLayout() {
        updateSnowFields()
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

    private func tick() {
        guard snow, !pausedForSession else { return }
        let now=ProcessInfo.processInfo.systemUptime-startTime
        if layoutCadence.take(at: now) { updateLayout() }
        if dockWinter && dockCadence.take(at: now) { updateDockStage() }
        if immersive || dockWinter || videoScene { refreshAirborneProtection(at:now) }
        let pointer = sweepTool>0 ? NSEvent.mouseLocation : nil
        let previous=lastPointer
        lastPointer=pointer
        func sweepPoints(for w:NSWindow) -> (CGPoint,CGPoint)? {
            guard let from=previous,let to=pointer,w.frame.insetBy(dx:-12,dy:-5).contains(to),
                  hypot(to.x-from.x,to.y-from.y)<170 else { return nil }
            func local(_ p:CGPoint)->CGPoint { CGPoint(x:p.x-w.frame.minX,y:p.y-w.frame.minY) }
            return (local(from),local(to))
        }
        let dockView=dockStage?.contentView as? DockWinterView
        if let stage=dockStage,let v=dockView {
            if frostFields.isEmpty { v.cancelRelay() }
            else { v.retainRelayWindows(Set(sceneWindows.map(\.id))) }
            if let (from,to)=sweepPoints(for:stage) { v.sweep(from:from,to:to,shovel:sweepTool==2) }
            v.advance(at:now,density:density)
            updateGiftTower(v,on:stage)
        }
        for w in frostFields {
            guard let frost=(w.contentView as? SnowfallView)?.frost else { continue }
            frost.lightsMode=lightsMode
            frost.testWindow=(smoke || panel?.isKeyWindow == true) ? demoPanelID : nil
            frost.relayDockFrame=dockStage?.frame
            frost.onPlowFinished={ [weak self] launch in
                guard let stage=self?.dockStage else {return}
                (stage.contentView as? DockWinterView)?.enqueueRelay(launch,in:stage.frame)
            }
            frost.update(at:now,frame:w.frame,desktopWindows:sceneWindows)
            if let (from,to)=sweepPoints(for:w) { frost.sweep(from:from,to:to,shovel:sweepTool==2,at:now) }
        }
        let airborne=dockView?.airborneRelay(at:now) ?? []
        for w in frostFields {
            (w.contentView as? SnowfallView)?.frost?.showRelay(airborne,in:w.frame,coveredBy:sceneWindows)
        }
        for w in fields {
            guard let particles=w.contentView as? SnowfallView else { continue }
            let receiver=frostFields.first {
                $0.frame.origin==w.frame.origin && $0.frame.width==w.frame.width
            }?.contentView as? SnowfallView
            particles.userWind=windOptions[selectedWind+2]
            particles.advance(at:now,density:density,depositOn:receiver?.frost)
        }
        for w in edges {
            guard let canvas=w.contentView as? TopEdgeSnowView else { continue }
            canvas.frameTime=now
            canvas.intensity=density
            if let field=fields.first(where:{$0.frame.contains(w.frame)}),
               let source=field.contentView as? SnowfallView {
                canvas.linkedFlakes=source.edgeFlakes(in:w.frame.offsetBy(dx:-field.frame.minX,dy:-field.frame.minY))
            } else {canvas.linkedFlakes=nil}
            canvas.needsDisplay=true
        }
    }

    private func runTopEdgeSmokeTest() {
        func finish(_ error: String? = nil) -> Never {
            if let error { FileHandle.standardError.write(Data(("Top-edge test failed: " + error + "\n").utf8)) }
            else { print("Smoke test passed: background-only downward snowfall, top-only switch, Dock icon and menu, reopen controls, density, pause/resume, pointer brushing and shovel, full-width Dock snow with thin, attached corner seams with a full-width melt edge and all seven building sprites and the Moai chimney, boating school bubbles and orbiting burger, spaced festive trees, rendered reef, shells and rocks, two-minute bilateral burger trips, compact porthole residences and daily postal schedule, snow peaks, bounded snowman sway, stronger 60-second wind, fuller slower leaf flights and plow pickup, eave knots, lanterns and high-contrast animated bucket handle lights, glowing hot dog and seven orbiting ingredients, three juggling acts, Sandy’s rooftop glow and active leaf vacuum, Squidward blowing bubbles and restored warm cash-bag glow, resident scarves, Gary and Patrick’s rooftop burger cycle, planted-foot gait and slower walks, neighborhood doors, guest visits and exclusive vehicle scheduling, slower shared vehicle speed and deep-snow threshold, five-second sleigh lead, vehicle clearance and two static edge snowmen and progressively rolling plow snowballs, verified small/mid/large ratios, immediate snow and rounded corner seams on all eligible windows, three to six per-window snowmen and real-window group tracking, accumulation and bundled resources.") }
            fflush(stdout)
            exit(error == nil ? 0 : 1)
        }
        var many: [WindowLedges.Window] = []
        for i in 0..<12 {
            let identifier = UInt32(500 + i)
            let left = CGFloat(i * 66 + 4)
            let rectangle = CGRect(x: left, y: 70.0, width: 60.0, height: 44.0)
            many.append(WindowLedges.Window(id: identifier, rect: rectangle))
        }
        let ledges=WindowLedges.project(many,size:CGSize(width:900,height:600))
        let maxed=WindowLedges.project([WindowLedges.Window(id:900,rect:CGRect(x:0,y:0,width:900,height:624))],
                                      size:CGSize(width:900,height:600))
        guard ledges.count==12, maxed.first?.rect.minY==594, WindowLedges.refreshInterval<0.10
        else { finish("small, numerous or maximized windows are missing") }
        let whole=WindowLedges.Window(id:901,rect:CGRect(x:90,y:90,width:390,height:240))
        let cover=WindowLedges.Window(id:902,rect:CGRect(x:230,y:300,width:100,height:80))
        let split=WindowLedges.project([cover,whole],size:CGSize(width:900,height:600))
        let cut=WindowLedges.project([WindowLedges.Window(id:903,rect:CGRect(x:-40,y:90,width:190,height:240))],
                                     size:CGSize(width:900,height:600))
        guard let visible=split.first(where:{ $0.id==901 }), visible.visibleTop.count==2,
              visible.rect.width==390, visible.roundLeft,visible.roundRight,
              visible.exposed(94,visible.edge(at:94)-4),visible.exposed(475,visible.edge(at:475)-4),
              !visible.exposed(275,330),
              cut.first?.roundLeft==false,cut.first?.roundRight==true,
              maxed.first?.roundLeft==false,maxed.first?.roundRight==false
        else { finish("rounding or occlusion on window corners is wrong") }
        let syntheticFrame=CGRect(x:0,y:0,width:900,height:600)
        guard maxed.first?.fillsScreen == true, ledges.allSatisfy({!$0.fillsScreen})
        else { finish("fullscreen window was not distinguished from a normal window") }
        let lane=CGRect(x:20,y:0,width:840,height:180)
        let modelScene=FrostScene(parent:CALayer())
        var launches:[DockPlowLaunch]=[]
        modelScene.relayDockFrame=lane
        modelScene.onPlowFinished={ launches.append($0) }
        let yard:[WindowLedges.Window]=[
            .init(id:785,rect:CGRect(x:60,y:140,width:180,height:116)),
            .init(id:786,rect:CGRect(x:310,y:210,width:200,height:110)),
            .init(id:787,rect:CGRect(x:760,y:130,width:135,height:120))]
        modelScene.update(at:0,frame:syntheticFrame,force:true,desktopWindows:yard)
        guard modelScene.plowingWindowIDs==Set(yard.map(\.id)) else {finish("new window trucks were not started independently")}
        for n in 1...20 {modelScene.update(at:Double(n)/30,frame:syntheticFrame,force:true,desktopWindows:yard)}
        guard let windowSmall=modelScene.visiblePlowRadius(on:785),windowSmall>1 else {finish("no visible coalescing window snowball")}
        for n in 21...50 {modelScene.update(at:Double(n)/30,frame:syntheticFrame,force:true,desktopWindows:yard)}
        guard let larger=modelScene.visiblePlowRadius(on:785),larger>windowSmall+0.8 else {finish("window snowball did not grow along the traveled ledge")}
        modelScene.update(at:4,frame:syntheticFrame,force:true,desktopWindows:yard)
        guard launches.count==3,modelScene.plowingWindowIDs.isEmpty,
              launches.allSatisfy({$0.ball.snow>0 && $0.ball.radius>1}),
              launches.contains(where:{$0.window==785 && abs($0.point.x-238)<0.01}),
              launches.contains(where:{$0.window==786 && abs($0.point.x-508)<0.01}),
              launches.contains(where:{$0.window==787 && abs($0.point.x-762)<0.01 && $0.direction == -1})
        else {finish("normal ledges did not issue exactly one matching landing point per window")}
        let fullScene=FrostScene(parent:CALayer())
        fullScene.relayDockFrame=lane
        fullScene.onPlowFinished={launches.append($0)}
        let full:[WindowLedges.Window]=[.init(id:888,rect:CGRect(x:0,y:0,width:900,height:624))]
        fullScene.update(at:0,frame:syntheticFrame,force:true,desktopWindows:full)
        guard fullScene.plowingWindowIDs==Set([888]) else {finish("maximized window has no native plow pass")}
        fullScene.update(at:16,frame:syntheticFrame,force:true,desktopWindows:full)
        guard launches.count==3,fullScene.plowingWindowIDs.isEmpty else {finish("maximized window truck fell instead of disappearing")}
        let orderedLaunches=launches.sorted{$0.window<$1.window}
        for launch in orderedLaunches {
            let relay=DockPlowRelay(launch:launch,frame:lane,began:10)
            let partial=relay.sample(at:10+relay.fall/2)
            let contact=relay.sample(at:10+relay.fall+0.000001)
            let moving=relay.sample(at:10+relay.fall+0.5)
            guard !partial.onDock, partial.point.x==launch.point.x,
                  abs(contact.point.x-launch.point.x)<0.01,contact.onDock,
                  (moving.point.x-contact.point.x)*launch.direction>30,
                  relay.sample(at:30).done
            else {finish("truck did not fall straight, land in place and push to the end")}
        }
        guard !DockPlowLaunch.canLand(from:CGPoint(x:3,y:270),on:lane)
        else {finish("truck would jump to the Dock from outside its horizontal reach")}
        let testLane=DockWinterView(frame:CGRect(origin:.zero,size:lane.size))
        let first=orderedLaunches[0], second=orderedLaunches[1]
        testLane.enqueueRelay(first,in:lane)
        testLane.enqueueRelay(second,in:lane)
        testLane.advance(at:0,density:150)
        guard testLane.relayOccupied,testLane.waitingForRelay,!testLane.model.roadOccupied,
              testLane.airborneRelay(at:0.1).count==2,
              testLane.airborneRelay(at:0.1).first(where:{$0.window==first.window})?.ball.radius==first.ball.radius
        else {finish("multiple arrivals did not reserve the street and wait their turn")}
        let roll=DockPlowRelay(launch:first,frame:lane,began:0)
        testLane.advance(at:roll.fall,density:150)
        guard let x=testLane.relayDockX,abs(x-(first.point.x-lane.minX))<1,
              testLane.relayDockBall?.radius==first.ball.radius,
              testLane.relayDockBall?.spin==first.ball.spin
        else {finish("real Dock renderer did not start plowing at the landing point")}
        for n in 1...45 {testLane.advance(at:roll.fall+0.01+Double(n)/30,density:150)}
        guard let rolling=testLane.relayDockBall,rolling.radius>=first.ball.radius,rolling.spin != first.ball.spin
        else {finish("the same handoff snowball did not continue rolling")}
        testLane.advance(at:roll.fall+20,density:150)
        guard testLane.relayDockBall==nil,testLane.relayDockX==nil else {finish("relay snowball survived its endpoint")}
        var snowRoute=DockWinterModel()
        for i in 0...30 {snowRoute.deposit(fraction:CGFloat(i)/30,amount:3)}
        let leftBefore=snowRoute.surface(at:0.2)
        let pickedUp=snowRoute.relaySweep(from:0.45,to:0.7)
        guard pickedUp>0,snowRoute.surface(at:0.2)==leftBefore, snowRoute.surface(at:0.54)<0.21
        else {finish("handoff plow cleared behind the landing position")}
        print("Window/Dock handoff checks passed: simultaneous openings, three distinct landings, both directions, no fullscreen drop, one vehicle in lane.")
        let syntheticScene=FrostScene(parent:CALayer())
        syntheticScene.update(at:0,frame:syntheticFrame,force:true,desktopWindows:many)
        guard many.allSatisfy({ (3...6).contains(syntheticScene.snowmen(on:$0.id).count) }),
              Set(many.map { syntheticScene.figureStyles(on:$0.id).count }).count>=3,
              many.contains(where:{ window in
                  let groups=Dictionary(grouping:syntheticScene.figureStyles(on:window.id),by:\.group)
                  return groups.values.contains(where:{ $0.count==2 && $0[0].height != $0[1].height })
              })
        else { finish("not every visible window got three to six varied snowmen") }
        syntheticScene.update(at:0.4,frame:syntheticFrame,force:true,
                              desktopWindows:[.init(id:620,rect:CGRect(x:18,y:264,width:880,height:355))])
        let tallPeople=syntheticScene.snowmen(on:620)
        guard (3...6).contains(tallPeople.count),tallPeople.allSatisfy({ $0.y<594 })
        else { finish("maximized window snowmen missing or overlapping the system menu bar") }
        let musicSample:[WindowLedges.Window]=[
            .init(id:710,rect:CGRect(x:64,y:-169,width:1337,height:1032)),
            .init(id:711,rect:CGRect(x:1036,y:806,width:334,height:50)),
            .init(id:712,rect:CGRect(x:204,y:-29,width:1057,height:752))
        ]
        guard WindowLedges.musicAuxiliaryIDs(musicSample)==Set([710,711]),
              WindowLedges.musicAuxiliaryIDs([musicSample[2]]).isEmpty,
              WindowLedges.project(musicSample.filter{ !WindowLedges.musicAuxiliaryIDs(musicSample).contains($0.id) },
                                   size:CGSize(width:1470,height:956)).map(\.id)==[712]
        else { finish("NetEase transparent helper can become a phantom snow ledge") }
        let protectedDock=DockWinterView(frame:CGRect(x:0,y:0,width:500,height:180))
        protectedDock.protectWindows([CGRect(x:0,y:0,width:250,height:180)],frame:protectedDock.frame)
        protectedDock.advance(at:0,density:150)
        guard let clipped=protectedDock.bitmapImageRepForCachingDisplay(in:protectedDock.bounds) else { finish("Dock clip fixture unavailable") }
        protectedDock.cacheDisplay(in:protectedDock.bounds,to:clipped)
        let cx=clipped.pixelsWide/4,cy=clipped.pixelsHigh-Int(43*CGFloat(clipped.pixelsHigh)/180)-1
        guard (clipped.colorAt(x:cx,y:cy)?.alphaComponent ?? 0)<0.01,
              (clipped.colorAt(x:3*cx,y:cy)?.alphaComponent ?? 0)>0.5
        else { finish("Dock overlays protected window content or hides the uncovered snow") }
        let sample=WindowLedges.airborneMask(size:CGSize(width:320,height:180),origin:CGPoint(x:30,y:40),
            appWindows:[CGRect(x:100,y:80,width:100,height:75),CGRect(x:140,y:96,width:115,height:74)])
        guard sample?.contains(CGPoint(x:15,y:15))==true,
              sample?.contains(CGPoint(x:72,y:42))==false,
              sample?.contains(CGPoint(x:150,y:90))==false,
              sample?.contains(CGPoint(x:205,y:111))==false
        else { finish("overlapping apps did not get a full snow cutout") }

        let aPath=visible.contour(Array(repeating:3,count:40))
        guard aPath.contains(CGPoint(x:91.5,y:visible.edge(at:91.5)-3)),
              aPath.contains(CGPoint(x:478.5,y:visible.edge(at:478.5)-3)),
              !aPath.contains(CGPoint(x:91.5,y:visible.rect.minY+1))
        else { finish("window snow leaves a corner gap or hangs off the edge") }

        guard let dock=dockStage, dock.isVisible, dock.ignoresMouseEvents,
              dock.contentView is DockWinterView,
              dock.frame.height==DockWinterLayout.height, DockWinterLayout.frame()==dock.frame,
              NSScreen.screens.contains(where:{ $0.frame.intersects(dock.frame) && dock.frame.minY + DockWinterLayout.base >= $0.visibleFrame.minY }),
              DockWinterView.buildings == [.rock,.moai,.pineapple,.krab,.bucket,.dome,.boatingSchool],
              DockWinterView.buildingCenters(left:0,span:1000).last==810,
              DockWinterView.dogCount==3
        else { finish("Dock winter overlay outside its safe lane") }
        let dockView=DockWinterView(frame:CGRect(origin:.zero,size:dock.frame.size))
        dockView.omitAirborneGrainsInFixture=true

        let strides=(0..<160).map { ResidentStride(CGFloat($0)/40) }
        guard ResidentStride.walkingSpeed==96, ResidentStride.stepDistance==46,
              strides.allSatisfy({ s in
                  min(s.footY(-1),s.footY(1))==0 &&
                    s.handX(1)*s.footX(1)<=0 && s.handX(-1)*s.footX(-1)<=0
              }),strides.contains(where:{ $0.footY(1)>2 }),strides.contains(where:{ $0.footY(-1)>2 })
        else { finish("walk lacks alternating support or opposing arm swing") }
        for r in DockResident.allCases {
            guard let scarf=dockView.residentSample(r,steps:0.34),
                  let otherStep=dockView.residentSample(r,steps:1.25),
                  let plain=dockView.residentSample(r,steps:0.34,wearScarf:false),
                  scarf.tiffRepresentation != otherStep.tiffRepresentation
            else { finish("resident sprite or movement missing") }
            var newRed=0
            for y in 0..<scarf.pixelsHigh {
                for x in 0..<scarf.pixelsWide {
                    guard let a=scarf.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                          a.alphaComponent>0.8,a.redComponent>0.78,a.greenComponent<0.46,a.blueComponent<0.46,
                          let b=plain.colorAt(x:x,y:y)?.usingColorSpace(.sRGB) else { continue }
                    if b.alphaComponent<0.45 || abs(a.redComponent-b.redComponent)+abs(a.greenComponent-b.greenComponent)+abs(a.blueComponent-b.blueComponent)>0.19 { newRed+=1 }
                }
            }
            guard newRed>=12 else { finish("resident has no visible scarf: " + String(describing:r)) }
        }
        if let path=ProcessInfo.processInfo.environment["NANOER_RESIDENT_TEST_SAMPLE"] {
            for r in [DockResident.sponge,.star,.crab,.sandy,.gary] {
                if let sprite=dockView.residentSample(r,steps:0.34),
                   let png=sprite.representation(using:.png,properties:[:]) {
                    try? png.write(to:URL(fileURLWithPath:path+"-"+String(describing:r)+".png"),options:.atomic)
                }
            }
        }
        var guestArt = Set<Data>()
        for r in DockResident.allCases where r.isGuestSprite {
            guard let sample=dockView.residentSample(r,steps:0.34),
                  let png=sample.representation(using:.png,properties:[:]),
                  guestArt.insert(png).inserted
            else { finish("added buyer has no distinct rendered sprite") }
        }
        guard guestArt.count==12 else { finish("the extended resident cast is incomplete") }
        var neighborhood=DockNeighborhood(seed:2546)
        var traffic=DockWinterModel()
        var sightings=Set<DockResident>(), doorsSeen=Set<Int>()
        var visited=false, returned=false, sawSleigh=false, sawPlow=false
        var leftEnd=false, rightEnd=false
        for _ in 0..<60000 {
            let blocked = traffic.roadOccupied
            let occupied=neighborhood.step(0.035,centers:dockView.sceneBuildingCenters,
                                           width:dockView.bounds.width,vehicle:blocked)
            traffic.step(0.035,pathWidth:dockView.bounds.width-108,reserveRoad:occupied)
            let vehicle = traffic.roadOccupied
            guard !vehicle || neighborhood.trips.isEmpty else { finish("resident in vehicle lane") }
            sawSleigh = sawSleigh || traffic.sleighProgress != nil
            sawPlow = sawPlow || traffic.truckInLane
            for i in 0..<7 where neighborhood.door(i)>0.45 { doorsSeen.insert(i) }
            for trip in neighborhood.trips {
                sightings.insert(trip.resident)
                visited = visited || (trip.host != nil && trip.destination != trip.source)
                returned = returned || trip.source==trip.destination
                leftEnd = leftEnd || trip.goal<dockView.bounds.midX
                rightEnd = rightEnd || trip.goal>dockView.bounds.midX
                let startWalk=trip.start+DockNeighborhood.Trip.doorTime
                let watchA=trip.pose(at:startWalk+trip.outTime*0.25)
                let watchB=trip.pose(at:startWalk+trip.outTime*0.75)
                let observedSpeed=abs(watchB.x-watchA.x)/(trip.outTime*0.50)
                guard observedSpeed<=96.001,
                      (trip.outTime<=0.25 || abs(observedSpeed-96)<0.001)
                else { finish("residents did not use the slower walking pace") }
                let pose=trip.pose(at:neighborhood.now)
                guard pose.x>=0,pose.x<=dockView.bounds.width,pose.opacity>=0,pose.opacity<=1
                else { finish("resident sprite went beyond the road") }
            }
            if sightings.count==DockResident.allCases.count && doorsSeen.count==7 &&
               visited && returned && sawSleigh && sawPlow && leftEnd && rightEnd { break }
        }
        guard sightings.count==DockResident.allCases.count,doorsSeen.count==7,
              visited,returned,sawSleigh,sawPlow,leftEnd,rightEnd
        else { finish("neighborhood did not exercise the full cast, visits, doors and vehicles") }
        // Run both the animator and civil-time scheduler without waiting a whole day.
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=TimeZone(secondsFromGMT:0)!
        let day=Date(timeIntervalSince1970:1_767_225_600)
        var postal=DockPostalClock(), deliveries=0
        for minute in 0..<1440 {
            let stamp=day.addingTimeInterval(Double(minute*60))
            let expected=DockPostalClock.minutes.contains(minute%60)
            let due=postal.due(at:stamp,calendar:calendar)
            guard expected==due, !postal.due(at:stamp.addingTimeInterval(12),calendar:calendar)
            else { finish("mail minute schedule repeated or missed a slot") }
            if due { deliveries+=1 }
        }
        guard deliveries==192 else { finish("wrong number of scheduled postal trips per day") }
        var burgerSchedule=DockBurgerClock(), stops:[[Int]]=[[],[]]
        for seconds in 0...610 {
            for side in burgerSchedule.due(through:CGFloat(seconds)) { stops[side.rawValue].append(seconds) }
            guard burgerSchedule.due(through:CGFloat(seconds)+0.35).isEmpty else { finish("duplicate burger trip") }
        }
        guard stops == [[2,122,242,362,482,602],[6,126,246,366,486,606]],
              burgerSchedule.due(through:3600).count==2,
              burgerSchedule.due(through:3600.25).isEmpty else { finish("burger trips did not recur separately every two minutes") }

        for width in [CGFloat(268),dockView.bounds.width] {
            let view=DockWinterView(frame:CGRect(x:0,y:0,width:width,height:DockWinterLayout.height))
            let layout=view.commerceLayout
            let clock=Calendar.current
            let wall=clock.date(bySettingHour:12,minute:3,second:0,of:day)!
            let minimumQueue = 2
            var market=DockCommerce(seed:78)
            var local=DockNeighborhood(seed:27)
            var vans=DockWinterModel()
            var rightQueueSizes=Set<Int>(), ingress=Set<Bool>()
            var outDoors=Set<Bool>(), inDoors=Set<Bool>()
            var assignedHomes:[DockResident:Int]=[:]
            let housing=layout.homes
            guard housing.count==(width>=530 ? 6 : 4),
                  housing.allSatisfy({ ($0.x<width/2)==$0.fromLeft && min($0.x,width-$0.x)<=88 }),
                  Set(housing.map(\.style)).count==housing.count else { finish("both edge districts must have real homes") }
            var hasDelivery=false,mailStarted=false,hadTruck=false,hadSleigh=false,eatingOnLeft=false
            var postponement=DockCommerce(seed:100)
            _=postponement.step(0.05,layout:layout,date:wall,elapsed:7,vehicle:true)
            guard postponement.mailPending==1,postponement.poster==nil,postponement.customers.isEmpty else { finish("mail did not wait for traffic") }
            _=postponement.step(0.05,layout:layout,date:wall.addingTimeInterval(6),elapsed:13,vehicle:false)
            guard postponement.poster != nil,postponement.mailPending==0,
                  Set(postponement.customers.map(\.fromLeft))==[true,false] else { finish("mail did not resume after traffic") }
            for i in 0..<21000 {
                let blocked=vans.roadOccupied
                let elapsed=CGFloat(i)*0.045
                let reserve=market.step(0.045,layout:layout,date:wall.addingTimeInterval(Double(elapsed)),
                                        elapsed:elapsed,vehicle:blocked,avoid:local.actors)
                let walking=local.step(0.045,centers:view.sceneBuildingCenters,width:width,
                                       vehicle:blocked,avoid:market.actors)
                vans.step(0.045,pathWidth:width-108,reserveRoad:reserve || walking)
                guard (!vans.roadOccupied || (market.actors.isEmpty && local.trips.isEmpty)),
                      market.actors.isDisjoint(with:local.actors),
                      market.actors.count==market.customers.count+(market.poster == nil ? 0 : 1) else {
                    finish("market pedestrian duplicated or entered active vehicle lane")
                }
                let lineup=market.customers.filter{ $0.phase == .line }
                rightQueueSizes.insert(lineup.count)
                guard lineup.allSatisfy({ $0.x>layout.shop && $0.facing == -1 }),
                      zip(lineup,lineup.dropFirst()).allSatisfy({ $1.x-$0.x>=layout.spacing-0.65 })
                else { finish("right-side queue lost its spacing or facing") }
                for p in market.customers {
                    if p.phase == .incoming { ingress.insert(p.fromLeft) }
                    if p.phase == .eating && p.x<layout.shop-1 && p.facing == -1 { eatingOnLeft=true }
                    guard housing.indices.contains(p.home),housing[p.home].fromLeft==p.fromLeft,
                          assignedHomes[p.actor].map({$0==p.home}) ?? true else { finish("customer did not keep the same house") }
                    assignedHomes[p.actor]=p.home
                    if p.phase == .departing || p.phase == .entering {
                        guard abs(p.x-housing[p.home].x)<0.36,
                              p.depth>=0,p.depth<=DockCommerce.doorstepDepth else { finish("customer did not cross the physical doorstep") }
                        if market.door(p.home)>0.82 {
                            if p.phase == .departing { outDoors.insert(p.fromLeft) }
                            else { inDoors.insert(p.fromLeft) }
                        }
                    }
                }
                mailStarted = mailStarted || (market.poster?.hatch(layout) ?? 0)>0.90
                hasDelivery = hasDelivery || (market.mailed>=1 && market.poster==nil)
                hadTruck = hadTruck || vans.truckInLane
                hadSleigh = hadSleigh || vans.sleighProgress != nil
                if rightQueueSizes.contains(where:{$0>=minimumQueue}),ingress.count==2,market.served>=12,
                    outDoors.count==2,inDoors.count==2,market.returned>=6,mailStarted,hasDelivery,hadTruck,hadSleigh,eatingOnLeft { break }
            }
            guard rightQueueSizes.contains(where:{$0>=minimumQueue}),ingress.count==2,market.served>=12,
                  outDoors.count==2,inDoors.count==2,market.returned>=6,mailStarted,hasDelivery,hadTruck,hadSleigh,eatingOnLeft
            else { finish("market coverage failed on \(width): queues \(rightQueueSizes), ingress \(ingress), served \(market.served), mail \(hasDelivery), truck \(hadTruck), sleigh \(hadSleigh)") }
        }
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
        for width: CGFloat in [180,320,520,dockDistance,2400] {
            var convoy=DockWinterModel()
            for i in 0..<58 {
                for _ in 0..<18 { convoy.deposit(fraction:(CGFloat(i)+0.5)/58,amount:0.83) }
            }
            var delay: CGFloat?=nil
            var overlap=false
            for _ in 0..<7000 {
                let prior=convoy.truckInLane
                convoy.step(0.02,snowfall:0,pathWidth:width)
                if !prior && convoy.truckInLane { delay=convoy.sleighElapsed }
                if convoy.truckInLane, let gap=convoy.convoyGap {
                    overlap=true
                    guard gap>=DockWinterModel.requiredGap-0.01,convoy.sleighLeads
                    else { finish("snow convoy failed clearance") }
                }
                if convoy.pass == .settling { break }
            }
            guard let delay, delay>=5.0,delay<=5.025,
                  width<600 || overlap else { finish("plow did not depart five seconds after the sleigh") }
        }
        let seam=CGRect(x:0,y:DockWinterLayout.base,width:dock.frame.width,height:1)
        let depths=Array(repeating:CGFloat(11),count:58)
        let slim=DockWinterLayout.snowOutline(depths,in:seam)
        let standard=SnowProfile.wrapped(depths,at:seam,radius:DockWinterLayout.corner,overlap:DockWinterLayout.overlap)
        for inset: CGFloat in [0.5,1.5,3,6,10,13] {
            for x in [inset,seam.width-inset] {
                let y=seam.minY-SnowProfile.lowerAtCorner(x,width:seam.width,radius:DockWinterLayout.corner)
                guard slim.contains(CGPoint(x:x,y:y)),slim.contains(CGPoint(x:x,y:y-1)),
                      !slim.contains(CGPoint(x:x,y:y-4.8)),
                      !slim.contains(CGPoint(x:x,y:y+4.8)),
                      standard.contains(CGPoint(x:x,y:y-4.8))
                else { finish("rounded Dock snow did not taper without opening a gap") }
            }
        }
        let melt=DockWinterLayout.meltThreads(width:seam.width)
        guard melt.count>=12,melt.filter({$0.x<22}).count==4,
              melt.filter({$0.x>seam.width-22}).count==4,
              melt.allSatisfy({$0.drop>3 && $0.drop<8 && $0.width<2}),
              let hanging=melt.first,
              let early=DockWinterLayout.meltDrop(hanging,at:1.29),
              let late=DockWinterLayout.meltDrop(hanging,at:1.77),
              early.opacity>0.3,late.y<early.y,
              early.y<hanging.seam-hanging.drop
        else { finish("corner melt did not hang below the seam and fall") }
        let hem=DockWinterLayout.meltHem(width:seam.width)
        for part in 1...99 {
            let x=seam.width*CGFloat(part)/100
            let y=DockWinterLayout.seamHeight(at:x,width:seam.width)
            let drop=DockWinterLayout.meltHemDepth(at:x,width:seam.width)
            guard hem.contains(CGPoint(x:x,y:y-1)),
                  hem.contains(CGPoint(x:x,y:y-drop+1.2)),
                  !hem.contains(CGPoint(x:x,y:y-drop-0.85))
            else { finish("continuous melt edge has a gap or clips outside the Dock") }
        }
        guard DockWinterLayout.meltHemDepth(at:seam.midX,width:seam.width)>12,
              melt.contains(where:{ $0.x>seam.midX*0.85 && $0.x<seam.midX*1.15 && $0.seam<seam.minY-9 })
        else { finish("melt did not reach below the center of the full Dock rail") }
        for v: CGFloat in [-9.5,-8,-1,1,9,10.8,11.4] {
            let probe=CGPoint(x:seam.midX,y:seam.minY+v)
            guard slim.contains(probe)==standard.contains(probe) else { finish("Dock snow center was thinned") }
        }
        var triggered=false, outbound=false, inbound=false
        var largest: CGFloat=0
        var completions=0
        var grew=false
        var plowDirections=Set<Bool>()
        for _ in 0..<6400 {
            let previous=model.pass
            model.step(0.02)
            if let sleigh=model.sleighProgress, !model.sleighLeads {
                guard !model.truckInLane else { finish("looping sleigh shares the plow route") }
                if sleigh<0.5 { outbound=true } else { inbound=true }
            }
            if previous == .gathering && model.pass == .plowing {
                guard model.maxSnow > DockWinterModel.threshold && model.meanSnow>=DockWinterModel.meanThreshold else { finish("early plow") }
                triggered=true
                plowDirections.insert(model.leftToRight)
            }
            if model.truckInLane {
                grew = grew || (largest>4 && model.ball.radius>largest+0.01)
                largest=max(largest,model.ball.radius)
            }
            if previous == .plowing && model.pass == .settling {
                guard model.ball.radius==0 && model.ball.snow==0 && !model.truckInLane
                else {finish("normal truck and snowball did not vanish together")}
                completions+=1
                if completions==2 {break}
            }
        }
        guard triggered,grew,largest>=12,outbound,inbound,plowDirections.count==2,completions==2
        else {finish("snowballs did not grow and vanish in both directions")}
        var emptyBall=PlowSnowball()
        emptyBall.roll(swept:0,distance:30,dt:1)
        guard emptyBall.radius==0,PlowSnowball.image != nil else {finish("empty route fabricated snow or sprite unavailable")}
        print("Rolling snowball checks passed: visible window growth, both Dock directions, continuous radius and spin at handoff, terminal disappearance.")
        dockView.advance(at:0,density:150)
        guard let rep=dockView.bitmapImageRepForCachingDisplay(in:dockView.bounds) else { finish("Dock winter rendering missing") }
        dockView.cacheDisplay(in:dockView.bounds,to:rep)
        let rows=0..<rep.pixelsHigh, cols=0..<rep.pixelsWide
        guard rows.contains(where: { y in cols.contains(where: { x in (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.4 }) })
        else { finish("Dock scene has no drawn pixels") }
        if let preview=ProcessInfo.processInfo.environment["NANOER_DOCK_TEST_PREVIEW"] {
            let staged=DockWinterView(frame:dockView.bounds)
            let stamp=Calendar.current.date(bySettingHour:12,minute:3,second:0,of:day)!
            var captured=Set<String>()
            for i in 0..<1020 {
                let t=Double(i)*0.05
                staged.advance(at:t,density:150,date:stamp.addingTimeInterval(t))
                var labels:[String]=[]
                if (staged.commerce.poster?.hatch(staged.commerceLayout) ?? 0)>0.98 { labels.append("post") }
                for actor in staged.commerce.customers where staged.commerce.door(actor.home)>0.94 {
                    if actor.phase == .departing { labels.append(actor.fromLeft ? "left-out" : "right-out") }
                    if actor.phase == .entering { labels.append(actor.fromLeft ? "left-home" : "right-home") }
                }
                if staged.commerce.customers.filter({ $0.phase == .line }).count>=2,
                   staged.commerce.customers.contains(where:{ $0.phase == .eating && $0.x<staged.commerceLayout.shop-42 }) { labels.append("market") }
                for label in labels where !captured.contains(label) {
                    if let frame=staged.bitmapImageRepForCachingDisplay(in:staged.bounds) {
                        staged.cacheDisplay(in:staged.bounds,to:frame)
                        if let png=frame.representation(using:.png,properties:[:]) {
                            try? png.write(to:URL(fileURLWithPath:preview+"."+label+".png"),options:.atomic)
                            captured.insert(label)
                        }
                    }
                }
                if captured.count==6 { break }
            }
        }
        let patScene=DockWinterView(frame:dockView.bounds)
        var patFrames=Set<DockPatrick.Phase>()
        var patVisits=Set<DockPatrick.Phase>()
        for tick in 0...8700 {
            let t=Double(tick)*0.05
            patScene.advance(at:t,density:150,date:day.addingTimeInterval(t))
            let p=patScene.patrick
            patVisits.insert(p.phase)
            if p.onRoad && (patScene.model.roadOccupied || !patScene.streetActors.isEmpty) {
                finish("Patrick’s order route overlapped a vehicle or resident")
            }
            if let preview=ProcessInfo.processInfo.environment["NANOER_DOCK_TEST_PREVIEW"],
               [.buying,.eating,.spinning].contains(p.phase), (p.age>0.6 && p.age<0.8 ||
               p.phase == .eating && p.age>30.7 || p.phase == .spinning && p.age>6.7),
               (p.phase == .buying || p.age>6), !patFrames.contains(p.phase),
               let shot=patScene.bitmapImageRepForCachingDisplay(in:patScene.bounds) {
                patScene.cacheDisplay(in:patScene.bounds,to:shot)
                if let png=shot.representation(using:.png,properties:[:]) {
                    try? png.write(to:URL(fileURLWithPath:preview+".patrick-"+String(describing:p.phase)+".png"),options:.atomic)
                    patFrames.insert(p.phase)
                }
            }
            if p.loops>=1 && p.orders>=2 { break }
        }
        guard patVisits==Set(DockPatrick.Phase.allCases),patScene.patrick.orders>=2,patScene.patrick.loops>=1
        else { finish("the real Dock scene did not complete Patrick’s route and repeat the order: \(patScene.patrick.phase)") }
        let centers=dockView.sceneBuildingCenters
        let windWidth=dock.frame.width
        let renderScale=CGFloat(rep.pixelsWide)/dockView.bounds.width
        let renderY=CGFloat(rep.pixelsHigh)/dockView.bounds.height
        let wing=min(150,windWidth*0.105)
        for leftWing in [true,false] {
            let x0=Int((leftWing ? 12 : windWidth-wing)*renderScale)
            let x1=Int((leftWing ? wing : windWidth-12)*renderScale)
            let top=rep.pixelsHigh-Int((DockWinterLayout.base+82)*renderY)
            let bottom=rep.pixelsHigh-Int((DockWinterLayout.base+37)*renderY)
            var distantPixels=0
            for y in top..<bottom {
                for x in x0..<x1 {
                    if (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.08 { distantPixels+=1 }
                }
            }
            guard distantPixels<60 else { finish("removed mirage still draws over the end neighborhood") }
        }
        let gustEast=4.8,gustWest=64.8
        let firstGust=DockWeather.leaves(at:2.45,width:windWidth,ground:DockWinterLayout.base)
        let firstLater=DockWeather.leaves(at:2.69,width:windWidth,ground:DockWinterLayout.base)
        let otherGust=DockWeather.leaves(at:62.45,width:windWidth,ground:DockWinterLayout.base)
        let otherLater=DockWeather.leaves(at:62.69,width:windWidth,ground:DockWinterLayout.base)
        let intervals=(0..<1220).map { CGFloat($0)*0.1 }
        let localScenery=DockWinterView.sceneryPeaks(width:windWidth)
        let reef=DockWinterView.scatteringReef(width:windWidth,peaks:localScenery)
        guard Set(reef.map(\.kind)) == Set(DockWinterView.ReefKind.allCases),
              reef.contains(where:{ $0.x<windWidth/3 }),reef.contains(where:{ $0.x>windWidth*2/3 }),
              reef.allSatisfy({ spot in
                  spot.x-spot.radius>29 && spot.x+spot.radius<windWidth-29 &&
                  centers.allSatisfy { abs($0-spot.x)>spot.radius+14 } &&
                  (!spot.kind.tall || !(windWidth*0.45..<windWidth*0.55).contains(spot.x))
              })
        else { finish("reef decoration missing a kind or blocking the street at \(windWidth): \(reef.map { "\($0.kind)@\(Int($0.x))" })") }
        let lean=intervals.map { DockWeather.snowmanAngle(at:$0,x:0.4,index:8) }
        guard DockWeather.direction(at:0)==1,DockWeather.direction(at:59.999)==1,
              DockWeather.direction(at:60)==(-1),DockWeather.direction(at:119.999)==(-1),
              DockWeather.direction(at:120)==1,
              DockWeather.gust(at:0.65,x:0)>0,DockWeather.gust(at:0.65,x:1)==0,
              DockWeather.gust(at:60.65,x:1)<0,DockWeather.gust(at:60.65,x:0)==0,
              DockWeather.gust(at:30,x:0.45)>0.55,DockWeather.gust(at:90,x:0.45)<(-0.55),
              abs(DockWeather.gust(at:59.99,x:0.5))<0.01,
              abs(DockWeather.snowDrift(at:3,x:0.4,radius:1.25))>122,
              abs(DockWeather.snowDrift(at:63,x:0.4,radius:1.25))>122,
              centers.enumerated().allSatisfy({ i,x in
                  DockWeather.buildingAngle(at:gustEast,x:x/windWidth,index:i)<(-1.35) &&
                  DockWeather.buildingAngle(at:gustWest,x:x/windWidth,index:i)>1.35
              }),
              let minLean=lean.min(),let maxLean=lean.max(),minLean<(-0.8),maxLean>0.8,
              lean.allSatisfy({abs($0)<=2.25}),
              firstGust.count>=4,otherGust.count>=4,
              (firstLater.first?.position.x ?? 0)>(firstGust.first?.position.x ?? windWidth),
              (otherLater.first?.position.x ?? windWidth)<(otherGust.first?.position.x ?? 0),
              intervals.allSatisfy({ DockWeather.leaves(at:$0,width:windWidth,ground:27).count<=DockWeather.leavesPerFlock }),
              intervals.contains(where:{ DockWeather.leaves(at:$0,width:windWidth,ground:27).count>=10 }),
              let leafFirst=firstGust.first,let leafLater=firstLater.first,
              abs((leafLater.position.x-leafFirst.position.x)/windWidth-0.24/5.15)<0.0001,
              DockWeather.leaves(at:11,width:windWidth,ground:27).isEmpty,
              localScenery.count>=4,Set(localScenery.map(\.height)).count==localScenery.count,
              localScenery.allSatisfy({ $0.height<17 && $0.x-$0.width/2>=43 && $0.x+$0.width/2<=windWidth-43 })
        else { finish("snow peaks, small sway, minute-long alternating gusts or limited leaves are out of range") }
        let timingView=DockWinterView(frame:CGRect(x:0,y:0,width:350,height:DockWinterLayout.height))
        timingView.advance(at:12.0,density:75)
        timingView.advance(at:72.0,density:75)
        guard timingView.weatherTime==60,DockWeather.direction(at:timingView.weatherTime)==(-1),timingView.model.clock<1
        else { finish("dropped frames delay the minute change") }
        for width:CGFloat in [220,590,1100,1700,3200] {
            let route=DockSantaDelivery(width:width,height:DockWinterLayout.height,ground:DockWinterLayout.base)
            let first=DockSantaDelivery.firstFlight, half=route.duration/2
            let right=route.sleigh(at:first+half),left=route.sleigh(at:first+DockSantaDelivery.interval+half)
            func gifts(_ elapsed:CGFloat) -> [DockSantaDelivery.Gift] {
                route.gifts(at:first+elapsed,snowHeight:{_ in 3})
            }
            let falling=stride(from:half-1,through:half+1,by:0.15)
                .flatMap(gifts).filter { !$0.landed }
            let settled=stride(from:CGFloat(0),through:CGFloat(30),by:0.2)
                .flatMap(gifts).filter { $0.landed }
            guard DockSantaDelivery.giftCount==15,DockSantaDelivery.interval==30,
                  route.sleigh(at:first-0.01)==nil,gifts(-0.01).isEmpty,
                  route.sleigh(at:first+29.999)==nil,
                  route.sleigh(at:first+30)?.direction == -1,
                  route.sleigh(at:first+60)?.direction==1,
                  right?.direction==1,left?.direction == -1,
                  let y=right?.y,y>125,y+42*DockSantaDelivery.spriteScale<DockWinterLayout.height,
                  !falling.isEmpty,falling.allSatisfy({$0.y>DockWinterLayout.base+3}),
                  Set(settled.map(\.index)).count==DockSantaDelivery.giftCount,Set(settled.map(\.style)).count==5,
                  settled.allSatisfy({$0.x>0 && $0.x<width && (0...3.61).contains($0.y-DockWinterLayout.base-3)}) else {
                finish("Santa delivery must fly both ways and drop five gift styles that settle on the Dock")
            }
        }
        for width:CGFloat in [260,1100,3200] {
            let delivery=DockSantaDelivery(width:width,height:180,ground:43)
            var collector=DockGiftCollector(seed:13)
            collector.advance(to:179,delivery:delivery,home:0.49)
            let original=delivery.drops(cycle:0)
            let waiting=collector.pending.filter { $0.landedAt<=179 }
            guard original.count==15,waiting.count>=75,Set(original.map(\.id)).isSubset(of:Set(waiting.map(\.id))),
                  collector.layers.isEmpty,collector.firstPickupAge==nil else {
                finish("gifts disappeared or were picked up before three minutes on the snow")
            }
            var outingStarts:[CGFloat]=[]
            var firstWalk:DockGiftCollector.Walk?
            var sawTwoClaws=false
            var sawEnd=false
            var maximumStack=0
            var previousWalk:DockGiftCollector.Walk?
            var previousFraction:CGFloat?
            for tick in 1800...36000 {
                let second=CGFloat(tick)/10
                collector.advance(to:second,delivery:delivery,home:0.49)
                if let walk=collector.walk {
                    if firstWalk==nil {firstWalk=walk}
                    if let toss=collector.toss,!toss.pickupOnly,collector.held != nil {sawTwoClaws=true}
                    maximumStack=max(maximumStack,collector.layers.count)
                    let current=walk.fraction(at:second)
                    if let previous=previousFraction,previousWalk?.born==walk.born,
                       (current-previous)*CGFloat(walk.side)<=0 {
                        finish("collector stopped or turned back while picking up")
                    }
                    previousFraction=current;previousWalk=walk
                } else if let old=previousWalk {
                    sawEnd=sawEnd || (second>=old.ends && (old.to<0 || old.to>1))
                    guard collector.held==nil,collector.layers.isEmpty,collector.toss==nil
                    else {finish("a stationary gift pile stayed behind after the crab left")}
                    previousWalk=nil;previousFraction=nil
                }
                if let outing=collector.lastOuting,outingStarts.last != outing {
                    outingStarts.append(outing)
                    guard collector.pending.filter({$0.landedAt<=CGFloat(second)}).count>=DockGiftCollector.groundReserve
                    else { finish("the collector left the snowy ground bare") }
                }
            }
            let gaps=zip(outingStarts,outingStarts.dropFirst()).map { $1-$0 }
            let inHand=(collector.toss==nil ? 0 : 1)+(collector.held==nil ? 0 : 1)
            guard let firstWalk,firstWalk.from==0.49,(firstWalk.to<0 || firstWalk.to>1),
                  sawEnd,sawTwoClaws else { finish("collector must carry one parcel while throwing another and vanish at the edge") }
            guard let first=collector.firstPickupAge,first>=180,firstWalk.born<230,
                  collector.sides==Set([-1,1]),maximumStack>=1,collector.carriedOffCount>35,gaps.count>=12,
                  gaps.allSatisfy({abs($0-90)<0.12}),
                  collector.carriedOffCount+collector.layers.count+collector.pending.count+inHand==collector.nextCycle*DockSantaDelivery.giftCount else {
                finish("gift collection must reach both sides and account for the gifts carried offscreen")
            }
        }
        let plowDelivery=DockSantaDelivery(width:1100,height:180,ground:43)
        var plowGifts=DockGiftCollector(seed:19)
        plowGifts.advance(to:179,delivery:plowDelivery,home:0.49,canLeave:false)
        plowGifts.sweep(from:0,to:1,at:179,reach:0.03)
        guard plowGifts.sweptCount==0 else { finish("plow cleared new gifts before three minutes") }
        plowGifts.advance(to:630,delivery:plowDelivery,home:0.49,canLeave:false)
        let sweptFrom=plowGifts.pending
        plowGifts.sweep(from:0.24,to:0.63,at:630,reach:0.025)
        let remaining=Set(plowGifts.pending.map(\.id))
        let removed=sweptFrom.filter {!remaining.contains($0.id)}
        guard !removed.isEmpty,removed.count==plowGifts.sweptCount,!plowGifts.plowCargo.isEmpty,
              plowGifts.pending.filter({$0.landedAt<=630}).count>=DockGiftCollector.groundReserve,
              removed.allSatisfy({$0.landedAt<=450 && (0.215...0.655).contains($0.fraction)}) else {
            finish("plow must carry older gifts along its actual sweep without stripping the snow")
        }
        plowGifts.emptyPlowCargo()
        guard plowGifts.plowCargo.isEmpty else { finish("plow cargo lingered after the pass") }
        let giftScene=DockWinterView(frame:CGRect(x:0,y:0,width:1050,height:180))
        giftScene.advance(at:0,density:150)
        var frameTime:CGFloat=0
        var expectedX:CGFloat=0
        for tick in 1800...3300 {
            frameTime=CGFloat(tick)/10
            giftScene.advance(at:Double(frameTime),density:150)
            if giftScene.giftCollector.layers.count>=3,let x=giftScene.giftTowerX,(80...970).contains(x) {
                expectedX=x;break
            }
        }
        guard expectedX>0,giftScene.giftCollector.held != nil,giftScene.giftCollectorScale>=1.05,
              let walk=giftScene.giftCollector.walk, giftScene.giftTowerTop>76 else {
            finish("walking gift stack fixture unavailable")
        }
        let tower=DockGiftTowerView(frame:CGRect(x:0,y:0,width:1050,height:120))
        tower.scene=giftScene;tower.sceneOffset=74
        let towerFrame=CGRect(x:0,y:74,width:1050,height:120)
        tower.protect([],frame:towerFrame)
        func captureStack() -> NSBitmapImageRep {
            guard let pixels=tower.bitmapImageRepForCachingDisplay(in:tower.bounds) else {
                finish("moving stack bitmap unavailable")
            }
            tower.cacheDisplay(in:tower.bounds,to:pixels)
            return pixels
        }
        func towerHasPaint(_ bitmap:NSBitmapImageRep,near x:CGFloat) -> Bool {
            let center=Int(x/tower.bounds.width*CGFloat(bitmap.pixelsWide))
            return (0..<bitmap.pixelsHigh).contains { y in
                (max(0,center-12)...min(bitmap.pixelsWide-1,center+12)).contains {
                    (bitmap.colorAt(x:$0,y:y)?.alphaComponent ?? 0)>0.2
                }
            }
        }
        let firstStack=captureStack()
        giftScene.advance(at:Double(frameTime+0.8),density:150)
        guard let shifted=giftScene.giftTowerX,(shifted-expectedX)*CGFloat(walk.side)>15,
              towerHasPaint(firstStack,near:expectedX),towerHasPaint(captureStack(),near:shifted)
        else {finish("rendered pile did not follow the walking claw")}
        tower.protect([towerFrame],frame:towerFrame)
        guard !towerHasPaint(captureStack(),near:shifted)
        else { finish("walking gift stack ignored an overlapping app window") }
        let firstLandings=DockWeather.landings(after:0,through:10)
        let laterLandings=DockWeather.landings(after:60,through:70)
        guard firstLandings.count==6,laterLandings.count==6,
              firstLandings.allSatisfy({ (0.13...0.87).contains($0.fraction) }),
              DockWeather.landings(after:9,through:11).isEmpty
        else { finish("leaves did not split into airborne and grounded groups") }
        var leafTest=DockLeafLitter()
        leafTest.add(firstLandings);leafTest.add(firstLandings)
        guard let target=firstLandings.min(by:{ $0.fraction<$1.fraction }),leafTest.fallen.count==6
        else { finish("fallen leaves were unstable or duplicated") }
        leafTest.scoop(from:0,to:target.fraction+0.001,reach:0)
        guard leafTest.cargo.map(\.id)==[target.id],leafTest.fallen.count==5
        else { finish("plow cleared leaves it had not reached") }
        leafTest.scoop(from:1,to:target.fraction,reach:0)
        guard leafTest.fallen.isEmpty,leafTest.cargo.count==6 else { finish("reverse pass did not pick up swept leaves") }
        leafTest.finishPass()
        guard leafTest.cargo.isEmpty else { finish("leaves were not carried out at the end") }
        let litterView=DockWinterView(frame:CGRect(x:0,y:0,width:590,height:DockWinterLayout.height))
        var sawLitter=false,sawCargo=false,cargoWasCleared=false,sawVacuum=false
        var lastVacuumID: Int?
        for n in 0..<5500 {
            let previous=Set(litterView.leafLitter.fallen.map(\.id))
            let wasPlowing=litterView.model.truckInLane
            litterView.advance(at:Double(n)*0.055,density:150)
            let current=Set(litterView.leafLitter.fallen.map(\.id))
            let plowing=litterView.model.truckInLane
            let picked=litterView.sandyLeaf?.leaf.id
            if let picked,picked != lastVacuumID {
                guard !current.contains(picked) else { finish("vacuumed leaf stayed on snow") }
                sawVacuum=true
                lastVacuumID=picked
            }
            let allowed=current.union(picked.map{[$0]} ?? [])
            guard previous.isSubset(of:allowed) || wasPlowing || plowing || litterView.relayOccupied
            else { finish("a landed leaf vanished before the plow or vacuum reached it") }
            sawLitter = sawLitter || (!plowing && current.count>=3)
            sawCargo = sawCargo || (plowing && !litterView.leafLitter.cargo.isEmpty)
            cargoWasCleared = cargoWasCleared || (wasPlowing && !plowing && sawCargo && litterView.leafLitter.cargo.isEmpty)
            if sawLitter && sawCargo && cargoWasCleared && sawVacuum { break }
        }
        guard sawLitter,sawCargo,cargoWasCleared,sawVacuum else { finish("Dock view never collected and removed real landed leaves") }
        let planted=DockWinterView.festiveTrees(width:dock.frame.width)
        let compact=DockWinterView.festiveTrees(width:360)
        let snowfolk=DockWinterView.festiveSnowmen(width:dock.frame.width)
        guard snowfolk.count>=5,Set(snowfolk.map { Int(($0.scale*100).rounded()) }).count>=4,
              Dictionary(grouping:snowfolk,by:{ $0.cluster }).values.contains(where:{ $0.count==2 }),
              snowfolk.allSatisfy({ !(dock.frame.width*0.45..<dock.frame.width*0.55).contains($0.x) })
        else { finish("static snowman clusters or scale variety are missing") }
        let eaves=DockWinterView.buildings.map(DockWinterView.festiveEaves)
        guard planted.count>=5,
              Set(planted.map { Int(($0.scale*100).rounded()) }).count>=4,
              Dictionary(grouping:planted,by:{ $0.family }).values.contains(where:{ $0.count>=2 }),
              Dictionary(grouping:planted,by:{ $0.family }).values.contains(where:{ $0.count==1 }),
              (planted+compact).allSatisfy({ $0.x>34 }),
              planted.allSatisfy({ !(dock.frame.width*0.45..<dock.frame.width*0.55).contains($0.x) }),
              eaves.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ abs($0.x)>=16 && $0.y-15*$0.size>7 }) }),
              eaves.flatMap({ $0 }).contains(where:{ $0.kind == .knot }),
              eaves.flatMap({ $0 }).contains(where:{ $0.kind == .lantern })
        else { finish("festival decorations are crowding the center or a doorway") }
        if let preview=ProcessInfo.processInfo.environment["NANOER_DOCK_TEST_PREVIEW"],
           let png=rep.representation(using:.png,properties:[:]) {
            try? png.write(to:URL(fileURLWithPath:preview),options:.atomic)
        }
        let pixelScale=CGFloat(rep.pixelsWide)/dockView.bounds.width
        let rowScale=CGFloat(rep.pixelsHigh)/dockView.bounds.height
        let paintedReef=Set(reef.filter { spot in
            let px=Int(spot.x*pixelScale), dx=max(2,Int(spot.radius*pixelScale))
            let y0=max(0,rep.pixelsHigh-Int((DockWinterLayout.base+19*spot.scale+1)*rowScale))
            let y1=min(rep.pixelsHigh,rep.pixelsHigh-Int((DockWinterLayout.base+2.6*spot.scale+1)*rowScale))
            return y0<y1 && (y0..<y1).contains { y in
                (max(0,px-dx)..<min(rep.pixelsWide,px+dx)).contains { x in
                    guard let c=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),c.alphaComponent>0.85 else { return false }
                    return max(c.redComponent,c.greenComponent,c.blueComponent)
                        - min(c.redComponent,c.greenComponent,c.blueComponent)>0.13 &&
                        min(c.redComponent,c.greenComponent,c.blueComponent)<0.65
                }
            }
        }.map(\.kind))
        guard paintedReef==Set(DockWinterView.ReefKind.allCases)
        else { finish("one or more reef or shell styles did not render: " + String(describing:paintedReef)) }

        let schoolScale=min(0.82,max(0.32,(dock.frame.width-108)*0.09/67))
        let stream=DockWinterView.smokeTrail(at:0)
        let shifting=DockWinterView.smokeTrail(at:0.64)
        guard stream.count==54,stream.first?.y==0,
              let upper=stream.last,upper.y>=60,upper.opacity<0.005,
              stream[33].radius>stream[0].radius*2,
              abs(stream[39].x-shifting[39].x)>1.0,
              let school=centers.last
        else { finish("chimney plume is short, disconnected or static") }
        func smokePixels(_ bitmap: NSBitmapImageRep, center: CGFloat,
                         scale: CGFloat, lower: CGFloat, upper: CGFloat=128) -> Set<Int> {
            var result=Set<Int>()
            let x0=Int((center-3*scale)*pixelScale)
            let x1=Int((center+54*scale)*pixelScale)
            let y0=rep.pixelsHigh-Int((DockWinterLayout.base+upper*scale)*rowScale)
            let y1=rep.pixelsHigh-Int((DockWinterLayout.base+lower*scale)*rowScale)
            for y in max(0,y0)..<min(rep.pixelsHigh,y1) {
                for x in max(0,x0)..<min(rep.pixelsWide,x1) {
                    guard let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                          c.alphaComponent>0.14,c.redComponent>0.73,c.greenComponent>0.76,
                          c.blueComponent>0.81 else { continue }
                    result.insert(y*rep.pixelsWide+x)
                }
            }
            return result
        }
        let moaiScale = min(0.90,max(0.32,(dock.frame.width-108)*0.09/67))
        let startMoaiSmoke=smokePixels(rep,center:centers[1],scale:moaiScale,lower:73)
        let highMoaiSmoke=smokePixels(rep,center:centers[1],scale:moaiScale,lower:103)
        guard startMoaiSmoke.count>Int(60*moaiScale*pixelScale),highMoaiSmoke.count>=20
        else { finish("Moai chimney plume was not visible above its roof") }
        let schoolStart=DockWinterView.schoolBubbleTrail(at:0)
        let schoolLater=DockWinterView.schoolBubbleTrail(at:0.42)
        guard schoolStart.count==5, schoolStart[0].y==49, schoolLater[0].y>schoolStart[0].y,
              schoolLater[0].radius>schoolStart[0].radius
        else { finish("boating school bubbles do not leave the pipe and expand") }

        // Snowman caps must be present above the bank at their spaced positions.
        for figure in snowfolk {
            let mid=Int(figure.x*pixelScale), pad=max(2,Int(7*figure.scale*pixelScale))
            let from=max(0,rep.pixelsHigh-Int((DockWinterLayout.base+figure.setback+44*figure.scale)*rowScale))
            let to=min(rep.pixelsHigh,rep.pixelsHigh-Int((DockWinterLayout.base+figure.setback+37*figure.scale)*rowScale))
            guard from<to,
                  (from..<to).contains(where:{ y in
                      (max(0,mid-pad)..<min(rep.pixelsWide,mid+pad)).contains { x in
                          guard let c=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB) else { return false }
                          return c.alphaComponent>0.72 && c.redComponent>0.6 && c.greenComponent<0.55
                      }
                  }) else { finish("a decorative snowman cap is missing") }
        }
        let mounts=DockWinterView.bucketHandleLights
        let scaleUnit=min(0.90,max(0.32,(dock.frame.width-108)*0.09/67))
        let lightCycle=(0...120).map { DockWinterView.bucketLightPulse(index:0,at:Double($0)*0.04) }
        guard DockWinterView.bucketBulbDiameter>=4.2, lightCycle.max()==1, lightCycle.min()==0,
              mounts.count==11,Set(mounts.map(\.tint)).count==4,
              mounts.filter({ $0.tint==0 }).count==6,
              let blink=dockView.bitmapImageRepForCachingDisplay(in:dockView.bounds)
        else { finish("bucket lights lack red-led color variety") }
        for n in 1...14 { dockView.advance(at:Double(n)*0.055,density:150) }
        dockView.cacheDisplay(in:dockView.bounds,to:blink)
        guard startMoaiSmoke.symmetricDifference(smokePixels(blink,center:centers[1],scale:moaiScale,lower:73)).count>Int(20*moaiScale*pixelScale)
        else { finish("one or more rendered chimney plumes did not move over time") }
        let changes=mounts.filter { mount in
            let cx=Int((centers[4]+mount.x*scaleUnit)*pixelScale)
            let cy=rep.pixelsHigh-Int((DockWinterLayout.base+mount.y*scaleUnit)*rowScale)
            return (-2...2).contains { dy in
                (-2...2).contains { dx in
                    let x=cx+dx,y=cy+dy
                    guard cols.contains(x),rows.contains(y),
                          let a=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                          let b=blink.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                          a.alphaComponent>0.6,b.alphaComponent>0.6 else { return false }
                    return abs(a.redComponent-b.redComponent)+abs(a.greenComponent-b.greenComponent)+abs(a.blueComponent-b.blueComponent)>0.58
                }
            }
        }.count
        guard changes>=7 else { finish("bucket handle bulbs did not visibly twinkle with strong contrast") }
        let firstOrbit=DockWinterView.hotDogIngredients(at:0)
        let nextOrbit=DockWinterView.hotDogIngredients(at:0.77)
        let extremes=firstOrbit.map(\.depth)
        guard Set(firstOrbit.map(\.kind))==Set(0..<7),extremes == extremes.sorted(),
              firstOrbit.allSatisfy({ ingredient in
                  nextOrbit.contains(where:{ $0.kind==ingredient.kind && hypot($0.x-ingredient.x,$0.y-ingredient.y)>10 })
              }) else { finish("hot dog ingredients did not follow a moving, depth-sorted orbit") }
        let hotY=DockWinterView.hotDogCenter(base:DockWinterLayout.base,scale:scaleUnit,width:windWidth,time:0)
        guard hotY-20*scaleUnit>DockWinterLayout.base+60*scaleUnit,
              hotY+23*scaleUnit<dockView.bounds.height else { finish("hot dog orbit clips the Bucket roof or overlay") }
        func dotPixels(_ frame: NSBitmapImageRep, warm: Bool, outerOnly: Bool) -> Set<Int> {
            let left=max(0,Int((centers[4]-38*scaleUnit)*pixelScale))
            let right=min(frame.pixelsWide,Int((centers[4]+38*scaleUnit)*pixelScale)+1)
            let top=max(0,frame.pixelsHigh-Int((hotY+23*scaleUnit)*rowScale))
            let bottom=min(frame.pixelsHigh,frame.pixelsHigh-Int((hotY-23*scaleUnit)*rowScale)+1)
            var spots=Set<Int>()
            for y in top..<bottom {
                for x in left..<right {
                    if outerOnly && abs(CGFloat(x)/pixelScale-centers[4])<25*scaleUnit { continue }
                    guard let c=frame.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                          c.alphaComponent>0.83, max(c.redComponent,c.greenComponent,c.blueComponent)
                              - min(c.redComponent,c.greenComponent,c.blueComponent)>0.23
                    else { continue }
                    if !warm || (c.redComponent>0.75 && c.blueComponent<0.65 && c.greenComponent>0.33) {
                        spots.insert(y*frame.pixelsWide+x)
                    }
                }
            }
            return spots
        }
        guard dotPixels(rep,warm:true,outerOnly:false).count>Int(130*scaleUnit*pixelScale),
              dotPixels(rep,warm:false,outerOnly:true).symmetricDifference(dotPixels(blink,warm:false,outerOnly:true)).count>Int(17*scaleUnit*pixelScale)
        else { finish("glowing hot dog or orbiting ingredients did not visibly render") }
        let demoTimes:[CGFloat]=[0.85,5.85,10.85]
        let tricks=demoTimes.map { DockWinterView.jugglingProps(at:$0) }
        let spongeY=DockWinterView.jugglerCenter(base:DockWinterLayout.base,scale:scaleUnit,time:0)
        let cashY=DockWinterView.moneyBagCenter(base:DockWinterLayout.base,scale:DockWinterView.shopScale(scaleUnit),time:0)
        guard demoTimes.map({ DockWinterView.jugglingAct(at:$0) }) == [0,1,2],
              tricks.allSatisfy({ Set($0.map(\.kind)) == Set(0..<3) }),
              tricks[0][0].angle != tricks[1][0].angle,
              spongeY+37*scaleUnit<dockView.bounds.height else { finish("juggling rotation or trio of tricks is missing") }
        func roofLight(_ x: CGFloat,_ y: CGFloat) -> CGFloat {
            let xmin=max(0,Int((x-30*scaleUnit)*pixelScale))
            let xmax=min(rep.pixelsWide,Int((x+30*scaleUnit)*pixelScale)+1)
            let ymin=max(0,rep.pixelsHigh-Int((y+19*scaleUnit)*rowScale))
            let ymax=min(rep.pixelsHigh,rep.pixelsHigh-Int((y-18*scaleUnit)*rowScale)+1)
            var light: CGFloat=0
            for row in ymin..<ymax {
                for col in xmin..<xmax {
                    if let c=rep.colorAt(x:col,y:row)?.usingColorSpace(.sRGB) {
                        light+=c.alphaComponent*(0.2126*c.redComponent+0.7152*c.greenComponent+0.0722*c.blueComponent)
                    }
                }
            }
            return light
        }
        let schoolY=DockWinterView.hotDogCenter(base:DockWinterLayout.base,scale:schoolScale,width:windWidth,time:0.7)
        let patrickRoof=DockPatrick.hoverFeet(base:DockWinterLayout.base,scale:scaleUnit,time:0)
        let patrickLater=DockPatrick.hoverFeet(base:DockWinterLayout.base,scale:scaleUnit,time:0.85)
        guard patrickRoof-39*scaleUnit-DockWinterLayout.base>=18*scaleUnit,
              abs(patrickRoof-patrickLater)>1.0,
              patrickLater+67*scaleUnit<dockView.bounds.height
        else { finish("Patrick does not float clearly above his rock or clips the overlay") }
        func painted(_ cx: CGFloat,_ cy: CGFloat,_ half: CGFloat,
                     _ qualifies:(NSColor)->Bool) -> Int {
            let a=max(0,Int((cx-half)*pixelScale)),b=min(rep.pixelsWide,Int((cx+half)*pixelScale)+1)
            let c=max(0,rep.pixelsHigh-Int((cy+half)*rowScale)),d=min(rep.pixelsHigh,rep.pixelsHigh-Int((cy-half)*rowScale)+1)
            guard a<b,c<d else { return 0 }
            var count=0
            for y in c..<d { for x in a..<b {
                if let sample=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),qualifies(sample) { count+=1 }
            }}
            return count
        }
        guard roofLight(school,schoolY)>100,
              painted(school,schoolY,11*schoolScale, { $0.alphaComponent>0.8 && $0.redComponent>0.73 && $0.greenComponent>0.4 && $0.blueComponent<0.48 })>8,
              painted(centers[0],patrickRoof+22*scaleUnit,12*scaleUnit, { $0.alphaComponent>0.82 && $0.redComponent>0.83 && $0.greenComponent<0.74 && $0.blueComponent>0.50 })>10,
              painted(DockWinterView.snailPositionX(pineapple:centers[2],shop:centers[3],scale:scaleUnit,time:0),DockWinterLayout.base+15*scaleUnit,9*scaleUnit,
                      { $0.alphaComponent>0.77 && $0.redComponent>0.78 && $0.greenComponent<0.78 && $0.blueComponent>0.51 })>7,
              DockWinterView.snailOffset(at:7)-DockWinterView.snailOffset(at:20)>40,
              abs(DockWinterView.snailOffset(at:1)-DockWinterView.snailOffset(at:0))<5.1
        else { finish("the orbiting burger, pink Patrick or Gary shell was not rendered") }
        let cashLight=roofLight(centers[3],cashY)
        let spongeLight=roofLight(centers[2],spongeY)
        guard spongeLight>90,cashLight>90 else { finish("juggler or warm cash-bag glow missing") }
        let sandyY=DockWinterView.sandyMedallionCenter(base:DockWinterLayout.base,scale:scaleUnit,width:windWidth,time:0)
        let laterSandy=DockWinterView.sandyMedallionCenter(base:DockWinterLayout.base,scale:scaleUnit,width:windWidth,time:0.77)
        let sandyLight=roofLight(centers[5],sandyY)
        guard sandyY-20*scaleUnit>DockWinterLayout.base+53*scaleUnit,
              sandyY+28*scaleUnit<dockView.bounds.height,abs(laterSandy-sandyY)>1.5,
              sandyLight>100 else { finish("Sandy glow, rooftop clearance or bobbing missing") }
        var flower=0
        let fLeft=Int((centers[5]+4.5*scaleUnit)*pixelScale)
        let fRight=Int((centers[5]+13*scaleUnit)*pixelScale)
        let fTop=rep.pixelsHigh-Int((sandyY+21*scaleUnit)*rowScale)
        let fBottom=rep.pixelsHigh-Int((sandyY+11*scaleUnit)*rowScale)
        for y in fTop..<fBottom {
            for x in fLeft..<fRight {
                if let pixel=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),pixel.alphaComponent>0.83,
                   pixel.redComponent>0.82,pixel.blueComponent>0.45,pixel.greenComponent<0.64 { flower+=1 }
            }
        }
        guard flower>=3 else { finish("Sandy signature pink helmet flower missing") }
        let squidX=centers[1]+DockWinterView.squidRoofShift*scaleUnit
        let squidY=DockWinterView.squidRoofCenter(base:DockWinterLayout.base,scale:scaleUnit,time:0)
        // Check the turquoise halo outside the silhouette, not just bright face pixels.
        func squidHaloPixels(_ frame: NSBitmapImageRep) -> Int {
            let left=Int((squidX+17*scaleUnit)*pixelScale)
            let right=Int((squidX+25*scaleUnit)*pixelScale)
            let top=rep.pixelsHigh-Int((squidY+19*scaleUnit)*rowScale)
            let bottom=rep.pixelsHigh-Int((squidY+9*scaleUnit)*rowScale)
            guard left>=0, right<frame.pixelsWide, top>=0, bottom<frame.pixelsHigh else { return 0 }
            var count=0
            for y in top..<bottom {
                for x in left..<right {
                    if let c=frame.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),
                       c.alphaComponent>=0.11, c.alphaComponent<0.7,
                       c.greenComponent>c.redComponent+0.16, c.blueComponent>c.redComponent+0.12 { count+=1 }
                }
            }
            return count
        }
        let growth=DockWinterView.squidBubbles(at:0.45)
        let drifting=DockWinterView.squidBubbles(at:0.95)
        let bursting=DockWinterView.squidBubbles(at:0.79)
        guard growth.contains(where: { $0.x >= -18 && $0.radius>=2 }),
              drifting.contains(where:{ $0.x < -30 && $0.y>11 }),
              bursting.contains(where:{ $0.pop>0 }),
              squidY+36*scaleUnit<dockView.bounds.height,
              roofLight(squidX,squidY)>130, squidHaloPixels(rep)>15, squidHaloPixels(blink)>15
        else { finish("Squidward bubble launch, float, burst or rendered rooftop figure missing") }




        if let preview=ProcessInfo.processInfo.environment["NANOER_DOCK_TEST_PREVIEW"],
           let png=blink.representation(using:.png,properties:[:]) {
            try? png.write(to:URL(fileURLWithPath:preview+".lit.png"),options:.atomic)
        }

        // Every planned group must actually have a green fir in the image.
        let drawn=Set(planted.filter { tree in
            let center=Int(tree.x*pixelScale), radius=max(2,Int(7*tree.scale*pixelScale))
            let lower=max(0,rep.pixelsHigh-Int((DockWinterLayout.base+26*tree.scale+1)*rowScale))
            let upper=min(rep.pixelsHigh,rep.pixelsHigh-Int((DockWinterLayout.base+6*tree.scale+1)*rowScale))
            return lower<upper && (lower..<upper).contains { y in
                (max(0,center-radius)..<min(rep.pixelsWide,center+radius)).contains { x in
                    guard let color=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB) else { return false }
                    return color.alphaComponent>0.8 && color.greenComponent>color.redComponent+0.1 &&
                           color.greenComponent>color.blueComponent+0.035
                }
            }
        }.map { $0.family })
        guard drawn == Set(planted.map { $0.family }) else { finish("one or more fir tree groups were not painted") }
        for figures in [melt.filter({$0.x<22}),melt.filter({$0.x>seam.width-22})] {
            let dripsShown=figures.filter { thread in
                let cx=Int((thread.x+thread.tilt*0.62)*pixelScale)
                let cy=rep.pixelsHigh-Int((thread.seam-thread.drop*0.72)*rowScale)
                return (-1...1).contains { dy in
                    (-1...1).contains { dx in
                        let x=cx+dx,y=cy+dy
                        return rows.contains(y) && cols.contains(x) && (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.32
                    }
                }
            }.count
            guard dripsShown>=2 else { finish("one corner did not render thin melting tongues below the seam") }
        }
        for part in 1...39 {
            let x=dock.frame.width*CGFloat(part)/40
            let seamY=DockWinterLayout.seamHeight(at:x,width:dock.frame.width)
            let fall=DockWinterLayout.meltHemDepth(at:x,width:dock.frame.width)
            let px=Int(x*pixelScale),py=rep.pixelsHigh-Int((seamY-fall+1.5)*rowScale)
            guard cols.contains(px),rows.contains(py),(rep.colorAt(x:px,y:py)?.alphaComponent ?? 0)>0.28
            else { finish("melt hem did not render continuously through the entire Dock") }
        }
        // Above each sprite's snowbank, require a real colored building, not just white flakes.
        let fromY=max(0,rep.pixelsHigh-Int((DockWinterLayout.base+34)*rowScale))
        let toY=min(rep.pixelsHigh,rep.pixelsHigh-Int((DockWinterLayout.base+8)*rowScale))
        guard fromY<toY, centers.allSatisfy({ cx in
            let px=Int(cx*pixelScale), half=max(3,Int(10*pixelScale))
            return (fromY..<toY).contains { y in
                (max(0,px-half)..<min(rep.pixelsWide,px+half)).contains { x in
                    guard let c=rep.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),c.alphaComponent>0.9 else { return false }
                    return max(c.redComponent,c.greenComponent,c.blueComponent)-min(c.redComponent,c.greenComponent,c.blueComponent)>0.16
                }
            }
        }) else { finish("one or more Dock buildings did not render") }
        let ends=[1,rep.pixelsWide-2]
        guard ends.allSatisfy({ x in rows.contains(where:{ y in (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.45 }) })
        else { finish("snow does not meet both Dock edges") }
        if let preview=ProcessInfo.processInfo.environment["NANOER_DOCK_TEST_PREVIEW"] {
            dockView.protectWindows([],frame:dock.frame)
            for tick in 15...87 { dockView.advance(at:Double(tick)*0.055,density:150) }
            if let windy=dockView.bitmapImageRepForCachingDisplay(in:dockView.bounds) {
                dockView.cacheDisplay(in:dockView.bounds,to:windy)
                if let png=windy.representation(using:.png,properties:[:]) {
                    try? png.write(to:URL(fileURLWithPath:preview+".gust.png"),options:.atomic)
                }
            }
        }
        if let preview=ProcessInfo.processInfo.environment["NANOER_DOCK_TEST_PREVIEW"] {
            for n in 0...7 { dockView.advance(at:64.4+Double(n)*0.055,density:150) }
            if let reverse=dockView.bitmapImageRepForCachingDisplay(in:dockView.bounds) {
                dockView.cacheDisplay(in:dockView.bounds,to:reverse)
                if let png=reverse.representation(using:.png,properties:[:]) {
                    try? png.write(to:URL(fileURLWithPath:preview+".reverse.png"),options:.atomic)
                }
            }
        }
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
            view.linkedFlakes=nil
            guard let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds) else { return nil }
            view.cacheDisplay(in:view.bounds,to:rep)
            return rep
        }
        guard let a=bitmap(at:0), let b=bitmap(at:0.46), a.tiffRepresentation != b.tiffRepresentation,
              (0..<a.pixelsWide).contains(where: { x in
                  (0..<a.pixelsHigh).contains(where: { y in (a.colorAt(x:x,y:y)?.alphaComponent ?? 0) > 0.2 })
              }) else { finish("edge snow frames not rendered") }
        toggleSnow()
        guard !driver.isRunning, edges.isEmpty, status.button?.image != nil else { finish("pause did not clear edge") }
        toggleSnow()
        guard driver.isRunning, !edges.isEmpty else { finish("resume did not restore edge") }
        guard Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String == "蟹You發財💰",
              status.menu?.items.first?.title == appName,
              status.button?.toolTip == appName,
              Bundle.main.object(forInfoDictionaryKey:"CFBundleName") as? String == appName,
              Bundle.main.bundleIdentifier == ProjectRuntime.bundleID,
              NSApp.activationPolicy() == .accessory,
              let url=Bundle.main.url(forResource:"KrabsCash",withExtension:"icns"),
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
        snowView.protectWindows([],frame:field.frame)
        guard let screen=NSScreen.screens.first(where:{$0.frame==field.frame}),
              before.allSatisfy({$0.position.y>=snowView.bounds.maxY}),
              !snowView.snowRegionContains(CGPoint(x:field.frame.width/2,y:field.frame.height-10)),
              snowView.snowRegionContains(CGPoint(x:2,y:field.frame.height-snowView.hiddenTopInset-2)),
              abs(field.frame.maxY-screen.frame.maxY)<0.2 else {
            finish("full-screen flakes must enter from the physical top without covering the menu-bar body")
        }
        let band=CGRect(x:0,y:snowView.bounds.height-TopEdge.height,width:snowView.bounds.width,height:TopEdge.height)
        var sawTopFlakes=false
        for frame in 1...560 {
            snowView.advance(at:now+Double(frame)*0.04,density:density)
            if frame<=80 && !snowView.edgeFlakes(in:band).isEmpty {sawTopFlakes=true}
        }
        let distributed=snowView.snapshot()
        snowView.advance(at:now+561*0.04,density:density)
        snowView.protectWindows(protectedWindows,frame:field.frame)
        let after=snowView.snapshot()
        let down=zip(distributed,after).filter { $0.position.y > $1.position.y }.count
        let quarters=Set(distributed.map { min(3,max(0,Int($0.position.y/max(1,field.frame.height)*4))) })
        guard sawTopFlakes, distributed.count>=40, quarters.count==4, down>=distributed.count*9/10,
              distributed.contains(where:{$0.size>10}), distributed.contains(where:{$0.size<5})
        else { finish("snow does not cross the physical edge or fall downward in layers") }
        _ = applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
        guard let installedVersion,versionLabel?.stringValue.contains("v"+installedVersion)==true,
              let versionLabel,let root=panel?.contentView,versionReminder?.isHidden==false,
              smokeSeenVersion==installedVersion else { finish("first open lacks the accurate installed version and update reminder") }
        root.layoutSubtreeIfNeeded()
        guard root.bounds.contains(versionLabel.convert(versionLabel.bounds,to:root))
        else { finish("the small version label is outside the controls") }
        panel?.orderOut(nil)
        showControls()
        guard versionReminder?.isHidden==true,versionLabel.stringValue.contains("v"+installedVersion)
        else { finish("the installed version reminder repeated after reopening") }
        let initialLanguage=language
        let expected=["English","繁體中文","简体中文"]
        let localizedToggle=["Enable Snow","開啟飄雪","开启飘雪"]
        for n in ProjectLocale.allCases.indices {
            selectLanguage(at:n)
            guard snowButton?.title==localizedToggle[n],
                  languageMenu().submenu?.items.map(\.title)==expected,
                  languageMenu().submenu?.items[n].state == .on
            else { finish("language selector: missing localized panel or incorrect menu order") }
        }
        if let index=ProjectLocale.allCases.firstIndex(of:initialLanguage) { selectLanguage(at:index) }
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
        guard !snow, !driver.isRunning, edges.isEmpty, fields.isEmpty, dockStage==nil else { finish("panel toggle failed") }
        switcher.performClick(nil)
        guard snow, !edges.isEmpty, !fields.isEmpty else { finish("panel resume failed") }
        toggleVideoScene()
        guard let frostField=frostFields.first, let frostView=frostField.contentView as? SnowfallView, let frost=frostView.frost,
              let background=fields.first, let particleView=background.contentView as? SnowfallView,
              background.level.rawValue<Int(CGWindowLevelForKey(.normalWindow)),
              frostField.level.rawValue>Int(CGWindowLevelForKey(.normalWindow)),
              frostView.snapshot().isEmpty,particleView.frost==nil
        else { finish("window decoration not available") }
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
            guard (3...6).contains(frost.snowmen(on:id).count), frost.bankDepth(on:id)>=2.7 else { finish("new window lacked instant snow") }
            guard frost.wrapsCorners(on:id) else { finish("real app window corners are not wrapped") }
            let clock=ProcessInfo.processInfo.systemUptime-startTime
            refreshAirborneProtection(at:clock,force:true)
            let center=CGPoint(x:fixture.frame.midX-background.frame.minX,y:fixture.frame.midY-background.frame.minY)
            let records=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
            func index(_ w: NSWindow) -> Int? {
                records.firstIndex { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == w.windowNumber }
            }
            guard let bg=index(background),let app=index(fixture),let fg=index(frostField),fg<app,app<bg,
                  !particleView.snowRegionContains(center) else {
                finish("real window is not in front of particles, or its interior is not protected: background=\(String(describing:index(background))), app=\(String(describing:index(fixture))), foreground=\(String(describing:index(frostField)))")
            }

            let previousXs=frost.snowmen(on:id).map(\.x)
            let previousStyles=frost.figureStyles(on:id)
            guard Set(previousStyles.map(\.height)).count>1
            else { finish("window snowmen have no size variety") }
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
                if let updated=frost.tracked(id), updated.minX>ledge.minX+20 {
                    let moved=frost.snowmen(on:id)
                    let drift=updated.minX-ledge.minX
                    // WindowServer may round the frame differently after moving it
                    // (e.g. 382 to 380 points). Small reflow is not a layout reset.
                    let tolerance=max(1.2,abs(updated.width-ledge.width)+1)
                    guard moved.count==previousXs.count,
                          zip(moved,previousXs).allSatisfy({abs($0.x-$1-drift)<tolerance}),
                          frost.figureStyles(on:id).map(\.tint)==previousStyles.map(\.tint)
                    else { finish("window movement reset or misplaced its snowman group: original=\(ledge) current=\(updated) previous=\(previousXs) moved=\(moved.map(\.x))") }
                    fixture.orderOut(nil); self.panel?.orderOut(nil)
                    self.toggleVideoScene()
                    guard self.frostFields.isEmpty, !self.fields.isEmpty else {
                        finish("exiting scene did not clear only window effects")
                    }
                    finish()
                }
                if n<6 { DispatchQueue.main.asyncAfter(deadline:.now()+0.19) { verifyMoved(n+1) }; return }
                finish("snowman did not track the moved window: original=\(ledge), moved=\(String(describing:frost.tracked(id))), previousX=\(previousXs), currentX=\(frost.snowmen(on:id)), fixture=\(fixture.frame)")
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
    private func reconcileScene() {
        let running = snow && !pausedForSession
        if !running {
            driver.setRunning(false)
            lastPointer = nil
            layoutCadence.reset()
            removeEdges()
            removeFields()
            removeDockStage()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime - startTime
        _ = layoutCadence.take(at: now, force: true)
        updateLayout()
        if !dockWinter || dockCadence.take(at: now) { updateDockStage() }
        driver.setRunning(true) { [weak self] in self?.tick() }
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
        reconcileScene()
        let m=NSMenu()
        let title=NSMenuItem(title:appName,action:nil,keyEquivalent:"")
        m.addItem(title);m.addItem(.separator())
        m.addItem(item(tr("Open Controls","開啟控制面板","打开控制面板"),#selector(showControls)))
        let lighting=[tr("Off","關閉","关闭"),tr("Color","彩色閃燈","彩色闪灯"),tr("Warm White","暖白閃燈","暖白闪灯")]
        m.addItem(item(tr("Window Lights","窗沿燈","窗沿灯")+": "+lighting[lightsMode],#selector(toggleLights)))
        m.addItem(item(tr("Send Window Plow","派出窗沿推雪車","派出窗沿推雪车"),#selector(triggerWindowPlow)))
        m.addItem(item(tr("Snow Tools","清雪工具","扫雪工具")+": "+tools[sweepTool],#selector(cycleTool)))
        m.addItem(item(tr("Window Ledge Snow and Snowmen","窗沿積雪與雪人","窗沿积雪与雪人"),#selector(toggleVideoScene),state:videoScene))
        m.addItem(item(tr("Dock Winter Scene","Dock 冬景：雪屋、推雪車、雪橇","Dock 冬景：雪屋、推雪车、雪橇"),#selector(toggleDockWinter),state:dockWinter))
        m.addItem(item(tr("Enable Snow","開啟飄雪","开启飘雪"),#selector(toggleSnow),state:snow))
        m.addItem(item(tr("Desktop Snow","全螢幕飄雪","全屏飘雪"),#selector(toggleScope),state:immersive))
        m.addItem(item(tr("Snow Amount","雪量","雪量")+": "+densities[density == 75 ? 0 : density == 150 ? 1 : 2],#selector(changeDensity)))
        m.addItem(.separator())
        m.addItem(item(tr("Open Advent Calendar","開啟聖誕日曆","打开圣诞日历"),#selector(openCalendar)))
        m.addItem(item(tr("Play “Winter Lullaby”","播放原創《冬夜小調》","播放原创《冬夜小调》"),#selector(toggleMusic),state:player?.isPlaying == true))
        m.addItem(.separator())
        m.addItem(languageMenu())
        m.addItem(item(tr("Quit","結束","退出"),#selector(quit)))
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
        } catch {message(tr("Could Not Open Audio","無法開啟音訊","音频未能打开"),tr("Check that the app’s bundled resources are intact.","請檢查應用程式資源是否完整。","检查应用资源是否完整。"))}
    }
    @objc private func quit(){NSApp.terminate(nil)}
    private func message(_ title:String,_ body:String) {
        NSApp.activate(ignoringOtherApps:true)
        let a=NSAlert();a.messageText=title;a.informativeText=body;a.runModal()
    }
    @objc private func openCalendar() {
        NSApp.activate(ignoringOtherApps:true)
        let today=Season.today()
        let result=NSTextField(wrappingLabelWithString:today.unlockedDoor==0 ? tr("Doors start opening on December 1.","每年 12 月 1 日開始開門。","每年 12 月 1 日开始开门。") : tr("The first \(today.unlockedDoor) doors are unlocked.","已解鎖前 \(today.unlockedDoor) 扇門。","已经解锁前 \(today.unlockedDoor) 扇门。"))
        result.preferredMaxLayoutWidth=330
        result.lineBreakMode = .byWordWrapping
        let cal=NSStackView();cal.orientation = .vertical;cal.spacing=6;cal.alignment = .leading
        let handler=DoorController(label:result,season:today,language:language)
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
        alert.messageText=tr("Christmas Countdown · ","聖誕倒數 · ","圣诞倒数 · ")+(today.days==0 ? tr("Merry Christmas!","聖誕快樂","圣诞快乐") : tr("\(today.days) days until Christmas","距聖誕節 \(today.days) 天","距圣诞节 \(today.days) 天"))
        alert.informativeText=tr("A door opens each day in December. Revisit any door you’ve unlocked.","12 月每天解鎖一扇門。已解鎖的門可以重看。","12 月每天解锁一扇门。已解锁的门可以回看。")
        alert.accessoryView=cal;cal.layoutSubtreeIfNeeded();cal.frame.size=cal.fittingSize
        alert.addButton(withTitle:tr("Close","關閉","关闭"))
        withExtendedLifetime(handler) { _ = alert.runModal() }
    }
}
final class DoorController:NSObject {
    let label:NSTextField
    let season:Season
    let language: ProjectLocale
    init(label:NSTextField, season:Season, language:ProjectLocale){self.label=label;self.season=season;self.language=language}
    @objc func tap(_ button:NSButton) {
        guard button.tag >= 1, button.tag <= season.unlockedDoor else {return}
        let messages=[
            language.text("Leave a warm light on for yourself tonight.","雪落窗沿，替自己留一盞暖燈。","雪落在窗沿，给自己留一盏暖灯。"),
            language.text("Pause and watch three snowflakes fall.","停一停，數三片飄落的雪。","停一停，数三片飘落的雪。"),
            language.text("Cold outside, warm inside.","窗外寒冷，屋裡的燈很暖。","窗外很冷，屋里的灯光很暖。"),
            language.text("Write a kind note for tomorrow’s you.","替明天的自己留一句溫暖的話。","给明天的自己留一句温暖的话。"),
            language.text("Keep a small idea like a gift.","把一個靈感當作禮物珍藏。","把一个灵感当作礼物珍藏。")
        ]
        let d=button.tag, key="opened.\(season.year).\(d)"
        defaults.set(true,forKey:key)
        label.stringValue=d == 25 ? language.text("25 · Merry Christmas!","25 · 聖誕快樂，願你等到自己的雪。","25 · 圣诞快乐，愿你等到自己的雪。") : "\(d) · "+messages[(d-1)%messages.count]
        button.title="✓ \(d)"
    }
}

let isSmokeTest = CommandLine.arguments.contains("--desktop-smoke-test")
let projectSession: ProjectSession?
if isSmokeTest {
    projectSession = nil
} else {
    switch ProjectSession.claim() {
    case .acquired(let session): projectSession = session
    case .running: exit(0)
    case .unavailable(let reason):
        fputs("Unable to start the project session (errno \(reason)).\n", stderr)
        exit(1)
    }
}
let app = NSApplication.shared
let appController = AppDelegate()
app.delegate = appController
app.setActivationPolicy(isSmokeTest ? .accessory : .regular)
withExtendedLifetime(projectSession) { app.run() }
