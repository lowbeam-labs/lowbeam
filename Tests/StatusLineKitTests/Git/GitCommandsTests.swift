import Foundation
import Testing

@testable import StatusLineKit

struct GitCommandsTests {
    private let temporary: TemporaryFolder

    /// Two repositories with a file that has changed: one that a session is started in, and one of a stranger.
    init() throws {
        temporary = try TemporaryFolder()
        for name in ["own", "strange"] {
            shell(
                """
                git init --quiet --initial-branch=main \(name); cd \(name)
                echo one > a.txt; echo '*.txt filter=x' > .gitattributes; git add .
                git -c user.name=t -c user.email=t@example.com commit --quiet --message=one; \(Self.change("a.txt"))
                """)
        }
    }

    /// Git only looks into a file when its size is the same and its time is not.
    private static func change(_ file: String) -> String { "echo two > \(file); touch -t 202001010000 \(file)" }

    /// A file that is missing in the repository, and settings that say from whom git can get it.
    private static func missing(_ setting: String) -> String {
        """
        rm -f .git/objects/$(git rev-parse HEAD:a.txt | sed 's|..|&/|'); git config core.repositoryformatversion 1
        git config \(setting); git config remote.o.url ssh://nobody.invalid/a
        git config core.sshCommand "touch '$RAN'; false"
        """
    }

    private var ran: URL { temporary.url.appending(path: "ran") }

    private func path(_ path: String) -> String { temporary.url.appending(path: path).path }

    @discardableResult
    private func shell(_ script: String) -> CommandResult {
        let settings = "export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1"
        return Command(["/bin/sh", "-c", "\(settings)\n\(script)"]).run(in: temporary.url.path, timeout: .seconds(50))
    }

    private func changes(in folder: String, startedIn start: String? = "own") -> [CommandResult] {
        GitCommands.changes(in: path(folder), startedIn: start.map(path), within: .seconds(50))
    }

    /// Whether git says something there, or is not asked at all.
    private func isAsked(in folder: String, startedIn start: String? = "own") -> Bool {
        let answers = changes(in: folder, startedIn: start)
        #expect(answers.count == 2)
        if answers == [.notStarted, .notStarted] { return false }
        #expect(answers.allSatisfy { $0.isSuccess })
        return true
    }

    /// Settings with a program that leaves a trace when somebody starts it.
    private func filter() -> String { "\n[filter \"x\"]\n\tclean = \"touch '\(ran.path)'; cat\"\n" }

    @Test(
        "A folder of a stranger starts no program, in whatever way its settings name one",
        arguments: [
            // In its own settings, in a file beside them, in one of an older kind, and in capital letters.
            "cat filter >> .git/config",
            "mv filter .git/more; git config include.path more",
            "mv filter .git/config.worktree; git config extensions.worktreeConfig true",
            "tr a-z A-Z < filter | sed 's/\\\"X\\\"/\"x\"/; s/CLEAN.*//' >> .git/config; tail -1 filter >> .git/config",
            // In the settings of another folder that the first one points at, also with a line break in its name.
            "mkdir .git/other; cp -R .git/objects .git/refs .git/config .git/other/; echo other > .git/commondir; cat filter >> .git/other/config",
            "mv .git good; cp -R good 'good\nbad'; cat filter >> 'good\nbad/config'; printf 'gitdir: good\\nbad\\n' > .git",
            // For files that are missing in it, and for whoever wants to know quickly what has changed.
            Self.missing("remote.o.promisor true"), Self.missing("extensions.partialClone o"),
            "git config core.fsmonitor \"touch '$RAN'; false\"",
            // In a repository inside of it: one that belongs to it, one that git does not like, and one that lies
            // around.
            "git clone --quiet . inner; git add inner 2> /dev/null; git -c user.name=t -c user.email=t@example.com commit --quiet -m two; cat filter >> inner/.git/config; \(change("inner/a.txt"))",
            "cat filter >> .git/config; mkdir -p inner/.git; \(change("inner/a.txt")); echo inner > where",
            // Behind a link, ".." is another folder for git than for whoever only reads the path.
            "mv .git good; mkdir -p sub/deep; cp -R good sub/good; cat filter >> sub/good/config; ln -s sub/deep link; echo 'gitdir: link/../good' > .git",
            // In a folder of git's own, git goes by the settings in there.
            "mkdir -p .git/modules/app; cp -R .git/objects .git/refs .git/HEAD .git/index .git/config a.txt .gitattributes .git/modules/app/; cd .git/modules/app; git config core.worktree .; cat ../../../filter >> config; cd ../../..; ln -s .git/modules/app app; echo app > where",
            // With a repository that points at the one of the session, wholly or in part.
            "git -C ../own config extensions.worktreeConfig true; rm -r .git; mkdir .g; echo 'gitdir: .g' > .git; echo 'ref: refs/heads/main' > .g/HEAD; echo ../../own/.git > .g/commondir; cp ../own/.git/index .g/; cp filter .g/config.worktree",
            "mkdir -p inner/.git; echo ../../../own/.git > inner/.git/commondir; cat filter >> .git/config; \(change("inner/a.txt")); echo inner > where",
            "cat filter >> ../own/.git/config; rm -r .git; echo 'gitdir: ../own/.git' > .git",
            "mkdir -p inner/objects inner/refs inner/below; echo 'ref: refs/heads/main' > inner/HEAD; printf \"[core]\\n\\trepositoryformatversion = 0\\n\\tbare = false\\n\\tworktree = ..\\n\\tfsmonitor = \\\"touch '$RAN'; false\\\"\\n\" > inner/config; echo inner/below > where",
        ])
    func stranger(script: String) throws {
        try temporary.write(filter(), to: "strange/filter")
        shell("cd strange; RAN='\(ran.path)'; \(script)")
        let below = (try? String(contentsOf: temporary.url.appending(path: "strange/where"), encoding: .utf8)) ?? ""
        let folder = "strange/" + below.trimmingCharacters(in: .newlines)

        _ = changes(in: folder)
        #expect(!FileManager.default.fileExists(atPath: ran.path))
        // Whoever simply asks git starts it.
        shell("cd '\(path(folder))'; git status --porcelain=v2; git diff-index --numstat HEAD --")
        #expect(FileManager.default.fileExists(atPath: ran.path))
    }

    @Test("In the repository that the session was started in, the programs of the user do their work, as everywhere")
    func own() throws {
        // A folder in there that looks like a repository itself came with the files, like everything that is cloned.
        try temporary.write("ref: refs/heads/main\n", to: "own/inner/HEAD")
        let settings = "repositoryformatversion = 0\n\tbare = false\n\tworktree = .."
        try temporary.write(
            "[core]\n\t\(settings)\n\tfsmonitor = \"touch '\(ran.path)'; false\"\n", to: "own/inner/config")
        shell("cd own/inner; mkdir objects refs below")
        _ = changes(in: "own/inner/below")
        #expect(!FileManager.default.fileExists(atPath: ran.path))
        shell("cd own/inner/below; git status --porcelain=v2")
        #expect(FileManager.default.fileExists(atPath: ran.path))
        shell("rm '\(ran.path)'; rm -r own/inner")

        try temporary.write(filter(), to: "own/filter")
        shell("cat own/filter >> own/.git/config; rm own/filter; git -C own worktree add --quiet ../linked")
        for folder in ["own", "linked"] {
            for start in ["own", "linked"] { #expect(isAsked(in: folder, startedIn: start)) }
        }
        #expect(FileManager.default.fileExists(atPath: ran.path))
        #expect(!isAsked(in: "own", startedIn: "strange"))
        #expect(!isAsked(in: "own", startedIn: nil))
    }

    @Test("Others are asked about all the same as long as nothing in them names a program, and so is a linked tree")
    func harmless() throws {
        shell("git -C strange worktree add --quiet ../linked; \(Self.change("linked/a.txt")); mkdir strange/below")
        for folder in ["strange", "strange/below", "linked"] { #expect(isAsked(in: folder)) }
        #expect(isAsked(in: "strange", startedIn: nil))
        #expect(!isAsked(in: "", startedIn: "own"))
        #expect(!isAsked(in: "gone", startedIn: "gone"))
    }

    @Test(
        "Only a setting that names a program keeps git from being asked, whatever else is called like one",
        arguments: [
            ("[filter \"x\"]\n\tprocess = a", false), ("[hook \"a\"]\n\tcommand = b", false),
            ("[lfs \"EXTENSION.a\"]\n\tclean = b", false), ("[remote \"a\"]\n\tpartialCloneFilter = b", false),
            ("[include]\n\tpath = more", false), ("[include]\n\tpath = none", true), ("[filter", false),
            ("[remote \"origin\"]\n\turl = https://github.com/acme/chrome-extension.filter.git", true),
            ("[branch \"filter.promisor\"]\n\tremote = origin", true), ("[lfs]\n\trepositoryformatversion = 0", true),
        ])
    func settings(text: String, isAsked: Bool) throws {
        try temporary.write(filter(), to: "strange/.git/more")
        try temporary.write(text, to: "more")
        shell("cat more >> strange/.git/config")
        #expect(self.isAsked(in: "strange") == isAsked)
    }

    @Test(
        "The programs that the user has set for every repository keep nobody from asking, but one of the repository does",
        arguments: [
            (["global", "filter.lfs.clean", "system", "filter.a.clean", "command", "hook.b.command"], true),
            (["unknown", "credential.helper", "local", "core.bare"], true),
            (["global", "filter.lfs.clean", "local", "filter.lfs.clean"], false),
            (["worktree", "filter.a.clean"], false),
            (["unknown", "filter.a.clean"], false),
        ])
    func places(settings: [String], isAsked: Bool) {
        let names = Array(settings.map { $0 + "\0" }.joined().utf8)
        var count = 0
        _ = GitCommands.changes(in: path("strange"), startedIn: path("own"), within: .seconds(9)) { commands, _, _ in
            count += commands.count
            return commands.map { _ in .finished(succeeded: true, output: names) }
        }
        #expect(count == (isAsked ? 3 : 1))
    }

    @Test("Before git has named all settings, nothing else is asked, and there is one time for all of it")
    func slowSettings() {
        for (answer, expected) in [
            (.timedOut, .timedOut), (.notStarted, .notStarted), (.finished(succeeded: false, output: []), .notStarted),
            (.finished(succeeded: true, output: []), .finished(succeeded: true, output: [1])),
        ] as [(CommandResult, CommandResult)] {
            var timeouts: [Duration] = []
            let answers = GitCommands.changes(in: path("strange"), startedIn: path("own"), within: .seconds(9)) {
                timeouts.append($2)
                return $0.count == 1 ? [answer] : $0.map { _ in .finished(succeeded: true, output: [1]) }
            }
            #expect(answers == [expected, expected])
            #expect(timeouts.count == (answer.isSuccess ? 2 : 1))
            #expect(timeouts.dropFirst().allSatisfy { .zero < $0 && $0 < .seconds(9) })
        }
    }
}
