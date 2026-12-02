#!/usr/bin/env bash
# Source from Bash, then call oscc_prepare_review_build with the expected SHA.
# Prints only sanitized errors. It reads no secrets and modifies no files.

oscc_prepare_review_build() {
  local expected="${1:-}" root repository status revision version
  root="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)" || return 1
  repository="$(git -C "$root" rev-parse --show-toplevel)" || return 1
  if [[ "$root" != "$repository" ]]; then
    echo "Build source is not the repository root." >&2
    return 1
  fi

  revision="$(git -C "$root" rev-parse --verify 'HEAD^{commit}')" || return 1
  if [[ ! "$revision" =~ ^[0-9a-f]{40}$ || "$revision" != "$expected" ]]; then
    echo "Build checkout does not match the expected full source revision." >&2
    return 1
  fi

  status="$(git -C "$root" status --porcelain --untracked-files=normal)" || return 1
  if [[ -n "$status" ]]; then
    echo "Review builds require a clean source tree. Commit or move local changes first." >&2
    return 1
  fi

  version="$(awk '/^version:/ {print $2}' "$root/pubspec.yaml")" || return 1
  local format='^([0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.-]+)?)\+([1-9][0-9]*)$'
  if (( ${#version} > 64 )) || [[ ! "$version" =~ $format ]]; then
    echo "Review build requires a pubspec version with a positive build number." >&2
    return 1
  fi

  oscc_build_name="${BASH_REMATCH[1]}"
  oscc_build_number="${BASH_REMATCH[3]}"
  oscc_revision="$revision"
  oscc_version="$version"
  oscc_review_defines=(
    "--dart-define=OSCC_REVIEW_REVISION=$oscc_revision"
    "--dart-define=OSCC_REVIEW_VERSION=$oscc_version"
  )
}
