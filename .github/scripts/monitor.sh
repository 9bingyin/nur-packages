#!/usr/bin/env bash

report_linux() {
  zramctl --bytes --noheadings --output DATA,COMPR,TOTAL | jq -Rsce \
    --rawfile mem /proc/meminfo --rawfile vm /proc/vmstat \
    --rawfile cpu /proc/pressure/cpu --rawfile memory /proc/pressure/memory --rawfile io /proc/pressure/io '
    def mib(key): $mem | capture("(?m)^" + key + ": +(?<kb>[0-9]+)") | .kb | tonumber / 1024 | floor;
    def psi(kind): capture("(?m)^" + kind + " avg10=(?<avg>[0-9.]+)") | .avg | tonumber;
    [scan("([0-9]+) +([0-9]+) +([0-9]+)")] as $devices |
    def zram(i): ([$devices[][i] | tonumber] | add // 0) / 1048576 | floor;
    {
      memory_mib: {used: (mib("MemTotal") - mib("MemAvailable")), total: mib("MemTotal")},
      swap_mib: {used: (mib("SwapTotal") - mib("SwapFree")), total: mib("SwapTotal")},
      zram_mib: {data: zram(0), compressed: zram(1), used: zram(2)},
      psi_avg10: {cpu: ($cpu | psi("some")), memory: ($memory | psi("full")), io: ($io | psi("full"))},
      oom_kill: ($vm | capture("(?m)^oom_kill (?<count>[0-9]+)") | .count | tonumber)
    }'
}

report_darwin() {
  vm_stat | jq -Rsce \
    --argjson total "$(sysctl -n hw.memsize)" \
    --arg swap "$(sysctl -n vm.swapusage)" \
    --arg load "$(sysctl -n vm.loadavg)" \
    --argjson pressure "$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || echo null)" '
    (capture("page size of (?<size>[0-9]+) bytes").size | tonumber) as $size |
    def pages(key): capture("(?m)^Pages " + key + ": +(?<count>[0-9]+)").count | tonumber;
    def mib: . * $size / 1048576 | floor;
    def swap_mib(key): $swap | capture(key + " = (?<value>[0-9.]+)M").value | tonumber | floor;
    pages("occupied by compressor") as $compressed |
    {
      memory_mib: {
        used: (pages("active") + pages("inactive") + pages("wired down") + $compressed | mib),
        total: ($total / 1048576 | floor)
      },
      swap_mib: ({used: swap_mib("used"), total: swap_mib("total")} // null),
      compressor_mib: {data: ((pages("stored in compressor") | mib) // null), used: ($compressed | mib)},
      memory_pressure: $pressure,
      loadavg: [$load | scan("[0-9.]+") | tonumber]
    }'
}

case "$RUNNER_OS" in
  Linux) report=report_linux ;;
  macOS) report=report_darwin ;;
  *) return 0 ;;
esac

sample() {
  "$report" || echo "::warning::Resource sampling failed on $RUNNER_OS (exit $?)" >&2
}

sample
while sleep 30 >/dev/null 2>&1; do
  sample
done &
monitor_pid=$!
trap 'kill "$monitor_pid" 2>/dev/null || true; sample' EXIT
