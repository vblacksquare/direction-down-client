#!/usr/bin/env bash
# CI only: what an annotated tag says, for the release and the client's "What is new". The first line of its message
# is the title, the rest (Markdown) the notes. Writes build/title.txt and build/notes.md, both empty for a
# lightweight tag.
set -euo pipefail
tag=${GITHUB_REF_NAME:?set GITHUB_REF_NAME}
# actions/checkout can leave the tag pointing straight at the commit: fetch the tag itself.
git fetch --force --quiet origin "refs/tags/$tag:refs/tags/$tag"
mkdir -p build
: >build/title.txt
: >build/notes.md
if [ "$(git cat-file -t "$tag")" = tag ]; then
	git tag -l --format='%(contents:subject)' "$tag" >build/title.txt
	git tag -l --format='%(contents:body)' "$tag" >build/notes.md
fi
