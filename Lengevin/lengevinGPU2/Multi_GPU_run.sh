#!/bin/bash
# Runs langevin on every GPU at the same time, one copy per GPU.
# All output goes into one folder.

N_GPUS=2                 # number of lines from nvidia-smi -L
TOTAL=100000000            # total particles across all GPUs
OUTDIR=camel_run         # folder for all files of this run

PER_GPU=$((TOTAL / N_GPUS))

mkdir -p $OUTDIR         # create the folder (no error if it already exists)

SECONDS=0                # bash's built-in timer, reset to 0

for g in $(seq 0 $((N_GPUS - 1))); do
    CUDA_VISIBLE_DEVICES=$g ./langevin $g $OUTDIR/gpu$g $PER_GPU > $OUTDIR/gpu$g.log &
done

wait
echo "All $N_GPUS runs finished in $SECONDS s. Output in $OUTDIR/"