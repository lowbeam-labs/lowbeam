# Contributing

Bugs, ideas and changes are welcome. Nobody but the maintainer can change this repository, so a change comes as a pull
request and gets in once the maintainer has approved it.

- **Something is wrong, or you have an idea:** [open an issue](https://github.com/lowbeam-labs/lowbeam/issues).
  Everybody can read it, so leave out what is private: a picture of the status line can show names, costs and what you
  work on. A weakness in security goes [another way](SECURITY.md).
- **You want to change something:** for more than a small fix, open an issue first, so that we agree on it before you do
  the work.

By sending a change you agree that it is published under the [MIT License](LICENSE). [How we treat each
other](CODE_OF_CONDUCT.md) goes for everything here.

## Build and test it

You need a Mac with Xcode 26 or later, or its command line tools. There are no other dependencies.

- `./release.sh` does all that GitHub does with a pull request on one Mac: it checks the style, runs all tests, builds
  the program for both kinds of processors and installs the package in an empty home folder. Only GitHub also tries the
  oldest Swift that it has to be built with.
- `swift test` runs the tests alone. `RECORD_SNAPSHOTS=1 swift test --filter SnapshotTests` records a change of the
  design.
- `Tests/installer.zsh` and `Tests/end-to-end.zsh` install the program in scratch home folders, use it with a stand-in
  for Claude Code, and remove it again. They take the one that is installed, or the one you name.
- `./install.sh` builds and installs it on your own Mac, and `~/.claude/bin/lowbeam --demo` prints examples of all lines
  in both palettes, `COLUMNS=60 …` at another width. `./benchmark.sh` times it.
- `swift docs/picture.swift` draws the pictures in the README anew, with the program that is installed or the one you
  name.

[How it works](docs/how-it-works.md) says where to find what.

## What a change needs

- A test that fails without it. Everything gets its clock, its files and its programs passed in, so every state can be
  tested.
- Words that say the same as before or better: short, and true in every case. The README and the [guide](docs/guide.md)
  change with them.
- Nothing that a refresh would have to wait for, and no process that stays behind.
- No dependency, and no request to the network but those that [the README names](README.md#your-data).

## Publish a version

Only the maintainer can do this.

1. Raise the number in `Sources/StatusLineKit/Setup/Version.swift`, commit and push it.
2. `git tag -s v1.1.0 && git push origin v1.1.0`. The first line of its message is a title, and what stands below that
   becomes the notes of the release.
3. GitHub tests and builds it on five kinds of Macs and signs a [proof of
   origin](https://docs.github.com/en/actions/concepts/security/artifact-attestations).
4. `./publish.sh v1.1.0` checks that proof and publishes exactly these files.
