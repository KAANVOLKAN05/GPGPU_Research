#!/bin/bash
# Double-well sweep into the high-temperature regime, one temperature after
# another, each spread over all GPUs.
#
# t_max = about 5 * tau_r, where tau_r = 1/lambda_1 is the EXACT relaxation time
# (lowest odd eigenvalue of the 1D Fokker-Planck operator), not the Kramers
# value, because Kramers is the thing that fails here.
# Every t_max is a multiple of 3, so n_steps = t_max/0.01 is divisible by
# n_saves = 300 and the run really ends at t_max (integer division in
# langevin.cu otherwise drops the remainder).
#
#   dV/temp   temp       tau_r exact  tau_r Kramers  t_max  steps
#   2.00      0.0625     17.6         16.4           90     9000   (overlap with old sweep)
#   1.50      0.083333   10.0         10.0           51     5100
#   1.25      0.1        7.42         7.75           36     3600
#   1.00      0.125      5.34         6.04           27     2700
#   0.75      0.166667   3.69         4.70           18     1800
#   0.50      0.25       2.36         3.66           12     1200
#   0.25      0.5        1.26         2.85           6      600

N_GPUS=6
TOTAL=8000000
BIN=./langevin

TEMPS=(0.0625 0.083333 0.1 0.125 0.166667 0.25 0.5)
TMAXS=(90     51       36  27    18       12   6)

# ---------------------------------------------------------------- checks ---
[ -x "$BIN" ] || { echo "missing $BIN (compile first)"; exit 1; }
[ ${#TEMPS[@]} -eq ${#TMAXS[@]} ] || { echo "TEMPS and TMAXS differ in length"; exit 1; }
for tm in "${TMAXS[@]}"; do
    (( tm % 3 == 0 )) || { echo "t_max $tm is not a multiple of 3"; exit 1; }
done

BASE=$((TOTAL / N_GPUS))
REM=$((TOTAL % N_GPUS))
TOTAL_START=$SECONDS

# ------------------------------------------------------------------ sweep ---
for i in "${!TEMPS[@]}"; do
    TEMP=${TEMPS[$i]}
    TMAX=${TMAXS[$i]}
    OUTDIR=dw_T$TEMP

    if [ -d "$OUTDIR" ] && ls "$OUTDIR"/gpu*_counts.bin >/dev/null 2>&1; then
        echo "skip temp $TEMP: $OUTDIR already holds results (delete it to rerun)"
        continue
    fi
    mkdir -p "$OUTDIR"
    RUN_START=$SECONDS
    PIDS=()

    for g in $(seq 0 $((N_GPUS - 1))); do
        N=$BASE; (( g < REM )) && N=$((BASE + 1))
        SEED=$((1000 * (i + 1) + g))     # unique per temperature and GPU
        CUDA_VISIBLE_DEVICES=$g $BIN $SEED "$OUTDIR/gpu$g" $N $TEMP $TMAX \
            > "$OUTDIR/gpu$g.log" 2>&1 &
        PIDS+=($!)
    done

    FAIL=0
    for p in "${PIDS[@]}"; do wait $p || FAIL=1; done
    if (( FAIL )); then
        echo "temp $TEMP: at least one GPU failed, see $OUTDIR/gpu*.log"; exit 1
    fi
    echo "temp $TEMP (t_max $TMAX) finished in $((SECONDS - RUN_START)) s"
done

echo "sweep finished in $((SECONDS - TOTAL_START)) s"
