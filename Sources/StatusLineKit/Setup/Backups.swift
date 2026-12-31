import Foundation

/// Where files of the user are kept as they were before this program has changed them.
struct Backups {
    let folder: URL
    var now: Date

    /// Such as 20261229T221500-settings.json. None ever takes the place of another one.
    func place(for file: URL) -> URL {
        let style = Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted, timeZone: .current)
        let time = now.formatted(style.year().month().day().time(includingFractionalSeconds: false))
        let name = file.lastPathComponent.split(separator: ".").joined(separator: ".")
        var backup = folder.appending(path: "\(time)-\(name)")
        var number = 1
        while FileManager.default.fileExists(atPath: backup.path) {
            number += 1
            backup = folder.appending(path: "\(time)-\(number)-\(name)")
        }
        return backup
    }
}
