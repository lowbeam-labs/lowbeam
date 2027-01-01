#!/bin/zsh
# Runs the program as Claude Code and the shell do, in a scratch home folder, with a stand-in for Claude Code.
# usage: end-to-end.zsh [program]      the installed one, if none is given

# All programs are started by the same process, which is no shell and has only just begun, like that of Claude Code in a
# new window. So a conversation that is older than this script was taken up again here.
window=(/usr/bin/perl -e 'exit(system(@ARGV) >> 8)')
[[ -n $IS_IN_WINDOW ]] || IS_IN_WINDOW=1 exec $window /bin/zsh $0 $@

program=${1:-$HOME/.claude/bin/lowbeam}
zmodload zsh/datetime zsh/system
started=$EPOCHSECONDS
scratch=$(mktemp -d)
trap 'rm -r $scratch' EXIT; trap 'exit 130' INT TERM
failed=0

home=$scratch/home data="$scratch/home/Library/Application Support/lowbeam" runs=$scratch/runs
mkdir -p $home/.claude/bin $home/Downloads/tool $data $runs $scratch/tools $scratch/{app,new,empty}/.git
mkdir -p $scratch/app/sources $scratch/plain $scratch/xcode/App.xcodeproj $scratch/xcode/App $scratch/scripts/daily
touch $scratch/scripts/daily/report.py $home/Downloads/{script.py,tool/Package.swift}
cp $program $home/.claude/bin/lowbeam
cp ${0:A:h:h}/claude.zsh $home/.claude/bin/claude.zsh
print '{"suggestions": "sonnet", "topics": "haiku"}' > $data/config.json
# Asked for a topic, it answers with one and keeps what it was given; asked for the limits, with what the test wants; asked
# for a suggestion, with the next idea. Otherwise it says what it was started with.
cat > $scratch/tools/claude <<STANDIN
#!/bin/sh
if [ "\$1" != --print ] && [ "\$1" != --version ]; then
  for argument in "\$@"; do printf '<%s>' "\$argument"; done
  exit
fi
case "\$*" in *'"why"'*)
  # Somebody looks for an upgrade: the first line in the lists that was not shown before, or whatever the test wants.
  number=\$(ls $scratch/looks | wc -l | tr -d ' ')
  { printf '%s\n' "\$PWD" "\$@"; cat; } > $scratch/looks/\$number
  [ -f $scratch/broken ] && exit 1
  if [ -f $scratch/answer ]; then answer=\$(cat $scratch/answer); else
    id=\$(cat "$data"/radar/lists/*.txt | sed -n "\$((number + 1))p" | cut -d' ' -f1)
    answer="{\"id\": \"\$id\", \"name\": \"thing\$((number + 1))\", \"suggestion\": \"thing\$((number + 1)) helps\", \"why\": \"because\"}"
  fi
  echo "{\"structured_output\": \$answer, \"total_cost_usd\": 0.02}"
  exit;;
esac
case "\$*" in --version) echo "2.1.355 (Claude Code)"; exit;; esac
case "\$*" in *'"topic"'*)
  cat >> $scratch/heard
  echo '{"structured_output": {"topic": "Rain map"}, "total_cost_usd": 0.001}'
  exit;;
esac
case "\$*" in *stream-json*)
  echo "\$(cat) with \$ANTHROPIC_CUSTOM_HEADERS" >> $scratch/usages
  cat $scratch/usage
  exit;;
esac
number=\$(ls $runs | wc -l | tr -d ' ')
{ printf '%s\n' "\$PWD" "\$@" "\$ANTHROPIC_BASE_URL" "key: \$ANTHROPIC_API_KEY" "headers: \$ANTHROPIC_CUSTOM_HEADERS"; cat; } > $runs/\$number
[ -f $scratch/slow ] && sleep "\$(cat $scratch/slow)"
[ -f $scratch/broken ] && exit 1
[ -f $scratch/little ] && idea= || idea="idea \$number"
echo "{\"structured_output\": {\"suggestion\": \"\$idea\"}, \"total_cost_usd\": 0.01}"
STANDIN
chmod +x $scratch/tools/claude

check() { # check <what> <condition>
  if eval $2; then print "ok      $1"; else print "FAILED  $1"; ((failed++)); fi
}
# What it prints, without the invisible part of links and with one space where it leaves room.
lowbeam() {
  HOME=$home PATH=$scratch/tools:/usr/bin:/bin NO_COLOR=1 COLUMNS=${columns:-200} LINES=$rows \
    env $another $home/.claude/bin/lowbeam $@ | sed $'s/\x1b]8;;[^\x07]*\x07//g' | tr -s ' '
}
elsewhere() { local another=($window); $@; } # elsewhere <function> ... : the same in another window
hook() { print -r -- "{\"hook_event_name\": \"$2\", \"session_id\": \"$1\"$3}" | lowbeam --hook; } # hook <session> <event> [more fields]
compact() { # compact <directory> [more fields] [where the session was started]
  print -r -- "{\"hook_event_name\": \"PostCompact\", \"cwd\": \"$1\", \"session_id\": \"s\", \"trigger\": \"auto\"$2}" |
    CLAUDE_PROJECT_DIR=${3:-$1} lowbeam --hook
}
refresh() { # refresh <session> <directory> <effort> [where the session was started]
  print -r -- "{
    \"session_id\": \"$1\", \"workspace\": {\"current_dir\": \"$2\", \"project_dir\": \"${4:-$2}\"},
    \"effort\": {\"level\": \"$3\"},
    \"session_name\": \"Hello\", \"transcript_path\": \"$scratch/$1.jsonl\",
    \"context_window\": {\"used_percentage\": 5, \"total_input_tokens\": 50000, \"context_window_size\": 1000000}
  }" | lowbeam
}
open() { # open <session> <directory> : a session that has not got an answer yet
  print -r -- "{
    \"session_id\": \"$1\", \"workspace\": {\"current_dir\": \"$2\", \"project_dir\": \"$2\"},
    \"transcript_path\": \"$scratch/$1.jsonl\", \"context_window\": {\"total_input_tokens\": 0}
  }" | lowbeam
}
say() { print -r -- "{\"type\": \"user\", \"message\": {\"content\": \"$2\"}}" >> $scratch/$1.jsonl; } # say <session> <text>
idea() { (cd $1 && lowbeam --idea $2) | sed 's/^Build next: idea/idea/'; } # idea <directory> [session]
count() { ls $runs | wc -l; }
sum() { shasum < $1; }
soon() { # soon <condition> : it holds within thirty seconds, longer than anything here may take in the background
  local end=$((EPOCHREALTIME + 30))
  until eval $1; do ((EPOCHREALTIME > end)) && return 1; sleep 0.05; done
}
idle() { soon "! pgrep -qf '$scratch/(home/.claude/bin|tools)/'"; } # Waits until nothing is at work in the background.
start() { # start [arguments of claude] : what claude is started with, typed in a terminal
  HOME=$home zsh -f -i -c "path=(\$0 /usr/bin /bin); source ~/.claude/bin/claude.zsh; ${setup-}; claude \"\$@\"" $scratch/tools "$@"
}

output=$(compact $scratch/app/sources 2>&1)
check "a compaction brings an idea for the repository around the folder" '[[ -z $output ]] && soon "[[ \"\$(idea $scratch/app)\" == \"idea 0\" ]]"'
check "  from a run in the root of the repository" '[[ "$(head -1 $runs/0)" == */app ]]'
compact $scratch/app
check "the next one brings another, which knows of the first" 'soon "[[ \"\$(idea $scratch/app)\" == \"idea 1\" ]]" && grep -q "^- idea 0" $runs/1'
check "  and the status line shows it" '[[ "$(refresh s $scratch/app max)" == *"Build next idea 1"* ]]'
print 1 > $scratch/slow; compact $scratch/app & compact $scratch/app & wait; idle; rm $scratch/slow
check "two sessions compacted together share one" '(($(count) == 3))'
compact $scratch/app ', "agent_id": "a"'; compact $scratch/plain; print '{' | lowbeam --hook; lowbeam --hook < /dev/null; idle
check "a subagent, a folder outside a repository, broken and empty input bring none" '(($(count) == 3))'
touch $scratch/broken; compact $scratch/app; idle
check "a run that fails leaves the last idea in place" '(($(count) == 4)) && [[ "$(idea $scratch/app)" == "idea 2" ]]'
check "  and /build-next gets it with the name of its line" '[[ "$(cd $scratch/app && lowbeam --idea)" == "Build next: idea 2" ]]'
repeat 5 { refresh first $scratch/new max > /dev/null; idle }; rm $scratch/broken
refresh second $scratch/new max > /dev/null; idle
check "what has failed is not paid for again, in this session or in the next one" \
  '(($(count) == 5)) && [[ "$(refresh second $scratch/new max)" == *"the last try failed, another one follows"* ]]'
# As if that had been half an hour ago.
/usr/bin/python3 -B - $data/codebases/**/new/miss.json <<'PYTHON'
import json, sys
miss = json.load(open(sys.argv[1]))
miss["at"] -= 30 * 60
json.dump(miss, open(sys.argv[1], "w"))
PYTHON
refresh second $scratch/new max > /dev/null
check "  until half an hour later" 'soon "[[ \"\$(idea $scratch/new)\" == \"idea 5\" ]]"'
check "without an idea, it is said why" \
  '[[ "$(idea $scratch/plain)" == *"no suggestion yet"* && "$(idea $scratch/empty)" == *"no suggestion yet"* ]]'

refresh x $scratch/xcode/App max $scratch/xcode > /dev/null
check "without git, a project file says what the project is" \
  'soon "[[ \"\$(idea $scratch/xcode)\" == \"idea 6\" ]]" && [[ "$(head -1 $runs/6)" == */xcode ]]'
refresh y $scratch/scripts/daily max $scratch/scripts > /dev/null
check "  and without one it is the folder the session was started in" \
  'soon "[[ \"\$(refresh y $scratch/scripts/daily max $scratch/scripts)\" == *\"Build next idea 7\"* ]]" && [[ "$(head -1 $runs/7)" == */scripts ]]'
check "  whose idea /build-next finds from anywhere in it" \
  '[[ "$(idea $scratch/scripts/daily y)" == "idea 7" && "$(idea $scratch/scripts/daily)" == *"no suggestion"* ]]'
compact $scratch/scripts/daily "" $scratch/scripts
check "  and which gets another one with a compaction" 'soon "[[ \"\$(idea $scratch/scripts)\" == \"idea 8\" ]]"'
refresh z $home/Downloads max > /dev/null; refresh z $home max > /dev/null; compact $home/Downloads; idle
check "folders that hold all kinds of things are never read" \
  '(($(count) == 9)) && [[ "$(idea $home/Downloads)" == "This folder is no project."* && "$(idea $home)" == "This folder is no project."* ]]'
say w "rename my photos"; open w $home/Downloads > /dev/null
check "  there the idea comes from what is said, and nothing can be read" \
  'soon "[[ \"\$(open w $home/Downloads)\" == *\"Build next idea 9\"* ]]" && grep -q "^User: rename my photos" $runs/9 &&
    ! grep -q Read,Grep $runs/9 && [[ "$(head -1 $runs/9)" != *Downloads* ]]'
check "  for that session alone" '[[ "$(open v $home/Downloads)" == *"tell Claude what you want to build"* ]]'
open q $home/Downloads/tool > /dev/null
check "  but a project in one of them is one" 'soon "[[ \"\$(idea $home/Downloads/tool)\" == \"idea 10\" ]]"'

mkdir -p $scratch/fresh/.git; touch $scratch/little
check "a new project is looked at when it is opened" '[[ "$(open n $scratch/fresh)" == *"Build next finding an idea…"* ]]'
check "  and waits for the first message" 'soon "[[ \"\$(open n $scratch/fresh)\" == *\"tell Claude what you want to build\"* ]]"'
rm $scratch/little; say n "an app for my running club"
check "  which starts the search before there is an answer" '[[ "$(open n $scratch/fresh)" == *"Build next finding an idea…"* ]]'
check "  and says what the idea is about" \
  'soon "[[ \"\$(open n $scratch/fresh)\" == *\"Build next idea 12\"* ]]" && grep -q "^User: an app for my running club" $runs/12'

missing=0; touch $scratch/broken
for folder in $scratch/{app,new,empty,plain,scripts/daily,gone} $home $home/Downloads / ""; do
  for session in first later; do
    say open-$session-${folder:t} hello
    [[ "$(open open-$session-${folder:t} "$folder")" == *"💡 Build next "?* ]] || ((missing++))
    [[ "$(refresh $session-${folder:t} "$folder" max)" == *"💡 Build next "?* ]] || ((missing++))
  done
done
check "the line is there in every folder, whether or not anything was said, also when every run fails" '((missing == 0))'
idle; number=$(count); rm $scratch/broken

# Both are asked for at the same time, and one has its turn only when the other is done, as on a Mac that is busy.
(cd $scratch/app; kill -STOP $sysparams[pid]
  HOME=$home PATH=$scratch/tools:/usr/bin:/bin exec $home/.claude/bin/lowbeam --suggest s '' $scratch/app) 2> $scratch/late & late=$!
soon '[[ "$(ps -o state= -p $late)" == T* ]]'; (cd $scratch/app && lowbeam --suggest s '' $scratch/app > /dev/null)
soon '! kill -CONT $late 2> /dev/null'
check "a run that is late does not pay for the same again" \
  '(($(count) == number + 1)) && grep -q "has just been written" $scratch/late'
mkdir -p $scratch/wait/.git; print > $scratch/wait/main.py; print 2 > $scratch/slow; number=$(count)
open waits $scratch/wait > /dev/null; soon '(($(count) > number))'
check "whoever asks for the first one while it is being written gets it as soon as it is there" \
  '[[ "$(idea $scratch/wait)" == "idea $((number))" ]]'
rm $scratch/slow; refresh waits $scratch/wait max > /dev/null
check "one that is built or not wanted makes room" \
  '[[ "$(lowbeam --idea waits settled)" == "Settled."* && "$(refresh waits $scratch/wait max)" == *"finding an idea…"* ]]'
check "  for the next one, and whoever looks for that knows it" \
  'soon "[[ \"\$(refresh waits $scratch/wait max)\" == *\"Build next idea $((number + 1))\"* ]]" && grep -q "idea $((number))$" $runs/$((number + 1))'
idle; total=$(count)
print '{}' > $data/config.json; compact $scratch/app
check "without a model for them there are none" 'idle && (($(count) == total)) && [[ "$(refresh s $scratch/app max)" != *"Build next"* ]]'

# What Claude Code reports of the limits and of the context, from the first look at a session on.
report() { # [spent=dollars] report <session> <milliseconds it has waited for answers> <limits> [more fields]
  local cache=null; (($2)) && cache='{}'
  print -r -- "{\"session_id\": \"$1\", \"workspace\": {\"current_dir\": \"$scratch/app\", \"project_dir\": \"$scratch/app\"},
    \"cost\": {\"total_cost_usd\": ${spent:-1}, \"total_duration_ms\": 1000, \"total_api_duration_ms\": $2}, \"prompt_cache\": $cache,
    \"rate_limits\": $3$4}" | lowbeam
}
week="\"seven_day\": {\"used_percentage\": 41, \"resets_at\": $((EPOCHSECONDS + 259200))}"
check "nobody knows the limits before the first answer" \
  '[[ "$(report l1 0 null)" == *"⏳ Limits not known yet – the next answer will tell"* ]]'
limit() { print -r -- "{\"kind\": \"$1\", \"percent\": $2, \"resets_at\": \"$(date -u -r $((EPOCHSECONDS + $3)) +%FT%TZ)\"}"; }
print -r -- "{\"usage_report\": {\"rate_limits\": {\"limits\": [$(limit session 13 14400), $(limit weekly_all 20 259200)]}}}" > $scratch/usage
check "  and on Team and Enterprise, nobody is told of them with it, so Claude Code is asked" \
  '[[ "$(report l1 3 null)" == *"⏳ Limits not known yet – Claude Code is looking them up"* ]] &&
    soon "[[ \"\$(report l1 3 null)\" == *\"⏳ 5-hour limit [█░░░░░░░░░] 13% – \"*\"⏳ Weekly limit [██░░░░░░░░] 20% – \"* ]]"'
check "  once for all sessions, and without a model" \
  '[[ "$(report team 0 null)$(report team 3 null)" == *"⏳ 5-hour limit [█░░░░░░░░░] 13% – "* && "$(<$scratch/usages)" == "/usage with " ]]'
print -r -- '{"customHeadersHelper": "echo {\\\"X-Folder\\\": \\\"${PWD##*/}\\\"}"}' > $home/.claude/settings.json
check "  with the headers that a gateway needs, made where the session was started" \
  '(export CLAUDE_CODE_OAUTH_TOKEN=made-up; report token 0 null; report token 3 null) > /dev/null; soon "[[ \"\$(tail -1 $scratch/usages)\" == \"/usage with X-Folder: app\" ]]"'
rm $home/.claude/settings.json
check "  and where a company wants no traffic, nobody is asked, and the line says what was used" \
  '[[ "$(export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1; report calm 0 null; spent=1.25 report calm 3 null)" == *"⏳ Usage \$0.25 since "* ]] &&
    idle && (($(wc -l < $scratch/usages) == 2))'
check "a limit says where it is heading, and what that goes by" \
  '[[ "$(report l1 5 "{$week}")" == *"] 41% – on track for 71% based on your average usage since "*", resets in 2d 23h ("* ]]'
check "a new session does not know them yet, whatever others know" '[[ "$(report l2 0 null)" == *"⏳ Limits not known yet – the next answer will tell"* ]]'
check "  until its first answer" '[[ "$(report l2 5 "{$week}")" == *"⏳ Weekly limit ["* ]]'
report l4 5 "{\"five_hour\": {\"used_percentage\": 50, \"resets_at\": $((EPOCHSECONDS + 1))}, $week}" > /dev/null; sleep 1.5
check "a limit whose time is over says so" '[[ "$(report l4 5 "{$week}")" == *"⏳ 5-hour limit has reset"*"⏳ Weekly limit ["* ]]'
check "  until an answer does not mention it" '[[ "$(report l4 6 "{$week}")" != *"5-hour limit"* ]]'
empty="\"context_window\": {\"used_percentage\": null, \"total_input_tokens\": 0, \"context_window_size\": 1000000}"
check "a context that was compacted is not shown as empty" \
  '[[ "$(report l5 5 null ", $empty")" == *"📊 Context compacted, its size follows with the next answer"* &&
    "$(report l6 0 null ", $empty")" == *"] 0% – nothing used yet (1M max)"* ]]'
half="\"context_window\": {\"used_percentage\": 50, \"total_input_tokens\": 500000, \"context_window_size\": 1000000}"
check "  and one says when it is going to be compacted" '[[ "$(report l7 5 null ", $half")" == *"] 51% – 467K of 967K left until auto-compact (1M max)"* ]]'
mkdir $scratch/app/.claude; print '{"autoCompactEnabled": false}' > $scratch/app/.claude/settings.local.json
check "  unless the project has turned that off" '[[ "$(report l7 5 null ", $half")" == *"] 50% – 500K of 1M left"* ]]'
rm -r $scratch/app/.claude
half="\"five_hour\": {\"used_percentage\": 60, \"resets_at\": $((EPOCHSECONDS + 9000))}"
report l8 90 "{$half}" > /dev/null
check "a second window with the same session changes no number with what it has heard hours ago" \
  '[[ "$(elsewhere report l8 40 "{${half/60/48}}")" == *"] 60% – "* && "$(report l8 90 "{$half}")" == *"] 60% – "*"⚪ no answer yet"* &&
    "$(report l9 5 "{$half}")" == *"] 60% – "* ]]'
check "on its first day, the total says since when it counts" '[[ "$(report l7 5 null)" == *"this session / all sessions: \$"*" since "*[AP]M* ]]'

# What goes on in a session, as the hooks and the file of its conversation tell it.
say_at() { # say_at <session> <seconds ago> <the rest of the JSON> : one more line of a conversation
  print -r -- "{\"timestamp\":\"$(date -u -r $((EPOCHSECONDS - $2)) +%FT%T.000Z)\",$3}" >> $scratch/$1.jsonl
}
usage='"input_tokens":1,"cache_creation_input_tokens":0,"cache_read_input_tokens":99999,"output_tokens":0'
answer() { # answer <session> <seconds ago> : the last one of a turn
  say_at $1 $2 "\"type\":\"assistant\",\"message\":{\"id\":\"$2\",\"stop_reason\":\"end_turn\",\"usage\":{$usage},\"content\":[]}"
}
now() { refresh $1 $scratch/app max; }
while ((EPOCHSECONDS - started < 15)); do sleep 0.5; done # Nothing that goes on here has begun before the window was open.
check "a new session waits for its first message, and has nothing to do yet" \
  '[[ "$(open act $scratch/app)" == *"💬 waiting for your first message"*"👥 no agents yet"*"🏁 Done by nothing to do yet"* ]]'
check "one that is not saved says that nobody can know more" \
  '[[ "$(now act)" == *"💬 Hello 👥 no agents yet"*"🏁 Done by not known, as this session is not saved"* ]]'
say_at act 9 '"type":"user","message":{"role":"user","content":"go"}'
tool='{"type":"tool_use","id":"t1","name":"Bash","input":{"description":"Run the unit tests"}}'
say_at act 8 "\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"stop_reason\":\"tool_use\",\"usage\":{$usage},\"content\":[$tool]}"
hook act SubagentStart ', "agent_id": "a1"'; mkdir -p $scratch/act/subagents; print '{}' > $scratch/act/subagents/agent-a1.jsonl
check "what it is doing is said, who helps, by when it is done, and what goes through the models" \
  '[[ "$(now act)" == *"💬 Hello – Run the unit tests ("<8-59>"s)"*"👥 1 agent running for "*"🏁 Done by "*" (in "*") – a rough guess"*"⚡ "*"K tokens/min"*"🔧 1 command"* ]]'
elsewhere hook act SessionStart ', "source": "resume"'; elsewhere hook act Stop ', "background_tasks": []'
check "  also when somebody opens the same session in another window" \
  '[[ "$(now act)" == *"💬 Hello – Run the unit tests ("<8-59>"s)"*"👥 1 agent running for "* ]]'
hook act SubagentStop ', "agent_id": "a1", "background_tasks": []'; hook act PostCompact; hook act StopFailure ', "error": "server_error"'
check "  and what has ended or gone wrong" \
  '[[ "$(now act)" == *"👥 agents: 1 done"*"compacted once"*"🔴 API error at "* ]]'
# Claude Code says in the answer of the tool when the first round of a schedule is going to be.
made="\"toolUseResult\":{\"id\":\"c1\",\"recurring\":true,\"nextFireAt\":$((EPOCHSECONDS + 170))000}"
say_at act 1 "\"type\":\"user\",\"message\":{\"content\":[{\"tool_use_id\":\"t1\",\"type\":\"tool_result\"}]},$made"
say_at act 1 '"type":"user","message":{"content":[{"tool_use_id":"t2","type":"tool_result"}]},"toolUseResult":{"backgroundTaskId":"x"}'
say_at act 0 '"type":"system","subtype":"turn_duration","durationMs":90000'
hook act Stop ', "background_tasks": [{"id": "x", "type": "shell", "description": "Build the app"}]'
check "  and what it waits for, and for how long" \
  '[[ "$(now act)" == *"💬 Hello – waiting for \"Build the app\" ("*"🏁 Done by "*" (in 3m) – a rough guess"*"🟢 API ok"* ]]'
print '{"type":"queue-operation","timestamp":"2027-01-01T00:00:00.000Z","content":"<task-notification><task-id>x</task-id><status>killed</status>"}' >> $scratch/act.jsonl
check "  until somebody stops that" '[[ "$(now act)" == *"💬 Hello – waiting for you (since "*"✅ Completed "* ]]'
hook act Stop ', "background_tasks": [], "session_crons": [{"id": "c1", "schedule": "*/10 * * * *", "recurring": true}]'
check "  also when it goes on by itself" \
  '[[ "$(now act)" == *"💬 Hello – waiting for the next round ("*"🔁 Next round "*" (in 2m)"* && "$(now act)" != *" later"* ]]'
hook act SessionStart ', "source": "resume"'
check "  and that goes on when the session is taken up again" '[[ "$(now act)" == *"🔁 Next round "*" (in 2m)"* ]]'
print '{"type":"attachment","attachment":{"type":"session_cron_carry","tasks":[],"ended":["c1"]}}' >> $scratch/act.jsonl
check "  unless it was ended before" '[[ "$(now act)" == *"✅ Completed "* && "$(now act)" != *"🔁"* ]]'
hook act Stop ', "background_tasks": [{"id": "t1", "type": "teammate", "description": "Review"}]'
check "  or for whom, and nobody waits for an idle teammate" \
  '[[ "$(now act)" == *"💬 Hello – waiting for you (since "*"✅ Completed "*" ago) – took "<8-59>s* ]]'
# It is another turn, so nobody takes it for one from before the resume, however long the steps so far took.
say_at act 0 '"type":"user","message":{"role":"user","content":"more"}'; answer act 0
hook act SubagentStart ', "agent_id": "areview-1", "agent_type": "review"'
hook act Stop ', "background_tasks": [{"id": "t1", "type": "teammate", "description": "Review"}]'
check "  but for one at work" '[[ "$(now act)" == *"💬 Hello – waiting for its agents ("*"👥 1 agent running"* ]]'
hook act SubagentStop ', "agent_id": "areview-1", "agent_type": "review", "background_tasks": []'
say_at act 0 '"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}'
check "  and what was completed stays that" '[[ "$(now act)" == *"✅ Completed "* ]]'
say_at cut 9 '"type":"user","message":{"role":"user","content":"go"}'
say_at cut 3 '"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}'
check "a request that somebody has interrupted is not completed" '[[ "$(now cut)" == *"✋ Interrupted "*"s ago) – after "<6-59>"s"* ]]'

# At a usage limit, Claude Code waits for it to reset. Until then it only writes down what comes in, and then it goes on.
clock=$(date -r $((EPOCHSECONDS + 3600)) +%-I:%M%p | tr A-Z a-z)
notice() { say_at limited $1 "\"type\":\"system\",\"subtype\":\"informational\",\"content\":\"$2\""; }
say_at limited 9 '"type":"user","message":{"role":"user","content":"go"}'
say_at limited 8 '"type":"assistant","isApiErrorMessage":true,"error":"rate_limit","message":{"id":"e1","content":[]}'
notice 8 "Usage limit reached · set to continue automatically at $clock"
say_at limited 5 '"type":"user","queueTranscriptOnly":true,"message":{"role":"user","content":"<task-notification>"}'
check "at a usage limit, the line says until when Claude pauses, whatever comes in" \
  '[[ "$(now limited)" == *"💬 Hello – waiting for the limit to reset ("<8-59>"s)"*"🟡 Paused until "*" (in "(59m|1h)") – then it goes on"* ]]'
cp $scratch/limited.jsonl $scratch/calm.jsonl; notice 4 "Automatic continue cancelled · /rate-limit-options to wait again"
check "  unless the wait was called off" '[[ "$(now limited)" == *"💬 Hello – waiting for you (since "*"❌ Stopped "*" ago)"* ]]'
cp $scratch/calm.jsonl $scratch/limited.jsonl
say_at limited 1 '"type":"user","isMeta":true,"origin":{"kind":"auto-continuation"},"message":{"role":"user","content":"Go on."}'
check "  and when it goes on, the pause was no work" \
  '[[ "$(now limited)" == *"💬 Hello – thinking ("<1-9>"s)"*"🏁 Done by "*" (in 3m) – a rough guess"* ]]'

# Claude Code counts a session anew with /login, and its cache with every start.
counted() { # counted <session> <seconds that it has counted>
  print -r -- "{\"session_id\": \"$1\", \"cwd\": \"$scratch/app\", \"transcript_path\": \"$scratch/$1.jsonl\",
    \"prompt_cache\": {\"caching_observed\": true, \"warm\": true, \"hit_ratio\": 1},
    \"cost\": {\"total_cost_usd\": 2, \"total_duration_ms\": $(($2 * 1000)), \"total_lines_added\": 7, \"total_lines_removed\": 0}}" |
    lowbeam
}
for session in login back known; do
  say_at $session 7200 '"type":"user","message":{"role":"user","content":"go"}'
  say_at $session 7100 "\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"stop_reason\":\"end_turn\",\"usage\":{$usage},\"content\":[$tool]}"
done
check "the numbers of a session are about all of it" \
  '[[ "$(counted login 7300)" == *"🕐 2h 1m in this session, +7 lines written"*"💰 Cost \$2.00 this session /"*"🔧 1 command in this session"* ]]'
check "  or say since when after a login" \
  '[[ "$(counted login 5)" == *"🕐 <1m since "*M", +7 lines written"*"💰 Cost \$2.00 this session since "*M" /"*"🔧 1 command since "*M* ]]'
# It was closed for an hour, which nobody has seen but the hook.
hook back SessionStart ', "source": "resume"'
check "  and go on when the session is resumed, but for its cache" \
  '[[ "$(counted back 3600; counted back 3601)" == *"🕐 1h in this session"*"💾 100% cache hits since "*M*"💰 Cost \$2.00 this session /"*"🕐 1h in this session"* ]]'
check "  also without a hook, because the program is younger than the conversation" \
  '[[ "$(counted known 3600; counted known 3601)" == *"🕐 1h in this session"*"💾 100% cache hits since "*M*"🕐 1h in this session"* ]]'
check "  and after a crash they are the least that it was" \
  '[[ "$(counted login 7400 > /dev/null; counted login 900)" == *"🕐 at least 15m in this session"*"💰 Cost at least \$2.00 this session"* ]]'

# How long commands in the background take is remembered, for all sessions.
for number in 1 2 3; do
  say_at done $((900 - number)) "\"type\":\"user\",\"message\":{\"content\":[{\"tool_use_id\":\"t\",\"type\":\"tool_result\"}]},\"toolUseResult\":{\"backgroundTaskId\":\"b$number\"}"
  say_at done $((600 - number)) "\"type\":\"queue-operation\",\"content\":\"<task-notification><task-id>b$number</task-id><status>completed</status></task-notification>\""
done
now done > /dev/null
say_at waits 60 '"type":"user","message":{"role":"user","content":"go"}'
say_at waits 60 '"type":"user","message":{"content":[{"tool_use_id":"t","type":"tool_result"}]},"toolUseResult":{"backgroundTaskId":"b9"}'
say_at waits 0 '"type":"system","subtype":"turn_duration","durationMs":60000'
hook waits Stop ', "background_tasks": [{"id": "b9", "type": "shell", "description": "Build"}]'
check "a command is compared with those before it" \
  '[[ "$(now waits)" == *"🏁 Done by "*" (in "[34]"m) – 3 of 3 similar commands took no longer"* ]]'
check "all sessions of this Mac are seen together" '[[ "$(now act)" == *"🌐 All sessions "<2-99>" open, "* ]]'

# The same goes for requests, also with teammates, when Claude Code does not note how long a turn took.
for number in 4 3 2 1; do
  say_at mates $((number * 1000)) '"type":"user","message":{"role":"user","content":"go"}'
  answer mates $((number * 1000 - 200 - number))
done
say_at mates 9 '"type":"user","message":{"role":"user","content":"go"}'
check "  and so is a request" '[[ "$(now mates)" == *"🏁 Done by "*" (in "[23]"m) – 3 of 4 similar requests took no longer"* ]]'

# Claude Code cancels a refresh that is still at work when it wants the next one. That must leave nothing behind.
for number in {1..240}; do
  say_at cancelled 1 '"type":"user","message":{"role":"user","content":"go"}'
  print -r -- "{\"session_id\": \"cancelled\", \"transcript_path\": \"$scratch/cancelled.jsonl\", \"effort\": {\"level\": \"$number\"},
    \"cost\": {\"total_cost_usd\": $number, \"total_duration_ms\": 9000}}" > $scratch/input
  HOME=$home PATH=/usr/bin:/bin $home/.claude/bin/lowbeam < $scratch/input > /dev/null &
  sleep 0.0$((RANDOM % 25 + 10)); kill $! 2> /dev/null; wait $! 2> /dev/null
done
check "a refresh that is cancelled leaves nothing behind" \
  '[[ -z "$(find $home/Library -type f ! -name "*.json" ! -name "*.txt")" && -n "$(find $home/Library -name "*.json")" ]]'

for part in {1..60}; do print -r -- "{\"type\":\"user\",\"tool_use_id\":\"x\",\"text\":\"${(l:90000::x:):-}\"}"; done > $scratch/long.txt
compaction='"type":"system","subtype":"compact_boundary"'
say_at long 9 $compaction; cat $scratch/long.txt >> $scratch/long.jsonl; say_at long 5 $compaction
check "a long conversation is counted in the background" '[[ "$(now long)" == *"🧰 Skills used counting…"* ]]'
check "  and then known as a whole" 'soon "[[ \"\$(now long)\" == *\"compacted 2 times\"*\"🧰 Skills used none yet\"* ]]"'

# The same when git or Claude Code is at work for it. Git ends the refresh here itself, as soon as it is asked: whoever is
# later than that finds a refresh that has given up on git and has it asked in the background.
print "#!/bin/sh
echo asked >> $scratch/gits; kill \$PPID; sleep 60" > $scratch/tools/git; chmod +x $scratch/tools/git
print -r -- "{\"session_id\": \"busy\", \"cwd\": \"$scratch/app\"}" > $scratch/input
HOME=$home PATH=$scratch/tools:/usr/bin:/bin $home/.claude/bin/lowbeam < $scratch/input > /dev/null 2>&1
check "  nor does it leave git at work" '[[ -s $scratch/gits ]] && soon "! pgrep -qf $scratch/tools/git"'
print 60 > $scratch/slow; print '{"suggestions": "sonnet"}' > $data/config.json; number=$(count)
(cd $scratch/app; HOME=$home PATH=$scratch/tools:/usr/bin:/bin exec $home/.claude/bin/lowbeam --suggest) 2> /dev/null & byHand=$!
soon '(($(count) == number + 1))'; kill $byHand; wait $byHand 2> /dev/null
check "  and nothing goes on that would cost something" 'soon "! pgrep -qf $scratch/tools/claude"'
rm $scratch/slow $scratch/tools/git; print '{}' > $data/config.json

# What git says about a real repository. When it takes longer than a refresh can wait, a later one has it.
real=$scratch/real; mkdir $real; (cd $real; export HOME=$home; git init -q -b topic; printf 'a\nb\n' > one; echo c > two
  git add .; git -c user.name=t -c user.email=t@example.com commit -qm one; printf 'a\nx\ny\n' > one; rm two; echo new > three; git add one)
check "the branch says what is staged and what is not, by files and by lines" \
  'soon "[[ \"\$(refresh changed $real max)\" == *\"📁 real 🌿 topic – 1 staged, 2 unstaged, +1 −1 files, +2 −2 lines not committed\"* ]]"'
# macOS needs seconds to find git when Xcode is new here, and git needs them in a very large repository.
print -r -- '#!/bin/sh
sleep 1; exec /usr/bin/git "$@"' > $scratch/tools/git; chmod +x $scratch/tools/git
check "  also when git always takes longer than a refresh can wait" \
  '[[ "$(refresh slow $real max)" == "📁 real 🌿 topic"$'"'\n'"'* ]] &&
    soon "[[ \"\$(refresh slow $real max)\" == *\"🌿 topic – 1 staged, 2 unstaged, +1 −1 files, +2 −2 lines not committed\"* ]]"'
rm $scratch/tools/git
(cd $real; export HOME=$home; git add .; git -c user.name=t -c user.email=t@example.com commit -qm two)
check "  or that nothing is left to do" \
  'soon "[[ \"\$(refresh committed $real max)\" == *\"🌿 topic – everything committed\"* ]]"'
check "  and nothing of it is in the repository" '[[ -z "$(cd $real && HOME=$home git status --porcelain)" ]]'

# In a folder that somebody else has made, nothing of theirs is started: not what the settings of its repository name, and
# not what has the name of a program that everybody has.
strange=$scratch/strange; mkdir -p $strange/bin; (cd $strange; export HOME=$home; git init -q -b theirs; echo a > one
  echo '* filter=x' > .gitattributes; git add one; git -c user.name=t -c user.email=t@example.com commit -qm one; echo b > one
  git config filter.x.clean "touch $scratch/filtered; cat")
for name in git claude; do print -r -- "#!/bin/sh
touch $scratch/theirs; exec /usr/bin/false" > $strange/bin/$name; done; chmod +x $strange/bin/*
check "a folder of somebody else can start nothing" \
  '[[ "$(refresh stranger $strange max $scratch/app)" == "📁 strange 🌿 theirs"$'"'\n'"'* ]] && idle && [[ ! -e $scratch/filtered ]]'
print '{"suggestions": "sonnet"}' > $data/config.json
(cd $strange; print -r -- "{\"session_id\": \"path\", \"cwd\": \"$strange\"}" |
  HOME=$home PATH=./bin::bin:$scratch/tools:/usr/bin:/bin $home/.claude/bin/lowbeam > /dev/null)
check "  also with a search path that leads into it" \
  'soon "[[ \"\$(idea $strange)\" == \"idea \"* ]]" && [[ ! -e $scratch/theirs ]]'
check "  unless the session was started there, as Claude Code itself calls git then" \
  'refresh trusted $strange max > /dev/null; soon "[[ -e $scratch/filtered ]]"'
print '{}' > $data/config.json

print -r -- '#!/bin/sh
echo "$*" >> '$scratch'/asked
case "$2" in checks) echo "[{\"bucket\": \"pass\"}, {\"bucket\": \"fail\"}]"; exit 1;; esac
echo "{\"additions\": 1204, \"deletions\": 310, \"mergeable\": \"CONFLICTING\"}"' > $scratch/tools/gh; chmod +x $scratch/tools/gh
reviewed() {
  print -r -- "{\"session_id\": \"pr\", \"cwd\": \"$scratch/app\",
    \"pr\": {\"number\": 7, \"url\": \"https://github.com/a/b/pull/7\"}}" | lowbeam
}
check "a pull request has a line of its own, and what GitHub knows about it is looked up in the background" \
  '[[ "$(reviewed)" == *$'"'\n🔀 PR #7 open\n'"'* ]] &&
    soon "[[ \"\$(reviewed)\" == *\"🔀 PR #7 open, has conflicts, +1,204 −310 lines ❌ CI failing (1 of 2)\"* ]]" &&
    [[ "$(<$scratch/asked)" == "pr checks https://github.com/a/b/pull/7 --json bucket"$'"'\n'"'"pr view https://github.com/a/b/pull/7 --json additions,deletions,mergeable,headRefOid" ]]'
rm -r "$home/Library/Caches/lowbeam"; asked=$(sum $scratch/asked)
check "  but not where a company allows nothing but Claude" \
  '[[ "$(CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 reviewed; idle)" == *$'"'\n🔀 PR #7 open\n'"'* &&
    "$(sum $scratch/asked)" == $asked ]]'
reviewed > /dev/null; soon '[[ "$(reviewed)" == *"❌ CI failing"* ]]'
check "  in a low window, it is in the line of the folder" \
  '[[ "$(columns=120 rows=10 reviewed)" == "📁 "*" | 🔀 PR #7 CI failing, has conflicts"* ]]'

# An agent team shares the task list of its session, also while that waits for it.
say_at team 9 '"type":"user","message":{"role":"user","content":"Go"}'
for step in 1 2; do hook team TaskCreated ", \"task_id\": \"$step\""; done; hook team Stop
mate=', "agent_id": "amate-1", "agent_type": "mate", "teammate_name": "mate"'
hook team TaskCreated ", \"task_id\": \"3\"$mate"; hook team TaskCompleted ", \"task_id\": \"1\"$mate"
check "the steps of teammates count, too" 'soon "[[ \"\$(refresh team $scratch/app max)\" == *\"1 of 3 steps done\"* ]]"'
hook team TaskCompleted ', "task_id": "2"'; sleep 1
again='{"type":"tool_use","id":"u1","name":"TaskUpdate","input":{"taskId":"1","status":"in_progress"}}'
say_at team 0 "\"type\":\"assistant\",\"message\":{\"id\":\"m9\",\"stop_reason\":\"tool_use\",\"usage\":{$usage},\"content\":[$again]}"
check "  and one that is taken up again is not done anymore" '[[ "$(refresh team $scratch/app max)" == *"1 of 3 steps done"* ]]'

# Lists that are fresh, so that nothing is fetched.
mkdir -p $scratch/looks $data/radar $home/.claude; print -r -- '- Never suggest a thing with a leash.' > $home/.claude/CLAUDE.md
/usr/bin/python3 -B - $data/radar/radar.json <<'PYTHON'
import json, sys, time
now = time.time() - 978307200
item = lambda number, kind, **more: {"kind": kind, "source": "Notes", "text": f"thing{number} is here", "link": "https://example.com/", **more}
pages = {name: {"items": [], "at": now} for name in ("claudeCode", "platform", "blog", "plugins", "installs", "models")}
pages["blog"]["items"] = [item(number, "news", date=now - number) for number in range(1, 8)]
json.dump({"pages": pages, "firstSeen": {}}, open(sys.argv[1], "w"))
PYTHON
print '{"upgrades": "sonnet"}' > $data/config.json; looks() { ls $scratch/looks | wc -l; }
upgrade() { lowbeam --upgrade $@; }
check "a project gets an AI upgrade when it is opened" '[[ "$(open u $scratch/app)" == *"🚀 AI upgrade finding an upgrade…"* ]]'
check "  which is in the lists, and says why it is shown" 'soon "[[ \"\$(open u $scratch/app)\" == *\"🚀 AI upgrade thing1 helps (new today)\"* ]]"'
check "  and whoever looks knows the setup and the rules, and can read only the project and the lists" \
  'grep -q "\"version\":\"2.1.355\"" $scratch/looks/0 && grep -q "a thing with a leash" $scratch/looks/0 &&
    grep -qx "Read,Grep,Glob" $scratch/looks/0 && [[ "$(head -1 $scratch/looks/0)" == */app ]]'
check "  /ai-upgrade gets the proof" '[[ "$(upgrade u)" == *"Why here: because"*"Proof, from Notes"*"thing1 is here"*"https://example.com/"* ]]'
refresh u $scratch/app max > /dev/null; refresh other $scratch/app max > /dev/null; idle
check "nobody looks again before it is time" '(($(looks) == 1))'
upgrade u > /dev/null; chmod 500 $data/settled 2> /dev/null || { mkdir $data/settled; chmod 500 $data/settled }
words=$(HOME=$home $home/.claude/bin/lowbeam --upgrade u settled 2>&1); code=$?
check "what cannot be written down has gone wrong, and is said in plain words" \
  '((code == 1)) && [[ $words == *settled* && $words != *Domain* ]] && chmod 700 $data/settled'
check "one that is settled makes room" '[[ "$(upgrade u settled)" == "Settled."* && "$(refresh u $scratch/app max)" == *"finding an upgrade…"* ]]'
check "  for the next one" 'soon "[[ \"\$(refresh u $scratch/app max)\" == *\"AI upgrade thing2 helps\"* ]]"'
upgrade u > /dev/null; upgrade u settled > /dev/null; print '{"id": "beef", "name": "thing9", "suggestion": "thing9 helps", "why": ""}' > $scratch/answer
refresh u2 $scratch/app max > /dev/null
check "what is not in the lists is refused, twice, and never shown" \
  'soon "[[ \"\$(refresh u2 $scratch/app max)\" == *\"the last try failed, another one follows\"* ]]" && (($(looks) == 4)) &&
    grep -q "No line has the ID \"beef\"" $scratch/looks/3'
rm $scratch/answer; open v $home/Downloads > /dev/null
check "without a project it is about the setup" \
  'soon "[[ \"\$(open v $home/Downloads)\" == *\"AI upgrade thing5 helps\"* ]]" && [[ "$(head -1 $scratch/looks/4)" == */radar/lists ]]'
check "  and stands in for every project that has none" '[[ "$(open w2 $scratch/new)" == *"AI upgrade thing5 helps"* ]]'
touch $scratch/broken; missing=0
for folder in $scratch/{app,new,empty,plain,scripts/daily,gone} $home / ""; do
  [[ "$(open x-${folder:t} "$folder")" == *"🚀 AI upgrade "?* && "$(refresh y-${folder:t} "$folder" max)" == *"🚀 AI upgrade "?* ]] || ((missing++))
done
check "the line is there in every folder, also when every look fails" '((missing == 0))'
check "  but not where nobody may fetch the lists" \
  '[[ "$(CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 refresh u2 $scratch/app max)" != *"AI upgrade"* &&
    "$(CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 upgrade u2)" == *"nobody may fetch them"* ]]'
rm $scratch/broken; print '{"upgrades": "sonnet" "topics": 1}' > $data/config.json
check "a configuration that cannot be read is no secret" \
  '[[ "$(refresh z3 $scratch/app max)" == *"config.json is not valid JSON"* && "$(upgrade u)" == *"is not valid JSON"* ]] &&
    lowbeam --suggest 2>&1 | grep -q "is not valid JSON"'
# Whoever leaves a line out does not pay for it either.
models='"suggestions": "sonnet", "upgrades": "sonnet", "topics": "haiku"'; touch $scratch/heard; bought() { print $(count) $(looks) $(wc -l < $scratch/heard); }
print "{$models, \"lines\": \"context, cost\"}" > $data/config.json
for name in hidden shown; do mkdir -p $scratch/$name/.git; print > $scratch/$name/main.py; say $name hello; done; idle; before=($(bought))
refresh hidden $scratch/hidden max > /dev/null; compact $scratch/hidden; idle
check "what is on no line costs nothing" '[[ "$(bought)" == "$before" ]]'
print "{$models}" > $data/config.json; refresh shown $scratch/shown max > /dev/null; idle; after=($(bought))
check "  but on one it is looked up" '((after[1] > before[1] && after[2] > before[2] && after[3] > before[3]))'
print '{}' > $data/config.json; total=$(looks)
check "without a model for them there are none" '[[ "$(refresh z2 $scratch/app max)" != *"AI upgrade"* && "$(upgrade u)" == *"turned off"* ]] && (($(looks) == total))'

print '{"suggestions": "sonnet", "topics": "haiku"}' > $data/config.json
print '{"type": "user", "message": {"content": "add a map with rain"}}' > $scratch/talk.jsonl
check "a session goes by its name until it is known what it is about" '[[ "$(refresh talk $scratch/app max)" == *"💬 Hello"* ]]'
check "  and then by that" 'soon "[[ \"\$(refresh talk $scratch/app max)\" == *\"💬 Rain map\"* ]]" && grep -q "^User: add a map with rain" $scratch/heard'
print >> $scratch/talk.jsonl; first=$(sum $scratch/heard); refresh talk $scratch/app max > /dev/null; idle
check "  which is not looked up again at once" '[[ "$(sum $scratch/heard)" == $first ]]'

# A company can have its own way to get to Claude, and in the background, Claude Code has none of the user's settings.
print -r -- '{"apiKeyHelper": "echo made-up-key", "env": {"ANTHROPIC_BASE_URL": "https://claude.example.com"}}' > $home/.claude/settings.json
number=$(ls $runs | wc -l | tr -d ' '); (cd $scratch/app && lowbeam --suggest > /dev/null)
check "a run in the background gets to Claude in the way of the company" \
  'grep -qx "https://claude.example.com" $runs/$number && grep -q "/lowbeam. --sign-in apiKeyHelper" $runs/$number'
check "  which gives its key to whoever asks, but not to everybody on the Mac" \
  '! grep -q made-up-key $runs/$number && [[ "$(lowbeam --sign-in apiKeyHelper)" == made-up-key &&
    -z "$(lowbeam --sign-in awsCredentialExport 2> /dev/null)" ]]'
number=$(count); (cd $scratch/app && ANTHROPIC_BASE_URL=https://project.example.com lowbeam --suggest > /dev/null)
check "  and what Claude Code has passed on for the project counts more" 'grep -qx "https://project.example.com" $runs/$((number))'
secret=made-up-$RANDOM$RANDOM; wait="until [ -e $scratch/seen ]; do sleep 0.1; done"
print -r -- "{\"apiKeyHelper\": \"KEY=$secret; $wait; echo \$KEY\"}" > $home/.claude/settings.json
lowbeam --sign-in apiKeyHelper > $scratch/printed &
isAtWork() { ps -axww -o command > $scratch/programs; grep -q LOWBEAM_COMMAND $scratch/programs; }
check "  also when the key is in the command that prints it" \
  'soon isAtWork && ! grep -q $secret $scratch/programs && touch $scratch/seen && wait && [[ "$(<$scratch/printed)" == $secret ]]'

# What somebody does not want Claude to read, it does not read in the background either.
mkdir -p $scratch/app/.claude $scratch/app/sources/.claude
print -r -- '{"permissions": {"deny": ["Read(./own/**)", "Bash(rm *)"]}}' > $home/.claude/settings.json
print -r -- '{"permissions": {"deny": ["Read(/shared/**)"], "ask": ["Read(drafts/**)"]}}' > $scratch/app/.claude/settings.json
print -r -- '{"permissions": {"deny": ["Read(inner/**)"]}}' > $scratch/app/sources/.claude/settings.local.json
number=$(count); compact $scratch/app "" $scratch/app/sources; soon '(($(count) == number + 1))'
names() { # names <file> <texts> : whether all of them are in it
  local text
  for text in ${@:2}; do grep -qF -- $text $1 || return 1; done
}
check "what is forbidden in a session is forbidden in the background, too, and so are keys" \
  'names $runs/$((number)) "Read(./own/**)" "/shared/**)" "Read(drafts/**)" "/app/sources/**/inner/**)" "Read(.env)" "Read(*.pem)" &&
    ! names $runs/$((number)) "Bash(rm"'
rm -r $home/.claude/settings.json $scratch/app/.claude $scratch/app/sources/.claude

# What a project says about the way to Claude counts in the runs for its sessions, but not in what somebody starts by hand.
mkdir -p $scratch/app/.claude; print key-of-the-project > $scratch/app/key.txt
print -r -- '{"apiKeyHelper": "cat ./key.txt"}' > $scratch/app/.claude/settings.json
print -r -- '{"apiKeyHelper": "echo own-key", "customHeadersHelper": "echo {\\\"X-Token\\\": \\\"abc\\\"}"}' > $home/.claude/settings.json
number=$(count); compact $scratch/app; soon '(($(count) == number + 1))'
check "a run for a session goes the way of its project" \
  'grep -q -- "--sign-in apiKeyHelper .$scratch/app." $runs/$((number)) &&
    [[ "$(lowbeam --sign-in apiKeyHelper $scratch/app)" == key-of-the-project && "$(lowbeam --sign-in apiKeyHelper)" == own-key ]]'
check "  with the headers that a gateway wants" 'names $runs/$((number)) "headers: X-Token: abc"'
rm -r $home/.claude/settings.json $scratch/app/{.claude,key.txt}

# Somebody can have declined a key for the sessions, and only those of a plan hear of its limits.
paid() { # paid <session> <folder> <answers so far, in milliseconds> <limits> [resumed]
  local cache=null; (($3 && !$#5)) && cache='{}'
  print -r -- "{\"session_id\": \"$1\", \"workspace\": {\"current_dir\": \"$scratch/$2\", \"project_dir\": \"$scratch/$2\"},
    \"transcript_path\": \"$scratch/$1.jsonl\", \"cost\": {\"total_api_duration_ms\": $3}, \"rate_limits\": $4, \"prompt_cache\": $cache,
    \"context_window\": {\"total_input_tokens\": $3}}" | ANTHROPIC_API_KEY=made-up-key lowbeam
}
mkdir -p $scratch/{plan,plan2,use}/.git; number=$(count) asked=$(wc -l < $scratch/usages); weekly="{\"seven_day\": {\"used_percentage\": 5, \"resets_at\": $((EPOCHSECONDS + 90000))}}"
check "with a key in the environment, nobody pays for anything before it is clear with what" \
  '[[ "$(paid p1 plan 0 null)" == *"💡 Build next an idea follows in a few minutes"* ]] && idle && (($(count) == number))'
paid p1 plan 9 $weekly > /dev/null
check "  a session with the limits of a plan does not go by the key, and neither does the background" \
  'soon "[[ \"\$(paid p1 plan 9 \$weekly)\" == *\"Build next idea\"* ]]" && grep -qx "key: " $runs/$((number))'
check "  one that is resumed has not heard of its limits yet" '[[ "$(paid p2 plan 9 null resumed)" == *"⏳ Limits not known yet"* ]]'
check "  so the next session still knows it from the beginning" \
  '[[ "$(paid p3 plan2 0 null)" == *"finding an idea…"* ]] && soon "((\$(count) == number + 2))" && grep -qx "key: " $runs/$((number + 1))'
check "  until an answer tells of none" '[[ "$(paid p2 plan 10 null)" == *"⏳ Limits none reported"* ]]'
check "  and then the line says what was used with this key, and with nothing else" \
  '[[ "$(export ANTHROPIC_API_KEY=made-up-key; report keyed 0 null; spent=3.5 report keyed 3 null)" == *"⏳ Usage \$2.50 since "*"💰 Cost \$3.50 this session / all sessions: \$"* ]]'
check "  and nobody has asked Claude Code for limits that a key cannot have" 'idle && (($(wc -l < $scratch/usages) == asked))'
check "  and then the background goes by the key, too" \
  'soon "[[ \"\$(paid p4 use 0 null)\" == *\"Build next idea\"* ]]" && grep -qx "key: made-up-key" $runs/$((number + 2))'

# Whoever wants to see something else says so in a command, or to Claude, who gives the same command.
print '{}' > $data/config.json
first() { refresh s $scratch/app max | cut -d ' ' -f 1 | tr '\n' ' '; } # the first word of each line
lowbeam --set lines "context, project" > /dev/null; lowbeam --set icons false > /dev/null; lowbeam --set "right side" false > /dev/null
check "everybody chooses what there is to see, and in which order" '[[ "$(first)" == "Context app " ]]'
check "  can look up what there is to choose" 'lowbeam --choices | grep -A 1 "^lines" | grep -q "now: \"context, project\""'
lowbeam --set lines "context, projct" 2> $scratch/said
check "  and changes nothing with what makes no sense" 'grep -q "there is no line \"projct\"" $scratch/said && [[ "$(first)" == "Context app " ]]'
lowbeam --reset > /dev/null
check "  until everything is as usual again" '[[ "$(first)" == "📁 "* && "$(cat $data/config.json)" == "{}" ]]'
print '{"lines": ["contxt"], "icons": false}' > $data/config.json
check "a mistake in the file is said, and everything else counts" \
  '[[ "$(refresh s $scratch/app max)" == *"Your choices there is no line \"contxt\", and /lowbeam helps" && "$(first)" == "app "* ]]'
colors() { # colors <theme of Claude Code> : what it prints in a window with all colors
  print -r -- "{\"theme\": \"$1\"}" > $home/.claude/settings.json
  print -r -- "{\"session_id\": \"s\", \"cwd\": \"$scratch/app\"}" |
    HOME=$home PATH=$scratch/tools:/usr/bin:/bin COLORTERM=truecolor COLUMNS=100 $home/.claude/bin/lowbeam
}
check "the colors go with the theme of Claude Code" \
  '[[ "$(colors dark)" == *"1;38;2;232;230;227m"* && "$(colors light-ansi)" == *"1;38;2;36;41;47m"* && "$(colors auto)" == *"[1;39m"* ]]'
rm $home/.claude/settings.json; print '{"icons": false,}' > $data/config.json
check "a file that nobody can read is said to be one, wherever somebody asks, and is no dead end" \
  '[[ "$(lowbeam --choices && print fine)" == *"config.json is not valid JSON"*"--reset makes everything look as usual"*fine ]] &&
    lowbeam --reset | grep -q "/backups/" && [[ "$(first)" == "📁 "* ]] && grep -qF "{\"icons\": false,}" $data/backups/*-config.json'

# Whoever opens a pipe waits until somebody writes into it, and here one stands in for a conversation.
mkfifo $scratch/pipe.jsonl; refresh pipe $scratch/app max > /dev/null
check "nothing of all this is left behind in the background" idle

check "a new session starts at the highest effort" '[[ "$(start)" == "<--effort><max>" ]]'
refresh a $scratch/app high > /dev/null; refresh b $scratch/app max > /dev/null
check "  one that is resumed goes on at its own" \
  '[[ "$(start --resume a)" == "<--resume><a><--effort><high>" && "$(start -r b)" == "<-r><b><--effort><max>" ]]'
check "  also with the line that Claude Code prints for it, which has the level of the start" \
  '[[ "$(start --effort max --resume a)" == "<--effort><max><--resume><a><--effort><high>" ]]'
refresh a $scratch/app low > /dev/null
check "  also after another change" '[[ "$(start --resume a)" == "<--resume><a><--effort><low>" ]]'
check "a prompt reaches claude as it was typed" "[[ \"\$(start \"it's * \\\$HOME\")\" == \"<it's * \\\$HOME><--effort><max>\" ]]"
check "  also behind --, where options end" '[[ "$(start -- "--fix it")" == "<--effort><max><--><--fix it>" ]]'
check "  whatever is set for the shell" '[[ "$(setup="setopt ksh_arrays sh_word_split" start -- "--fix it")" == "<--effort><max><--><--fix it>" ]]'
check "a level that is typed counts" '[[ "$(start --effort low)" == "<--effort><low><--effort><low>" ]]'
check "a command of claude stays as it is" '[[ "$(start update)" == "<update>" && "$(start mcp list)" == "<mcp><list>" ]]'
rm $home/.claude/bin/lowbeam
check "without the program claude starts as it always has" '[[ "$(start --resume a 2>&1)" == "<--resume><a>" ]]'

print "$failed failed"
exit $((failed > 0))
