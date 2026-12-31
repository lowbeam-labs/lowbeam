import Darwin
import Foundation
import Testing

@testable import StatusLineKit

struct RestrictionsTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private var claudeFolder: URL { folder.url.appending(path: "home/.claude") }

    private func write(_ permissions: String, to file: String) throws {
        try folder.write(#"{"permissions": \#(permissions)}"#, to: file)
    }

    /// The rules that somebody has set, in a run for a codebase.
    private func rules(startedIn start: String = "/work/app", codebase: String = "/work/app") -> [String] {
        let restrictions = Restrictions(
            claudeFolder: claudeFolder, codebase: codebase, startedIn: start,
            home: folder.url.appending(path: "home").path)
        #expect(restrictions.rules.starts(with: Restrictions().rules))
        return Array(restrictions.rules.dropFirst(Restrictions().rules.count))
    }

    @Test("Keys are left alone even if nobody has forbidden anything, and nothing else is")
    func secrets() {
        let patterns = Restrictions().rules.map {
            String($0.dropFirst("Read(".count).dropLast()).replacing("**/", with: "*")
        }
        let isClosed = { (path: String) in
            let name = String(path.split(separator: "/").last ?? "")
            return patterns.contains { fnmatch($0, $0.contains("/") ? path : name, 0) == 0 }
        }
        for path in [
            ".env", "server/.env.production", "prod.env", ".envrc", "secrets/db.txt", "secrets.yml", "credentials.json",
            "client_secret_1.json", "service-account-1.json", "serviceAccountKey.json", ".netrc", ".npmrc", ".pypirc",
            ".htpasswd", ".git-credentials", ".git/config", ".ssh/config", ".aws/credentials", ".kube/config",
            ".docker/config.json", "id_rsa", "id_ecdsa", "id_ed25519", "a.pem", "a.key", "AuthKey_1.p8", "a.p12",
            "a.pfx", "a.ppk", "a.jks", "a.keystore", "a.kdbx", "prod.tfvars", "prod.tfvars.json", "a.tfstate",
            "a.tfstate.backup", ".claude/settings.json", "app/.claude/settings.local.json", ".mcp.json",
        ] { #expect(isClosed(path), "\(path)") }
        for path in ["README.md", "Sources/Environment.swift", "docs/about-secrets.md", ".claude/CLAUDE.md", "key.ts"] {
            #expect(!isClosed(path), "\(path)")
        }
        #expect(self.rules().isEmpty)
    }

    @Test("What is forbidden stays forbidden, and so does what somebody wants to be asked about first")
    func denials() throws {
        try write(
            #"{"deny": ["Read(./private/**)", "Read"], "ask": ["Read(notes.txt)"], "allow": ["Read(src/**)"]}"#,
            to: "home/.claude/settings.json")
        #expect(rules() == ["Read(./private/**)", "Read", "Read(notes.txt)"])
    }

    @Test("Only what is about reading is passed on, because everybody can see how a program was started")
    func tools() throws {
        try write(
            #"{"deny": ["Bash(curl -H key *)", "Edit(a)", "WebFetch", "Grep", "Glob(b)", "*", "G*", 7, "", "("]}"#,
            to: "home/.claude/settings.json")
        #expect(rules() == ["Grep", "Glob(b)", "*", "G*"])
    }

    @Test("A path that begins where the settings are is found from anywhere")
    func anchors() throws {
        try write(
            #"{"deny": ["Read(/own/**)", "Read(//etc/hosts)", "Read(~/Documents/**)"]}"#,
            to: "home/.claude/settings.json")
        #expect(
            rules() == ["Read(/\(claudeFolder.path)/own/**)", "Read(//etc/hosts)", "Read(~/Documents/**)"])
    }

    @Test("The settings of the project count, the shared ones and those of the user")
    func project() throws {
        let app = folder.url.appending(path: "app").path
        try write(#"{"deny": ["Read(/keys/**)"]}"#, to: "app/.claude/settings.json")
        try write(#"{"ask": ["Read(drafts/**)"]}"#, to: "app/.claude/settings.local.json")
        #expect(rules(startedIn: app, codebase: app) == ["Read(/\(app)/keys/**)", "Read(drafts/**)"])
    }

    @Test("So do those of the folder that the session was started in, in that folder and in the codebase")
    func start() throws {
        let app = folder.url.appending(path: "app").path
        let part = app + "/part"
        try write(#"{"deny": ["Read(.secret)", "Read(~/notes/**)"]}"#, to: "home/.claude/settings.json")
        try write(#"{"deny": ["Read(/keys/**)"]}"#, to: "app/.claude/settings.json")
        try write(#"{"deny": ["Read(./drafts/**)"]}"#, to: "app/part/.claude/settings.json")
        #expect(
            rules(startedIn: part, codebase: app) == [
                "Read(.secret)", "Read(/\(part)/**/.secret)", "Read(~/notes/**)",
                "Read(/\(app)/keys/**)", "Read(/\(part)/keys/**)",
                "Read(./drafts/**)", "Read(/\(part)/**/drafts/**)",
            ])
    }

    @Test("In a part of another repository, what is kept at the top of that counts, too")
    func otherRepository() throws {
        let other = folder.url.appending(path: "other").path
        try FileManager.default.createDirectory(atPath: other + "/.git", withIntermediateDirectories: true)
        try write(#"{"deny": ["Read(notes/**)"]}"#, to: "other/.claude/settings.local.json")
        #expect(rules(startedIn: other + "/part") == ["Read(notes/**)", "Read(/\(other)/part/**/notes/**)"])
        #expect(rules(startedIn: other) == ["Read(notes/**)", "Read(/\(other)/**/notes/**)"])
    }

    @Test("The name of a folder means nothing but itself")
    func names() throws {
        let app = folder.url.appending(path: #"a [1]*?!#\(b)"#).path
        try write(#"{"deny": ["Read(/keys/**)"]}"#, to: #"a [1]*?!#\(b)/.claude/settings.json"#)
        let name = ##"a \[1\]\*\?\!\#\\(b)"##
        #expect(rules(startedIn: app, codebase: app) == ["Read(/\(folder.url.path)/\(name)/keys/**)"])
    }

    @Test("An exception from a rule is left out: it could allow what somebody else has forbidden")
    func exceptions() throws {
        try write(#"{"deny": ["Read(*.env)", "Read(!sample.env)"]}"#, to: "home/.claude/settings.json")
        #expect(rules() == ["Read(*.env)"])
    }

    @Test(
        "Settings that say nothing about it, or cannot be read, forbid nothing",
        arguments: ["{}", #"{"deny": "Read"}"#, "{"])
    func others(permissions: String) throws {
        try write(permissions, to: "home/.claude/settings.json")
        #expect(rules().isEmpty)
    }
}
