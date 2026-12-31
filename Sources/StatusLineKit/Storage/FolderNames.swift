import Darwin

enum FolderNames {
    /// Goes through the names of the files in a folder until one of them is enough, and says whether one was. The names
    /// come one by one, which is many times faster than asking for all of them in a folder with thousands of files.
    @discardableResult
    static func contain(in folder: String, _ isEnough: (String) -> Bool) -> Bool {
        guard let files = opendir(folder) else { return false }
        defer { closedir(files) }
        while let file = readdir(files) {
            let length = Int(file.pointee.d_namlen)
            let name = withUnsafeBytes(of: &file.pointee.d_name) { String(decoding: $0.prefix(length), as: UTF8.self) }
            if isEnough(name) { return true }
        }
        return false
    }
}
