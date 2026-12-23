#!/usr/bin/env bash
# Copyright (c) 2026 VH & Co BV. Licensed under the Business Source License 1.1. See LICENSE for details.
#
# push-chart.sh TARBALL VERSION REGISTRY
#
# Pushes a packaged chart and prints its digest on stdout once the chart can be pulled by its version.
# Fails otherwise.
#
# helm push uploads the chart by digest and then tags it. GHCR can answer "not found" to the second step
# for a chart it has just accepted, which leaves a release nobody can pull by version (0.17.2 to 0.17.4,
# 2026-12-22). Pushing the same file again repeats only what is missing, so that is retried. The digest is
# read from helm's own "Digest:" line, never from an error message, which can name one too.
set -euo pipefail

tarball="$1" version="$2" registry="$3"
name="$(basename "$tarball" "-$version.tgz")"
attempts="${PUSH_ATTEMPTS:-6}" pause="${PUSH_PAUSE:-5}"
work="$(mktemp -d)"

# retry COMMAND: runs it up to $attempts times, waiting a little longer after each failure.
retry() {
  local i
  for ((i = 1; i <= attempts; i++)); do
    "$@" && return 0
    ((i == attempts)) || sleep $((pause * i))
  done
  return 1
}

digest_of() { sed -n 's/^Digest: \(sha256:[a-f0-9]\{64\}\)$/\1/p' "$1" | head -1; }

push() {
  helm push "$tarball" "$registry" >"$work/push.log" 2>&1 && [ -n "$(digest_of "$work/push.log")" ] && return 0
  echo "helm push did not finish:" >&2
  cat "$work/push.log" >&2
  return 1
}

# pullable: the version resolves for a customer's own command, to the chart that was just pushed.
pullable() {
  if ! helm pull "$registry/$name" --version "$version" --destination "$work" >"$work/pull.log" 2>&1; then
    cat "$work/pull.log" >&2
    return 1
  fi
  [ "$(digest_of "$work/pull.log")" = "$digest" ] && cmp -s "$tarball" "$work/$name-$version.tgz" && return 0
  echo "version $version resolves to $(digest_of "$work/pull.log"), not to $digest" >&2
  return 1
}

retry push || { echo "::error::$name $version was not published: helm push failed $attempts times" >&2; exit 1; }
digest="$(digest_of "$work/push.log")"
cat "$work/push.log" >&2
retry pullable || { echo "::error::$name $version was pushed as $digest but cannot be pulled by its version" >&2; exit 1; }
echo "$digest"
