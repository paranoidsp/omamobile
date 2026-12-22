#!/usr/bin/env bash
# phone.lua honours ~/.local/state/mobile-os/desktop-mode: with it, no maximize rule or gap override is
# registered (Omarchy's desktop rules apply); without it, the phone layout is registered. Stubs hl/o.
set -u
here=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cat > "$T/run.lua" <<'LUA'
local n = { maximize = 0, gaps = 0, rules = 0 }
local any; any = setmetatable({}, { __index = function() return any end, __call = function() return any end })
local noop = any
local stub = setmetatable({}, { __index = function(_, k)
  if k == "window_rule" then return function(r) n.rules = n.rules + 1; if r.maximize == true then n.maximize = n.maximize + 1 end end end
  if k == "config" then return function(c) if c.general then n.gaps = n.gaps + 1 end end end
  return noop end })
hl = stub
o = setmetatable({}, { __index = function() return noop end })
local ok, err = pcall(dofile, arg[1])
if not ok then io.stderr:write(tostring(err), "\n") os.exit(2) end
print(n.maximize, n.gaps)
LUA
fail=0
LUA=$(command -v lua5.4 || command -v lua) || { echo "ok desktop mode: no lua, skipped"; exit 0; }
mkdir -p "$T/off"; r=$(HOME="$T/off" "$LUA" "$T/run.lua" "$here/hypr/phone.lua" 2>&1) || { echo "not ok phone.lua (phone mode) errored: $r"; exit 1; }
set -- $r; [ "$1" -gt 0 ] && [ "$2" -gt 0 ] && echo "ok phone mode registers maximize and gaps" || { echo "not ok phone mode ($r)"; fail=1; }
mkdir -p "$T/on/.local/state/mobile-os"; touch "$T/on/.local/state/mobile-os/desktop-mode"
r=$(HOME="$T/on" "$LUA" "$T/run.lua" "$here/hypr/phone.lua" 2>&1) || { echo "not ok desktop mode errored: $r"; exit 1; }
set -- $r; [ "$1" = 0 ] && [ "$2" = 0 ] && echo "ok desktop mode skips maximize and gaps" || { echo "not ok desktop mode ($r)"; fail=1; }
exit $fail
