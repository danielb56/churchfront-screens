import Foundation

/// A list that is slow to ask for (the system's cameras take a round trip to its camera service), kept between
/// asks so a view that redraws many times a second reads it for nothing. The first read asks and waits. Every
/// read after that returns what is kept at once; when that is older than `every` seconds, or has been marked
/// out of date, it is asked for again off the main thread, and the read after that has the new answer.
final class KeptList<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [T]?
    private var askedAt = Date.distantPast
    private var asking = false
    /// A change came while the list was being asked for, so that answer may already be out of date.
    private var changedMeanwhile = false
    private var count = 0
    private let every: TimeInterval
    private let ask: () -> [T]
    /// Runs the asking somewhere other than the caller's thread. Tests run it where they can see it.
    private let later: (@escaping () -> Void) -> Void

    init(every: TimeInterval, later: ((@escaping () -> Void) -> Void)? = nil, ask: @escaping () -> [T]) {
        self.every = every
        self.ask = ask
        if let later {
            self.later = later
        } else {
            self.later = { work in DispatchQueue.global(qos: .utility).async(execute: work) }
        }
    }

    /// How many times the list has been asked for, for tests.
    var asks: Int {
        lock.lock(); defer { lock.unlock() }
        return count
    }

    /// The list. Only the very first read waits for it.
    func get(now: Date = Date()) -> [T] {
        lock.lock()
        let current = kept
        let old = now.timeIntervalSince(askedAt) > every
        let stale = current != nil && old && !asking
        if stale { asking = true }
        lock.unlock()
        guard let have = current else {
            let found = ask()
            keep(found, at: now)
            return found
        }
        if stale {
            later { [self] in keep(ask(), at: Date()) }
        }
        return have
    }

    /// Marks what is kept as out of date: the next read asks again, off the caller's thread, and still returns
    /// at once.
    func expire() {
        lock.lock()
        askedAt = .distantPast
        lock.unlock()
    }

    /// Asks again now, off the caller's thread, so the next read is up to date without anyone waiting (a
    /// camera was plugged in or pulled out).
    func refresh() {
        lock.lock()
        let go = !asking
        if go { asking = true } else { changedMeanwhile = true }
        lock.unlock()
        if go {
            later { [self] in keep(ask(), at: Date()) }
        }
    }

    private func keep(_ found: [T], at when: Date) {
        lock.lock()
        kept = found
        askedAt = changedMeanwhile ? .distantPast : when
        changedMeanwhile = false
        asking = false
        count += 1
        lock.unlock()
    }
}
