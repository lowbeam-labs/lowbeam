# Guide

What [Lowbeam](../README.md) shows, and where it knows that from.

## What it says

The right side always begins in the same column. In a narrow window, details on the left side make room for it first.
Where that is not enough, it gives way, and after that more of the left side leaves. The status line has three tenths of
the height of the window, and in a low one up to nine lines, so that all but the skills and the other sessions is there
in the smallest usual window, 80 × 24, as well. When that is too little, the skills leave first, then the other
sessions, and the pull request moves into the first line. After that the AI upgrade and the suggestion leave, and at
last the current work, the arrival and the cost. The project, the context and the limits stay, unless you want even
fewer lines. When you have [chosen the lines](../README.md#make-it-yours) yourself, those further down leave first. What
is wrong stays longer than what is fine: checks that have failed, conflicts, or an error of the API.

Green is what is good or was added, yellow is what is still open or asks for something soon, and red is what was
removed, has failed or asks for something now. The words always say the same as the color. The colors go with the theme
that you have chosen in Claude Code. When that is `auto` or one of your own, nobody tells whether the window is dark or
light, and the status line has colors that can be read on both.

A number about a session is about all of it, with its agents, and where that is not so, the line says it as long as
there is room for the words. The commands and edits are those of Claude itself, without its agents, and so are the
skills. The context and its cache are those of the conversation, which agents have no part in.

With `/login`, Claude Code begins to count the cost, the time and the lines of a session anew. From then on the line
says since when each number counts: `$1,234.50 this session since 8:15 AM`, but `123,456 commands since Nov 3`. When
Claude Code was cut off, for example by a crash of the Mac, it can go on from an older count when the session is
resumed. Then something is missing, and the line says `at least $12.85 this session`. When the same session is open in
two windows, each of them shows its own cost, its own time and what goes on in it.

Times are written as your Mac shows them, with AM and PM or with 24 hours. In terminals that can open links, the
project, the pull request and the AI upgrade are links; Terminal, the app of macOS, cannot.

| Shown | Meaning |
|---|---|
| light and deep shades | the context has the light ones and the limits have the deep ones, so that one look tells them apart |
| `5 staged, 8 unstaged` | files that are going to be in the next commit, and files with something that is not. A file can be both, and a new folder counts as one file. What git is told not to show is not counted (`status.showUntrackedFiles`). In a narrow window a star behind the branch stands for them |
| `+3 −1 files, +212 −48 lines not committed` | the files among them that are new and that are gone, and what differs from the last commit. Lines of a file that git does not know yet are not in it |
| `2 commits not pushed, 4 commits not pulled` | commits that only you have, and those that only the server has, as of the last fetch |
| `PR #142 approved, +1,204 −310 lines` | the pull request of the branch, its review and its size, and beside it its checks, see [Pull requests](#pull-requests) |
| `Rain cards` | what the session is about now, see [Topic](#topic) |
| `Run the unit tests (1m 12s)` | what Claude is doing at this moment, in its own words, and for how long. Otherwise it is `thinking`, or `waiting for` its agents, something in the background, the next round of a `/loop`, a usage limit to reset, your answer or you |
| `3 agents running, longest 4m 12s, 1 failed, 12 done` | the subagents of the session, and for how long the first of those at work has been at it. One that was stopped or cut off counts as failed |
| `Done by 8:45 AM (in 45m) – …` | an estimate, and always what it is based on, see [Arrival](#arrival) |
| `Completed 7:51 AM (9m ago) – took 28m` | Claude has finished what you have asked for, and nothing goes on for it anymore. The time counts from your message, with everything that was started for it in the background. When much of it was a wait for you or for a usage limit, or the Mac was asleep, it says how much |
| `Paused 7:51 AM (9m ago) – 2 of 5 steps done, after 28m` | Claude has ended its turn with something left: steps on its list or, with a model for `topics`, a count in its last words, such as "7 of 12 files" |
| `Paused until 9:30 AM (in 1h 30m) – then it goes on by itself` | a usage limit is reached, and Claude Code [waits for it to reset](https://code.claude.com/docs/en/interactive-mode#wait-for-a-usage-limit-to-reset). Or an error came in the way of a `/goal`, and it tries again |
| `Interrupted`, `Stopped` | you or the end of the program have cut it off, or an error has, such as a limit that Claude Code does not wait for |
| `47m in this session, +5,230 −1,940 lines written` | how long the session has been open so far, and the lines of code that Claude and its agents have written and taken away in that time, in whatever folder, committed or not. What a command writes is not in it. After `/login` it is `5h 36m since 8:15 AM`, and `open 5h 36m since 8:15 AM` when the session was closed for a while in between. In a narrow window it is `47m open` |
| `14s per answer` | how long the last ten answers took on average |
| `387K of 967K left until auto-compact (1M max)` | the room that is left in the context until Claude Code compacts it, and what the model can hold, see [Context](#context) |
| `+3K/min, full in 2h 35m` | how fast the context has grown since it was last compacted, within the last hour, and how long the room lasts at that pace |
| `94% cache hits, $49.42 saved since Jan 7` | the share of the prompts that came from the prompt cache, and what they would have cost more without it, see [Cost](#cost). Claude Code counts this anew every time a session is resumed |
| `cache cold` | the prompt cache has expired, so the next message costs more |
| `less than 1% used` | Claude Code reports whole percents, and this limit is at 0 |
| `on track for 72%` | the limit resets first, and at this pace so much of it is used by then |
| `runs out in 1d 2h based on your average usage since last Mon` | when a limit is used up at your average pace, see [Limits](#limits) |
| `63% of $500` | a spend limit says what it comes to |
| `Usage $310.20 this month – on track for $671 by Jan 31` | for an account without limits: what its sessions on this Mac have cost this month, and what that comes to by the end of it at your average pace, see [Plans](#plans) |
| `runs out in 2h 26m based on your last hour` | the same at the pace of the last hour, when that is faster |
| `API ok, limits updated 7:58 AM` | the API has answered, and that is how old the limits are; with several limits, one below the other. After half an hour it turns yellow, or later where they are looked up less often, and after an error it turns red and says which one. Without limits, it says when the last answer came |
| `no answer for 20m` | Claude has been waiting for an answer of the API for much longer than usual |
| `$12.85 this session / all sessions: $31.40 today, $86.05 since Jan 7` | what this session has cost, and what all sessions on this Mac have cost today and since the status line was installed; from the next month on it is `this month` |
| `This session: 820K tokens/min` | everything that has gone through the models in the last five minutes, for the session and its agents, also what came from the cache |
| `$21.30 an hour` | what the session costs in an hour at the pace of the last ten minutes |
| `All sessions: 18.6M tokens/min, $164.20 an hour` | the same for all sessions that are open on this Mac, this one included |
| `3 open, 2 at work` | the sessions on this Mac, and those in which Claude or an agent is doing something |
| `412 commands, 38 edits in this session, without agents` | what Claude has done itself since the conversation began. What its agents have done is not in it |

## Changes

The status line asks git what has changed, with the settings of your repository, as Claude Code does it, and neither
changes nor locks anything there. Those settings can name programs that git starts, such as a filter. So in any other
repository than the one you started Claude in, for example in one that Claude has only just downloaded, git is asked
only when its settings name none. Otherwise the line shows the name of the branch alone.

## Arrival

"Done by" says when Claude will be done with what you have asked for, and always on what evidence. The best there is
counts:

1. **Something was counted.** When Claude says how much of the work is done, such as "1,234 of 5,678 files", the status
   line measures how fast that number grows. Each time it says so again, the estimate gets better. Which count is about
   all of the work, and not just a part of it, is found out together with the [topic](#topic), so this needs a model for
   `topics`, and the status line checks that Claude has really said it. Work that stands still moves the time further
   away. The steps on Claude's own task list are counted, too, with those that an agent team adds to it, and one that is
   taken up again is not done anymore. Of a list that several sessions share with `CLAUDE_CODE_TASK_LIST_ID`, each of
   them only knows what was done in it. When both are known, the one that was counted more often says when Claude is
   done. What is left from an earlier request counts until nothing was done of it for three times the usual time of a
   step, and after that only when somebody goes on with it. Breaks do not count: the time until your next message, until
   you answer a question, until Claude goes on after a usage limit or another error, and while the Mac was asleep. When
   something went on in the background in that time, the pace of the other steps says how much of it most likely was
   work. A usage limit stops the agents, too, so that only commands can go on. An open permission prompt counts as work,
   because nothing says when it was answered. Newer models have the list in every session when
   `CLAUDE_CODE_ENABLE_TODO_TOOLS` is `1`, best under `env` in `~/.claude/settings.json`: then sessions that are open
   get it at once, too.
2. **Similar requests.** Otherwise it looks at earlier requests that had taken as long as this one so far. The time
   shown is when three of four of them were done: `9 of 12 similar requests took no longer`. It takes those of the same
   session or, with fewer than three, those of all sessions. How long each stretch of work took, the status line
   measures itself: from your message, or from the report of something in the background, to the last word of Claude,
   without the breaks. In a replay of thousands of real ones this promise held in 74% of the cases.
3. **A rough guess.** When fewer than three took this long before, it takes three times as long again, and at least
   three more minutes. The line says that this is a guess.

The color says whether that is normal. The time is green as long as it takes no longer than usual. It is yellow and
`slower than usual` when no more than one in four took this long, and red and `much slower than usual` when no more than
one in twenty did, the one at hand included. As long as there is too little to compare with, nobody can say that: then
it is yellow and a rough guess. For something that is counted, it is the step at hand that is compared with those before
it: from one and a half times their usual time on it is slower, and from three times on much slower.

When Claude is done but something still goes on for it, the line tells of that:

- **Agents and commands in the background** are compared with earlier ones, too: agents with those of the session, and
  commands, like requests, with those of the session first and then with those of all. When several are at work, the
  last one counts. In a replay of thousands of real commands, this promise held in 70% of the cases. A command can also
  be a server that never ends. So one that was started for this request is waited for, but after ten minutes only as
  long as earlier ones have taken that long, too. With one from before your last message, that goes from the beginning.
  Whatever goes on longer is taken for a server: the request counts as completed, and the line says what is `still
  running`.
- **The next round** of a `/loop` or of a scheduled task says when it begins. Claude Code starts most of them [a little
  late](https://code.claude.com/docs/en/scheduled-tasks#how-late-a-recurring-task-runs), but each as late as the one
  before it, and it says when the first one is going to be. Only where that is not known, or where the times are not
  evenly spaced, the line says how much later than its time a round can begin.
- **A usage limit** has a time at which it resets, and then Claude Code goes on by itself. Until then, the line says
  that Claude pauses. What comes in during that time is only written down. When it goes on, the estimate leaves the
  pause out. When you have called the wait off, or when Claude Code has not gone on five minutes after the reset, for
  example because the Mac was asleep for long, the line says that it is your turn. The same goes for the next try after
  an error with a `/goal`. A `/rewind` in the meantime goes unnoticed: it ends the wait, but Claude Code writes that
  down nowhere, so the line is wrong until your next message, or until five minutes after the reset.
- **Your answer** and news from something that is being watched have no time that anybody could know. Then it says what
  it depends on.

A hook that checks the work at the end of a turn, as `/goal` does, can send Claude on. While it checks, the line says
`Completed` already; when Claude goes on, the time goes on from your message.

## Context

Claude Code compacts a session a little before its window is full, because the summary needs room, too: at [about 967K
of 1M, or 367K of 400K](https://code.claude.com/docs/en/model-config#compaction-near-400k-on-a-1m-model). The
percentage, the bar, the room that is left and the time that it lasts all count to that moment. `autoCompactWindow` in
`~/.claude/settings.json` sets a smaller window for every model, and `/autocompact 400K` one for the model of the
session, which then comes first. Claude Code tells a status line which percentage of the window is used but not how
large it is, so a smaller one is worked out from that and from the tokens. When `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE` has
Claude Code compact earlier, that counts. When auto-compact is turned off in your settings, in those of the project or
in the environment, nothing is compacted, and everything counts to the end of the window. In the first moments of a
session nobody can tell where it is going to be compacted. Then the line says how much is used, and what the model can
hold.

## Topic

Claude Code names a session after its first message, which soon says little about it. With a model for `topics` in [your
choices](../README.md#make-it-yours), the status line shows what the session is about now: a run of Claude Code without
any tools reads the last 25 messages between you and Claude, and answers with a few words. It takes about five seconds
in the background and less than a cent, once after the first answer and then at most every ten minutes, when the
conversation has gone on.

## Sessions

Every window leaves a small file with its numbers at each refresh, and each adds up those of the last minute and a half.
So every terminal shows what all sessions do together, without asking any of them. A session that is open in two windows
counts as one.

An agent is at work from its start to its end, as Claude Code tells the hook. One that has not written anything for an
hour was cut off. The teammates of an [agent team](https://code.claude.com/docs/en/agent-teams) count, too, while they
work on something, and as done while they are idle. Those that have a pane of their own are sessions of their own: they
are among the sessions of this Mac, but not among the agents of the one that leads them.

A long conversation that the status line sees for the first time is counted in the background, which says `counting…`
until it is done: a file of 70 megabytes takes a second, one of several gigabytes a minute. After that, each refresh
only reads what is new.

A session that Claude Code does not save has no file to read. Its line for the current work has only its name and its
agents, and its arrival and its skills are `not known, as this session is not saved`.

## Pull requests

As long as the branch has an open pull request, it has a line of its own. Claude Code says which one it is and how its
review stands. Its size, whether it has conflicts and its checks come from GitHub's own program `gh`: at once when you
have pushed something, every minute while some checks are running or about to begin, and every five minutes otherwise.
When GitHub cannot be reached, what it has said last stays for an hour, and it is asked again after a minute, then after
twice as long each time, and at least every quarter of an hour. Without `gh` or a sign-in, nothing is said about them.
Of a merge request of GitLab, Claude Code only says whether it `can be merged`, and for that it needs `glab`, signed in
with `glab auth login`.

## Limits

The status line shows the limits that Claude Code reports for your account: the 5-hour limit, the weekly limit, or the
spend limit of your company, each in a line of its own. Some accounts have only one of them. A limit belongs to the
account, so all sessions share what they hear of it, and an idle one is up to date as well. When a limit is raised or
its use set back, for example after a change of your plan, the lower number counts from the next answer on, if it is
lower by three points or more: a smaller difference only means that an answer was late. Accounts that you use side by
side with `CLAUDE_CONFIG_DIR` are kept apart. Two logins in the same folder are told apart by when their limits reset.
Where those are [looked up](#plans), a new window can show the ones of the former login for a moment, and for ten
minutes at most.

Every limit that says when it resets has an estimate, and behind it stands what that goes by:

- Your average usage, nights and breaks included, since the limit began. When you have changed to another account in the
  middle of its week, it counts from your first use there, because the days before say nothing.
- Your last hour, when at that pace the rest is used up sooner: within five hours, or within a quarter of the time left.
  That is as if you worked like this for six hours of each day to come. In simulated weeks of all kinds of users, this
  rule was right most often.

An average needs half an hour of a 5-hour limit, and half a day of a weekly one. Until then it is too early for an
estimate, unless the last hour alone is reason enough to warn you.

## Plans

The status line works with every plan and every way to pay. What Claude Code tells it depends on that:

| Plan | Limits | Cost |
|---|---|---|
| Pro, Max, Ultra | the 5-hour limit and the weekly limit, from the first answer on | what the same use would cost on the API. The plan covers it, and usage credits what goes beyond |
| Team, and Enterprise with seats | the same two, shortly after the first answer, and the spend limit that your company has set for you, once you have spent some of it | the same |
| Enterprise that is billed by use, the API, Amazon Bedrock, Google Cloud, Microsoft Foundry | Claude Code tells of none. `Usage` says what this month has cost and where it is heading | an estimate at the list prices of Anthropic, if your company has not set others; what you pay can differ |
| a company with a [Claude apps gateway](https://code.claude.com/docs/en/claude-apps-gateway-spend-limits) | its spend limit, such as `63% of $500` | an estimate |

On Team and Enterprise, Claude Code [does not tell a status line of the
limits](https://code.claude.com/docs/en/statusline#available-data). When an answer has come without any, Lowbeam asks
for them with `/usage` in the background. That uses no model and costs nothing, but Claude Code reads all that it has
saved in the last week for it, which can take a minute. So Lowbeam asks only after a new answer, and once for all
sessions that sign in the same way. Then it waits ten minutes, or thirty times as long as it took. Limits of single
models are only in `/usage` itself.

`Usage` adds up the sessions of one account on this Mac since the month began, or since Lowbeam has first seen it at
work. Another account is not in it: one with another `CLAUDE_CONFIG_DIR`, or one that you reach in another way, such as
with a key instead of a login. Two logins or two keys that you use in turn count as one. What has no status line, such
as `claude -p`, is not in it either. The estimate goes by the average since then, nights and weekends included, and
needs half a day. A spend limit that your company has set for such an account is not in it, because Claude Code does not
tell of it. With a login, Lowbeam looks again after ten minutes, and then once an hour at most, whether there are
limits after all. With a key or a cloud there cannot be any, so nobody asks. When you have left out the cost, there is
no `Usage` either.

What runs in the background gets to Claude in the same way as the session that it is for: with your sign-in, with a key
or a cloud from the environment, with the key that `apiKeyHelper` or `awsCredentialExport` prints, with the headers of
`customHeadersHelper`, and with the names that `modelOverrides` gives the models. The settings of a project count as
they do in its sessions; Claude Code shows a status line only in a folder that you trust. What you start by hand, such
as `~/.claude/bin/lowbeam --suggest`, goes by your own settings alone. No key is ever written down or named in the
arguments of a program. Where `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` keeps the keys of the environment to Claude Code
itself, a sign-in, a helper or `env` in your own settings works.

Claude Code asks you once whether to use a key that is in `ANTHROPIC_API_KEY`. In the background it would use it without
asking, and you would pay for that. So when your sessions go by your plan although there is such a key, the runs in the
background leave it alone, too, and there are none before your first answer has shown which of the two it is. On Team
and Enterprise, Lowbeam cannot tell which it is, and goes by the key in the background: you pay for the ideas with it,
and the line says `Usage` in place of your limits. So unset a key that you have declined.

### In a company

The installer changes nothing but files in your own account, so it needs no administrator. But what a company has set
for Claude Code counts more than your own settings:

- `allowManagedHooksOnly` allows no status line but one of the company, and `disableAllHooks` turns off every one. When
  the company has set a status line itself, Claude Code shows only that. The installer says which of these it is, and
  only an administrator of the company can change it.
- `strictPluginOnlyCustomization` can lock skills, hooks or both. Without your skills there is no `/lowbeam`,
  `/build-next` or `/ai-upgrade`. `~/.claude/bin/lowbeam --choices` says how to choose in Terminal, and for the other
  two you can tell Claude in your own words: "Run `~/.claude/bin/lowbeam --idea` and plan what it says", or `--upgrade`
  to have that explained. Without your hooks, Lowbeam does not hear of steps on the task list, of work in the
  background and of errors of the API, it counts agents at work as done, and no new suggestion follows a compaction.
- `/lowbeam`, `/build-next` and `/ai-upgrade` have Claude run `~/.claude/bin/lowbeam`. You allow that by typing them,
  but Claude can ask before it turns on what costs something, and when something is settled later in the conversation.
  When only the permission rules of the company count (`allowManagedPermissionRulesOnly`), or your own ones say so, it
  asks every time. With the [sandbox](https://code.claude.com/docs/en/sandboxing) turned on, a choice has to be written
  down outside of it, which Claude does in a second try. Where that is not allowed, or no command at all, make your
  choices in Terminal. `/build-next` and `/ai-upgrade` find something without commands, too.
- `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` lets nothing be fetched but what Claude itself needs. Then nobody asks for
  the limits on Team and Enterprise, the status line does not say what the cache has saved or what GitHub knows about a
  pull request, and there are no AI upgrades.
- If your company allows only certain models, name one of them in [your choices](../README.md#make-it-yours). Otherwise
  Claude Code takes another one in the background, which can cost more.
- If your company measures Claude Code with [OpenTelemetry](https://code.claude.com/docs/en/monitoring-usage), each run
  that Lowbeam starts counts as a session.
- If your Mac only starts programs from a list, Lowbeam has to be on it by its hash, and again for every new version,
  because it has no Developer ID from Apple. The README says [how to check where it comes from](../README.md#install).

## Cost

Claude Code estimates what a session costs; on a subscription that is what the same use would cost on the API. The
status line adds the sessions up, and goes on with that when Claude Code counts a session anew. Only two windows with
the same session whose counts have begun within the same minute can be taken for one. It cannot know what was spent
before it was installed. So in its first month the total says since when it counts, and "today" appears from the second
day on. The runs for suggestions, topics and upgrades are in the totals, except for one that is stopped because it takes
too long, or with Ctrl-C: then nobody says what it has cost.

The status line itself costs nothing without a model in `config.json`, and nothing for a line that you have [left
out](../README.md#make-it-yours). With `haiku` for the topics and `sonnet` for the other two, as measured on a large
app:

| What | When | Cost |
|---|---|---|
| a topic | at most every ten minutes in each session, while it goes on | less than 0.1 cents, so half a cent an hour |
| a suggestion | after each compaction, whenever `/build-next` has settled one, once for a new project, and once for each session in a folder that is no project. As long as there is too little to go by, it is tried again, with longer and longer breaks | 10 to 17 cents |
| an AI upgrade | at most every six hours in each project, and only when something is new, but at once whenever `/ai-upgrade` has settled one | 9 to 24 cents, so 3 cents an hour |

So a project that you open for the first time costs 20 to 40 cents. After that, compactions decide what it comes to: a
quiet day costs a few cents an hour, and sessions that work through the night with many agents 20 to 30. With `haiku`
for the suggestions it is about a quarter of that.

What the cache has saved is worked out from what Claude Code says about it and from the official price list, which is
fetched once a day: the tokens that came from the cache at the price they would have had otherwise, less what it has
cost to put them there. It is about the conversation alone, without its agents. For a model that is not on the list, and
when the list could not be fetched for a month, nothing is said.

## Suggestions

There are none until [your choices](../README.md#make-it-yours) name a model for them, because they cost something. The
installer asks for that. A suggestion comes from a run of Claude Code, which counts toward your limits and your costs.
It can search and read the files of the project, and nothing else, and it works at medium effort. On a large app a run
took about a minute and 10 to 17 cents with `sonnet`, 1 to 2 cents with `haiku`; it is stopped at 50 cents.

What Claude may not read in your sessions, it cannot read there either: everything under `permissions.deny` in your
settings and in those of the project counts, and so does what you want to be asked about first, because there is nobody
to ask. Files that usually hold keys, such as `.env` and `*.pem`, are closed to it even if nobody has forbidden them.
Your hooks do not run there, so what only a hook forbids is not forbidden there. Nor does it know of rules that hold for
one session alone, such as those behind `--disallowedTools`.

A suggestion comes from the code of the project you work in, and keeps in mind what your own `CLAUDE.md` says. The first
one is looked for as soon as you open a project, and a new one whenever a session is compacted: Claude Code runs the
hook then, and the old one is shown until the new one is there. One that you have built or skipped goes at once. When a
run fails, the next one begins half an hour later at the earliest, then after twice as long each time. Each project has
its own suggestions, and former ones are not repeated.

A project that was just created has no code to go by. There it comes from what you tell Claude, starting with your first
message, and goes one step beyond what you ask for.

As long as there is no suggestion, the line says what that is waiting for:

| Line | Meaning |
|---|---|
| `finding an idea…` | one is being written: seconds in a small project, about a minute in a large one |
| `tell Claude what you want to build, and an idea follows` | there is no code yet that could tell, so your message does |
| `an idea follows in a few minutes` | the session has just asked for one for another project, and it does not pay for many at once. Or there is a key in `ANTHROPIC_API_KEY`, and the first answer has to show who [pays](#plans) |
| `the last try failed, another one follows` | `~/.claude/bin/lowbeam --suggest` says why, in the folder of the project |

A project does not have to be in git. What it is, the status line finds out like this:

1. In git it is the repository.
2. Elsewhere it is the folder with the project file, such as an Xcode project, `Package.swift` or `package.json`: the
   one you started Claude in, or one below it that the session is in.
3. Without one it is the folder you started Claude in, if there is code in it, or a `README` or `CLAUDE.md`.

Folders that hold all kinds of things are no projects: your home folder, Desktop, Documents, Downloads and the like,
whole disks, and hidden folders. Nothing in them is read. A session there has a suggestion of its own, which comes from
nothing but the conversation. A project in one of them is one.

- `/build-next` takes the suggestion that is shown and comes back with a plan for it. What you type after it is taken
  into account: `/build-next only for saved places`. Once it is built, the line looks for the next one, and
  `/build-next no` skips it. While one is being written, Claude waits up to 90 seconds for it. Where there is none, also
  because suggestions are turned off, it looks for an idea itself, in your session.
- `~/.claude/bin/lowbeam --suggest` writes a new one now, for the project whose folder you are in. Outside git, that has
  to be the top folder of the project.
- `codebases` in the [folder with your data](../README.md#your-data) has one file per project, the newest suggestion
  last. Delete the last line to go back to the one before it.

## AI upgrades

With a model for `upgrades` in [your choices](../README.md#make-it-yours), the last line shows the one thing from the
world of AI that would help most with the project you work in: a feature of Claude Code you do not use yet, a plugin, a
model for a certain job, or a new way of working. Claude looks at how the project is worked on and at what is said in
the session, and chooses from lists of what there is.

The lists come from six public pages: the release notes of Claude Code and of the Claude platform, the Claude blog,
Anthropic's own plugin marketplace with its numbers of installs, and the models of all makers on OpenRouter. They are
fetched again when they are three hours old, and news and models leave them after 30 days. What is from the last two
weeks comes first, then what many people use. The end of the line says which it is: `(new today)`, or `(118,419
installs)`.

What Claude chooses is checked before you see it: it has to be in the lists, it must not be a plugin that you have
already or have turned off, it was not shown before, and it must not contain a web address. A find stays until something
helps clearly more, for two weeks at most. Claude looks when you open a project and while you work in it, at most every
six hours but at once when you have settled the last find, and it costs nothing when nothing is new. A look took 15 to
30 seconds and 9 to 24 cents with `sonnet`; it is stopped at 50 cents.

- `/ai-upgrade` explains the find: what it is, what it costs and what it can do on your Mac. It sets it up once you
  agree, and then the line looks for the next one. `/ai-upgrade no` skips it. Either way it is not brought up again in
  any project. Where there is none, also because upgrades are turned off, Claude reads what is new in Claude Code and
  chooses something itself, unless nobody may fetch the lists.
- `~/.claude/bin/lowbeam --scout` looks now, for the project whose folder you are in. Outside git, that has to be the
  top folder of the project.

Your code and your messages go to Claude, as in every session, and to nobody else. The requests for the six pages say
nothing about you or your project. Claude is told what is set up already, by names alone, such as those of plugins and
commands, and never with a value. It also gets your own `CLAUDE.md` and what it has saved about the project itself, so
that it can leave out what you have ruled out.

Where there is no code, the find is about your setup in general. That one also stands in for a project that has none
yet. The line says `finding an upgrade…` the first time, and `the last try failed, another one follows` when there is
nothing to show and the last look came to nothing.

## Effort

The option `--highest-effort` of the [installer](../README.md#install) is for those who want every new session at `max`.
The settings of Claude Code take no level above `xhigh`, and the environment variable that does would switch off
`/effort`. So `~/.zshrc` reads `claude.zsh`, which starts `claude` with its own `--effort` option: a new session at
`max`, and `claude --resume ID` at the level that session was set to last. That goes for zsh, the shell of macOS, and
counts in every window that you open from then on. To take it back, delete the line with `claude.zsh` from the file that
the installer has named, which is `~/.zshrc` unless you keep the files of zsh somewhere else.

Claude Code forgets the level when a session ends; the status line remembers it. The line that Claude Code prints for
resuming a session repeats the level of its start, which does not count; a level that you type behind the ID does.
`/effort` works as usual in every session, and skills with a level of their own keep it.

Nobody can know the level beforehand with `claude --continue`, or with `claude --resume` alone or with a name. Such a
session starts at `max`, and that is its level from then on. `/clear` and `/resume` in a session go on at the level it
has. A single word, as in `claude hello`, is taken for a command like `claude update` and starts at the level of your
settings.
