#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../CloudnKit"
exec python3 -u Tests/Server/test_server.py --swift-test "$@"
