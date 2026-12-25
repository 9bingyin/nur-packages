#!/usr/bin/env bash

[[ $RUNNER_OS == Linux ]] || return 0

report_memory() {
  zramctl --bytes --noheadings --output DATA,COMPR,TOTAL | jq -Rsc \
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

report_memory || true
while sleep 30 >/dev/null 2>&1; do
  report_memory || true
done &
monitor_pid=$!
trap 'kill "$monitor_pid" 2>/dev/null || true; report_memory || true' EXIT
