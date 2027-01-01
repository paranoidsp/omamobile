#!/bin/bash
# SPDX-License-Identifier: MIT
# The Report a problem page's backend is Python; the app starts every backend with bash. No -B or -I surprises: the
# tool it loads is the installed one.
exec /usr/bin/python3 -I -B "$(dirname -- "${BASH_SOURCE[0]}")/report.py" "$@"
