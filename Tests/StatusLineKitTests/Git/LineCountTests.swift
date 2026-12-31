import Testing

@testable import StatusLineKit

struct LineCountTests {
    @Test(
        "The lines of all files add up, and a file without lines has none",
        arguments: zip(
            [
                "3\t1\ta.swift\n12\t0\tb c.swift\n", "-\t-\tpicture.png\n0\t5\t\"odd\\tname\"\n", "0\t0\told => new\n",
                "7\t2\tno end of line", "", "\n\n", "7\n5\t5\ta", "fatal: bad revision 'HEAD'\n",
            ],
            [
                LineCount(added: 15, removed: 1), .init(removed: 5), .init(), .init(added: 7, removed: 2), .init(),
                .init(),
                .init(added: 5, removed: 5), .init(),
            ]))
    func numstat(output: String, expected: LineCount) {
        #expect(LineCount(numstat: Array(output.utf8)) == expected)
    }
}
