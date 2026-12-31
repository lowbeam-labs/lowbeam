#!/bin/zsh
# Makes what everybody installs, in .build/package: lowbeam.zip, with the ready program for Macs with an Apple and with
# an Intel processor and what belongs to it, and install.sh, which gets that from GitHub. It passes all tests first, and
# nothing about the Mac that it is made on is in it. GitHub runs this for every proposal and for every version, see
# .github/workflows, and publish.sh publishes a version.
#
# usage: release.sh
set -euo pipefail

fail() { print -u2 -r -- $1; exit ${2:-1}; }
[[ $# == 0 ]] || fail "usage: release.sh" 64

package=${0:A:h}
cd $package
scratch=$(mktemp -d)
trap 'rm -r $scratch' EXIT; trap 'exit 130' INT TERM
folder=$scratch/lowbeam
mkdir $folder

swift format lint --strict --recursive Package.swift Sources Tests docs
swift test --scratch-path $scratch/tests
for processor in arm64 x86_64; do
  build=(swift build --scratch-path $scratch/$processor --configuration release --triple $processor-apple-macosx14.0)
  $build --product lowbeam
  # Without the names of files on this Mac, which are only there for a debugger.
  strip -S -x -o $scratch/lowbeam-$processor $($build --show-bin-path)/lowbeam 2> /dev/null
done
lipo -create -output $folder/lowbeam $scratch/lowbeam-*
codesign --force --sign - --identifier lowbeam $folder/lowbeam
Tests/installer.zsh $folder/lowbeam
Tests/end-to-end.zsh $folder/lowbeam

mkdir $folder/docs
cp docs/*.(md|png) $folder/docs/
cp -R README.md CONTRIBUTING.md CODE_OF_CONDUCT.md SECURITY.md LICENSE install.sh claude.zsh skills $folder/
for trace in $HOME $package $scratch "$(scutil --get ComputerName 2> /dev/null || true)"; do
  [[ -z $trace ]] || ! grep -raqF -- $trace $folder || fail "\"$trace\" is in the package:
$(grep -ralF -- $trace $folder)"
done

result=$package/.build/package
rm -rf $result
mkdir -p $result
cp install.sh $result/
(cd $scratch && zip -X -q -r $result/lowbeam.zip lowbeam)

# It has to work the way everybody gets it, in an empty home folder. For that, a stand-in for Claude Code will do.
mkdir -p $scratch/{home,tools}
print -r -- '#!/bin/sh
echo "99.0 (Claude Code)"' > $scratch/tools/claude
chmod +x $scratch/tools/claude
(cd $scratch/home && unzip -q $result/lowbeam.zip && export HOME=$PWD PATH=$scratch/tools:$PATH &&
  zsh lowbeam/install.sh --with-ideas && .claude/bin/lowbeam --demo) > $scratch/output 2>&1 ||
  fail "It cannot be installed: $(cat $scratch/output)"

print "$result, version $($folder/lowbeam --version)"
shasum -a 256 $result/*
