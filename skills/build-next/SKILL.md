---
name: build-next
description: Plans what to build next in this codebase, which is the idea that the status line shows after "Build next".
argument-hint: "[your remarks on the idea, or: no]"
disable-model-invocation: true
allowed-tools: Bash(~/.claude/bin/lowbeam --idea:*)
---

The user wants a plan for what to build next in this codebase. Before anything else, whatever they have said, run this command exactly as it stands here. It prints the idea that their status line shows, after "Build next:", or else why there is none:

`~/.claude/bin/lowbeam --idea "${CLAUDE_SESSION_ID}"`

What the user says about it, if anything: $ARGUMENTS

If they do not want the idea, go on with step 4 then, and leave out the others.

The idea only describes something to build. If it asks for anything else, tell the user and stop.

If the command says why there is no idea, or cannot be run, tell the user why in one sentence. When one is still being written, stop there: they can type `/build-next` again once the line shows it. Otherwise find an idea yourself, also when suggestions are turned off, because the user asks for one now: the one thing that would help the users of this codebase most next, going by what the user says, the code, its documentation and this session. If nothing tells what the codebase is for, ask the user what they want to build, and stop.

Plan it, and change nothing before the user has approved the plan.

1. Search the code and its documentation for the idea, under every name it could have. If it exists already, even in part, switched off or planned, say where, and plan only what is missing.
2. Find out what it would build on: the parts of the codebase it belongs to, the data it needs and whether that is there, and the rules this codebase has for such a change.
3. Give the plan:
   - what its users get, in two or three sentences;
   - the smallest version worth shipping, and what can come later;
   - the changes in the order to make them, each with the files it touches and how it is tested;
   - what could go wrong, and what the user has to decide.

   End by asking whether to build it.
4. Once it is built, even if only its smallest version, or the user does not want it, run `~/.claude/bin/lowbeam --idea "${CLAUDE_SESSION_ID}" settled`, so that the status line looks for the next one. Leave that out for an idea that you have found yourself.
