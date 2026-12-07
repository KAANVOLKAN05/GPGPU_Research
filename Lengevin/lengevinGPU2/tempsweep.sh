#!/bin/bash
# One temperature of the double-well sweep, spread over all GPUs.

N_GPUS=8
TOTAL=8000000
TEMP=0.0208              # change for each run
TMAX=4500                 # change for each run
OUTDIR=dw_T$TEMP         # folder name includes the temperature

PER_GPU=$((TOTAL / N_GPUS))
mkdir -p $OUTDIR
SECONDS=0

for g in $(seq 0 $((N_GPUS - 1))); do
    CUDA_VISIBLE_DEVICES=$g ./langevin $g $OUTDIR/gpu$g $PER_GPU $TEMP $TMAX > $OUTDIR/gpu$g.log &
done

wait
echo "temp $TEMP finished in $SECONDS s. Output in $OUTDIR/"
