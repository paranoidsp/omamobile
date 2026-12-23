#!/bin/bash
# SPDX-License-Identifier: MIT
# The Apps page's backend is Python; the app starts every backend with bash.
exec /usr/bin/python3 -I "$(dirname -- "${BASH_SOURCE[0]}")/apps.py" "$@"
