/// What git says about a working tree.
struct GitStatus: Codable, Equatable {
    enum Head: Codable, Equatable {
        case branch(String)
        case detached(commit: String)
    }

    /// The files that are not committed. A new folder counts as one, with everything in it.
    struct Changes: Codable, Equatable {
        /// Those that are going to be in the next commit, and those with something that is not. A file can be both.
        var staged = 0
        var unstaged = 0
        /// Those that are new and those that are gone, staged or not.
        var added = 0
        var deleted = 0
        /// Those that were changed on two sides, and that somebody has to decide about.
        var conflicts = 0

        var isEmpty: Bool { self == Changes() }
    }

    var head: Head
    /// The full name of the commit there. Nil when there is none yet, or as long as git has not said.
    var commit: String?
    /// Nil as long as git has not said.
    var changes: Changes?
    /// The lines in all these files, but not in those that git does not know yet. Nil as long as git has not said.
    var lines: LineCount?
    /// How many commits only this side has, and how many only the branch on the server, as far as git has fetched them.
    /// Nil when there is no such branch.
    var ahead: Int?
    var behind: Int?

    /// The last commit that is on the server, too, when it is the one here.
    var pushedCommit: String? { ahead == 0 ? commit : nil }
}

extension GitStatus {
    /// From what `git status --porcelain=v2 --branch` prints. Nil when that does not say where HEAD is.
    init?(porcelain output: [UInt8]) {
        var commit: String?
        var head: Head?
        var changes = Changes()
        var (ahead, behind): (Int?, Int?)

        for line in output.split(separator: UInt8(ascii: "\n")) {
            guard line.first == UInt8(ascii: "#") else {
                changes.count(line)
                continue
            }
            let words = String(decoding: line, as: UTF8.self).split(separator: " ")
            guard words.count > 2 else { continue }
            switch words[1] {
            // It says "(initial)" before the first one.
            case "branch.oid": commit = words[2].first == "(" ? nil : String(words[2])
            case "branch.head":
                head =
                    words[2] == "(detached)"
                    ? .detached(commit: String(commit?.prefix(7) ?? "")) : String(words[2]).displayable.map(Head.branch)
            // Such as "+2 -0".
            case "branch.ab": (ahead, behind) = (Int(words[2].dropFirst()), words.last.flatMap { Int($0.dropFirst()) })
            default: break
            }
        }

        guard let head else { return nil }
        self.init(head: head, commit: commit, changes: changes, ahead: ahead, behind: behind)
    }
}

extension GitStatus.Changes {
    /// Takes one line about a file. It begins with the kind of the line and, for files that git knows, two letters:
    /// what is going to be committed, and what is not. A dot stands for nothing.
    fileprivate mutating func count(_ line: ArraySlice<UInt8>) {
        switch line.first {
        case UInt8(ascii: "?"):
            unstaged += 1
            added += 1
        case UInt8(ascii: "u"): conflicts += 1
        case UInt8(ascii: "1"), UInt8(ascii: "2"):
            let letters = line.dropFirst(2).prefix(2)
            if letters.first != UInt8(ascii: ".") { staged += 1 }
            if letters.last != UInt8(ascii: ".") { unstaged += 1 }
            // A copy of another file is new, too.
            if letters.contains(where: "AC".utf8.contains) {
                added += 1
            } else if letters.contains(UInt8(ascii: "D")) {
                deleted += 1
            }
        default: break
        }
    }
}
