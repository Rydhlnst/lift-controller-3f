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
| `IDLE` | `door_hold` (tombol buka pintu) tanpa permintaan di lantai ini | `DOOR_OPEN` |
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
  3. 15 skenario berarah (urutan lantai berhenti dibandingkan dengan hasil hitungan manual) ditambah uji acak 20.000 siklus dengan batas waktu tunggu permintaan (anti-starvation).
- `tb/tb_lift_basys3.v`: testbench wrapper FPGA (core + debounce + prescaler + 7-segment) dengan tombol/switch yang memantul, posisi switch saat power-on, tampilan 7-segment, LED, mode cepat, dan reset.

### Cara menjalankan

Butuh Icarus Verilog (`iverilog`, `vvp`), misalnya dari [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build). Dari root repository:

```sh
iverilog -g2005 -Wall -o tb/sim.vvp src/*.v tb/lift_golden.v tb/tb_lift_core.v
vvp -n tb/sim.vvp
```

Atau jalankan semuanya sekaligus (core dengan tick tiap 3 clock dan tiap clock, lalu wrapper Basys 3):

```sh
sh tb/run_sim.sh                                        # Linux / WSL
powershell -ExecutionPolicy Bypass -File tb\run_sim.ps1  # Windows (iverilog di PATH)
```

Keluaran akhir `TEST PASSED` menandakan semua pengecekan lolos. Waveform tersimpan di `tb/waves/`; `.vcd` di lokasi lain diabaikan oleh Git.

### Melihat waveform (GTKWave)

```sh
sh tb/view_waves.sh            # konfigurasi tickdiv3 (default)
sh tb/view_waves.sh tickdiv1   # konfigurasi tickdiv1
```

Dari PowerShell Windows di root repository (GTKWave terpasang di WSL, jendela tampil lewat WSLg):

```powershell
wsl -- sh tb/view_waves.sh
```

Skrip ini memuat `tb/waves/lift_core.gtkw` (sinyal dikelompokkan: clock/reset, tombol, FSM, aktuator, lampu, timer internal), menampilkan `state_dbg` sebagai nama state lewat `tb/waves/state_names.txt`, dan langsung zoom ke bagian skenario berarah T1–T13 (bagian uji acak tidak direkam).

### Lint dan cek sintesis

```sh
verilator --lint-only -Wall --top-module lift_core src/*.v
verilator --lint-only -Wall --top-module lift_basys3_top src/*.v fpga/*.v
yosys -p "read_verilog src/*.v; synth -flatten -top lift_core; stat"
yosys -p "read_verilog src/*.v fpga/*.v; synth_xilinx -family xc7 -flatten -top lift_basys3_top; stat"
```

### Hasil dry test (7 Desember 2026)

Dijalankan dengan Icarus Verilog 12.0, Verilator 5.020, Yosys 0.33 (Ubuntu 24.04 di WSL).

| Pengecekan | Hasil |
|---|---|
| Simulasi core, tick tiap 3 clock (seed 20261207) | `TEST PASSED`: 25 cek berarah + 20.000 siklus acak, 0 beda dengan golden model, tunggu terlama 120 siklus |
| Simulasi core, tick tiap clock (seed 12345) | `TEST PASSED`: 25 cek berarah + 20.000 siklus acak, 0 beda dengan golden model, tunggu terlama 35 siklus |
| Simulasi wrapper Basys 3 | `TEST PASSED`: 23 cek (debounce, switch power-on, 7-segment, LED, mode cepat, reset) |
| Lint `verilator -Wall` (core dan wrapper) | bersih (0 warning) |
| Yosys `synth` generik, core | 0 latch; 18 flip-flop, 225 sel total (sebelum pemetaan ke sel standar Sky130) |
| Uji mutasi testbench | 7/7 bug sengaja yang ditanam terdeteksi (arah layanan, prioritas clear, buka ulang pintu, timer off-by-one, perpanjang pintu, indeks tombol turun) |

Rincian 18 flip-flop core: state 3, lantai 2, arah 1, timer 5, permintaan 7 (kabin 3, naik 2, turun 2).

## Implementasi FPGA (`fpga/`) — Digilent Basys 3

Board: Basys 3, Artix-7 `xc7a35tcpg236-1`, clock 100 MHz. Core `src/` dipakai tanpa perubahan; wrapper hanya menambahkan bagian khusus board.

| File | Isi |
|---|---|
| `lift_basys3_top.v` | Top-level FPGA: reset, debounce, prescaler, core, LED, 7-segment |
| `debounce.v` | Sinkronizer 2-FF + debounce (sampel 1 ms, stabil 4 sampel) |
| `tick_gen.v` | Prescaler tick 10 Hz (normal) / 40 Hz (mode cepat) |
| `sevenseg_mux.v` | Driver multiplex 4 digit seven-segment |
| `basys3.xdc` | Constraint pin (dari master XDC Digilent) dan timing (clock 10 ns, false path I/O asinkron) |
| `build_vivado.tcl` | Sintesis, implementasi, laporan (utilisasi, timing, Fmax, daya, DRC), bitstream |
| `program_basys3.tcl` | Memprogram bitstream ke board lewat USB |

### Cara memakai di board

Lantai ditampilkan **1, 2, 3** (sama dengan lantai 0, 1, 2 di core).

| Kontrol | Fungsi |
|---|---|
| `BTND` / `BTNC` / `BTNU` | Tombol kabin lantai 1 / 2 / 3 (kolom tengah, bawah ke atas) |
| `BTNL` | Buka pintu: membuka pintu saat diam, menahan pintu saat terbuka, membuka kembali saat menutup |
| `BTNR` | Reset |
| `SW0` / `SW1` | Panggilan **naik** di lantai 1 / 2 (geser ke arah mana pun = tekan sekali) |
| `SW2` / `SW3` | Panggilan **turun** di lantai 2 / 3 (geser ke arah mana pun = tekan sekali) |
| `SW15` | Mode demo cepat (4× lebih cepat) |

| Tampilan | Arti |
|---|---|
| 7-seg digit kanan | Lantai sekarang (1–3) |
| 7-seg digit ke-2 | `U` motor naik, `d` motor turun, `-` diam |
| 7-seg dua digit kiri | `OP` pintu terbuka, `CL` pintu menutup, kosong = tertutup |
| `LD0` / `LD1` | Lampu panggilan naik lantai 1 / 2 (di atas SW0 / SW1) |
| `LD2` / `LD3` | Lampu panggilan turun lantai 2 / 3 (di atas SW2 / SW3) |
| `LD4` / `LD5` / `LD6` | Lampu panggilan kabin lantai 1 / 2 / 3 |
| `LD9`..`LD7` | State FSM dalam biner (0 IDLE … 5 DOOR_CLOSE) |
| `LD10` / `LD11` | Pintu menutup / pintu terbuka |
| `LD12` / `LD13` | Motor turun / motor naik |
| `LD14` | Arah layanan naik |
| `LD15` | Mode cepat aktif |

Waktu normal: 2 detik per lantai, pintu terbuka 3 detik, menutup 1 detik.

### Build dan program (Vivado)

Dari root repository (Vivado 2020.2 atau lebih baru):

```sh
vivado -mode batch -source fpga/build_vivado.tcl     # sintesis s.d. bitstream + laporan
vivado -mode batch -source fpga/program_basys3.tcl   # program board lewat USB
```

Laporan untuk Bab VI tersimpan di `fpga/reports/` (`utilization.rpt`, `timing_summary.rpt`, `fmax.txt`, `power.rpt`, `drc.rpt`). Bitstream final `fpga/lift_basys3.bit` diabaikan Git; simpan dengan `git add -f fpga/lift_basys3.bit`.

**Perkiraan resource (Yosys `synth_xilinx`, belum dari Vivado):**

| Desain | LUT | Flip-flop | CARRY4 | MUXF7/F8 |
|---|---|---|---|---|
| Core saja (`lift_core`) | 51 | 18 | 2 | 9 / 3 |
| Wrapper lengkap (`lift_basys3_top`) | 142 | 153 | 20 | 8 / 1 |

Kapasitas xc7a35t: 20.800 LUT dan 41.600 flip-flop, jadi desain memakai < 1 %. Angka resmi untuk laporan (termasuk Fmax) diambil dari `fpga/reports/` setelah Vivado dijalankan.

## Analisis Performa

### 1. Performa layanan (simulasi lalu lintas penumpang)

`tb/tb_lift_perf.v` menjalankan `lift_core` dengan waktu board sebenarnya (1 tick = 0,1 s; 2 s per lantai; pintu terbuka 3 s; menutup 1 s) dan model penumpang. Penumpang datang acak, menekan tombol hall, naik saat pintu terbuka searah tujuannya, menekan tombol kabin, lalu turun di tujuan. Tiap skenario 60 menit kedatangan × 3 seed acak; angka adalah rata-rata 3 run (kolom "maks" = terbesar dari 3 run).

```sh
sh tb/run_perf.sh     # hasil mentah: tb/perf_results.txt, ringkasan: tb/perf_summary.md
```

| Skenario | AWT (s) | Tunggu maks (s) | ATT (s) | AJT (s) | Perjalanan maks (s) | Penumpang/jam | Motor jalan | Pintu terbuka | Terlayani |
|---|---|---|---|---|---|---|---|---|---|
| seragam 1/mnt | 2.7 | 15.7 | 7.2 | 9.9 | 25.7 | 58 | 7.0 % | 12.4 % | 3/3 run |
| seragam 2/mnt | 3.6 | 20.5 | 7.1 | 10.7 | 30.1 | 119 | 13.3 % | 23.8 % | 3/3 run |
| seragam 4/mnt | 5.3 | 24.3 | 7.4 | 12.7 | 32.6 | 242 | 23.3 % | 41.2 % | 3/3 run |
| seragam 6/mnt | 6.5 | 25.0 | 7.8 | 14.3 | 36.5 | 361 | 28.8 % | 51.9 % | 3/3 run |
| seragam 10/mnt | 8.0 | 30.4 | 8.3 | 16.4 | 38.7 | 600 | 31.3 % | 61.4 % | 3/3 run |
| seragam 15/mnt | 8.9 | 34.6 | 8.9 | 17.8 | 44.2 | 910 | 30.7 % | 65.9 % | 3/3 run |
| up-peak 70 % dari lantai 1, 2/mnt | 3.9 | 22.4 | 7.4 | 11.3 | 32.7 | 119 | 15.1 % | 23.5 % | 3/3 run |
| up-peak 70 % dari lantai 1, 4/mnt | 4.4 | 22.2 | 8.3 | 12.7 | 29.4 | 242 | 24.2 % | 39.6 % | 3/3 run |

Keterangan: **AWT** = waktu tunggu rata-rata (tekan tombol hall sampai masuk kabin), **ATT** = waktu di dalam kabin, **AJT** = AWT + ATT. "Motor jalan" dan "Pintu terbuka" = persentase waktu (indikator beban kerja dan energi).

Pengamatan:

- **Tidak ada starvation.** Di semua 24 run, 100 % penumpang terlayani dan tidak ada yang menunggu lebih dari 60 s. Tunggu terlama (34,6 s) sekitar satu putaran penuh lantai 1 → 3 → 1, sesuai sifat algoritma SCAN: setiap permintaan pasti dilayani paling lambat dalam satu putaran.
- **Cek teori ATT.** Pada lalu lintas seragam, 2/3 perjalanan berjarak 1 lantai (3 s pintu + 1 s menutup + 2 s jalan ≈ 6 s) dan 1/3 berjarak 2 lantai (≈ 8 s), jadi ATT teoritis ≈ 6,7 s. Hasil simulasi pada beban ringan 7,1–7,2 s; selisihnya dari pemberhentian di lantai antara.
- **Efek pengelompokan (collective).** Dari 2/mnt ke 15/mnt, beban naik 7,5× tetapi AWT hanya naik 2,5× (3,6 → 8,9 s), karena satu kali berhenti melayani beberapa penumpang sekaligus. Fraksi motor jalan jenuh di ~31 %: lift sudah berhenti di setiap lantai pada setiap lintasan.
- **Batasan model:** kapasitas kabin dianggap tidak terbatas dan waktu naik-turun penumpang sudah termasuk dalam 3 s pintu terbuka. Pada lift nyata (mis. kapasitas 8 orang) beban di atas ±6/mnt akan mulai jenuh.

### 2. Performa perangkat keras

| Besaran | Nilai | Sumber |
|---|---|---|
| Latensi respons kontrol | 2 siklus clock (20 ns pada 100 MHz): tombol tercatat pada clock ke-1, perintah motor/pintu keluar pada clock ke-2 | simulasi `tb_lift_core` |
| Latensi tombol di board | + ±4 ms debounce (4 sampel × 1 ms) | desain `debounce.v` |
| Kedalaman logika jalur kritis core | 7 level (4 LUT + 3 MUXF7/F8), dari register permintaan ke enable register state | Yosys `synth_xilinx` + `sta` |
| Tunda jalur kritis core, tanpa routing | 3,3 ns (0,76 ns clock-to-Q + 2,5 ns logika) | Yosys `sta` dengan model tunda sel Xilinx |
| Tunda jalur kritis wrapper Basys 3, tanpa routing | 3,7 ns | Yosys `sta` |
| Target clock board | 10 ns (100 MHz) | `basys3.xdc` |
| Resource core / wrapper | 51 / 142 LUT, 18 / 153 FF (< 1 % xc7a35t) | Yosys `synth_xilinx` |

Tunda tanpa routing di atas adalah batas bawah; tunda sebenarnya (termasuk routing) dan Fmax resmi diambil dari `fpga/reports/fmax.txt` dan `timing_summary.rpt` setelah `fpga/build_vivado.tcl` dijalankan. Dengan tunda logika 3,3–3,7 ns terhadap periode 10 ns, desain diperkirakan lolos timing 100 MHz dengan margin besar. Angka ASIC (area, daya, timing Sky130) diambil dari hasil run LibreLane.

## Anggota Tim

| Nama | NIM |
|---|---|
| [Nama] | [NIM] |
| [Nama] | [NIM] |
| [Nama] | [NIM] |
