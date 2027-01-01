# Security

Please report a weakness in private, with [Report a
vulnerability](https://github.com/lowbeam-labs/lowbeam/security/advisories/new) on GitHub, and not in an issue, which
everybody can read. Fixes come with the newest version, and older ones get none.

What to look for:

- **Text from strangers.** Names of files, branches, sessions, pull requests and models, and everything in a
  conversation or a repository can come from somebody else. None of it may start a program, send control characters to
  the terminal, or get out of the folder that Lowbeam keeps its data in.
- **Folders of strangers.** Git starts programs that the settings of a repository name. In a repository other than the
  one that somebody has started Claude in, it is asked only when they name none, and no program is ever looked for in
  the folder that a session is in.
- **Keys.** No key may be written down, printed, or named in the arguments of a program, where others on the Mac could
  read it.
- **What Claude may read.** A run for a suggestion reads the files of a project. What is forbidden in the settings, and
  files that usually hold keys, must stay closed to it.
- **Your settings.** The installer may change nothing but what the [README](README.md#install) says, and `--uninstall`
  has to take exactly that away again.

What the program does on a Mac: it reads what Claude Code hands to it, the settings of Claude Code and the file of the
conversation, asks `git` and `gh`, and fetches [a few public pages](README.md#your-data). It also starts `claude` in the
background, with the helpers that your settings name for signing in: to ask for [your limits](docs/guide.md#plans), and
for ideas, if you want them. For an idea, it hands it the last messages of the session, your `CLAUDE.md`, what Claude
has saved about the project, and the names of what you have set up. It needs no rights of an administrator, the
installer says no to `sudo`, and no process of it stays behind.
