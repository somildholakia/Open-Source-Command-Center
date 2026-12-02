#!/usr/bin/env bash
set -euo pipefail
here="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
mkdir "$fixture/tool"
cp "$here/review_build_info.sh" "$fixture/tool/"
git -C "$fixture" init --quiet
printf '%s\n' 'version: 1.2.3-rc.1+42' > "$fixture/pubspec.yaml"
printf '%s\n' 'ignored.conf' > "$fixture/.gitignore"
git -C "$fixture" add .
commit() {
  git -C "$fixture" -c user.name=Fixture -c user.email=fixture@example.invalid \
    -c commit.gpgsign=false commit "$@" --quiet -m fixture
}
commit
revision="$(git -C "$fixture" rev-parse HEAD)"
source "$fixture/tool/review_build_info.sh"

# Allowed local Firebase config is ignored by repository policy.
touch "$fixture/ignored.conf"
oscc_prepare_review_build "$revision"
[[ "$oscc_revision" == "$revision" && "$oscc_version" == "1.2.3-rc.1+42" ]]
[[ "$oscc_build_name" == "1.2.3-rc.1" && "$oscc_build_number" == 42 ]]
[[ "${oscc_review_defines[0]}" == "--dart-define=OSCC_REVIEW_REVISION=$revision" ]]
[[ "${oscc_review_defines[1]}" == "--dart-define=OSCC_REVIEW_VERSION=1.2.3-rc.1+42" ]]

refuse() {
  if oscc_prepare_review_build "$1" 2>/dev/null; then
    echo 'Unexpectedly accepted an invalid review build.' >&2
    exit 1
  fi
}
refuse "${revision:0:8}"
refuse '1111111111111111111111111111111111111111'
touch "$fixture/untracked.txt"
refuse "$revision"
rm -- "$fixture/untracked.txt"
printf '%s\n' 'version: 1.2.3+0' > "$fixture/pubspec.yaml"
refuse "$revision"
commit -a
refuse "$(git -C "$fixture" rev-parse HEAD)"
echo 'Review build stamp preflight passed.'
