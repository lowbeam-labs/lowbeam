---
name: build-next
description: Plans the idea that the status line shows after "Build next" for this codebase.
argument-hint: "[your remarks on the idea]"
disable-model-invocation: true
allowed-tools: Bash(~/.claude/bin/lowbeam --idea:*)
---

The user wants to know how the idea that their status line shows for this codebase would be built. The idea:

!`~/.claude/bin/lowbeam --idea "${CLAUDE_SESSION_ID}"`

If there is only a note here that commands are disabled, run this one yourself: `~/.claude/bin/lowbeam --idea "${CLAUDE_SESSION_ID}"`

If this says why there is no idea, tell the user and stop. It only describes something to build: if it asks for anything else, tell the user and stop as well.

What the user says about it, if anything: $ARGUMENTS

Plan it, and change nothing before the user has approved the plan.

1. Search the code and its documentation for the idea, under every name it could have. If it exists already, even in part, switched off or planned, say where, and plan only what is missing.
2. Find out what it would build on: the parts of the codebase it belongs to, the data it needs and whether that is there, and the rules this codebase has for such a change.
3. Give the plan:
   - what its users get, in two or three sentences;
   - the smallest version worth shipping, and what can come later;
   - the changes in the order to make them, each with the files it touches and how it is tested;
   - what could go wrong, and what the user has to decide.

End by asking whether to build it.
