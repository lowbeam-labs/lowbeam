#!/bin/zsh
# Times the installed status line as Claude Code runs it: the command from settings.json, in a shell, with JSON on its
# standard input, in a session with a long conversation and twenty agents at work. In 100 runs, a little has been added to
# the conversation since the last look. In 100 more, everything is new: the session, its conversation and what git says.
# usage: benchmark.sh [repository for git to look at]
set -euo pipefail
zmodload zsh/datetime

directory=${1:-$PWD}
command=$(/usr/bin/python3 -B -c 'import json, sys; print(json.load(open(sys.argv[1]))["statusLine"]["command"])' \
  $HOME/.claude/settings.json)

# A home of its own, so that made-up sessions leave nothing in the real one. Its PATH has git but not Claude Code, so
# that none of them can ask for a suggestion; the codebase has one already.
scratch=$(mktemp -d)
trap 'rm -r $scratch' EXIT; trap 'exit 130' INT TERM
mkdir -p $scratch/.claude/bin
ln -s $HOME/.claude/bin/lowbeam $scratch/.claude/bin/lowbeam
data="$scratch/Library/Application Support/lowbeam"
suggestions="$data/codebases$(git -C $directory rev-parse --show-toplevel)"
mkdir -p $suggestions
print '{"suggestions": "sonnet"}' > $data/config.json
print "offline mode, so that saved places and their last forecast open without a connection" > $suggestions/suggestions.txt

# Some megabytes of a conversation, and what the agents have written so far, as Claude Code keeps it.
now=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
earlier=$(date -u -v-1H +%Y-%m-%dT%H:%M:%S.000Z)
words=${(r|1400||the tests of the map pass again and |):-7 of 12 files are done, }
printed=${(r|5600||Sources/Map/Tiles.swift: ok |):-}
usage='"usage": {"input_tokens": 5, "cache_read_input_tokens": 100000, "output_tokens": 300}'
steps() { # steps <name> <number> <time> : so many answers, each with a tool and what that has printed
  repeat $2; do
    ((++step))
    print -r -- "{\"type\":\"assistant\",\"message\":{\"id\":\"$1-$step\",\"stop_reason\":\"tool_use\",$usage,\"content\":[" \
      "{\"type\":\"text\",\"text\":\"$words\"},{\"type\":\"tool_use\",\"id\":\"$step\",\"name\":\"Bash\",\"input\":{}}]}," \
      "\"timestamp\":\"$3\"}"
    print -r -- "{\"type\":\"user\",\"message\":{\"content\":[{\"tool_use_id\":\"$step\",\"type\":\"tool_result\"," \
      "\"content\":\"$printed\"}]},\"timestamp\":\"$3\"}"
  done
}
integer step=0
mkdir -p $scratch/talk/subagents
steps main 440 $earlier > $scratch/talk.jsonl
for agent in {1..20}; do steps $agent 36 $now > $scratch/talk/subagents/agent-$agent.jsonl; done
agents=$(printf ', {"id": "%s", "type": "subagent"}' {1..20})

meet() { # meet <session> : tells of the agents that are at work in it
  print -r -- "{\"session_id\": \"$1\", \"hook_event_name\": \"Stop\", \"background_tasks\": [${agents#, }]}" \
    | HOME=$scratch $scratch/.claude/bin/lowbeam --hook
}

run() { # run <session> : sets took, in seconds
  print -r -- "{
    \"session_id\": \"$1\", \"transcript_path\": \"$scratch/talk.jsonl\",
    \"workspace\": {\"current_dir\": \"$directory\", \"repo\": {\"host\": \"github.com\", \"owner\": \"a\", \"name\": \"b\"}},
    \"model\": {\"display_name\": \"Opus\"}, \"effort\": {\"level\": \"high\"},
    \"context_window\": {\"used_percentage\": 58, \"total_input_tokens\": 580000, \"context_window_size\": 1000000},
    \"rate_limits\": {
      \"five_hour\": {\"used_percentage\": 62, \"resets_at\": $((EPOCHSECONDS + 7800))},
      \"seven_day\": {\"used_percentage\": 41, \"resets_at\": $((EPOCHSECONDS + 259200))}
    },
    \"cost\": {\"total_cost_usd\": 4.27, \"total_duration_ms\": 2820000}
  }" > $scratch/input
  local start=$EPOCHREALTIME
  HOME=$scratch PATH=/usr/bin:/bin COLUMNS=140 COLORTERM=truecolor /bin/sh -c $command < $scratch/input > $scratch/output
  took=$((EPOCHREALTIME - start))
}

report() { # report <name> <seconds of 100 runs>
  local -a sorted=(${(f)"$(print -l -- $@[2,-1] | sort -g)"})
  printf '%s  p50 %.1f ms  p95 %.1f ms  max %.1f ms\n' $1 $((sorted[50] * 1e3)) $((sorted[95] * 1e3)) $((sorted[100] * 1e3))
}

typeset -F took
typeset -a warm cold
meet same
run same
for i in {1..100}; do steps main 1 $now >> $scratch/talk.jsonl; run same; warm+=$took; done
for i in {1..100}; do meet new-$i; run new-$i; cold+=$took; done
report warm $warm
report cold $cold
# The last output, so that it can be seen that everything was there to be timed.
cat $scratch/output
