import SwiftUI
import UIKit

// The iPad companion renders entirely inside its own app.
@main struct WinterPad: App {
    var body: some Scene { WindowGroup { WinterPadView() } }
}

struct WinterPadView: View {
    @AppStorage("projectLanguage") private var selected = ProjectLocale.preferred(Locale.preferredLanguages).rawValue
    @AppStorage("projectFontFamily") private var family = ""
    @AppStorage("snow") private var snow = true
    @State private var fontPicker = false
    @State private var query = ""
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var language: ProjectLocale { ProjectLocale(rawValue:selected) ?? .english }
    private func tr(_ en: String, _ hant: String, _ hans: String) -> String { language.text(en,hant,hans) }
    private var uiFont: Font {
        if let first=UIFont.fontNames(forFamilyName:family).first { return .custom(first,size:16,relativeTo:.body) }
        return .body
    }
    private var background: UIImage? {
        Bundle.main.url(forResource:"Cabin",withExtension:"jpg").flatMap { UIImage(contentsOfFile:$0.path) }
    }
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(red:0.036,green:0.10,blue:0.19).ignoresSafeArea()
                if let background {
                    Image(uiImage:background).resizable().scaledToFill().frame(width:proxy.size.width,height:proxy.size.height).clipped()
                        .accessibilityHidden(true)
                }
                if snow {
                    TimelineView(.animation(minimumInterval:1.0/30,paused:phase != .active || reduceMotion)) { tick in
                        Canvas { g, size in
                            let time=tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:240)
                            for i in 0..<136 {
                                let speed=Double(13+(i*17)%57)
                                let radius=Double(7+(i*11)%20)/10
                                let x0=Double((i*71)%137)/137*size.width
                                let x=x0+12*sin(time*0.64+Double(i)*2.3)
                                let y=(Double((i*89)%139)/139*size.height+time*speed).truncatingRemainder(dividingBy:size.height+16)-8
                                g.fill(Path(ellipseIn:CGRect(x:x-radius,y:y-radius,width:radius*2,height:radius*2)),
                                       with:.color(.white.opacity(0.33+Double(i%5)*0.12)))
                            }
                        }
                        .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                VStack(alignment:.leading,spacing:12) {
                    Text("蟹You發財💰").font(.largeTitle.bold())
                    Text(tr("iPad winter scene","iPad 冬景","iPad 冬景")).font(.title3)
                    Text(tr("Snow stays inside this app.","雪景只在此應用程式內顯示。","雪景只在本应用内显示。"))
                        .foregroundStyle(.secondary)
                    Spacer(minLength:20)
                    HStack(spacing:16) {
                        Toggle(tr("Snow","飄雪","飘雪"),isOn:$snow).fixedSize()
                        Spacer()
                        Button { fontPicker=true } label: {
                            Label(tr("Font","字體","字体"),systemImage:"textformat")
                        }
                        Menu {
                            ForEach(ProjectLocale.allCases,id:\.rawValue) { entry in
                                Button { selected=entry.rawValue } label: {
                                    if selected==entry.rawValue { Label(entry.nativeName,systemImage:"checkmark") }
                                    else { Text(entry.nativeName) }
                                }
                            }
                        } label: {
                            Label(tr("Language","語言","语言"),systemImage:"globe")
                        }
                    }
                    .padding(15)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
                }
                .padding(24)
                .font(uiFont)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented:$fontPicker) {
            NavigationStack {
                List {
                    Button(tr("System Font","系統字體","系统字体")) { family="";fontPicker=false }
                    ForEach(UIFont.familyNames.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                        .filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) },id:\.self) { candidate in
                        Button { family=candidate;fontPicker=false } label: {
                            if family==candidate { Label(candidate,systemImage:"checkmark") }
                            else { Text(candidate) }
                        }
                    }
                }
                .searchable(text:$query)
                .navigationTitle(tr("Choose Font","選擇字體","选择字体"))
                .toolbar { Button(tr("Done","完成","完成")) { fontPicker=false } }
            }
        }
    }
}
