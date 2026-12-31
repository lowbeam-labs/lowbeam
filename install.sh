#!/bin/zsh
# Installs Lowbeam, a status line for Claude Code, or a newer version of it:
#
#   curl -fsSL https://github.com/lowbeam-labs/lowbeam/releases/latest/download/install.sh | zsh
#
# From a pipe like that, or as a file on its own, it gets the latest release and goes on with the ready program in
# there. In the folder of a release, it does so at once. In a copy of the source code, it builds the program first, for
# which Swift has to be there.
#
# usage: zsh install.sh [--with-ideas | --without-ideas] [--highest-effort]      see README.md
# As zsh is at first, whatever somebody has set in ~/.zshenv.
emulate -R zsh
set -euo pipefail

# In braces, so that nothing of it runs when only a part of it has arrived.
{
fail() { print -u2 -r -- $1; exit ${2:-1}; }

for option in $@; do
  [[ $option == (--with-ideas|--without-ideas|--highest-effort) ]] ||
    fail "usage: zsh install.sh [--with-ideas | --without-ideas] [--highest-effort]" 64
done

autoload -Uz is-at-least
is-at-least 14 "$(sw_vers -productVersion 2> /dev/null || print 0)" || fail "This needs macOS 14 or later."

scratch=$(mktemp -d)
trap 'rm -r $scratch' EXIT; trap 'exit 130' INT TERM

# A release and the source code have this, and no other folder in which somebody has put the installer alone.
package=${${ZSH_SCRIPT-}:+${ZSH_SCRIPT:A:h}}
if [[ -z $package || ! -f $package/skills/lowbeam/SKILL.md ]]; then
  release=https://github.com/lowbeam-labs/lowbeam/releases/latest/download/lowbeam.zip
  curl -fsSL -o $scratch/lowbeam.zip $release && unzip -q $scratch/lowbeam.zip -d $scratch ||
    fail "The latest release could not be downloaded: $release"
  zsh $scratch/lowbeam/install.sh $@
  exit
fi

if [[ -f $package/lowbeam ]]; then
  # A copy of its content alone has no mark of a download, with which macOS would not let it start.
  cat $package/lowbeam > $scratch/lowbeam
else
  xcode-select -p > /dev/null 2>&1 || fail "This is the source code, and there is nothing here to build it with. A \
release has the ready program and needs nothing else, see README.md. Or install Apple's command line tools with \
'xcode-select --install', and run this again."
  # It says itself what is wrong, such as that nobody has agreed to the license of a new Xcode.
  swift=$(swift --version 2> $scratch/why | sed -n 's/.*Swift version \([0-9.]*\).*/\1/p') || fail "$(<$scratch/why)"
  is-at-least 6.2 ${swift:-0} || fail "To build this, you need Swift 6.2 or later, which comes with Xcode 26 and its \
command line tools, and here is ${swift:-none}. A release has the ready program and needs nothing else, see README.md."
  build=(swift build --package-path $package --scratch-path $scratch/build --configuration release)
  $build --product lowbeam
  cat $($build --show-bin-path)/lowbeam > $scratch/lowbeam
fi
chmod 755 $scratch/lowbeam
$scratch/lowbeam --install $package $@
}
