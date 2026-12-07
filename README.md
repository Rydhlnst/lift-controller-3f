# Perancangan Digital Core Pengendali Lift 3 Lantai dengan Penjadwalan Permintaan Berbasis FSM pada FPGA dan ASIC (LibreLane)

Proyek mata kuliah Teknik Komputer, Telkom University. Repository ini berisi perancangan digital core pengendali lift 3 lantai yang menjadwalkan permintaan (panggilan dari dalam kabin dan dari tiap lantai) menggunakan Finite State Machine (FSM). Desain ditulis sebagai RTL Verilog/SystemVerilog yang portabel, diverifikasi dengan testbench self-checking dan golden model, lalu diimplementasikan pada FPGA (wrapper vendor, constraint pin dan timing) serta pada ASIC melalui alur RTL-to-GDSII menggunakan LibreLane dengan PDK terbuka Sky130. Hasil kedua jalur dibandingkan pada aspek PPA (power, performance, area).

## Struktur Folder

Satu folder per tahap alur RTL-to-GDSII:

| Folder | Isi |
|---|---|
| `src/` | RTL core portabel (`.v` / `.sv`) |
| `tb/` | Testbench self-checking, golden model, waveform (`.vcd`, di `tb/waves/`) |
| `fpga/` | Wrapper vendor, constraint pin dan timing, bitstream, video demo |
| `librelane/` | `config.json` LibreLane dan folder `runs/` (hasil run tidak dilacak) |
| `docs/` | Laporan akhir (`.docx`), slide, analisis log, tabel FPGA vs ASIC |

## Desain Core (`src/`)

Verilog-2005 murni (tanpa primitif vendor), reset asinkron aktif rendah, satu domain clock.

| File | Peran | Partisi |
|---|---|---|
| `lift_core.v` | Top-level core, menghubungkan semua submodul | top |
| `lift_req_reg.v` | Latch permintaan kabin / hall naik / hall turun, hapus saat dilayani | datapath |
| `lift_sched.v` | Logika penjadwalan SCAN (arah efektif, berhenti, lanjut) | datapath (kombinasional) |
| `lift_timer.v` | Penghitung tick untuk perjalanan dan pintu | datapath |
| `lift_ctrl.v` | FSM 6 state + register lantai dan arah | control |

**State FSM:** `IDLE` (0), `MOVE_UP` (1), `MOVE_DN` (2), `ARRIVE` (3), `DOOR_OPEN` (4), `DOOR_CLOSE` (5).

| Dari | Kondisi | Ke |
|---|---|---|
| `IDLE` / `ARRIVE` | ada permintaan yang dilayani di lantai ini | `DOOR_OPEN` |
| `IDLE` / `ARRIVE` | ada permintaan di depan arah layanan | `MOVE_UP` / `MOVE_DN` |
| `ARRIVE` | tidak ada permintaan | `IDLE` |
| `MOVE_UP` / `MOVE_DN` | `TRAVEL_TICKS` habis (lantai ± 1) | `ARRIVE` |
| `DOOR_OPEN` | `door_hold` atau tombol lantai ini | `DOOR_OPEN` (timer diulang) |
| `DOOR_OPEN` | `DOOR_OPEN_TICKS` habis | `DOOR_CLOSE` |
| `DOOR_CLOSE` | `door_hold` atau tombol lantai ini | `DOOR_OPEN` |
| `DOOR_CLOSE` | `DOOR_CLOSE_TICKS` habis | `IDLE` |

**Penjadwalan (collective / SCAN):** lift mempertahankan arah selama masih ada permintaan di depan; berhenti di lantai bila ada panggilan kabin atau panggilan hall yang searah; membalik arah hanya jika permintaan di depan sudah habis. Panggilan hall berlawanan arah di lantai yang dilewati tidak membuat lift berhenti.

**Antarmuka `lift_core`:**

| Port | Arah | Lebar | Keterangan |
|---|---|---|---|
| `clk`, `rst_n` | in | 1 | clock, reset asinkron aktif rendah |
| `tick` | in | 1 | enable basis waktu (prescaler di FPGA; diikat 1 untuk ASIC) |
| `car_call` | in | 3 | tombol kabin lantai 0..2 |
| `hall_up` | in | 2 | tombol hall naik lantai 0..1 |
| `hall_dn` | in | 2 | tombol hall turun lantai 1..2 (bit0 = lantai 1) |
| `door_hold` | in | 1 | tombol buka pintu / sensor halangan |
| `floor` | out | 2 | posisi lantai (0..2) |
| `dir_up` | out | 1 | arah layanan (1 naik, 0 turun) |
| `motor_up`, `motor_dn` | out | 1 | perintah motor |
| `door_open`, `door_closing` | out | 1 | status pintu |
| `car_lamp`, `up_lamp`, `dn_lamp` | out | 3/2/2 | lampu permintaan tertunda |
| `state_dbg` | out | 3 | state FSM (debug) |

Total 11 pin masukan (termasuk `clk` dan `rst_n`) dan 17 pin keluaran. Parameter: `TMR_W` (lebar timer, default 5), `TRAVEL_TICKS` (20), `DOOR_OPEN_TICKS` (30), `DOOR_CLOSE_TICKS` (10). Masukan tombol diasumsikan sudah tersinkron dan bebas bouncing (dikerjakan wrapper FPGA).

## Verifikasi (`tb/`)

- `tb/lift_golden.v`: golden model behavioral yang ditulis langsung dari spesifikasi, terpisah dari struktur RTL.
- `tb/tb_lift_core.v`: testbench self-checking dengan tiga lapis pengecekan:
  1. semua keluaran RTL dibandingkan dengan golden model setiap siklus,
  2. invarian keselamatan (motor tidak jalan saat pintu terbuka, tidak naik dan turun bersamaan, lantai 0..2, perpindahan maksimal satu lantai),
  3. 13 skenario berarah (urutan lantai berhenti dibandingkan dengan hasil hitungan manual) ditambah uji acak 20.000 siklus dengan batas waktu tunggu permintaan (anti-starvation).

### Cara menjalankan

Butuh Icarus Verilog (`iverilog`, `vvp`), misalnya dari [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build). Dari root repository:

```sh
iverilog -g2005 -Wall -o tb/sim.vvp src/*.v tb/lift_golden.v tb/tb_lift_core.v
vvp -n tb/sim.vvp
```

Atau jalankan dua konfigurasi (tick tiap 3 clock dan tick tiap clock) sekaligus:

```sh
sh tb/run_sim.sh                                        # Linux / WSL
powershell -ExecutionPolicy Bypass -File tb\run_sim.ps1  # Windows (iverilog di PATH)
```

Keluaran akhir `TEST PASSED` menandakan semua pengecekan lolos. Waveform tersimpan di `tb/waves/` (buka dengan GTKWave); `.vcd` di lokasi lain diabaikan oleh Git.

### Lint dan cek sintesis

```sh
verilator --lint-only -Wall --top-module lift_core src/*.v
yosys -p "read_verilog src/*.v; synth -flatten -top lift_core; stat"
```

### Hasil dry test (7 Desember 2026)

Dijalankan dengan Icarus Verilog 12.0, Verilator 5.020, Yosys 0.33 (Ubuntu 24.04 di WSL).

| Pengecekan | Hasil |
|---|---|
| Simulasi tick tiap 3 clock (seed 20261207) | `TEST PASSED`: 21 cek berarah + 20.000 siklus acak, 0 beda dengan golden model, tunggu terlama 113 siklus |
| Simulasi tick tiap clock (seed 12345) | `TEST PASSED`: 21 cek berarah + 20.000 siklus acak, 0 beda dengan golden model, tunggu terlama 35 siklus |
| Lint `verilator -Wall` | bersih (0 warning) |
| Yosys `synth` generik | 0 latch; 18 flip-flop, 220 sel total (sebelum pemetaan ke sel standar Sky130) |
| Uji mutasi testbench | 7/7 bug sengaja yang ditanam terdeteksi (arah layanan, prioritas clear, buka ulang pintu, timer off-by-one, perpanjang pintu, indeks tombol turun) |

Rincian 18 flip-flop: state 3, lantai 2, arah 1, timer 5, permintaan 7 (kabin 3, naik 2, turun 2).

## Anggota Tim

| Nama | NIM |
|---|---|
| [Nama] | [NIM] |
| [Nama] | [NIM] |
| [Nama] | [NIM] |
