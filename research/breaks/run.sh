#!/bin/bash
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd)
export MPLBACKEND=Agg
export PYTHONDONTWRITEBYTECODE=1
uv run --project "$here" --locked --offline python "$here/prepare.py" --verify
exec uv run --project "$here" --locked --offline python "$here/study.py" "$@"
