import Foundation

extension FileHandle {
    /// For reading a file that somebody else has named. Nil when there is none, and also for something else than a
    /// file: whoever opens a pipe, for example, waits until somebody writes into it.
    convenience init?(readingFile path: String) {
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG else {
            Darwin.close(descriptor)
            return nil
        }
        self.init(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}

extension Data {
    /// All of such a file, which can be nothing.
    init?(ofFile file: URL) {
        guard let file = FileHandle(readingFile: file.path) else { return nil }
        do { self = try file.readToEnd() ?? Data() } catch { return nil }
    }
}

extension String {
    /// The text of such a file.
    init?(ofFile file: URL) {
        guard let data = Data(ofFile: file) else { return nil }
        self.init(decoding: data, as: UTF8.self)
    }
}
