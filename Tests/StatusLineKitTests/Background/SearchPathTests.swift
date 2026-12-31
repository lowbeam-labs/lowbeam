import Testing

@testable import StatusLineKit

@Test(
    "No program is looked for in the folder that somebody is in, or as seen from there",
    arguments: [
        ("/usr/bin:/bin", "/usr/bin:/bin"), ("./bin:/usr/bin", "/usr/bin"), (":/usr/bin:/bin", "/usr/bin:/bin"),
        ("/usr/bin::/bin:", "/usr/bin:/bin"), ("node_modules/.bin:~/bin:/opt/a b", "/opt/a b"), (".", "/usr/bin:/bin"),
        ("", "/usr/bin:/bin"),
    ])
func searchPath(path: String, expected: String) {
    #expect(SearchPath.absolute(path) == expected)
}
