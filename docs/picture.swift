// Draws what the program shows with --demo: the two pictures in the README, for a dark and for a light page, and the one
// that stands for this project where somebody shares a link to it. GitHub gets that one by hand, so it is not kept here.
// usage: swift docs/picture.swift [program]      the installed one, if none is given
import AppKit

/// The state that they show, and in a window of how many columns. The text in the README is the same.
let state = "Full data, on pace"
let columns = 146
/// How wide the names of the states are, which stand before the lines.
let margin = 26

struct Letter {
    var text: String
    var color: UInt32
    var isBold: Bool
    var isWide: Bool
}

/// The lines of the state in one half of the demo, letter by letter.
func lines(in demo: String, half: String) -> [[Letter]] {
    var (rows, isHalf, isState): ([[Letter]], Bool, Bool) = ([], false, false)
    for line in demo.split(separator: "\n") {
        let row = letters(in: line)
        let name = row.prefix(margin).map(\.text).joined().trimmingCharacters(in: .whitespaces)
        if ["Dark", "Light"].contains(name) { isHalf = name == half }
        if !name.isEmpty { isState = name == state }
        if isHalf, isState { rows.append(Array(row.dropFirst(margin))) }
    }
    return rows
}

/// Follows the codes for colors, `ESC [ … m`, and leaves out those for links, `ESC ] … BEL`.
func letters(in line: Substring) -> [Letter] {
    var (letters, color, isBold): ([Letter], UInt32, Bool) = ([], 0, false)
    var rest = line[...]
    while let character = rest.popFirst() {
        guard character == "\u{1B}" else {
            letters.append(
                Letter(text: String(character), color: color, isBold: isBold, isWide: isWide(character)))
            continue
        }
        if rest.popFirst() == "]" {
            rest = rest.drop { $0 != "\u{7}" }.dropFirst()
            continue
        }
        let codes = rest.prefix { $0 != "m" }.split(separator: ";").compactMap { UInt32($0) }
        rest = rest.drop { $0 != "m" }.dropFirst()
        if codes.first == 1 || codes.first == 22 { isBold = codes.first == 1 }
        if let start = codes.firstIndex(of: 38), codes.count >= start + 5 {
            color = codes[start + 2] << 16 | codes[start + 3] << 8 | codes[start + 4]
        }
    }
    return letters
}

func isWide(_ character: Character) -> Bool {
    let first = character.unicodeScalars.first!
    return first.properties.isEmojiPresentation || character.unicodeScalars.contains("\u{FE0F}")
}

func color(_ value: UInt32) -> NSColor {
    let parts = [value >> 16, value >> 8, value].map { CGFloat($0 & 255) / 255 }
    return NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
}

/// Writes a picture of this size, with so many pixels for each point.
func picture(_ size: CGSize, scale: Int, to path: String, draw: () -> Void) throws {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    draw()
    try image.representation(using: .png, properties: [:])!.write(to: URL(filePath: path))
    print(path, image.pixelsWide, "x", image.pixelsHigh)
}

/// The size of a letter, and the room around all of them.
let (cell, space) = (CGSize(width: 7, height: 17), CGFloat(14))

func windowSize(of rows: [[Letter]]) -> CGSize {
    CGSize(width: CGFloat(columns) * cell.width + 2 * space, height: CGFloat(rows.count) * cell.height + 2 * space)
}

/// Draws a window with these lines, its lower left corner at the origin.
func draw(_ rows: [[Letter]], on background: UInt32) {
    let size = windowSize(of: rows)
    color(background).setFill()
    NSBezierPath(roundedRect: CGRect(origin: .zero, size: size), xRadius: 8, yRadius: 8).fill()
    // The font of Terminal, so large that each letter fills its cell.
    let fonts = ["Menlo-Regular", "Menlo-Bold"].map { NSFont(name: $0, size: cell.width / 0.60205)! }
    for (index, row) in rows.enumerated() {
        var place = CGPoint(x: space, y: size.height - space - CGFloat(index + 1) * cell.height + 1)
        for letter in row {
            NSAttributedString(
                string: letter.text,
                attributes: [.font: fonts[letter.isBold ? 1 : 0], .foregroundColor: color(letter.color)]
            ).draw(at: place)
            place.x += letter.isWide ? 2 * cell.width : cell.width
        }
    }
}

/// The name, what it is, and the left half of the window, which is still legible when all of this is as small as a
/// stamp.
func drawCard(_ rows: [[Letter]], in size: CGSize) {
    color(0x0B0D12).setFill()
    CGRect(origin: .zero, size: size).fill()
    for (text, height, font, shade) in [
        ("Lowbeam", CGFloat(520), NSFont.systemFont(ofSize: 72, weight: .bold), UInt32(0xFFFFFF)),
        ("A status line for Claude Code", 462, .systemFont(ofSize: 34, weight: .regular), 0xA9B1BD),
    ] {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color(shade)])
            .draw(at: CGPoint(x: 64, y: height))
    }
    let scale = 1.74
    let move = NSAffineTransform()
    move.translateX(by: 64, yBy: 440 - windowSize(of: rows).height * scale)
    move.scale(by: scale)
    move.concat()
    draw(rows, on: 0x1E1E1E)
}

let program = Process()
program.executableURL =
    CommandLine.arguments.count > 1
    ? URL(filePath: CommandLine.arguments[1])
    : FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/bin/lowbeam")
program.arguments = ["--demo"]
program.environment = ["COLUMNS": "\(columns)", "COLORTERM": "truecolor"]
let output = Pipe()
program.standardOutput = output
try program.run()
let demo = String(decoding: try output.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
let folder = URL(filePath: #filePath).deletingLastPathComponent().path
let (dark, light) = (lines(in: demo, half: "Dark"), lines(in: demo, half: "Light"))
try picture(windowSize(of: dark), scale: 2, to: folder + "/dark.png") { draw(dark, on: 0x1E1E1E) }
try picture(windowSize(of: light), scale: 2, to: folder + "/light.png") { draw(light, on: 0xFFFFFF) }
let card = CGSize(width: 1280, height: 640)
try picture(card, scale: 1, to: NSTemporaryDirectory() + "card.png") { drawCard(dark, in: card) }
