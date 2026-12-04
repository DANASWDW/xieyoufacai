import AppKit
import AVFoundation

let defaults = UserDefaults.standard
let artNames = ["Cabin", "Aurora", "Twilight"]
let artLabels = ["蓝夜木屋", "极光森林", "暮色灯火"]
// Draw only into the image owned by NSStatusBarButton. There is no
// desktop overlay, window tracking, or screen-capture permission.
private enum MenuBarSnow {
    static let size = NSSize(width: 19, height: 17)
    static func icon(at seconds: Double, count: Int) -> NSImage {
        let image = NSImage(size:size, flipped:false) { rect in
            NSBezierPath(rect:rect).addClip()
            for i in 0..<count {
                let seed = Double(i)
                let speed = 5.2 + Double(i % 4) * 1.85
                let travel = (seconds*speed + Double((i*71) % 191)*0.11).truncatingRemainder(dividingBy:20)
                let x = 2.3 + Double((i*47)%139)*0.102 + 0.9*sin(seconds*1.2+seed*1.7)
                let y = 18.1-travel
                let radius = i%4 == 0 ? 1.10 : (i%3 == 0 ? 0.82 : 0.60)
                let fade = max(0, min(1, min(y/2, (17-y)/2)))
                guard fade > 0 else { continue }
                NSColor.black.withAlphaComponent(0.87*fade).setFill()
                NSBezierPath(ovalIn:CGRect(x:x-radius,y:y-radius,width:radius*2,height:radius*2)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem!
    private var timer: Timer?
    private var snow = true
    private var density = 10
    private var player: AVAudioPlayer?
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
        apply()
        if smoke { runMenuBarSmokeTest() }
    }

    func applicationWillTerminate(_ n: Notification) { timer?.invalidate() }

    private func drawSnow(at seconds: Double) {
        status.button?.image = MenuBarSnow.icon(at:seconds,count:density)
    }

    @objc private func tick(_ t: Timer) {
        guard snow, status.isVisible, status.button?.window?.isVisible == true else { return }
        drawSnow(at:ProcessInfo.processInfo.systemUptime-startTime)
    }

    private func runMenuBarSmokeTest() {
        func finish(_ error: String? = nil) -> Never {
            if let error { FileHandle.standardError.write(Data(("Menu bar test failed: " + error + "\n").utf8)) }
            else { print("Menu bar test passed: native status item, changing snow frames, square slot, start/stop, no overlay window, bundled art and audio.") }
            fflush(stdout)
            exit(error == nil ? 0 : 1)
        }
        guard let button=status.button, let statusWindow=button.window, statusWindow.isVisible,
              status.length == NSStatusItem.squareLength,
              (status.menu?.numberOfItems ?? 0) >= 8 else { finish("native menu item unavailable") }
        guard !NSApp.windows.contains(where:{ $0 !== statusWindow && $0.isVisible }) else { finish("unexpected app window") }
        drawSnow(at:0)
        guard let first=button.image?.tiffRepresentation, button.image?.isTemplate == true,
              button.image?.size == MenuBarSnow.size,
              let pixels = NSBitmapImageRep(data:first),
              (0..<pixels.pixelsWide).contains(where: { x in
                  (0..<pixels.pixelsHigh).contains(where: { y in (pixels.colorAt(x:x,y:y)?.alphaComponent ?? 0) > 0.2 })
              }) else { finish("missing snow pixels") }
        drawSnow(at:0.63)
        guard let second=button.image?.tiffRepresentation, first != second, timer?.isValid == true else { finish("no animation") }
        toggleSnow()
        guard timer == nil, button.image != nil, status.length == NSStatusItem.squareLength else { finish("pause did not retain menu item") }
        toggleSnow()
        guard timer?.isValid == true else { finish("failed to resume") }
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
            drawSnow(at:ProcessInfo.processInfo.systemUptime-startTime)
            if timer == nil {
                let t=Timer(timeInterval:1.0/16.0,target:self,selector:#selector(tick(_:)),userInfo:nil,repeats:true)
                t.tolerance=0.012
                RunLoop.main.add(t,forMode:.common)
                timer=t
            }
        } else {
            timer?.invalidate()
            timer=nil
            status.button?.image=NSImage(systemSymbolName:"snowflake",accessibilityDescription:"Annan 雪夜桌面")
        }
        let m=NSMenu()
        let title=NSMenuItem(title:"Annan 雪夜桌面",action:nil,keyEquivalent:"")
        m.addItem(title);m.addItem(.separator())
        m.addItem(item("菜单栏飘雪",#selector(toggleSnow),state:snow))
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
app.setActivationPolicy(.accessory)
app.run()
