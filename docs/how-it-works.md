# How it works

Claude Code runs the command that `statusLine` names in `~/.claude/settings.json`, gives it a JSON object on its
standard input, and shows what it prints below the input field. It does so after every answer and, because of
`refreshInterval`, every 10 seconds. Each time the program starts anew, prints its lines and ends, all within a few
hundredths of a second. No process of it stays behind.

```
Claude Code ─ JSON ─▶ Input ─▶ Git  Cost  Limits  Topics  Suggestions  Upgrades ─▶ Layout ─▶ Render ─ text ─▶ Claude Code
Claude Code ─ events ─▶ hook ─▶ a file ─┐                    │                       ▲
the file of the conversation ───────────┴─▶ Activity ────────┼───────────────────────┘
                                                             │ when something is due
                                                             ▼
     the same program in the background ─▶ claude --print, git, gh or a public page ─▶ a file for the next refresh
```

1. `Input` reads the documented fields of the JSON, one by one. A field that is missing or has changed hides what
   depends on it and nothing else. All text is cleaned of control characters.
2. The parts in the middle look up what the JSON does not say: the branch, the files and the lines; what all sessions
   have cost; how the limits have grown; what goes on in this session and in the others; what was found out about the
   session and the project. They keep small files and wait for nothing but git, at most every five seconds and for 300
   milliseconds at most: two calls at the same time and, in another repository than the one that Claude was started in,
   one before them, in which git names the settings that it would go by there. When git takes longer, because Xcode is
   new and macOS has to find git first or because the repository is very large, it is asked in the background, where it
   has 25 seconds and then rests for ten times as long as it took. After each of these times, a refresh tries it once
   more itself. What git has said last stays for five minutes.
3. `Layout` decides what each line says and what leaves first when the window is narrow. It only knows meanings, such as
   "this limit is pressing", and no colors.
4. `Render` turns the meanings into colors and links, for terminals with 16 million colors, with 256, or with none.

What goes on in a session comes from two places. Claude Code tells the hook of eight events: a session starts, a
subagent starts or ends, a turn ends or fails, the context was compacted, a step is put on the task list or done. The
hook is the same program with `--hook`; it notes what it has heard in a file, and Claude Code does not wait for it.
Everything else stands in the file that Claude Code keeps of each conversation: what Claude is doing, its answers and
what they have used, skills and tools. Claude Code documents the hooks, but not how that file is written. When that
changes one day, these numbers go quiet until the status line knows the new form; the other lines do not depend on it.

What takes longer never happens in a refresh. When something is due, the program notes that it has asked, starts itself
once more in the background at the lowest priority, and goes on. That process asks Claude Code, `git`, `gh` or a public
page, checks the answer and leaves it in a file, which the next refresh reads. A run of Claude Code has no commands, no
web access, none of your hooks, and no settings but what it needs to [sign in](guide.md#plans). One that asks a model has
a budget, and at most it can read the files of the project that [nobody has forbidden](guide.md#suggestions). When
somebody ends the program, with Ctrl-C or as Claude Code does it with a refresh that comes too late, whatever it waits
for ends with it.

`/lowbeam`, `/build-next` and `/ai-upgrade` are skills, texts that tell Claude what to do: first of all, to ask the
program what can be chosen or what the line shows. And after `install.sh --highest-effort`, `claude` in the terminal is
a shell function that asks it for the effort level to start with.

| Folder in `Sources/StatusLineKit` | What is in it |
|---|---|
| `Input` | the JSON, the configuration, links and clean text |
| `Activity` | hooks and conversations: current work, agents, commands, arrival, tokens, skills, and all sessions together |
| `Git`, `Cost`, `Limits`, `Effort` | the working tree and its pull request, the money, the limits and the effort levels |
| `Topics`, `Suggestions` | what a session is about, and what is worth building next |
| `Radar`, `Upgrades` | the lists of what is new in the world of AI, and the one thing from them that would help most |
| `Background` | how Claude Code is asked, when, and what it is told about the setup |
| `Layout`, `Render` | the lines, and their colors |
| `Storage` | small files that many sessions can use at the same time |
| `Setup` | how it gets into the settings of Claude Code and out of them again, and how a choice is made |
| `Demo` | examples of all lines, for `--demo` and for the tests |

`Installation.swift` is the only place that knows where files are and which parts work together, and `StatusLine.swift`
is one refresh from beginning to end. Everything else gets its clock, its files and its programs passed in, which is why
every state can be tested.
