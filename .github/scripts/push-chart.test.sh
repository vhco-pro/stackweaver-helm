#!/usr/bin/env bash
# Copyright (c) 2026 VH & Co BV. Licensed under the Business Source License 1.1. See LICENSE for details.
#
# Tests push-chart.sh with a fake helm. FAIL_TAGS is how many pushes end in GHCR's "not found" for the
# tag, FAIL_PULLS how many pulls do; WRONG=1 makes the version resolve to another chart.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
dir="$(mktemp -d)"
mkdir "$dir/bin"
cat >"$dir/bin/helm" <<'HELM'
#!/usr/bin/env bash
count() { local n; n=$(($(cat "$STATE/$1" 2>/dev/null || echo 0) + 1)); echo "$n" >"$STATE/$1"; echo "$n"; }
digest="sha256:$(printf 'a%.0s' {1..64})"
case "$1" in
  push)
    if (($(count push) <= FAIL_TAGS)); then
      echo "Error: failed to perform \"Tag\" on destination: $digest: not found" >&2; exit 1
    fi
    echo "Pushed: ghcr.io/x/charts/stackweaver:1.2.3"; echo "Digest: $digest"; cp "$2" "$STATE/chart" ;;
  pull)
    if (($(count pull) <= FAIL_PULLS)); then echo "Error: ghcr.io/x/charts/stackweaver:1.2.3: not found" >&2; exit 1; fi
    [ -z "$WRONG" ] || digest="sha256:$(printf 'b%.0s' {1..64})"
    echo "Pulled: ghcr.io/x/charts/stackweaver:1.2.3"; echo "Digest: $digest"
    cp "$STATE/chart" "$6/stackweaver-1.2.3.tgz" ;;
esac
HELM
chmod +x "$dir/bin/helm"
echo chart >"$dir/stackweaver-1.2.3.tgz"
export PATH="$dir/bin:$PATH" PUSH_ATTEMPTS=3 PUSH_PAUSE=0
failed=0

# check NAME WANT_STATUS WANT_STDOUT WANT_STDERR: FAIL_TAGS, FAIL_PULLS and WRONG come from the caller.
check() {
  local status=0 out
  STATE="$(mktemp -d)"; export STATE
  out="$("$here/push-chart.sh" "$dir/stackweaver-1.2.3.tgz" 1.2.3 oci://ghcr.io/x/charts 2>"$STATE/err")" || status=$?
  if [ "$status" = "$2" ] && [ "$out" = "$3" ] && grep -qF -- "$4" "$STATE/err"; then echo "ok   $1"
  else echo "FAIL $1: status $status, stdout '$out'"; sed 's/^/     /' "$STATE/err"; failed=1; fi
}

digest="sha256:$(printf 'a%.0s' {1..64})"
export FAIL_TAGS=0 FAIL_PULLS=0 WRONG=
check "a push that works prints the digest" 0 "$digest" "Pushed:"
FAIL_TAGS=2 check "a refused tag is tried again" 0 "$digest" 'failed to perform "Tag"'
FAIL_TAGS=9 check "a tag that is never accepted fails, though the error names a digest" 1 "" "::error::stackweaver 1.2.3 was not published"
FAIL_PULLS=2 check "a version that resolves a little later passes" 0 "$digest" "not found"
FAIL_PULLS=9 check "a version that never resolves fails" 1 "" "cannot be pulled by its version"
WRONG=1 check "a version that resolves to another chart fails" 1 "" "resolves to sha256:bbbb"
exit "$failed"
