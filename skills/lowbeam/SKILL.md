---
name: lowbeam
description: Changes the status line below the input field, which is Lowbeam. Use it whenever the user wants another look, other lines, another order, other colors or no icons there, or asks what the status line can do.
argument-hint: "[what you want, such as: only context and limits, no icons]"
allowed-tools: Bash(~/.claude/bin/lowbeam --choices:*), Bash(~/.claude/bin/lowbeam --set:*), Bash(~/.claude/bin/lowbeam --reset:*)
---

The user wants to change their status line. What they have said about it, if anything: $ARGUMENTS

This is what can be chosen, and how it is now:

!`~/.claude/bin/lowbeam --choices`

If there is only a note here that commands are disabled, run this one yourself: `~/.claude/bin/lowbeam --choices`

If they have not said what they want, tell them in a few plain sentences what can be changed, give three examples of what they could say, and stop.

1. Make each choice with `~/.claude/bin/lowbeam --set NAME VALUE`. Put a value with spaces or signs in single quotes: `--set lines 'context, limits, cost'`, `--set colors '{"good": "#4C8DFF", "limitGood": "#2F6FE0"}'`. A choice replaces all that was there under this name, so say again what has to stay.
2. `--reset NAME` makes one choice as usual again, and `--reset` alone everything that they can see.
3. The limits have colors of their own: `limitGood`, `limitWarning`, `limitCritical`. Everything else goes by `good`, `warning` and `critical`: the context, the changes, the checks and the arrival. When the user names one color for both, choose two shades of it that can be told apart, and that are easy to read on their window.
4. `topics`, `suggestions` and `upgrades` are the ideas: what Claude itself says in the status line. To turn them on, set `topics` to `haiku` and the other two to `sonnet`, unless the user names other models; to turn them off, set all three to `off`. They cost some cents an hour, and `suggestions` and `upgrades` 10 to 25 cents each when a project is opened for the first time. Say so when you turn them on.
5. The status line changes by itself within seconds. Say in one or two sentences what is different now, and how to get it back.

If the text above says that `config.json` is not valid JSON, read that file, put right what is wrong with its JSON and nothing else, and go on from there.

What cannot be chosen, say so plainly. Change nothing else: not `settings.json`, and no other file of Lowbeam.
