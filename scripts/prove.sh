#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product VoicerestSelfCheck
check="$(swift build -c release --show-bin-path)/VoicerestSelfCheck"
"$check" --offline
for fault in response isolation speakers resume notify settings preview bridge gain peak delay silence click pause tail recovery finite work; do
    case "$fault" in
        response) expected=6 ;;
        isolation|resume|notify|preview|bridge) expected=2 ;;
        *) expected=3 ;;
    esac
    status=0
    log=$("$check" --inject "$fault") || status=$?
    if [[ $status != 1 || $(grep -c "^FAIL $fault " <<<"$log") != "$expected" || $(grep -c '^FAIL ' <<<"$log") != "$expected" ]]; then
        echo "Unexpected result for $fault (exit $status)"
        echo "$log"
        exit 1
    fi
    echo "Confirmed $fault injection (exit $status, $expected cases)"
    grep '^FAIL ' <<<"$log"
done
