#!/bin/bash
# Only build the developer tool tests when testing the tools themselves.
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
    tools) shift; product=DevToolsFullUnitTests ;;
    "") echo "usage: $0 [tools] <filter>" >&2; exit 2 ;;
    *) product=EdenTests ;;
esac
filter="${1:?supply a test filter}"
shift
exec ../../scripts/serial swift test --test-product "$product" --filter "$filter" "$@"
