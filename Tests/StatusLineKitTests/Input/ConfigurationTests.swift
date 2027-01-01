import Foundation
import Testing

@testable import StatusLineKit

struct ConfigurationTests {
    private func configuration(_ json: String) -> Configuration { Configuration(json: Data(json.utf8)) }

    @Test func readsEveryChoice() {
        let json = """
            {
              "lines": ["context", "limits", "done by"], "rightSide": false, "icons": false, "height": 8,
              "palette": "light", "colors": {"good": "#4C8DFF", "limit good": "#2F6FE0"},
              "suggestions": "sonnet", "topics": "haiku", "upgrades": "opus",
              "repoNames": {"ios-sunny": "weather-app"}
            }
            """
        #expect(
            configuration(json)
                == Configuration(
                    arrangement: Arrangement(
                        lines: [.context, .limits, .arrival], hasRightSide: false, hasIcons: false, height: 8),
                    palette: .light, colors: [.good: .init(0x4C8DFF, 69), .limitGood: .init(0x2F6FE0, 26)],
                    repoNames: ["ios-sunny": "weather-app"], suggestionModel: "sonnet", topicModel: "haiku",
                    upgradeModel: "opus"))
    }

    @Test("What is chosen can be written in many ways, as long as only one thing can be meant")
    func spelling() {
        for lines in [
            #"["Context", "ALL SESSIONS", "doneBy"]"#, #"["context", "sessions", "done-by", "Context"]"#,
            #""context, sessions, done""#,
        ] { #expect(configuration("{\"Lines\": \(lines)}").arrangement.lines == [.context, .sessions, .arrival]) }
        #expect(
            configuration(#"{"right side": false, "HEIGHT": 3}"#).arrangement == .init(hasRightSide: false, height: 3))
        #expect(configuration(#"{"colors": {"limitGood": "48f"}}"#).colors == [.limitGood: .init(0x4488FF, 69)])
        for usual in [#"{"palette": "auto"}"#, #"{"lines": "all"}"#, #"{"lines": ["All"]}"#] {
            #expect(configuration(usual) == Configuration())
        }
        // Every name that a line has, and what stands on the screen before it.
        for name in LineName.allCases { #expect(LineName(name.rawValue) == name) }
        // "ext" is in "context" and in "build next".
        for word in ["", "pr", "e", "contxt", "i t", "ext"] { #expect(LineName(word) == nil) }
    }

    @Test func whatCostsSomethingCanBeTurnedOff() {
        #expect(configuration(#"{"suggestions": "off", "topics": "off", "upgrades": "off"}"#) == Configuration())
    }

    @Test("A choice that makes no sense is as usual, the others count, and the user hears of it")
    func mistakes() {
        for (json, mistake) in [
            (#"{"pallete": "light"}"#, #"there is no choice "pallete""#),
            (#"{"palette": "?"}"#, #""palette" has to be "auto", "dark" or "light""#),
            (#"{"palette": 7}"#, #""palette" has to be "auto", "dark" or "light""#),
            (#"{"icons": "no"}"#, #""icons" has to be true or false"#),
            (#"{"rightSide": 1}"#, #""rightSide" has to be true or false"#),
            (#"{"height": 0}"#, #""height" has to be a number of lines, such as 8"#),
            (#"{"height": "8"}"#, #""height" has to be a number of lines, such as 8"#),
            (#"{"lines": []}"#, #""lines" has to name at least one line"#),
            (#"{"lines": {"a": 1}}"#, #""lines" has to name at least one line"#),
            (#"{"lines": ["contxt"]}"#, #"there is no line "contxt""#),
            (#"{"colors": "blue"}"#, ##""colors" has to name colors, such as {"good": "#4C8DFF"}"##),
            (##"{"colors": {"sky": "#4C8DFF"}}"##, #"there is nothing called "sky" to color"#),
            (#"{"colors": {"good": "blue"}}"#, #"the color for "good" has to be like #4C8DFF"#),
            (#"{"colors": {"good": 1}}"#, #"the color for "good" has to be like #4C8DFF"#),
            (#"{"suggestions": 1}"#, #""suggestions" has to be a model, such as "haiku", or "off""#),
            (#"{"topics": null}"#, #""topics" has to be a model, such as "haiku", or "off""#),
            (#"{"upgrades": "--print"}"#, #""upgrades" has to be a model, such as "haiku", or "off""#),
            (#"{"topics": "haiku sonnet"}"#, #""topics" has to be a model, such as "haiku", or "off""#),
            (#"{"repoNames": []}"#, #""repoNames" has to name repositories and names for them"#),
        ] { #expect(configuration(json) == Configuration(mistakes: [mistake])) }
        let some = configuration(
            ##"{"lines": ["cost", "contxt", 7], "icons": false, "x": 1, "colors": {"text": "red", "good": "#000"}}"##)
        #expect(some.arrangement == Arrangement(lines: [.cost], hasIcons: false))
        #expect(some.colors == [.good: .init(0x000000, 16)])
        #expect(
            some.mistakes == [
                #"the color for "text" has to be like #4C8DFF"#, #"there is no line "contxt""#,
                #"there is no choice "x""#,
            ])
    }

    @Test("Whatever somebody has written there, only a short text comes out of it")
    func harmless() {
        let json = "{\"\\u001b[31mred\\u0007\\n" + String(repeating: "x", count: 500) + "\": 1}"
        let mistake = configuration(json).mistakes.first ?? ""
        #expect(mistake.hasPrefix(#"there is no choice "[31mredxxx"#) && mistake.count < 60)
        #expect(mistake.displayable == mistake)
    }

    @Test(
        "A file that is there but cannot be read is a mistake that the user has to hear of",
        arguments: zip(
            ["", "\n", "{}", #"{"palette": 7}"#, #"{"a": 1 "b": 2}"#, "[]", "{", #"{"icons": false,}"#],
            [false, false, false, false, true, true, true, true]))
    func damage(json: String, isDamaged: Bool) {
        let configuration = configuration(json)
        #expect(configuration.isDamaged == isDamaged)
        #expect(
            configuration.mistakes.first?.contains("not valid JSON")
                == (isDamaged ? true : json.count > 2 ? false : nil))
    }

    @Test("The colors go with the theme of Claude Code, unless the user has chosen others")
    func palettes() {
        let automatic = Configuration()
        for (theme, palette) in [
            ("dark", Palette.dark), ("dark-daltonized", .dark), ("dark-ansi", .dark), ("light", .light),
            ("light-daltonized", .light), ("light-ansi", .light), ("auto", .neutral), ("custom:dark", .neutral),
            (nil, .neutral),
        ] { #expect(automatic.palette(theme: theme) == palette) }
        #expect(Configuration(palette: .dark).palette(theme: "light") == .dark)
        var own = Palette.light
        (own.state.good, own.limit.critical) = (.init(0x4C8DFF, 69), .init(0x000000, 16))
        let colors: [Palette.Name: Palette.Color] = [.good: own.state.good, .limitCritical: own.limit.critical]
        #expect(Configuration(colors: colors).palette(theme: "light") == own)
    }
}
