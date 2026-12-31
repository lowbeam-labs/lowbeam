import Foundation

/// Files that say what a folder is, where git does not.
enum ProjectFiles {
    /// At the top of a project, and nowhere else.
    private static let names: Set = [
        ".hg", ".jj", ".svn", "build.gradle", "build.gradle.kts", "build.sbt", "build.zig", "Cargo.toml",
        "CMakeLists.txt", "composer.json", "deno.json", "deno.jsonc", "deps.edn", "dune-project", "Gemfile", "go.mod",
        "go.work", "Makefile", "meson.build", "mix.exs", "MODULE.bazel", "package.json", "Package.swift", "Pipfile",
        "platformio.ini", "pom.xml", "project.clj", "project.godot", "pubspec.yaml", "pyproject.toml", "rebar.config",
        "requirements.txt", "settings.gradle", "settings.gradle.kts", "setup.py", "stack.yaml",
    ]
    private static let extensions: Set = [
        "cabal", "csproj", "fsproj", "gemspec", "nimble", "rproj", "sln", "slnx", "uproject", "vbproj", "xcodeproj",
        "xcworkspace",
    ]
    private static let code: Set = [
        "applescript", "astro", "bash", "c", "cc", "cjs", "clj", "cpp", "cs", "cxx", "dart", "elm", "erl", "ex", "exs",
        "f90", "fish", "fs", "gd", "glsl", "go", "groovy", "h", "hlsl", "hpp", "hs", "ino", "ipynb", "java", "jl", "js",
        "jsx", "kt", "kts", "lua", "m", "metal", "mjs", "ml", "mm", "nim", "php", "pl", "ps1", "py", "r", "rb", "rs",
        "scala", "scss", "sh", "sol", "svelte", "swift", "tex", "tf", "ts", "tsx", "vb", "vue", "zig", "zsh",
    ]
    /// Whoever writes one of these takes the folder for a project.
    private static let descriptions: Set = [
        "agents.md", "claude.md", "index.html", "readme", "readme.md", "readme.txt",
    ]

    /// Whether one of them lies in the folder. This is asked at every refresh, also in a folder with thousands of
    /// files.
    static func mark(_ folder: String) -> Bool {
        FolderNames.contain(in: folder, isMark)
    }

    /// Whether there is code in a folder that no such file marks, or somebody has described it. Not far below, and not
    /// among thousands of other files: then it is something else that happens to hold some code. Projects can lie
    /// deeper, because people sort them into folders.
    static func isCode(in root: String, depth: Int = 3, projectDepth: Int = 6, limit: Int = 2000) -> Bool {
        var folders = [(url: URL(filePath: root, directoryHint: .isDirectory), level: 1)]
        var seen = 0
        var next = 0
        while next < folders.count {
            let (folder, level) = folders[next]
            next += 1
            let files = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey])
            for file in files ?? [] {
                seen += 1
                guard seen <= limit else { return false }
                let name = file.lastPathComponent
                if isMark(name) { return true }
                if name.hasPrefix(".") { continue }
                if level <= depth && code.contains(file.pathExtension.lowercased())
                    || (level == 1 && descriptions.contains(name.lowercased()))
                {
                    return true
                }
                let isFolder = try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory
                if level < projectDepth, isFolder == true { folders.append((file, level + 1)) }
            }
        }
        return false
    }

    private static func isMark(_ name: String) -> Bool {
        guard let dot = name.utf8.lastIndex(of: UInt8(ascii: ".")) else { return names.contains(name) }
        return names.contains(name) || extensions.contains(name[name.utf8.index(after: dot)...].lowercased())
    }
}
