#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../CloudnKit"
python3 Tests/Server/test_server.py 8765 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for attempt in {1..20}; do
    if python3 -c 'import socket; socket.create_connection(("127.0.0.1", 8765), 1).close()' 2>/dev/null; then
        CLOUDN_TEST_SERVER=http://127.0.0.1:8765 swift test "$@"
        exit
    fi
    sleep 0.5
done
echo 'Test server did not start.' >&2
exit 1
