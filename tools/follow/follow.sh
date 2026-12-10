#!/usr/bin/env bash
# Canonical follow bar (kit v3). One probe, one frame rate, no overrides.
# usage: tools/follow/follow.sh <outdir> [sub:seed ...]
#   default configs: 3:4242 5:4242 3:8 5:8 3:1234 5:1234 (serial, one Godot at a time)
#   GODOT_BIN: Godot 4.7.2 executable (as for scripts/check.sh)
set -euo pipefail
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$KIT/../.." && pwd)"
PROBE="$KIT/follow_probe_v3.gd"
FPS=30
OUT="${1:?usage: tools/follow/follow.sh <outdir> [sub:seed ...]}"
shift
GODOT_BIN="${GODOT_BIN:-/tmp/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64}"
[[ -x "$GODOT_BIN" ]] || { echo "Godot executable not found or not executable: $GODOT_BIN" >&2; exit 127; }
CFGS=("$@")
[[ ${#CFGS[@]} -eq 0 ]] && CFGS=("3:4242" "5:4242" "3:8" "5:8" "3:1234" "5:1234")
HEAD="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
DIRTY="$(git -C "$ROOT" status --porcelain --untracked-files=no -- scripts scenes tools 2>/dev/null | head -1)"
mkdir -p "$OUT"
rm -rf "$OUT/follow"
mkdir -p "$OUT/follow"
{
	echo "FOLLOW KIT v3 probe=tools/follow/follow_probe_v3.gd md5=$(md5sum "$PROBE" | cut -d' ' -f1)"
	echo "FOLLOW fps=--fixed-fps $FPS frames=9000 mode=idle head=$HEAD${DIRTY:+ (dirty)}"
} | tee "$OUT/header.txt"
[[ -d "$ROOT/.godot" ]] || timeout 300 "$GODOT_BIN" --headless --path "$ROOT" --editor --quit >/dev/null 2>&1 || true
for pair in "${CFGS[@]}"; do
	sub=${pair%%:*}; seed=${pair##*:}
	data="$(mktemp -d "${TMPDIR:-/tmp}/vault-follow.XXXXXX")"
	set +e
	PT_EMUC=0 PT_EMU=0 PT_SUB=$sub PT_SEED=$seed PT_MODE=idle PT_FRAMES=9000 PT_RELAY=0 PT_RECORDS="$data/rec.json" \
		PT_LOG="$OUT/follow/s${seed}_0${sub}_follow.log" XDG_DATA_HOME="$data" \
		timeout 900 "$GODOT_BIN" --headless --fixed-fps $FPS --path "$ROOT" --script res://tools/follow/follow_probe_v3.gd \
		> "$OUT/follow/s${seed}_0${sub}.stdout" 2>&1
	rc=$?
	set -e
	rm -rf -- "$data"
	echo "s$seed 0$sub exit $rc"
done
gzip -f "$OUT"/follow/*.jsonl
python3 "$KIT/gaps.py" "$OUT/follow" -v > "$OUT/follow-gaps.txt" 2>&1
grep -E "^RUN|^ END" "$OUT/follow-gaps.txt" | cut -c1-220 > "$OUT/summary.txt"
# The bar: every run wins with nobody dead, and every gap before and after Stock is <= 27 s.
python3 - "$OUT/follow-gaps.txt" <<'PY' | tee -a "$OUT/summary.txt"
import re, sys
ok = True
run = None
for line in open(sys.argv[1]):
    m = re.match(r"RUN (s\d+_\d+)_follow.* pre>=10: .* longest=([\d.]+) post>=10 n=\d+ longest=([\d.]+)", line)
    if m:
        run = m.group(1)
        pre, post = float(m.group(2)), float(m.group(3))
        good = pre <= 27.0 and post <= 27.0
        ok = ok and good
        print(f"GAPS {run} pre={pre:.1f} post={post:.1f} {'ok' if good else 'OVER 27'}")
    elif line.startswith(" END"):
        win = "reason=win" in line and "deaths={  }" in line
        ok = ok and win
        print(f"END  {run} {'win, nobody dead' if win else 'NOT A CLEAN WIN: ' + line.strip()}")
print("FOLLOW BAR", "PASS" if ok else "FAIL")
PY
