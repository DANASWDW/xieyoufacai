import Foundation
import CoreGraphics
import Darwin

@main enum ProjectRuntimeSpec {
    static func main() throws {
        var cadence = SceneCadence(interval: 0.5)
        precondition(cadence.take(at: 0))
        precondition(!cadence.take(at: 0.499))
        precondition(cadence.take(at: 0.5))
        precondition(!cadence.take(at: .infinity))
        precondition(cadence.take(at: 10))
        precondition(!cadence.take(at: 10.1))
        precondition(cadence.take(at: 10.1, force: true))
        cadence.reset()
        precondition(cadence.take(at: 0))

        var dock = DockFrameTracker()
        let normal = CGRect(x: 10, y: 2, width: 500, height: 180)
        let expanded = CGRect(x: 3, y: 6, width: 518, height: 180)
        precondition(dock.accept(nil) == nil)
        precondition(dock.accept(normal) == normal)
        precondition(dock.accept(expanded) == normal)
        precondition(dock.accept(nil) == normal)
        precondition(dock.accept(expanded) == normal)
        precondition(dock.accept(normal.offsetBy(dx: 1, dy: 1)) == normal)
        precondition(dock.accept(expanded) == normal)
        precondition(dock.accept(expanded) == expanded)
        dock.reset()
        precondition(dock.accept(nil) == nil)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        func verifyExclusive() {
            guard case .acquired(let session) = ProjectSession.claim(in: directory) else { fatalError("First launch blocked") }
            withExtendedLifetime(session) {
                guard case .running = ProjectSession.claim(in: directory) else { fatalError("Duplicate launch allowed") }
            }
        }
        verifyExclusive()
        verifyExclusive() // Exiting releases lock without removing the file.
        let driver = SceneDriver()
        var original = 0, duplicate = 0
        driver.setRunning(true) { original += 1 }
        driver.setRunning(true) { duplicate += 1 }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(driver.isRunning && original > 0 && duplicate == 0)
        driver.setRunning(false)
        let stopped = original
        RunLoop.main.run(until: Date().addingTimeInterval(0.09))
        precondition(!driver.isRunning && stopped == original)
        print("Project runtime: cadence, Dock settling, exclusive session, frame loop passed.")
    }
}
