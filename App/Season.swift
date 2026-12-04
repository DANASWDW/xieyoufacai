import Foundation

struct Season {
    let year: Int
    let days: Int
    let unlockedDoor: Int
    var label: String { days == 0 ? "圣诞快乐" : "距圣诞节 \(days) 天" }
    static func today(_ date: Date = Date(), zone: TimeZone = .current) -> Season {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        let today = cal.startOfDay(for: date)
        let year = cal.component(.year, from: today)
        let month = cal.component(.month, from: today)
        let day = cal.component(.day, from: today)
        let base = cal.date(from: DateComponents(year:year,month:12,day:25)) ?? today
        let christmas = today > base ? (cal.date(byAdding:.year,value:1,to:base) ?? base) : base
        return Season(year:year, days:max(0,cal.dateComponents([.day],from:today,to:christmas).day ?? 0),
                      unlockedDoor:month == 12 ? min(25,day) : 0)
    }
}
