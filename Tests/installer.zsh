#!/bin/zsh
# Installs and removes the status line in scratch home folders. Instead of building, it hands over a program that is there
# already.
# usage: installer.zsh [program]      the installed one, if none is given
program=${1:-$HOME/.claude/bin/lowbeam}
unset ZDOTDIR CLAUDE_CONFIG_DIR # Whoever tests this can have set them.
scratch=$(mktemp -d)
trap 'rm -r $scratch' EXIT; trap 'exit 130' INT TERM
failed=0

# A copy of the project at a path with a space, to see that it can lie anywhere and that nothing is written into it.
project="$scratch/some where/lowbeam"
mkdir -p $project $scratch/{tools,products,repository/.git}
(cd ${0:A:h:h} && tar --exclude .build --exclude .git -cf - .) | tar -xf - -C $project
cp $program $scratch/products/lowbeam
print -r -- "#!/bin/sh
case \"\$*\" in
  build*--show-bin-path*) echo '$scratch/products';;
  --version) echo \"Apple Swift version \$(cat $scratch/swift) (x)\";;
  build*--product*) ;;
  *) exit 1;;
esac" > $scratch/tools/swift
print -r -- "#!/bin/sh
cat $scratch/claude" > $scratch/tools/claude
print -r -- "#!/bin/sh
cat $scratch/macos" > $scratch/tools/sw_vers
chmod +x $scratch/tools/*
print 6.2.1 > $scratch/swift
print "2.1.356 (Claude Code)" > $scratch/claude
installers=() failures=0
print 14.0 > $scratch/macos

check() { # check <what> <condition>
  if eval $2; then print "ok      $1"; else print "FAILED  $1"; ((failed++)); fi
}
home() { # home <name> : another home folder
  home=$scratch/$1 settings=$home/.claude/settings.json
  data="$home/Library/Application Support/lowbeam"
  mkdir -p $home/.claude
}
run() { HOME=$home PATH=$scratch/tools:/usr/bin:/bin zsh $project/install.sh $@ > $home/output 2>&1; code=$?; }
uninstall() { HOME=$home PATH=/usr/bin:/bin $home/.claude/bin/lowbeam --uninstall > $home/output 2>&1; code=$?; }
lowbeam() { HOME=$home PATH=/usr/bin:/bin $home/.claude/bin/lowbeam $@; }
sum() { cat $@ | shasum; }
files() { (cd $project && find . -type f | sort | tr '\n' '\0' | xargs -0 shasum); }
same_but_for_ours() { # same_but_for_ours <settings before>
  /usr/bin/python3 -B - $1 $settings <<'PYTHON'
import json, sys
before, after = (json.load(open(path)) for path in sys.argv[1:])
ours = {"hooks": [{"type": "command", "command": "~/.claude/bin/lowbeam --hook", "async": True}]}
del after["statusLine"]
assert len(after["hooks"]) == 8 and all(ours in groups for groups in after["hooks"].values())
after["hooks"] = {event: rest for event, groups in after["hooks"].items() if (rest := [g for g in groups if g != ours])}
sys.exit(after != before)
PYTHON
}
# What a new shell prints. Without the name of a terminal session, or Terminal would add a line about restoring it.
shell() { HOME=$home TERM_SESSION_ID= zsh -ic $1 2> /dev/null; }
has_start_command() { [[ "$(shell 'whence -w claude')" == *"claude: function" ]]; }
before=$(files)

home new; run
check "a new home gets the program, its commands and the settings" \
  '[[ $code == 0 && -x $home/.claude/bin/lowbeam && $(ls $home/.claude/skills/{lowbeam,build-next,ai-upgrade}/SKILL.md | wc -l) -eq 3 ]] &&
    (($(grep -c "lowbeam --hook" $settings) == 8)) && grep -q refreshInterval $settings'
check "  its shell is left alone" '[[ ! -e $home/.zshrc && ! -e $home/.claude/bin/claude.zsh ]]'
check "  nothing that costs money runs when nobody was there to ask" \
  '[[ "$(cd $scratch/repository && HOME=$home $home/.claude/bin/lowbeam --idea)" == "Suggestions are turned off."* ]]'
check "  and its commands leave it to Claude to run something, because Claude can ask first" \
  '! grep -q "!\`" $home/.claude/skills/*/SKILL.md'
check "  which it also does before something is turned on that costs money" \
  'allowed=$(grep "^allowed-tools:" $home/.claude/skills/lowbeam/SKILL.md) && [[ $allowed == *"--set lines:"* ]] &&
    ! grep -qE -- "--set(:|[^,]*(topics|suggestions|upgrades))" <<< $allowed'
first=$(sum $settings); run
check "a second run changes nothing" '[[ $code == 0 && "$(sum $settings)" == $first && ! -e $data/backups ]]'
run --highest-effort
check "--highest-effort adds the start command" '[[ $code == 0 ]] && has_start_command'
first=$(sum $home/.zshrc); print "# an old one of ~/.claude/bin/lowbeam" > $home/.claude/bin/claude.zsh; run
check "  a later run without it renews the command and leaves .zshrc alone" \
  '[[ "$(sum $home/.zshrc)" == $first ]] && cmp -s $project/claude.zsh $home/.claude/bin/claude.zsh'
run --highest-effort
check "  and one with it adds no second line" '[[ "$(sum $home/.zshrc)" == $first ]]'

home no-line-break; printf 'export GREETING=hello' > $home/.zshrc; run --highest-effort
check "a .zshrc that ends without a line break stays whole" \
  '[[ "$(shell "print \$GREETING")" == hello ]] && has_start_command'
check "  and has a backup" '[[ "$(cat $data/backups/*-zshrc)" == "export GREETING=hello" ]]'

home others; print -r -- '{
  "name": "Zoë", "hooks": {
    "Stop": [{"hooks": [{"type": "command", "command": "say é"}]}],
    "PostCompact": [{"matcher": "auto", "hooks": [{"type": "command", "command": "say done"}]}]
  }, "list": [1, 2.50, null], "last": true
}' > $settings; chmod 600 $settings; cp $settings $scratch/before; run
check "settings of others stay as they are, hooks on the same event too" \
  '[[ $code == 0 ]] && same_but_for_ours $scratch/before && grep -q "say done" $settings && grep -q "say é" $settings'
check "  with their permissions, and a backup" '[[ $(stat -f %Lp $settings) == 600 ]] && cmp -s $scratch/before $data/backups/*-settings.json'

home changed; print -r -- '{
  "statusLine": {"type": "command", "command": "~/.claude/bin/lowbeam", "padding": 1},
  "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "~/.claude/bin/lowbeam --hook", "timeout": 9}]}]}
}' > $settings; run
check "what somebody has changed in our settings stays" \
  '[[ $code == 0 ]] && grep -q "\"padding\": 1" $settings && grep -q "\"timeout\": 9" $settings &&
    (($(grep -c "lowbeam --hook" $settings) == 8))'
home windows; printf '{\r\n  "theme": "dark"\r\n}\r\n' > $settings; run
check "every line ends as the others in the file do" \
  '[[ $code == 0 && $(grep -c $'"'"'\r$'"'"' $settings) == $(wc -l < $settings | tr -d " ") ]]'

home broken; print '{"a": 1,}' > $settings; run
check "settings that are no JSON are left alone, and nothing is installed" \
  '[[ $code != 0 && "$(cat $settings)" == "{\"a\": 1,}" && "$(ls $home/.claude)" == settings.json ]]'
home link; print '{}' > $home/elsewhere.json; ln -s $home/elsewhere.json $settings; run
check "a settings.json that is a link stays one" '[[ $code == 0 && -L $settings ]] && grep -q hook $home/elsewhere.json'

home volume; ln -s $scratch/gone/settings.json $settings; run
check "  and one that leads to a volume that is not there at the moment is left alone" \
  '[[ $code == 1 && -L $settings && "$(ls $home/.claude)" == settings.json ]] && grep -q "gone/settings.json" $home/output'
home emptied; print '{"hooks": {"Stop": [], "PreToolUse": []}}' > $settings; run
check "an event whose hooks somebody has deleted is no reason to refuse" \
  '[[ $code == 0 ]] && (($(grep -c "lowbeam --hook" $settings) == 8))'

home twice; for number in 1 2 3; do
  HOME=$home PATH=$scratch/tools:/usr/bin:/bin zsh $project/install.sh > $home/output.$number 2>&1 &
  installers+=($!)
done
for installer in $installers; do wait $installer || ((failures++)); done
check "whoever installs it in several windows at once has it afterwards, and is told so in each of them" \
  '[[ $failures == 0 && -x $home/.claude/bin/lowbeam && $(ls -A $home/.claude/bin) == lowbeam ]] &&
    (($(grep -c "lowbeam --hook" $settings) == 8 && $(cat $home/output.* | grep -c "is installed") == 3))'

home namesake; mkdir -p $home/.claude/skills/build-next; print theirs > $home/.claude/skills/build-next/SKILL.md; run
check "a command of somebody else with the same name stays, and nothing is installed" \
  '[[ $code == 1 && "$(cat $home/.claude/skills/build-next/SKILL.md)" == theirs && ! -e $settings && ! -e $home/.claude/bin ]] &&
    grep -q "another name" $home/output'

home ideas; run --with-ideas
check "--with-ideas turns on what asks Claude" '[[ $code == 0 && $(grep -c "sonnet\|haiku" $data/config.json) == 3 ]]'
run --without-ideas
check "  and --without-ideas turns it off" '[[ $code == 0 && $(grep -c "\"off\"" $data/config.json) == 3 ]]'
at_terminal() { # at_terminal <answer> ... : installs it in a window, where somebody has typed ahead and gives these answers
  mkdir -p $home/tmp; HOME=$home TMPDIR=$home/tmp PATH=$scratch/tools:/usr/bin:/bin /usr/bin/python3 -B - $project/install.sh "$@" > $home/output 2>&1 <<'PYTHON'
import os, pty, sys
installer, *answers = sys.argv[1:]
process, terminal = pty.fork()
if process == 0: os.execv("/bin/zsh", ["zsh", installer])
os.write(terminal, b"n\n\n")
seen = b""
while True:
    try: new = os.read(terminal, 4096)
    except OSError: break
    if not new: break
    seen += new
    if answers and seen.endswith((b"[Y/n] ", b"for no: ")): os.write(terminal, answers.pop(0).encode() + b"\n")
print(seen.decode())
PYTHON
}
home yes; at_terminal ""
check "at a terminal it asks before Claude costs something, and return alone means yes" \
  'grep -q "Turn it on? \[Y/n\]" $home/output && [[ "$(grep -c "sonnet\|haiku" $data/config.json)" == 3 ]]'
at_terminal n
check "  but only once" '! grep -q "\[Y/n\]" $home/output && [[ "$(grep -c "sonnet\|haiku" $data/config.json)" == 3 ]]'
home no; at_terminal "what?" n
check "  and no means no" 'grep -q "is installed" $home/output && [[ "$(grep -c "\"off\"" $data/config.json)" == 3 ]]'

home cancelled; at_terminal $'\x03'
check "  Ctrl-C there ends it, and nothing of it is left behind" \
  'grep -q "Turn it on?" $home/output && [[ -z "$(ls -A $home/.claude $home/tmp | grep -v "^$\|:$")" && ! -e $data/config.json ]]'

home old; print "2.1.335 (Claude Code)" > $scratch/claude; run
check "an old Claude Code is not touched" \
  '[[ $code == 1 && -z "$(ls $home/.claude)" ]] && grep -q "claude update" $home/output'
print "2.1.356 (Claude Code)" > $scratch/claude; mv $scratch/tools/claude $scratch/elsewhere; run
check "and without Claude Code, there is nothing to install it for" \
  '[[ $code == 1 && -z "$(ls $home/.claude)" ]] && grep -q https $home/output'
mv $scratch/elsewhere $scratch/tools/claude
print 13.7.8 > $scratch/macos; run
check "an old macOS is told of at once" '[[ $code == 1 && -z "$(ls $home/.claude)" ]] && grep -q "macOS 14" $home/output'
print 27.2 > $scratch/macos; print 6.1.2 > $scratch/swift; run
check "an old Swift is told of before it builds" \
  '[[ $code == 1 && -z "$(ls $home/.claude)" ]] && grep -q "Swift 6.2 or later.*here is 6.1.2" $home/output'

# A release has the program beside the installer. Nothing on this Mac is needed then, and it does not matter how it came.
home release; cp $program $project/lowbeam
find $project | while read -r file; do xattr -w com.apple.quarantine "0083;00000000;Safari;" $file; done; run
check "a release needs no Swift, and its program starts although it was downloaded" \
  '[[ $code == 0 && "$(HOME=$home $home/.claude/bin/lowbeam --version)" == <->.<->(|.<->) ]] &&
    ! xattr -r $home/.claude | grep -q quarantine'
rm $project/lowbeam; xattr -cr $project; print 6.2.1 > $scratch/swift

# Read from a pipe, the installer gets the latest release. A stand-in for curl has one. The folder it is called in looks
# like a project, which must not matter.
mkdir -p $scratch/release; cp -R $project $scratch/release/lowbeam; cp $program $scratch/release/lowbeam/lowbeam
(cd $scratch/release && zip -q -r $scratch/lowbeam.zip lowbeam)
print -r -- "#!/bin/sh
echo \"\$*\" >> $scratch/asked
while [ \"\$1\" != -o ]; do shift; done
cp $scratch/\$(cat $scratch/found) \"\$2\"" > $scratch/tools/curl
chmod +x $scratch/tools/curl
pipe() { # pipe <bytes of the installer that arrive> [options]
  (cd $scratch/release/lowbeam && head -c $1 $project/install.sh |
    HOME=$home PATH=$scratch/tools:/usr/bin:/bin /bin/zsh -s -- ${@[2,-1]}) > $home/output 2>&1; code=$?
}
home pipe; print lowbeam.zip > $scratch/found; pipe 100000 --with-ideas
check "one line installs the latest release, with the options behind it" \
  '[[ $code == 0 && -x $home/.claude/bin/lowbeam ]] && grep -q sonnet $data/config.json && grep -q "lowbeam --hook" $settings &&
    [[ "$(cut -d " " -f 4 $scratch/asked)" == https://github.com/lowbeam-labs/lowbeam/releases/latest/download/lowbeam.zip ]]'
home first
HOME=$home PATH=$scratch/tools:/usr/bin:/bin zsh $scratch/release/lowbeam/install.sh --highest-effort |
  grep -q "is installed"
check "  all of it, also for whoever reads only the first line of what it says" \
  '[[ -x $home/.claude/bin/lowbeam ]] && grep -q "lowbeam --hook" $settings'
home cut; pipe 1500
check "  and nothing happens when only a part of the installer has arrived" \
  '[[ $code != 0 && -z "$(ls $home/.claude)" ]] && (($(wc -l < $scratch/asked) == 1))'
home offline; print nothing > $scratch/found; pipe 100000
check "  or when there is no connection" \
  '[[ $code == 1 && -z "$(ls $home/.claude)" ]] && grep -q "could not be downloaded" $home/output'

home unusual; print 'setopt ksh_arrays sh_word_split no_unset no_clobber glob_subst; print hello' > $home/.zshenv
HOME=$home PATH=$scratch/tools:/usr/bin:/bin zsh $project/install.sh > $home/output 2>&1; code=$?
check "unusual settings of the shell do not matter" '[[ $code == 0 && -x $home/.claude/bin/lowbeam ]]'
home elsewhere; mkdir $home/shell; print 'ZDOTDIR=~/shell; print hello' > $home/.zshenv; run --highest-effort
check "the start command is where zsh looks for its files, also when only that knows where" \
  '[[ $code == 0 && ! -e $home/.zshrc ]] && grep -q "source ~/.claude/bin/claude.zsh" $home/shell/.zshrc && has_start_command'
home alone; mkdir $home/downloads; cp $project/install.sh $home/downloads/; print lowbeam.zip > $scratch/found
# What else is there is none of its business.
touch $home/downloads/Package.swift; print "touch $home/ran" > $home/downloads/lowbeam; chmod +x $home/downloads/lowbeam
HOME=$home PATH=$scratch/tools:/usr/bin:/bin zsh $home/downloads/install.sh > $home/output 2>&1; code=$?
check "the installer alone gets the rest, wherever somebody has put it" \
  '[[ $code == 0 && -x $home/.claude/bin/lowbeam && ! -e $home/ran ]]'
home license; mv $scratch/tools/swift $scratch/swift-before
print '#!/bin/sh
echo "You have not agreed to the Xcode license agreements." >&2; exit 69' > $scratch/tools/swift; chmod +x $scratch/tools/swift; run
check "when Swift does not work, it is said what it says" \
  '[[ $code != 0 && -z "$(ls $home/.claude)" ]] && grep -q "Xcode license" $home/output'
mv $scratch/swift-before $scratch/tools/swift

home folder; other=$home/work; CLAUDE_CONFIG_DIR=$other run
check "another folder for the settings has them and the commands" \
  '[[ $code == 0 && -f $other/skills/build-next/SKILL.md && ! -e $settings ]] && grep -q "lowbeam --hook" $other/settings.json'
removal=$(sed -n 's/^To remove it: //p' $home/output); uninstall
check "  which work until they are removed there, too" \
  '[[ $code == 0 && -x $home/.claude/bin/lowbeam ]] && grep -q "lowbeam --hook" $other/settings.json && grep -qF $removal $home/output'
(cd / && HOME=$home PATH=/usr/bin:/bin zsh -f -c $removal) > $home/output 2>&1; code=$?
check "  with the command that was named" \
  '[[ $code == 0 && ! -e $home/.claude/bin/lowbeam && "$(cat $other/settings.json)" == "{}" ]]'
home relative; cd $home; CLAUDE_CONFIG_DIR=work run; cd - > /dev/null
check "  and one that is no whole path, so that Claude Code would look for it anywhere, is refused" \
  '[[ $code == 1 && -z "$(ls -A $home/.claude)" && ! -e $home/work ]] && grep -q "whole path" $home/output'

home gone; print -r -- '{
  "statusLine": {"type": "command", "command": "echo mine"}, "theme": "dark"
}' > $settings; print "alias a=b" > $home/.zshrc; cp $settings $scratch/before; run --highest-effort --with-ideas; uninstall
check "removing it leaves everything as it was before" \
  '[[ $code == 0 && "$(cat $home/.zshrc)" == "alias a=b" ]] && cmp -s $scratch/before $settings &&
    [[ -z "$(find $home/.claude $home/Library/Caches -type f 2> /dev/null | grep -v settings.json)" ]]'
check "  but for what it has kept, and says where that is" '[[ -f $data/config.json ]] && grep -q "still in ~/Library/Application Support/lowbeam" $home/output'

home reset; run --with-ideas; lowbeam --set icons false > /dev/null; lowbeam --reset > $home/output
check "everything can look as usual again, without anything being lost that Claude does" \
  '[[ "$(lowbeam --choices | grep -c "now: as usual")" == 7 && $(grep -c "sonnet\|haiku" $data/config.json) == 3 ]] && grep -q "stays as it is" $home/output'

home option; run --bogus
check "an unknown option does nothing" '[[ $code == 64 && -z "$(ls $home/.claude)" ]] && grep -q usage $home/output'
check "nothing was written into the project" '[[ "$(files)" == $before ]]'

print "$failed failed"
exit $((failed > 0))
