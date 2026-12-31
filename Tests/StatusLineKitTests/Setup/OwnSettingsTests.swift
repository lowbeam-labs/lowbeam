import Foundation
import Testing

@testable import StatusLineKit

struct OwnSettingsTests {
    private func settings(_ json: String) throws -> JSONText { try #require(JSONText(Data(json.utf8))) }

    private func string(_ settings: JSONText?) throws -> String {
        String(decoding: try #require(settings).data, as: UTF8.self)
    }

    private static let hook = #"{"type": "command", "command": "~/.claude/bin/lowbeam --hook", "async": true}"#

    @Test("In new settings it is what the documentation of Claude Code describes")
    func newSettings() throws {
        let content = try #require(OwnSettings.added(to: try settings("{}"))).content
        #expect(Set(content.keys) == ["statusLine", "hooks"])
        #expect(
            (content["statusLine"] as? NSDictionary)
                == ["type": "command", "command": "~/.claude/bin/lowbeam", "refreshInterval": 10])
        let hooks = try #require(content["hooks"] as? [String: [NSDictionary]])
        #expect(Set(hooks.keys) == Set(HookEvent.Kind.allCases.map(\.rawValue)))
        for groups in hooks.values {
            #expect(
                groups == [
                    ["hooks": [["type": "command", "command": "~/.claude/bin/lowbeam --hook", "async": true]]]
                ])
        }
    }

    @Test(
        "What is added can be taken away again, and then every character is as it was before",
        arguments: [
            #"{"theme": "dark"}"#, #"{ "theme": "dark" }"#, #"{"hooks": {"Stop": [{"hooks": []}]}, "theme": "dark"}"#,
            #"{"a": 1, "hooks": { "Stop": [ {"hooks": []} ] }}"#, "{}", "{}\n", "{\n  \"theme\": \"dark\"\n}\n",
            "{\n\t\"a\": [1, 2.50, null],\n\n\t\"b\" : {}\n}",
            "{\r\n    \"a\": 1\r\n}\r\n",
            "{\n  \"hooks\": {\n    \"Stop\": [\n      {\n        \"hooks\": []\n      }\n    ]\n  },\n  \"last\": true\n}",
            "{\n  \"hooks\": {\n    \"PreToolUse\": [\n      {\n        \"matcher\": \"Bash\",\n        \"hooks\": []\n      }\n    ]\n  }\n}",
        ])
    func thereAndBack(json: String) throws {
        let added = try #require(OwnSettings.added(to: try settings(json)))
        #expect(OwnSettings.hasOurStatusLine(added))
        #expect(try string(OwnSettings.added(to: added)) == string(added))
        #expect(try string(OwnSettings.removed(from: added)) == json)
        #expect(try string(OwnSettings.removed(from: try settings(json))) == json)
    }

    @Test(
        "The status line that was there before comes back exactly as it was",
        arguments: [
            "{\n    \"statusLine\": { \"command\":\"mine\",\n   \"type\": \"command\" },\n    \"a\": 1\n}\n",
            #"{"statusLine": {"command": "mine"}}"#, #"{ "a": 1, "statusLine": {"command": "mine"}, "hooks": {} }"#,
        ])
    func former(json: String) throws {
        let before = try settings(json)
        #expect(!OwnSettings.hasOurStatusLine(before))
        let added = try #require(OwnSettings.added(to: before))
        #expect(OwnSettings.hasOurStatusLine(added))
        let after = try string(OwnSettings.removed(from: added, former: before.text(at: ["statusLine"])))
        // An empty list of hooks stands for none.
        #expect(after == json.replacing(#", "hooks": {}"#, with: ""))
        let without = try #require(OwnSettings.removed(from: added)).content
        #expect(without as NSDictionary == before.content.filter { $0.key == "a" } as NSDictionary)
    }

    @Test("An event whose last hook somebody has deleted is no reason to refuse the settings")
    func emptyEvent() throws {
        for json in [#"{"hooks": {"Stop": []}}"#, #"{"hooks": {"Stop": [], "PreToolUse": []}}"#] {
            let added = try #require(OwnSettings.added(to: settings(json)))
            #expect(OwnSettings.hasOurStatusLine(added))
            let removed = try #require(OwnSettings.removed(from: added))
            #expect((removed.content["hooks"] as? [String: Any])?["Stop"] == nil)
        }
    }

    @Test("What somebody has changed in ours stays, and is still known as ours")
    func changedOnes() throws {
        for command in [
            "~/.claude/bin/lowbeam", "/Users/you/.claude/bin/lowbeam", "'/Users/a b/.claude/bin/lowbeam'",
            "~/.claude/bin/lowbeam 2>/dev/null || true", "$HOME/.claude/bin/lowbeam|cat",
            "nice -n 5 ~/.claude/bin/lowbeam",
        ] {
            let json = """
                {"statusLine": {"command": "\(command)", "padding": 1},
                 "hooks": {"Stop": [{"hooks": [{"command": "\(command) --hook", "timeout": 9}]}]}}
                """
            let added = try #require(OwnSettings.added(to: try settings(json)))
            #expect((added.content["statusLine"] as? NSDictionary) == ["command": command, "padding": 1])
            let stop = (added.content["hooks"] as? [String: Any])?["Stop"] as? NSArray
            #expect(stop == [["hooks": [["command": "\(command) --hook", "timeout": 9]]]])
            #expect(try string(OwnSettings.removed(from: added)) == "{}")
        }
        // Other programs can have a hook of the same name.
        let hooks = try settings(#"{"hooks": {"Stop": [{"hooks": [{"command": "~/bin/mine --hook"}]}]}}"#)
        #expect(try string(OwnSettings.removed(from: hooks)) == string(hooks))
        for other in ["~/.claude/bin/lowbeam.sh", "~/.claude/bin/lowbeam-old", "mystatusline", ""] {
            #expect(!OwnSettings.hasOurStatusLine(try settings(#"{"statusLine": {"command": "\#(other)"}}"#)))
        }
    }

    @Test("Of two values with the same name the last one counts, as for Claude Code")
    func twice() throws {
        let two =
            #"{"hooks": {"Stop": []}, "statusLine": {"command": "x"}, "statusLine": 1, "hooks": {"PreToolUse": []}}"#
        let added = try #require(OwnSettings.added(to: try settings(two)))
        #expect(OwnSettings.hasOurStatusLine(added))
        let hooks = try #require(added.content["hooks"] as? [String: [Any]])
        #expect(hooks.count == HookEvent.Kind.allCases.count + 1)
        #expect(hooks["Stop"]?.count == 1)
    }

    @Test("A change that would touch another setting is none")
    func safety() throws {
        let before = try settings(#"{"theme": "dark", "hooks": {"PreToolUse": [{"hooks": [{"command": "mine"}]}]}}"#)
        #expect(OwnSettings.changed(before) { _ in } != nil)
        #expect(OwnSettings.changed(before) { $0.set("statusLine", to: "1") } != nil)
        #expect(OwnSettings.changed(before) { $0.set("theme", to: "\"light\"") } == nil)
        #expect(OwnSettings.changed(before) { $0.remove(at: ["hooks", "PreToolUse", .index(0)]) } == nil)
        #expect(OwnSettings.changed(before) { $0.set("theme", to: "nonsense") } == nil)
    }

    @Test("Hooks of others stay when ours go, in the same group as well")
    func hooksOfOthers() throws {
        let other = #"{"type": "command", "command": "say done"}"#
        let removed = { (groups: String) in
            let settings = try settings(#"{"hooks": {"Stop": [\#(groups)], "PreToolUse": [{"hooks": [\#(other)]}]}}"#)
            let hooks = try #require(OwnSettings.removed(from: settings)?.content["hooks"] as? [String: Any])
            return hooks["Stop"] as? NSArray
        }
        let theirs = ["type": "command", "command": "say done"]
        #expect(try removed(#"{"hooks": [\#(Self.hook)]}"#) == nil)
        #expect(try removed(#"{"hooks": [\#(Self.hook)]}, {"hooks": [\#(other)]}"#) == [["hooks": [theirs]]])
        #expect(try removed(#"{"hooks": [\#(other), \#(Self.hook)]}"#) == [["hooks": [theirs]]])
        #expect(try removed(#"{"hooks": [\#(Self.hook), \#(other), \#(Self.hook)]}"#) == [["hooks": [theirs]]])
        #expect(try removed(#"{"hooks": [\#(other)]}"#) == [["hooks": [theirs]]])
        // One that has no command, but a prompt.
        #expect(try removed(#"{"hooks": [{"type": "prompt"}]}"#) == [["hooks": [["type": "prompt"]]]])
    }

    @Test("Values that stand for nothing are filled, and others that make no sense keep it from changing anything")
    func oddOnes() throws {
        for json in [
            #"{"hooks": null}"#, #"{"hooks": {"Stop": null}}"#, #"{"statusLine": null}"#, #"{"hooks": {"x": 1}}"#,
        ] {
            let added = try #require(OwnSettings.added(to: try settings(json)))
            #expect(((added.content["hooks"] as? [String: Any])?["Stop"] as? [Any])?.count == 1)
            #expect(OwnSettings.hasOurStatusLine(added))
        }
        for json in [
            #"{"hooks": []}"#, #"{"hooks": 1}"#, #"{"hooks": {"Stop": "x"}}"#, #"{"hooks": {"Stop": [1]}}"#,
            #"{"hooks": {"Stop": [{"hooks": 1}]}}"#,
        ] {
            #expect(OwnSettings.added(to: try settings(json)) == nil)
            #expect(OwnSettings.removed(from: try settings(json)) == nil)
        }
    }
}
