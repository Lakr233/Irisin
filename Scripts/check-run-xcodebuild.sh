#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
wrapper="$root/Scripts/run-xcodebuild.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/check-run-xcodebuild.XXXXXX")"
trap 'rm -rf -- "${tmp:?}"' EXIT

cat <<'STUB' > "$tmp/xcodebuild"
#!/usr/bin/env bash
printf '%s\n' "${FAKE_XC_OUT:-}"
exit "${FAKE_XC_EXIT:-0}"
STUB
chmod +x "$tmp/xcodebuild"

assert_rc() {
    local name="$1" expected="$2" code="$3" out="$4" rc=0
    PATH="$tmp:/usr/bin:/bin" FAKE_XC_EXIT="$code" FAKE_XC_OUT="$out" \
        "$wrapper" >/dev/null 2>&1 || rc=$?
    if [[ "$rc" -ne "$expected" ]]; then
        echo "error: run-xcodebuild.sh case '$name': expected exit $expected, got $rc" >&2
        exit 65
    fi
}

assert_rc "benign-commit-graph" 0 0 $'skipping cache due to an error: The file “commit-graph-chain.lock” doesn’t exist.\n** BUILD SUCCEEDED **'
assert_rc "benign-tmp-graph" 0 0 $'  warning: skipping cache due to an error: The file “tmp_graph_HGbygm” doesn’t exist.\n** BUILD SUCCEEDED **'
assert_rc "benign-nonzero-exit" 65 65 $'skipping cache due to an error: The file “commit-graph-chain.lock” doesn’t exist.'
assert_rc "real-compiler-error" 1 0 $'Foo.swift:12:5: error: cannot find bar'
assert_rc "error-prefixed-cache" 1 0 $'error: skipping cache due to an error: fatal'
assert_rc "mixed-benign-and-real" 1 0 $'skipping cache due to an error: cache miss\nld: error: undefined symbol'
assert_rc "clean-success" 0 0 $'** BUILD SUCCEEDED **'
