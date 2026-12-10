# Follow bar (kit v3)

`tools/follow/follow.sh <outdir>` is the one follow bar. It plays the six idle configs
(sub 03 and 05, seeds 4242, 8, 1234) for 9000 frames at `--fixed-fps 30` and follows each
new Next tip once, the way a player clicks once. It then reports the longest stretch
without progress before and after Stock for every run.

- Bar: every run wins at 280 s with nobody dead, and every gap is at most 27 s.
- The header prints the probe md5, the frame rate and the head, so a result always says
  which probe made it. There is no probe override.
- `--fixed-fps 30` is required. Without it, headless frames are not simulation steps,
  9000 frames never reach the win, and logs differ run to run.
- Godot: `GODOT_BIN=/path/to/Godot_v4.7.2 tools/follow/follow.sh /tmp/follow-out`.
  Runs are serial (one Godot at a time), about 30 s each.

Files:
- `follow_probe_v3.gd`: the probe. Kit v2 plus no re-follow of a build tip while Next's
  2.0 s hold still shows it. Kit v2 placed duplicate buildings during that hold and
  read 25.0 s on 05 s1234 and 05 s8 when the honest numbers were 27.9 s and 33.1 s.
- `gaps.py`: turns the probe's per-frame `.jsonl` into the gap report.
- Output: `<outdir>/header.txt`, `follow/` (logs), `follow-gaps.txt`, `summary.txt`
  (one GAPS and END line per run, then `FOLLOW BAR PASS` or `FAIL`).
