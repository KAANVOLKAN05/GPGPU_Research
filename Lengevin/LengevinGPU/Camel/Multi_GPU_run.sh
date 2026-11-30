#!/bin/bash
# Runs langevin on every GPU at the same time, one copy per GPU.

N_GPUS=8                 # number of lines from nvidia-smi -L
TOTAL=1000000            # total particles across all GPUs
PREFIX=camel             # output files: camel_gpu0_counts.bin, ...

PER_GPU=$((TOTAL / N_GPUS))

for g in $(seq 0 $((N_GPUS - 1))); do
    # CUDA_VISIBLE_DEVICES=g : this copy only sees GPU g
    # seed = g               : every copy gets different random numbers
    CUDA_VISIBLE_DEVICES=$g ./langevin $g ${PREFIX}_gpu$g $PER_GPU > ${PREFIX}_gpu$g.log &
done

wait                     # wait until all copies have finished
echo "All $N_GPUS runs finished."