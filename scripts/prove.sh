#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product VoicerestSelfCheck
check="$(swift build -c release --show-bin-path)/VoicerestSelfCheck"
"$check" --offline
for fault in isolation speakers resume notify settings preview bridge gain peak delay silence click pause tail recovery finite work; do
    status=0
    log=$("$check" --inject "$fault") || status=$?
    if [[ $status != 1 || $(grep -c "^FAIL $fault " <<<"$log") != 2 || $(grep -c '^FAIL ' <<<"$log") != 2 ]]; then
        echo "Unexpected result for $fault (exit $status)"
        echo "$log"
        exit 1
    fi
    echo "Confirmed $fault injection (exit $status, two cases)"
    grep '^FAIL ' <<<"$log"
done
