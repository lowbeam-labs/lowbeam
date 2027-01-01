import Foundation
import StatusLineKit

func show(_ text: String) {
    // Claude Code closes the pipe when it cancels a refresh, and then nobody is left to tell.
    try? FileHandle.standardOutput.write(contentsOf: Data(text.utf8))
}

/// Somebody who types a command and sees nothing for a minute takes it for broken.
func askForPatience() {
    guard isatty(STDERR_FILENO) != 0 else { return }
    FileHandle.standardError.write(Data("Claude is at work on it. That can take a few minutes.\n".utf8))
}

func fail(_ message: String, status: Int32) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(status)
}

/// Does something for the user, or says what has gone wrong.
func attempt(_ body: () throws -> Void) {
    do { try body() } catch { fail(error.words, status: EXIT_FAILURE) }
}

/// Says what somebody asks for. Why there is none is an answer, too, and nothing that has gone wrong.
func answer(_ body: () throws -> String) {
    attempt {
        do { show(try body() + "\n") } catch let reason as any OwnFailure { show("\(reason)\n") }
    }
}

/// For so many milliseconds somebody who asks for it waits for what is being written. Claude gives a command two
/// minutes.
let patience = 100_000

SearchPath.leaveOutRelativeFolders()

// Nobody waits for what goes on in the background, so it has to end by itself, whatever holds it up.
if CommandLine.arguments.count > 1 { alarm(3600) }

switch CommandLine.arguments.dropFirst().first {
case nil where isatty(STDIN_FILENO) == 0:
    let input = try? FileHandle.standardInput.readToEnd()
    show(StatusLine.live().render(input ?? Data()))
case "--demo":
    var window = winsize()
    let isWindow = ioctl(STDOUT_FILENO, TIOCGWINSZ, &window) == 0
    let demo = Demo(
        environment: ProcessInfo.processInfo.environment,
        windowColumns: isWindow ? Int(window.ws_col) : nil)
    show(demo.render())
case "--hook":
    let message = try? FileHandle.standardInput.readToEnd()
    HookReceiver.live().receive(message ?? Data())
case "--history" where CommandLine.arguments.count == 5:
    Errand.readHistory(
        of: CommandLine.arguments[2], in: CommandLine.arguments[3], before: CommandLine.arguments[4])
case "--git" where CommandLine.arguments.count == 5:
    Errand.askGit(
        about: CommandLine.arguments[3], for: CommandLine.arguments[2], startedIn: CommandLine.arguments[4])
case "--pull-request" where CommandLine.arguments.count == 3:
    Errand.lookUpPullRequest(at: CommandLine.arguments[2])
case "--usage":
    Errand.lookUpUsage(startedIn: CommandLine.arguments.dropFirst(2).first)
case "--prices":
    Errand.fetchPrices()
case "--sign-in" where (3...4).contains(CommandLine.arguments.count):
    Errand.signIn(with: CommandLine.arguments[2], startedIn: CommandLine.arguments.dropFirst(3).first)
    fail("There is no \(CommandLine.arguments[2]) in your settings.", status: EXIT_FAILURE)
case "--version":
    show(Version.current + "\n")
case "--install" where CommandLine.arguments.count > 2:
    let options = CommandLine.arguments.dropFirst(3).map(Installer.Option.init)
    guard !options.contains(nil) else { fail("There is no such option.", status: EX_USAGE) }
    attempt {
        let package = URL(filePath: CommandLine.arguments[2], directoryHint: .isDirectory)
        try Installer.live { show($0 + "\n") }.install(from: package, with: Set(options.compactMap(\.self)))
    }
case "--uninstall":
    attempt { try Installer.live { show($0 + "\n") }.uninstall() }
case "--choices":
    show(ChoiceEditor.live().overview())
case "--set" where CommandLine.arguments.count == 4:
    attempt { show(try ChoiceEditor.live().set(CommandLine.arguments[2], to: CommandLine.arguments[3]) + "\n") }
case "--reset":
    attempt { show(try ChoiceEditor.live().reset(Array(CommandLine.arguments.dropFirst(2))) + "\n") }
case "--effort":
    show(StartEffort.live().level(for: Array(CommandLine.arguments.dropFirst(2))) + "\n")
case "--idea":
    answer {
        let arguments = Array(CommandLine.arguments.dropFirst(2))
        let directory = FileManager.default.currentDirectoryPath
        let desk = try SuggestionDesk.live()
        guard let session = arguments.first, arguments.dropFirst().first == "settled" else {
            // Without the name of the line, Claude can take the sentence for something else.
            return try "Build next: "
                + desk.newest(of: arguments.first, in: directory, patience: patience, announce: askForPatience)
        }
        try desk.settle(session, in: directory)
        return "Settled. The status line looks for the next one."
    }
case "--scout":
    attempt {
        // The status line names the session; whoever types this by hand wants a new find.
        let reference = SessionReference(arguments: CommandLine.arguments.dropFirst(2))
        let scout = try UpgradeScout.live(for: reference)
        askForPatience()
        show(try scout.look(byHand: reference.isEmpty) + "\n")
    }
case "--upgrade":
    answer {
        let arguments = Array(CommandLine.arguments.dropFirst(2))
        let directory = FileManager.default.currentDirectoryPath
        let desk = try UpgradeDesk.live()
        guard let session = arguments.first, arguments.dropFirst().first == "settled" else {
            return try desk.report(
                of: arguments.first, in: directory, patience: patience, announce: askForPatience)
        }
        return try desk.settle(session, in: directory)
    }
case "--topic" where CommandLine.arguments.count == 5:
    let reference = SessionReference(arguments: CommandLine.arguments.dropFirst(2))
    TopicFinder.live(for: reference)?.find(reference)
case "--suggest":
    attempt {
        let reference = SessionReference(arguments: CommandLine.arguments.dropFirst(2))
        let suggester = try Suggester.live(for: reference)
        askForPatience()
        show(try suggester.suggest() + "\n")
    }
default:
    let usage = """
        usage: lowbeam < JSON              the JSON that Claude Code sends to a status line
               lowbeam --hook < JSON       the JSON that Claude Code sends to a hook
               lowbeam --effort ARGUMENTS  the effort level to start "claude ARGUMENTS" with
               lowbeam --topic ID FILE FOLDER
                                           finds out what the session with this conversation is about that was started
                                           there
               lowbeam --history ID FILE END
                                           counts what is in the first END bytes of this conversation
               lowbeam --git ID FOLDER START
                                           asks git about this folder, for the session with this ID that was started in
                                           START, and waits longer than a status line can
               lowbeam --pull-request ADDRESS
                                           looks up what GitHub says about a pull request
               lowbeam --usage [FOLDER]    looks up your limits with /usage, as for a session that was started in this
                                           folder
               lowbeam --prices            looks up what the models cost
               lowbeam --sign-in SETTING [FOLDER]
                                           runs the command that your settings name for this, such as apiKeyHelper, or
                                           those of the project in this folder
               lowbeam --suggest [ID FILE FOLDER]
                                           finds out what is worth building next in this codebase or, where there is no
                                           code, in the session with this conversation that was started there
               lowbeam --idea [ID [settled]]
                                           what it found last, or what the session with this ID shows, or makes room for
                                           the next one
               lowbeam --scout [ID FILE FOLDER]
                                           looks for what would help most here from the world of AI
               lowbeam --upgrade [ID [settled]]
                                           what it found last, or makes room for the next one
               lowbeam --choices           what you can choose, and how it is now
               lowbeam --set NAME VALUE    makes that choice, such as --set lines "context, limits, cost"
               lowbeam --reset [NAME ...]  makes it as usual again, or everything that you see
               lowbeam --demo              examples of all lines, in both palettes
               lowbeam --version           which one this is
               lowbeam --install FOLDER [--with-ideas | --without-ideas] [--highest-effort]
                                           puts itself in its place, with what belongs to it from this folder
               lowbeam --uninstall         takes all of that away again
        """
    fail(usage, status: EX_USAGE)
}
