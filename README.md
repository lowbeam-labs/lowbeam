# Lowbeam

[![Tests](https://github.com/lowbeam-labs/lowbeam/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/lowbeam-labs/lowbeam/actions/workflows/tests.yml)

A status line for [Claude Code](https://code.claude.com/docs/en/overview) on the Mac. At a glance it says where you are,
what Claude is doing and when it will be done, how much room is left in the context, whether you will hit a limit, and
what all of it costs.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/dark.png">
  <img src="docs/light.png" alt="Twelve lines, each with an icon, a label and its numbers in color">
</picture>

<details>
<summary>The same as text</summary>

```
📁 weather-app  🌿 main – 5 staged, 8 unstaged, +3 −1 files, +212 −48 lines, 2 not pushed           🧠 Opus 5.6 (high effort)
🔀 PR #142      approved, +1,204 −310 lines                                                         ✅ CI passing
💬 Rain cards – Run the unit tests (1m 12s)                                                         👥 3 agents running, longest 4m 12s
🏁 Done by      8:45 AM (in 45m) – 7 of 12 screens done, 9m each                                    🕐 47m in this session
📊 Context      [█████░░░░░] 59% – 387K of 967K left, +3K/min, full in 2h 23m, compacted 7 times    💾 94% cache hits, $49.42 saved
⏳ 5-hour limit [████░░░░░░] 48% – on track for 84%, resets in 2h 10m                               🟢 API ok, 14s per answer
⏳ Weekly limit [████░░░░░░] 41% – on track for 72%, resets in 3d 1h                                🔄 limits updated 7:58 AM
💰 Cost         $12.85 this session / all sessions: $31.40 today, $310.20 this month                ⚡ This session: 820K tokens/min
🌐 All sessions 3 open, 2 at work, 24 agents running                                                ⚡ All sessions: 18.6M tokens/min
🧰 Skills used  swiftui, code-review, swift-testing, simplify                                       🔧 412 commands, 38 edits in this session
💡 Build next   offline mode, so that saved places and their last forecast open without a connection
🚀 AI upgrade   /doctor prompt-audit now checks saved notes, so rules that make Claude write worse can be found (new today)
```

</details>

The low beam of a car is the light that is always on: it shows the next stretch of the road and blinds nobody. This one
shows you

- **when Claude will be done**, and how it knows that: `7 of 12 screens done, 9m each`, or how long similar requests
  took;
- **whether you will hit a limit** before it resets, and when, at your own pace;
- **when it is time to compact**: how much room is left, how fast it fills up, and what the cache saves you;
- **what all your sessions do together**: how many are open and at work, and what they cost today and this month;
- **what to do next**: what is worth building next in this codebase, and the one new thing from the world of AI that
  would help most with it. [Two commands](#what-to-do-next) make a plan of the first and set up the second.

Whatever you would rather have another way, [say so in your own words](#make-it-yours): which lines there are, in which
order, with which colors.

It is a small native program that starts, prints its lines and ends, all within a few hundredths of a second. It needs
nothing but Claude Code. What it keeps is on your Mac, and nobody but Claude is told [any of it](#your-data).

## Install

Run this in Terminal:

```sh
curl -fsSL https://github.com/lowbeam-labs/lowbeam/releases/latest/download/install.sh | zsh
```

Every session shows it within seconds, also those that are open. You need a Mac with macOS 14 or later, with an Apple or
an Intel processor, and [Claude Code](https://code.claude.com/docs/en/setup) 2.1.336 or later. Windows and Linux are not
supported.

The installer asks one question: whether Claude itself may say what a session is about, what is worth building next, and
what is new in the world of AI that would help most. That costs [some cents an hour](docs/guide.md#cost), and 20 to 40
cents when you open a project for the first time. All of it counts toward your plan or your bill. Press Return for yes,
or type `n` for no. You can change your mind at any time.

| To | Do this |
|---|---|
| get a newer version | run the first line again |
| remove it | run `~/.claude/bin/lowbeam --uninstall`. The status line that you had before, if any, is back then. What it has kept stays in [its folder](#your-data) until you delete that |
| install it without a question, such as in a script | put `-s -- --with-ideas` or `-s -- --without-ideas` behind `zsh`. What you have turned off stays off with the first one |
| start every new session at the highest effort | put `-s -- --highest-effort` behind `zsh`, and open a new Terminal window, see [Effort](docs/guide.md#effort) |
| have it with settings in another folder | put `CLAUDE_CONFIG_DIR=~/.claude-work`, or whatever folder it is, in front of `zsh`, also to get a newer version, and in front of `~/.claude/bin/lowbeam --uninstall` to remove it there |
| look at everything first | get `lowbeam.zip` from the [latest release](https://github.com/lowbeam-labs/lowbeam/releases/latest), unpack it, and run `zsh install.sh` in its folder |
| build it yourself | clone this repository and run `./install.sh` in it. That needs Swift 6.2 or later, which comes with Xcode 26 and its command line tools |

The installer puts the program into `~/.claude/bin`, and the commands `/lowbeam`, `/build-next` and `/ai-upgrade` into
`~/.claude/skills`. In `~/.claude/settings.json` it sets `statusLine` and adds one hook to eight events, see [How it
works](docs/how-it-works.md). Every other character in that file stays as it is, and a copy of it as it was goes into
the folder with [your data](#your-data) first. When Claude Code is too old, when your settings cannot be read, or when
something of yours has the name of one of these files, the installer says so and changes nothing.

GitHub builds every release from the code that you see here and signs a proof of that: `gh attestation verify
lowbeam.zip --repo lowbeam-labs/lowbeam`. The program is not notarized by Apple, so macOS does not let you open it by
hand after a download with a browser. The installer makes a copy of it that starts.

## What to do next

The last two lines say what is worth building next in the project that you work in, and which news from the world of AI
would help most with it. Two commands in Claude Code go on from there:

| You type | What happens |
|---|---|
| `/build-next` | Claude makes sure that the idea is not there yet, and plans it: what your users get, the smallest version worth shipping, which files change, and how each change is tested. It builds nothing before you agree |
| `/build-next only for saved places` | the same, with what you have to say about it |
| `/build-next no` | the line looks for another idea, and this one does not come back. It also goes on to the next one when Claude has built it |
| `/ai-upgrade` | Claude checks the news and explains it: what gets better here, what it costs, what it can do on your Mac, and how to undo it. It sets nothing up before you agree |
| `/ai-upgrade no` | the line looks for something else, and this one does not come back in any project |

Both work without these lines, too, for example when you have said no to the ideas. Then Claude looks for something once
you type the command.

## Make it yours

Type `/lowbeam` in Claude Code and say how you want it:

```
/lowbeam show only the context, the limits and the cost
/lowbeam no icons, and blue instead of green
/lowbeam everything as it was at first
```

Claude makes the change, and you see it within seconds. In Terminal, the same goes with a command, such as
`~/.claude/bin/lowbeam --set lines "context, limits, cost"`. `--choices` tells what there is. `--reset` makes everything
look as usual again and leaves what Claude says as you have chosen it, and `--reset icons` does that with one choice.

All of it is in `~/Library/Application Support/lowbeam/config.json`, which comes with your first choice and which you
can also change by hand. What is left out there is as usual, and when something in it makes no sense, the status line
says so. Here some lines are chosen, without icons and with a blue instead of the green, and Claude says what a session
is about and what is worth building next:

```json
{
  "lines": ["project", "work", "done by", "context", "limits", "cost", "build next"],
  "icons": false,
  "colors": {"good": "#4C8DFF", "limitGood": "#2F6FE0"},
  "topics": "haiku",
  "suggestions": "sonnet"
}
```

| Choice | What it can be | Left out |
|---|---|---|
| `lines` | the lines from top to bottom: `project`, `pull request`, `work`, `done by`, `context`, `limits`, `cost`, `all sessions`, `skills used`, `build next`, `ai upgrade`. What is on none of them is not looked up and costs nothing | all of them in this order |
| `rightSide` | `false` for a left side alone | `true` |
| `icons` | `false` for words alone | `true` |
| `height` | how many lines there are at most, up to half of the window | three tenths of the window, and more in a low one |
| `palette` | `"dark"` or `"light"`, for a window of that kind | goes with the theme of Claude Code |
| `colors` | colors of your own for `text`, `quiet`, `model` and `branch`, for the limits `limitGood`, `limitWarning` and `limitCritical`, and for everything else, such as the context, the changes and the arrival, `good`, `warning` and `critical` | those of the palette |
| `topics` | the model that says what a session is about, or `"off"` | `"off"`, and the session goes by its name |
| `suggestions` | the model that says what is worth building next, or `"off"` | `"off"` |
| `upgrades` | the model that looks for what would help most from the world of AI, or `"off"` | `"off"` |
| `repoNames` | other names for repositories and folders, such as `{"ios-sunny": "weather-app"}` | the names that they have |

## When something is missing

`~/.claude/bin/lowbeam --demo` prints examples of all lines. When that works, the program does, and the reason is one of
these:

| You see | What to do |
|---|---|
| no status line at all | Claude Code shows one only in a folder that you trust, and never with `disableAllHooks` in your settings. A project can have a status line of its own, which comes first, and [so can a company](docs/guide.md#in-a-company) |
| no `/lowbeam` | some companies allow [no skills of your own](docs/guide.md#in-a-company). `~/.claude/bin/lowbeam --choices` says how to choose without it |
| no `Build next` and no `AI upgrade` | type `/lowbeam turn on the ideas`. When the last try has failed, `~/.claude/bin/lowbeam --suggest` or `--scout` says why, in the folder of the project |
| `Usage` in place of the limits | the account pays by use, see [Plans](docs/guide.md#plans). If `/usage` does show limits, unset `ANTHROPIC_API_KEY` when you have declined that key, and see whether `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` is set |
| no line for the pull request, or none of its checks | it needs GitHub's own program: `gh auth status` says whether that is there and signed in. For GitLab it needs `glab`, see [Pull requests](docs/guide.md#pull-requests) |
| no changes behind the branch | after an update of Xcode, and in a very large repository, they come some seconds later. In another repository than the one you started Claude in, there are none when its settings name programs, see [Changes](docs/guide.md#changes). Without git, only the name of the branch is known: `xcode-select --install` gets it |
| `config.json is not valid JSON` | type `/lowbeam put my choices right`, or `~/.claude/bin/lowbeam --reset` in Terminal, which keeps a copy of the file |
| colors that are hard to read | the theme of Claude Code does not go with your window. Choose another one with `/theme`, or type `/lowbeam my window is light` |
| fewer lines than above | the window is low, see [What it says](docs/guide.md#what-it-says). `/lowbeam always show all lines` gives them half of it |

## Your data

Everything the status line keeps is in `~/Library/Application Support/lowbeam`, and nothing of it in the folder of the
project: the configuration, what the sessions have cost, what was counted in them, what they are about, the limits, the
price list, the suggestions, the AI upgrades and the lists they come from, the effort levels, and backups of the files
that the installer has changed. What belongs to a session is deleted once you have used Claude Code on 60 other days
since. What git and GitHub have said a moment ago is in `~/Library/Caches/lowbeam`.

Only former suggestions and AI upgrades leave your Mac: Claude is told them, so that it does not repeat them. What needs
Claude, such as a suggestion, goes to Claude, as in every session. Apart from that, the status line gets four things
from the network, always in the background: six public pages with [AI news](docs/guide.md#ai-upgrades), the public price
list of the models, what GitHub knows about your pull request, which its own program asks for with your sign-in, and
your limits where Claude Code does not tell a status line of them, [as on Team and Enterprise](docs/guide.md#plans). For
those it has Claude Code ask, in the same way.

## More about it

| | |
|---|---|
| [What it says](docs/guide.md#what-it-says) | every line and every number, and what the colors mean |
| [Arrival](docs/guide.md#arrival) | how it knows when Claude will be done |
| [Limits](docs/guide.md#limits), [plans](docs/guide.md#plans) and [cost](docs/guide.md#cost) | what the estimates go by, and what it can know with your plan |
| [Suggestions](docs/guide.md#suggestions) and [AI upgrades](docs/guide.md#ai-upgrades) | where `Build next` and `AI upgrade` come from, and what they may read |
| [How it works](docs/how-it-works.md) | what happens in a refresh, in the hook and in the background |
| [Contributing](CONTRIBUTING.md) | bugs, ideas and changes, and how to build and test it |
| [Security](SECURITY.md) | how to report a weakness in private |

Made by Mohammad Sameer, and published under the [MIT License](LICENSE).

Lowbeam is an independent project. It is not made, endorsed or supported by Anthropic. Claude is a trademark of
Anthropic.
