import Foundation
import CoreGraphics
import Darwin

// Runtime for 蟹You發財💰. Nothing here needs another app, login, or network.
enum ProjectRuntime {
    static let displayName = "蟹You發財💰"
    // Intentional compatibility anchor for existing preferences and macOS.
    static let bundleID = "org.annan.winterdesk"
    static let lockName = "org.annan.xieyoufacai.session.lock"
    static let frameInterval: TimeInterval = 1.0 / 30.0
}

final class ProjectSession {
    enum Attempt {
        case acquired(ProjectSession), running, unavailable(Int32)
    }
    private let descriptor: Int32

    private init(descriptor: Int32) { self.descriptor = descriptor }
    deinit { close(descriptor) } // Kernel also releases the lock on crash/exit.

    static func claim(in directory: URL = FileManager.default.temporaryDirectory) -> Attempt {
        let path = directory.appendingPathComponent(ProjectRuntime.lockName).path
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { return .unavailable(errno) }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return .acquired(ProjectSession(descriptor: fd)) }
        let reason = errno
        close(fd)
        return reason == EWOULDBLOCK ? .running : .unavailable(reason)
    }
}

struct SceneCadence {
    let interval: TimeInterval
    private var next = -Double.infinity

    init(interval: TimeInterval) { self.interval = interval }
    mutating func reset() { next = -Double.infinity }
    mutating func take(at time: TimeInterval, force: Bool = false) -> Bool {
        guard time.isFinite, force || time >= next else { return false }
        next = time + interval
        return true
    }
}

final class SceneDriver {
    private var timer: Timer?
    var isRunning: Bool { timer?.isValid == true }

    func setRunning(_ enabled: Bool, frame: @escaping () -> Void = {}) {
        if !enabled {
            timer?.invalidate()
            timer = nil
        } else if !isRunning {
            let t = Timer(timeInterval: ProjectRuntime.frameInterval, repeats: true) { _ in frame() }
            t.tolerance = 0.004
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    deinit { timer?.invalidate() }
}

// The Dock briefly expands when hovered or when an application launches.
// Don't move the scene for a single transient or failed geometry sample.
struct DockFrameTracker {
    private var current: CGRect?
    private var candidate: CGRect?

    mutating func reset() {
        current = nil
        candidate = nil
    }

    mutating func accept(_ sample: CGRect?) -> CGRect? {
        guard let sample else { candidate = nil; return current }
        guard let current else { current = sample; return sample }
        func near(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX-b.minX) <= 1 && abs(a.maxX-b.maxX) <= 1 && abs(a.minY-b.minY) <= 1 &&
            abs(a.height-b.height) <= 1
        }
        if near(sample, current) { candidate = nil; return current }
        if let candidate, near(candidate, sample) {
            self.current = sample
            self.candidate = nil
            return sample
        }
        candidate = sample
        return current
    }
}
