---
name: lowbeam
description: Changes the status line below the input field, which is Lowbeam. Use it whenever the user wants another look, other lines, another order, other colors or no icons there, or asks what the status line can do.
argument-hint: "[what you want, such as: only context and limits, no icons]"
allowed-tools: Bash(~/.claude/bin/lowbeam --choices:*), Bash(~/.claude/bin/lowbeam --set lines:*), Bash(~/.claude/bin/lowbeam --set rightSide:*), Bash(~/.claude/bin/lowbeam --set icons:*), Bash(~/.claude/bin/lowbeam --set height:*), Bash(~/.claude/bin/lowbeam --set palette:*), Bash(~/.claude/bin/lowbeam --set colors:*), Bash(~/.claude/bin/lowbeam --set repoNames:*), Bash(~/.claude/bin/lowbeam --reset:*)
---

The user wants to change their status line. What they have said about it, if anything: $ARGUMENTS

Before anything else, run `~/.claude/bin/lowbeam --choices` exactly as it stands here. It says what can be chosen, and how it is now.

If they have not said what they want, tell them in a few plain sentences what can be changed, give three examples of what they could say, tell them that `/build-next` plans what is shown after "Build next" and `/ai-upgrade` explains and sets up what is shown after "AI upgrade", and stop.

1. Make each choice with `~/.claude/bin/lowbeam --set NAME VALUE`. Put a value with spaces or signs in single quotes: `--set lines 'context, limits, cost'`, `--set colors '{"good": "#4C8DFF", "limitGood": "#2F6FE0"}'`. A choice replaces all that was there under this name, so say again what has to stay.
2. `--reset NAME` makes one choice as usual again, and `--reset` alone everything that they can see.
3. The limits have colors of their own: `limitGood`, `limitWarning`, `limitCritical`. Everything else goes by `good`, `warning` and `critical`: the context, the changes, the checks and the arrival. When the user names one color for both, choose two shades of it that can be told apart, and that are easy to read on their window.
4. `topics`, `suggestions` and `upgrades` are the ideas: what Claude itself says in the status line. To turn them on, set `topics` to `haiku` and the other two to `sonnet`, unless the user names other models; to turn them off, set all three to `off`. Do that for all three in one command, with `&&` between them, because the user can be asked whether they want it. They cost some cents an hour, and `suggestions` and `upgrades` 10 to 25 cents each when a project is opened for the first time. Say so when you turn them on. What is on none of the lines costs nothing, whatever is set here.
5. The status line changes by itself within seconds. Say in one or two sentences what is different now, and what the user can type to get it back, such as `/lowbeam show all lines again`.

If a command says that `config.json` is not valid JSON, read that file, put right what is wrong with its JSON and nothing else, and go on from there.

What cannot be chosen, say so plainly. Change nothing else: not `settings.json`, and no other file of Lowbeam.
