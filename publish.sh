#!/bin/zsh
# Publishes a version: exactly what GitHub has built from its tag and tested, with the message of the tag as its notes.
# Only the owner of the repository can do that. Before it, the number has to be in Version.swift, committed and pushed:
#
#   git tag -s v1.1.0 && git push origin v1.1.0
#
# usage: publish.sh v1.1.0      once GitHub is done with it
set -euo pipefail

fail() { print -u2 -r -- $1; exit ${2:-1}; }
[[ $# == 1 && $1 == v<->.<->.<-> ]] || fail "usage: publish.sh v1.1.0" 64

cd ${0:A:h}
tag=$1
[[ "$(git cat-file -t refs/tags/$tag 2> /dev/null)" == tag ]] || fail "There is no tag $tag with a message."
number=$(git show $tag:Sources/StatusLineKit/Setup/Version.swift | sed -n 's/.*static let current = "\(.*\)"/\1/p')
[[ $tag == v$number ]] || fail "The program that $tag names says that it is version $number."

repository=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
run=$(gh run list --repo $repository --workflow release.yml --branch $tag --commit "$(git rev-parse "$tag^{commit}")" \
  --status success --limit 1 --json databaseId --jq '.[].databaseId')
[[ -n $run ]] || fail "GitHub is not done with $tag, or a test has failed: gh run list --workflow release.yml"

scratch=$(mktemp -d)
trap 'rm -r $scratch' EXIT; trap 'exit 130' INT TERM
gh run download $run --repo $repository --name release --dir $scratch
for file in $scratch/{lowbeam.zip,install.sh}; do
  gh attestation verify $file --repo $repository --signer-workflow $repository/.github/workflows/release.yml \
    --source-ref refs/tags/$tag > /dev/null
done
git tag --list $tag --format '%(contents:body)' > $scratch/notes.md
gh release create $tag $scratch/{lowbeam.zip,install.sh} --repo $repository --verify-tag \
  --title "Lowbeam $number" --notes-file $scratch/notes.md
