# Langevin Monte Carlo on CUDA: Function Specification

Target: Tesla K80 (compute capability 3.7), CUDA 11.4, compiled with `-arch=sm_37`.
Scope: the Langevin Monte Carlo section of `FokkervsMC_2D.ipynb`. The FD solver, interpolation, RMS comparison and plotting remain in Python.
First target: double-well potential. Final target: three-hump camel potential.

---

## 1. Design decisions (fixed)

| Decision | Choice | Consequence |
|---|---|---|
| Build | CUDA only, no CPU reference build | Validation is against the Python notebook output |
| Binning | On the GPU | Particle positions never leave device memory |
| Output | Raw binary dump | No header; shape and dtype are known by convention on the Python side |
| Stored quantity | Integer counts per bin | Python applies the `density=True` normalization |
| Precision | `double` for positions and parameters | K80 FP64 is about 1/3 of FP32 rate, which is acceptable |
| RNG | cuRAND Philox (`curandStatePhilox4_32_10_t`), one state per particle | Matches NumPy statistically, not sample-for-sample |
| Parallel mapping | One GPU thread per particle | Scalar per-particle functions replace NumPy's vectorized array functions |

---

## 2. Program-level inputs and outputs

### 2.1 Inputs

All inputs are grouped in one `SimParams` struct, passed by value to kernels.

| Field | Type | Double well | Camel | Source in Python |
|---|---|---|---|---|
| `a`, `b`, `c` | `double` | 1, 2, 1 | unused | `a, b, c` |
| `temp` | `double` | 0.25 | 0.25 | `temp` / `temp_camel` |
| `dt` | `double` | 0.01 | 0.005 | `dt` / `dt_camel` |
| `t_max` | `double` | 4 | 20 | `t_max` / `t_max_camel` |
| `n_particles` | `int` | 1,000,000 | 1,000,000 | `n_particles` |
| `seed` | `unsigned long long` | 42 | 42 | `default_rng(42)` |
| `x0`, `y0`, `sigma` | `double` | 0, 0, 0.2 | 0, 0, 0.2 | starting Gaussian |
| `n_saves` | `int` | 100 | 100 | `n_saves` |
| `L` | `double` | 2.0 | 2.5 | `bins = linspace(-L, L, n_bins+1)` |
| `n_bins` | `int` | 100 | 100 | 101 edges → 100 bins |

Derived fields, computed once on the host:

| Field | Formula |
|---|---|
| `noise_coef` | `sqrt(2 * temp * dt)` |
| `n_steps` | `(int)(t_max / dt)` |
| `save_every` | `n_steps / n_saves` |
| `n_frames` | `n_saves + 1` (frame 0 is the initial state) |

Command-line inputs (for multi-GPU runs, one process per GPU): `seed`, `output prefix`, and optionally `n_particles`.

### 2.2 Outputs

| File | dtype | Shape | Size (defaults) | Content |
|---|---|---|---|---|
| `<prefix>_counts.bin` | `int64`, little-endian | `(n_frames, n_bins, n_bins)`, row-major | 101 × 100 × 100 × 8 B ≈ 8.1 MB | Particle counts per bin per save |
| `<prefix>_t.bin` | `float64`, little-endian | `(n_frames,)` | 808 B | Time of each frame |

Index convention: `counts[k][ix][iy]`, with `ix` the x-bin and `iy` the y-bin. This matches `np.histogram2d(x, y)`, whose first axis is x. The existing `imshow(P.T, origin="lower")` calls therefore work unchanged.

Python read-back (the shape constants must match the C++ run):

```python
counts = np.fromfile("run0_counts.bin", dtype=np.int64).reshape(n_saves + 1, n_bins, n_bins)
t_history = np.fromfile("run0_t.bin", dtype=np.float64)
area = (2 * L / n_bins) ** 2
P_history = counts / (counts.sum(axis=(1, 2), keepdims=True) * area)   # == density=True
```

---

## 3. Function specifications

Notation: **[device]** runs on the GPU and is called from a kernel. **[kernel]** is launched from the host, with one thread per particle. **[host]** runs on the CPU.

### 3.1 `gradV`: potential gradient **[device]**

Python source: `gradV(x, y, a, b, c)` and `gradV_camel(x, y)`.

| Direction | Name | Type | Meaning |
|---|---|---|---|
| in | `x`, `y` | `double` | Position of one particle |
| in | `p` | `const SimParams&` | Supplies `a, b, c` (ignored by the camel variant) |
| out | `dVdx`, `dVdy` | `double&` | Gradient components |

Formulas:

| Potential | `dVdx` | `dVdy` |
|---|---|---|
| Double well, V = −a x²/2 + b x⁴/4 + c y²/2 | `-a*x + b*x*x*x` | `c*y` |
| Camel, V = 2x² − 1.05x⁴ + x⁶/6 + xy + y² | `4*x - 4.2*x*x*x + x*x*x*x*x + y` | `x + 2*y` |

This is the only potential-specific function. Switching to the camel replaces this function body and changes nothing else.

### 3.2 `langevin_step`: one Euler–Maruyama step **[device]**

Python source: `langevin_step(x, y, dt, noise_coef, rng, a, b, c)`, converted from array form to scalar form.

| Direction | Name | Type | Meaning |
|---|---|---|---|
| in/out | `x`, `y` | `double&` | Particle position, overwritten with the new position |
| in/out | `state` | `curandStatePhilox4_32_10_t&` | RNG state, advanced by 2 normal draws |
| in | `p` | `const SimParams&` | Supplies `dt` and `noise_coef`, forwarded to `gradV` |

Update rule:

```
(dVdx, dVdy) = gradV(x, y)
(zx, zy)     = two standard normals   (curand_normal2_double)
x ← x − dt·dVdx + noise_coef·zx
y ← y − dt·dVdy + noise_coef·zy
```

### 3.3 `init_particles`: initial Gaussian and RNG seeding **[kernel]**

Python source: the inline lines `x = x_pos + sigma * rng.standard_normal(n_particles)` and its `y` counterpart.

| Direction | Name | Type | Meaning |
|---|---|---|---|
| in | `p` | `SimParams` | Supplies `n_particles`, `x0, y0, sigma`, `seed` |
| out | `x`, `y` | `double*` (device, length n) | Initial positions |
| out | `states` | `curandStatePhilox4_32_10_t*` (device, length n) | One RNG state per particle |

Thread `i` calls `curand_init(seed, i, 0, &states[i])`. Using the particle index as the subsequence gives each particle an independent stream. Thread `i` then draws two normals and sets `x[i] = x0 + sigma*zx` and `y[i] = y0 + sigma*zy`.

Launch configuration: 256 threads per block and `ceil(n / 256)` blocks. Threads with `i >= n` return immediately.

### 3.4 `advance_particles`: `save_every` steps per particle **[kernel]**

Python source: the inner part of `for i in range(n_steps)`, grouped into the steps between two saves.

| Direction | Name | Type | Meaning |
|---|---|---|---|
| in/out | `x`, `y` | `double*` (device, length n) | Positions |
| in/out | `states` | `curandStatePhilox4_32_10_t*` (device, length n) | RNG states |
| in | `n_steps_chunk` | `int` | Number of steps to take, normally `save_every` |
| in | `p` | `SimParams` | Forwarded to `langevin_step` |

Thread `i` loads `x[i]`, `y[i]` and `states[i]` into registers, calls `langevin_step` `n_steps_chunk` times, and writes the results back once. Keeping the state in registers across the loop avoids a global-memory round trip per step.

### 3.5 `histogram2d`: binning on the GPU **[kernel]**

Python source: `np.histogram2d(x, y, bins=[bins, bins])`, with counts only and no density.

| Direction | Name | Type | Meaning |
|---|---|---|---|
| in | `x`, `y` | `const double*` (device, length n) | Positions |
| in | `p` | `SimParams` | Supplies `n_particles`, `L`, `n_bins` |
| out | `counts` | `unsigned long long*` (device, length n_bins²) | Counts for one frame. Must be zeroed before launch |

Bin index:

```
ix = floor((x + L) / (2L) * n_bins)
iy = floor((y + L) / (2L) * n_bins)
```

If both indices lie in `[0, n_bins)`, the thread calls `atomicAdd(&counts[ix*n_bins + iy], 1ULL)`. Otherwise the particle is skipped, which matches NumPy dropping out-of-range samples. The 64-bit `atomicAdd` on `unsigned long long` is supported on sm_37.

Edge-case difference: NumPy places `x == L` exactly in the last bin, while this formula drops it. The event has probability zero for continuous doubles, so it is ignored.

### 3.6 `write_binary`: raw dump **[host]**

| Direction | Name | Type | Meaning |
|---|---|---|---|
| in | `path` | `const char*` | Output file |
| in | `data` | `const void*` | Host buffer |
| in | `bytes` | `size_t` | Buffer size in bytes |
| out | (none) | (none) | File written; returns `false` on `fopen` or `fwrite` failure |

This is a plain `fopen` / `fwrite` / `fclose`. No header is written. `unsigned long long` and `int64` share the same 8-byte layout for non-negative values, so counts are written directly.

### 3.7 `CUDA_CHECK`: error-checking macro **[host]**

| Direction | Name | Type | Meaning |
|---|---|---|---|
| in | expression | `cudaError_t` | Any CUDA runtime call |
| out | (none) | (none) | On error, prints file, line and `cudaGetErrorString`, then exits |

After each kernel launch, the program calls `CUDA_CHECK(cudaGetLastError())`. Without this, kernel failures are silent and produce zero-filled output.

### 3.8 `main`: driver **[host]**

Python source: the parameter cell, the time loop with the save check, and the history lists.

| Stage | Action | Memory |
|---|---|---|
| 1. Setup | Parse arguments, fill `SimParams`, compute derived fields | (negligible) |
| 2. Allocate | `x`, `y`, `states` on the device; `counts_dev` for all frames on the device; `counts_host` and `t_host` on the host | Device: 16 MB positions + about 64 MB RNG states + 8 MB counts. Host: about 8 MB |
| 3. Initialize | Launch `init_particles`; zero `counts_dev` with `cudaMemset` | (none) |
| 4. Frame 0 | Launch `histogram2d` into frame 0; set `t[0] = 0` | (none) |
| 5. Loop k = 1 … n_saves | Launch `advance_particles(save_every)`, then `histogram2d` into frame k; set `t[k] = k·save_every·dt` | (none) |
| 6. Copy back | One `cudaMemcpy` of all frames, device to host | (none) |
| 7. Write | `write_binary` for counts and for t | (none) |
| 8. Free | Release all device and host buffers | (none) |

Kernel launches on the default stream execute in order, so the loop needs no explicit synchronization. `cudaMemcpy` blocks until all kernels finish.

---

## 4. Call graph

```
main [host]
├── init_particles [kernel]
│     └── curand_init, curand_normal2_double
├── histogram2d [kernel]                 frame 0
└── loop k = 1 … n_saves
      ├── advance_particles [kernel]
      │     └── langevin_step [device] × save_every
      │           ├── gradV [device]     ← only potential-specific piece
      │           └── curand_normal2_double
      └── histogram2d [kernel]           frame k
├── cudaMemcpy (counts → host)
└── write_binary [host] × 2
```

---

## 5. Multi-GPU (later stage)

One process per GPU, selected with `CUDA_VISIBLE_DEVICES=g`. Each process receives its own seed and output prefix, plus `n_particles / n_gpus` if the total particle count is to stay fixed. In Python, the per-GPU counts files are summed before normalization. Distinct seeds give independent Philox streams across processes.

---

## 6. Validation plan

1. Run the double well with the notebook parameters.
2. Load the output in Python and normalize it as in §2.2.
3. Feed the result into the existing RMS cell, comparing MC against FD and MC against the exact solution. The curves should match the NumPy MC within statistical noise. Bin-by-bin equality is not expected.
4. Check that `counts[k].sum()` is at most `n_particles` for every k, with the gap equal to the number of escaped particles.
5. Replace the `gradV` body with the camel formulas, set `dt=0.005`, `t_max=20` and `L=2.5`, and compare against the notebook's camel histograms.
