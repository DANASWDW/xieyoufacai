import Foundation
@main struct SeasonSpec {
    static func main() {
        let utc=TimeZone(secondsFromGMT:0)!
        var cal=Calendar(identifier:.gregorian);cal.timeZone=utc
        func date(_ y:Int,_ m:Int,_ d:Int)->Date {cal.date(from:DateComponents(year:y,month:m,day:d))!}
        assert(Season.today(date(2026,11,30),zone:utc).unlockedDoor==0)
        assert(Season.today(date(2026,12,1),zone:utc).unlockedDoor==1)
        assert(Season.today(date(2026,12,25),zone:utc).days==0)
        assert(Season.today(date(2026,12,25),zone:utc).unlockedDoor==25)
        assert(Season.today(date(2027,12,26),zone:utc).days==365)
        print("5 native season checks passed")
    }
}
