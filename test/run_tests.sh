#!/usr/bin/env bash
# Offline checks for longevity (no norns needed).
# usage: test/run_tests.sh [path/to/norns-checkout] ["tag ..."]   (default checkout: ../norns, then ../../norns)
# env: FX_CHECKOUT (sixolet/fx-style checkout, default ../fx), FX_RACK (vehka/fx v2 checkout, optional)
# needs: lua + luac (5.3+), git; optional: sclang/scsynth, uv (for numpy/soundfile/pillow)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(dirname "$HERE")"
if [ -n "${1:-}" ]; then NORNS="$1"
elif [ -d "$PROJ/../norns" ]; then NORNS="$PROJ/../norns"
else NORNS="$PROJ/../../norns"; fi
# the Lua stages run on every core in TAGS: stable and master (3.x) by default
TAGS="${2:-v2.9.4 origin/main}"
FIRST="${TAGS%% *}"
OUT="$(mktemp -d -t longevity-test-XXXX)"
PY="uv run -q --no-project --with numpy --with soundfile python -I -W ignore"
echo "== output: $OUT"

echo "== lua syntax"
luac -p "$PROJ/longevity.lua" "$PROJ"/lib/*.lua

# the core's Lua, then the harnesses that run against it (script, fx v1, fx rack)
lua_stages() {
  echo "== norns core $TAG"
  rm -rf "$OUT/core" "$OUT/data"; mkdir -p "$OUT/core"
  git -C "$NORNS" archive "$TAG" lua | tar -x -C "$OUT/core"

  echo "== lua harness (params, knob laws, enc/key, crow and midi CV, animation clock, session, monitor)"
  status=0
  lua "$HERE/harness.lua" "$OUT/core" "$PROJ" "$OUT/data/" > "$OUT/harness.log" 2>&1 || status=$?
  grep -v "clobber\|maintainer\|collision\|^!!!\|^pset >>" "$OUT/harness.log" || true
  [ "$status" = 0 ] || { echo "lua harness failed ($TAG)"; exit 1; }

  FX="$(cd "${FX_CHECKOUT:-$PROJ/../fx}" 2>/dev/null && pwd || true)"
  if [ -n "$FX" ] && [ -f "$FX/lib/fx.lua" ]; then
    echo "== fx mod effect: lib/mod.lua against $FX/lib/fx.lua"
    lua "$HERE/mod_harness.lua" "$OUT/core" "$PROJ" "$FX" "$OUT"
    if command -v uv >/dev/null; then
      uv run -q --no-project --with pillow python -I "$HERE/raster.py" "$OUT" menu_nofx menu_noscript menu_slot menu_mix menu_freq menu_live menu_sings menu_off
      echo "   $OUT/{menu_nofx,menu_noscript,menu_slot,menu_mix,menu_freq,menu_live,menu_sings,menu_off}.png"
    fi
  else
    echo "== fx mod effect: no fx checkout (set FX_CHECKOUT), skipped"
  fi

  # vehka/fx (the rack, v2 branch): set FX_RACK to a checkout of it
  FX_RACK="$(cd "${FX_RACK:-/nonexistent}" 2>/dev/null && pwd || true)"
  if [ -n "$FX_RACK" ] && [ -f "$FX_RACK/lib/core.lua" ]; then
    echo "== fx rack (vehka/fx): lib/mod.lua against $FX_RACK/lib/core.lua"
    lua "$HERE/mod_rack_harness.lua" "$OUT/core" "$PROJ" "$FX_RACK"
  fi
}
for TAG in $TAGS; do
  if ! git -C "$NORNS" rev-parse -q --verify "$TAG^{commit}" >/dev/null; then
    echo "== norns core $TAG: not in $NORNS (git fetch there?), skipped"
    continue
  fi
  lua_stages
done
# the later stages (previews, SuperCollider) use the first core
TAG="$FIRST"
rm -rf "$OUT/core"; mkdir -p "$OUT/core"
git -C "$NORNS" archive "$TAG" lua | tar -x -C "$OUT/core"

if command -v uv >/dev/null; then
  echo "== screen preview"
  mkdir -p "$OUT/framedata"
  lua "$HERE/frame.lua" "$OUT/core" "$PROJ" "$OUT" 2>&1 | grep -v "^pset >>" || true
  uv run -q --no-project --with pillow python -I "$HERE/raster.py" "$OUT" start default spec1 spec2 spec4 spec5 spec6 sings wah turning exp bypass
  echo "   $OUT/{start,default,spec1,spec2,spec4,spec5,spec6,sings,wah,turning,exp,bypass}.png"
fi

if command -v sclang >/dev/null; then
  echo "== engine compile + NRT renders"
  mkdir -p "$OUT/stub"
  cp "$HERE/CroneEngineStub.sc.stub" "$OUT/stub/CroneEngineStub.sc"
  cat > "$OUT/lang.yaml" <<YAML
includePaths:
  - $OUT/stub
  - $PROJ/lib
excludePaths: []
postInlineWarnings: false
YAML
  # name, source, then control/value pairs (render.scd); FREQ 0.532 is 1 kHz, where the spec
  # sheet's example curves sit
  F="freq 0.532 noise 0"
  runs=(
    "flat noise $F q 0.5 gain 0.5 tilt 0.5" "spec1 noise $F q 0 gain 0 tilt 0" "spec2 noise $F q 0.5 gain 0 tilt 0.8"
    "spec3 noise $F q 0.5 gain 0 tilt 0" "spec4 noise $F q 0 gain 0 tilt 0.5" "spec5 noise $F q 0.72 gain 0.5 tilt 0"
    "spec6 noise $F q 0.58 gain 0.2 tilt 0.4" "boost noise $F q 0.5 gain 1 tilt 0.5" "hp noise $F q 0.35 gain 0 tilt 1"
    "pad noise $F q 0.5 gain 0.5 tilt 0.5 input 1"
    "sings quiet $F q 1 gain 0.5 tilt 0" "sings_lo quiet freq 0.25 noise 0 q 1 gain 0.5 tilt 0"
    "voct quiet $F q 0.9 gain 0.5 tilt 0 mod_src 4 cv_f@2 1" "sings_notch quiet $F q 0.9 gain 0 tilt 0.5"
    "loud loud $F q 0.79 gain 1 tilt 0.5"
    "mono left $F q 0.6 field 1 spread 6" "stereo left $F q 0.6 field 2" "mw left $F q 0.6 field 3 spread 6"
    "byp pluck $F q 0.95 gain 1 bypass@2 1"
    "hiss quiet freq 1 q 0.5 gain 0.5 noise 1" "hiss_lo quiet freq 0.532 q 0.5 gain 0.5 noise 1"
  )
  pids=()
  for run in "${runs[@]}"; do
    set -- $run; name=$1; shift
    # POSIXLY_CORRECT: sclang's getopt would take a negative value for an option
    (cd "$OUT" && POSIXLY_CORRECT=1 timeout 120 sclang -l "$OUT/lang.yaml" "$HERE/render.scd" "$OUT" "$name" "$@" > "$OUT/render-$name.log" 2>&1) &
    pids+=($!)
    # a few at a time
    if [ ${#pids[@]} -ge 4 ]; then wait "${pids[@]}" || true; pids=(); fi
  done
  wait || true
  for run in "${runs[@]}"; do
    set -- $run
    grep -q "RENDER DONE" "$OUT/render-$1.log" && [ -f "$OUT/$1.wav" ] || { echo "render $1 failed, see $OUT/render-$1.log"; exit 1; }
  done
  if command -v uv >/dev/null; then $PY "$HERE/check_renders.py" "$OUT"; fi
  # fx mod effect: compiled beside each fx framework variant (needs a checkout of the fx mod with
  # remote "upstream" = sixolet/fx; the default branch is the sonocircuit-style fork)
  if [ -n "$FX" ] && [ -d "$FX/lib" ]; then
    mkdir -p "$OUT/fx_fork" "$OUT/fx_original"
    cp "$FX"/lib/*.sc "$OUT/fx_fork/"
    git -C "$FX" archive upstream/main lib 2>/dev/null | tar -x -C "$OUT/fx_original" --strip-components=1 || true
    for v in fork original; do
      ls "$OUT/fx_$v"/*.sc >/dev/null 2>&1 || { echo "-- fx $v: no sources, skipped"; continue; }
      echo "-- fx mod effect, $v framework"
      sed "s|excludePaths|  - $OUT/fx_$v\nexcludePaths|" "$OUT/lang.yaml" > "$OUT/lang_fx_$v.yaml"
      mkdir -p "$OUT/fx_$v/out"
      (cd "$OUT" && timeout 120 sclang -l "$OUT/lang_fx_$v.yaml" "$HERE/fx.scd" "$OUT/fx_$v/out" "$v" > "$OUT/render-fx-$v.log" 2>&1) || true
      grep "^OK\|^FAIL\|CHECKS" "$OUT/render-fx-$v.log" || { echo "fx render failed, see $OUT/render-fx-$v.log"; exit 1; }
      grep -q "CHECKS PASSED" "$OUT/render-fx-$v.log" || exit 1
      if command -v uv >/dev/null; then $PY "$HERE/rms.py" "$OUT/fx_$v/out/fx.wav" 0.2,2 2.2,4; fi
    done
  fi
  if [ -n "$FX_RACK" ] && [ -f "$FX_RACK/lib/FxUnit.sc" ]; then
    echo "-- fx rack effect (vehka/fx): native unit, def, NRT render (VOL -6 dB at 2 s: rms halves)"
    mkdir -p "$OUT/fx_rack/out"
    cp "$FX_RACK"/lib/*.sc "$OUT/fx_rack/"
    sed "s|excludePaths|  - $OUT/fx_rack\nexcludePaths|" "$OUT/lang.yaml" > "$OUT/lang_fx_rack.yaml"
    (cd "$OUT" && timeout 120 sclang -l "$OUT/lang_fx_rack.yaml" "$HERE/fx_rack.scd" "$OUT/fx_rack/out" > "$OUT/render-fx-rack.log" 2>&1) || true
    grep "^OK\|^FAIL\|CHECKS" "$OUT/render-fx-rack.log" || { echo "fx rack render failed, see $OUT/render-fx-rack.log"; exit 1; }
    grep -q "CHECKS PASSED" "$OUT/render-fx-rack.log" || exit 1
    if command -v uv >/dev/null; then
      $PY -c "
import sys, numpy as np, soundfile as sf
x, sr = sf.read(sys.argv[1]); assert not np.isnan(x).any()
a, b = [np.sqrt((x[int(t0*sr):int(t1*sr)]**2).mean()) for t0, t1 in ((1.0, 2.0), (3.0, 4.0))]
print(f'   rack render: rms {a:.4f} -> {b:.4f} after VOL -6 dB (ratio {b/a:.3f}, expect 0.5)')
assert 0.48 < b / a < 0.52" "$OUT/fx_rack/out/fx_rack.wav"
    fi
  fi
fi
echo "== done"
