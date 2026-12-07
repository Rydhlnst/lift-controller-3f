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

## Cara Menjalankan Simulasi

Contoh dengan Icarus Verilog (ganti nama file sesuai desain yang ditambahkan nanti):

```sh
iverilog -g2012 -o tb/sim.vvp src/<modul>.v tb/<testbench>.v
vvp tb/sim.vvp
```

Waveform `.vcd` yang ingin disimpan ke repository diletakkan di `tb/waves/`; `.vcd` di lokasi lain diabaikan oleh Git.

## Anggota Tim

| Nama | NIM |
|---|---|
| [Nama] | [NIM] |
| [Nama] | [NIM] |
| [Nama] | [NIM] |
