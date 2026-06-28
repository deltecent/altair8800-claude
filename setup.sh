#!/bin/sh
# setup.sh — create the simdrive Python environment.
#
# The system Python is PEP-668 "externally managed", so pexpect can't be
# installed globally.  This creates an isolated venv at simdrive/.venv and
# installs pexpect into it.  Idempotent: re-run any time to repair/refresh.
#
#   ./setup.sh
#
# Afterwards, run driver/test scripts with simdrive/run, e.g.:
#   simdrive/run examples/smoke_test.py

set -e
here=$(cd "$(dirname "$0")" && pwd)
venv="$here/simdrive/.venv"

py=${PYTHON:-python3}
if ! command -v "$py" >/dev/null 2>&1; then
    echo "error: $py not found; set PYTHON=/path/to/python3 and retry" >&2
    exit 1
fi

if [ ! -x "$venv/bin/python" ]; then
    echo "Creating venv at $venv"
    "$py" -m venv "$venv"
fi

echo "Installing pexpect into the venv"
"$venv/bin/python" -m pip install --quiet --upgrade pip
"$venv/bin/python" -m pip install --quiet pexpect

"$venv/bin/python" - <<'PY'
import pexpect
print(f"OK: pexpect {pexpect.__version__} ready in venv")
PY

echo "Done. Run scripts with: $here/simdrive/run <script.py>"
