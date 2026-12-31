import Foundation
import Testing

@testable import StatusLineKit

struct CacheTests {
    private let temporary: TemporaryFolder
    private let cache: Cache
    /// In the past, so that a file written during a test is never old.
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        temporary = try TemporaryFolder()
        cache = Cache(folder: temporary.url.appending(path: "cache"))
    }

    private func files() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: cache.folder.path))
    }

    @Test func aValueComesBackUnderItsOwnKey() {
        #expect(cache.store(7, for: "a"))
        #expect(cache.store(["b"], for: "b"))

        #expect(cache.value(for: "a") == 7)
        #expect(cache.value(for: "b") == ["b"])
        #expect(cache.value(for: "c") == Int?.none)
    }

    @Test("A damaged file, or one of another version, counts as none and is replaced")
    func damage() throws {
        cache.store("old", for: "a")
        #expect(cache.value(for: "a") == Int?.none)
        let file = try #require(try files().first)
        try Data("{".utf8).write(to: cache.folder.appending(path: file))

        #expect(cache.value(for: "a") == String?.none)
        #expect(cache.store("new", for: "a"))
        #expect(cache.value(for: "a") == "new")
    }

    /// Writes files that have changed so many days ago for the last time, named after that.
    private func store(daysAgo ages: [Int]) throws {
        let cache = Cache(folder: cache.folder, lifetime: 99)
        for age in ages {
            let known = (try? files()) ?? []
            #expect(cache.store(age, for: "\(age)"))
            try setAge(days: age, of: try files().subtracting(known))
        }
    }

    private func kept(_ cache: Cache, of ages: [Int]) -> [Int] {
        ages.filter { cache.value(for: "\($0)") == $0 }
    }

    @Test("A new key removes the files since whose last change something else has changed on more than one day")
    func oldFiles() throws {
        let ages = [2, 3, 5, 9]
        try store(daysAgo: ages)
        #expect(kept(cache, of: ages) == ages)
        // Another value for a key that is there is no reason to look for them.
        cache.store(2, for: "2")
        #expect(kept(cache, of: ages) == ages)
        cache.store("new", for: "a")
        #expect(kept(cache, of: ages) == [2, 3])
    }

    @Test("A cache keeps its files for as many days as it is told, and only those count on which something has changed")
    func lifetime() throws {
        let cache = Cache(folder: cache.folder, lifetime: 3)
        let ages = [1, 2, 40, 41, 90]
        try store(daysAgo: ages)
        cache.store("new", for: "a")
        #expect(kept(cache, of: ages) == [1, 2, 40, 41])
        cache.store("newer", for: "b")
        #expect(kept(cache, of: ages) == [1, 2, 40])
    }

    @Test("A date that is wrong for a moment, or several of them, makes no file too old")
    func wrongDate() throws {
        let cache = Cache(folder: cache.folder, lifetime: 10)
        let ages = [1, 2, 3, 4, 5]
        try store(daysAgo: ages)
        for wrong in [-70, -400, 5000] {
            try store(daysAgo: [wrong])
            cache.store("new", for: "a \(wrong)")
        }
        #expect(kept(cache, of: ages) == ages)
    }

    @Test("Days that are still to come take the place of none, and nothing goes when there are no others")
    func daysToCome() throws {
        let toCome = [-50_000, -50_001]
        try store(daysAgo: toCome)
        cache.store("new", for: "a")
        #expect(kept(cache, of: toCome) == toCome)
        try store(daysAgo: [2, 3])
        cache.store("new", for: "b")
        #expect(kept(cache, of: toCome + [2, 3]) == toCome + [2])
    }

    @Test("A folder for a key belongs to it alone, and goes when nobody has changed anything in it for too long")
    func folders() throws {
        let folder = cache.folder(for: "a")
        #expect(folder != cache.folder(for: "b"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("1".utf8).write(to: folder.appending(path: "file"))
        try setAge(days: 3, of: [folder.lastPathComponent])
        try store(daysAgo: [2])
        #expect(FileManager.default.fileExists(atPath: folder.path))
        try store(daysAgo: [1])
        cache.store(1, for: "a")
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(cache.value(for: "a") == 1)
    }

    private func setAge(days: Int, of files: Set<String>) throws {
        for file in files {
            try FileManager.default.setAttributes(
                [.modificationDate: start - Double(days) * Cache.day],
                ofItemAtPath: cache.folder.appending(path: file).path)
        }
    }

    @Test func aFolderThatCannotBeWrittenToSaysSo() {
        let cache = Cache(folder: URL(filePath: "/dev/null/cache"))
        #expect(!cache.store(1, for: "a"))
        #expect(cache.value(for: "a") == Int?.none)
    }
}
