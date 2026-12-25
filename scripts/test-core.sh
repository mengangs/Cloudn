#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../CloudnKit"

fixture_log="$(mktemp "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/cloudn-fixture.XXXXXXXX")"
python3 -u Tests/Server/test_server.py 0 >"$fixture_log" 2>&1 &
server=$!
cleanup() {
    kill "$server" 2>/dev/null || true
    rm -f "$fixture_log"
}
trap cleanup EXIT

for attempt in {1..60}; do
    port="$(head -n 1 "$fixture_log")"
    if [[ "$port" =~ ^[0-9]+$ ]]; then
        echo "Cloudn test fixture listening on loopback port $port"
        CLOUDN_TEST_SERVER="http://127.0.0.1:$port" swift test "$@"
        exit
    fi
    kill -0 "$server" 2>/dev/null || break
    sleep 0.5
done
echo 'Test server did not bind.' >&2
cat "$fixture_log" >&2
exit 1
