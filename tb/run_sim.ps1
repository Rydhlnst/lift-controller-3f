# Menjalankan semua simulasi lift_core dari root repository.
#   powershell -ExecutionPolicy Bypass -File tb\run_sim.ps1
# Membutuhkan iverilog + vvp di PATH (mis. OSS CAD Suite: C:\oss-cad-suite\environment.bat
# atau tambahkan C:\oss-cad-suite\bin dan C:\oss-cad-suite\lib ke PATH).

$ErrorActionPreference = "Stop"
Set-Location (Split-Path -Parent $PSScriptRoot)

$src = @("src\lift_timer.v", "src\lift_req_reg.v", "src\lift_sched.v", "src\lift_ctrl.v", "src\lift_core.v")
$tb  = @("tb\lift_golden.v", "tb\tb_lift_core.v")

# Konfigurasi: tick tiap 3 clock (mode FPGA) dan tick tiap clock (mode ASIC),
# masing-masing dengan seed acak berbeda.
$runs = @(
    @{ name = "tickdiv3"; args = @("-Ptb_lift_core.TICK_DIV=3", "-Ptb_lift_core.SEED=20261207") },
    @{ name = "tickdiv1"; args = @("-Ptb_lift_core.TICK_DIV=1", "-Ptb_lift_core.SEED=12345") }
)

$failed = 0
foreach ($r in $runs) {
    Write-Host "##### $($r.name) #####"
    $out = "tb\sim_$($r.name).vvp"
    & iverilog -g2005 -Wall -o $out @($r.args) @src @tb
    if ($LASTEXITCODE -ne 0) { Write-Host "COMPILE FAILED"; $failed++; continue }
    $log = & vvp -n $out
    $log | ForEach-Object { Write-Host $_ }
    if (-not ($log -match "^TEST PASSED")) { $failed++ }
    # simpan waveform tiap konfigurasi
    if (Test-Path "tb\waves\tb_lift_core.vcd") {
        Move-Item -Force "tb\waves\tb_lift_core.vcd" "tb\waves\tb_lift_core_$($r.name).vcd"
    }
}

# Wrapper FPGA Basys 3 (core + debounce + tick + 7-segment)
Write-Host "##### basys3 wrapper #####"
$fpga = @("fpga\debounce.v", "fpga\tick_gen.v", "fpga\sevenseg_mux.v", "fpga\lift_basys3_top.v")
& iverilog -g2005 -Wall -o "tb\sim_basys3.vvp" @src @fpga "tb\tb_lift_basys3.v"
if ($LASTEXITCODE -ne 0) { Write-Host "COMPILE FAILED"; $failed++ }
else {
    $log = & vvp -n "tb\sim_basys3.vvp"
    $log | ForEach-Object { Write-Host $_ }
    if (-not ($log -match "^TEST PASSED")) { $failed++ }
}

if ($failed -eq 0) { Write-Host "SEMUA SIMULASI PASSED"; exit 0 }
else { Write-Host "$failed konfigurasi GAGAL"; exit 1 }
