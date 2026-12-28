#!/usr/bin/env bash
set -Eeuo pipefail

CPU_THRESHOLD=${CPU_THRESHOLD:-80}
MEMORY_THRESHOLD=${MEMORY_THRESHOLD:-80}
DISK_THRESHOLD=${DISK_THRESHOLD:-80}
PROCESS_THRESHOLD=${PROCESS_THRESHOLD:-500}
LOG_FILE=${LOG_FILE:-/tmp/system-health.log}
CPU_SAMPLE_SECONDS=${CPU_SAMPLE_SECONDS:-1}

is_percentage() {
  [[ $1 =~ ^[0-9]+(\.[0-9]+)?$ ]] &&
    awk -v value="$1" 'BEGIN { exit !(value >= 0 && value <= 100) }'
}

if ! is_percentage "$CPU_THRESHOLD" ||
  ! is_percentage "$MEMORY_THRESHOLD" ||
  ! is_percentage "$DISK_THRESHOLD" ||
  [[ ! $PROCESS_THRESHOLD =~ ^[1-9][0-9]*$ ]] ||
  [[ ! $CPU_SAMPLE_SECONDS =~ ^[1-9][0-9]*$ ]]; then
  echo "Thresholds must be percentages from 0 to 100; process threshold and sample interval must be positive integers." >&2
  exit 2
fi

read_cpu_counters() {
  local user nice system idle iowait irq softirq steal
  read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
  CPU_TOTAL=$((user + nice + system + idle + iowait + irq + softirq + steal))
  CPU_IDLE=$((idle + iowait))
}

read_cpu_counters
previous_total=$CPU_TOTAL
previous_idle=$CPU_IDLE
sleep "$CPU_SAMPLE_SECONDS"
read_cpu_counters
total_delta=$((CPU_TOTAL - previous_total))
idle_delta=$((CPU_IDLE - previous_idle))

if ((total_delta <= 0)); then
  echo "Unable to calculate CPU usage from /proc/stat." >&2
  exit 1
fi

cpu_usage=$(awk -v total="$total_delta" -v idle="$idle_delta" 'BEGIN { printf "%.1f", 100 * (total - idle) / total }')
memory_usage=$(awk '
  /MemTotal:/ { total = $2 }
  /MemAvailable:/ { available = $2 }
  END {
    if (total <= 0 || available < 0) exit 1
    printf "%.1f", 100 * (total - available) / total
  }
' /proc/meminfo) || {
  echo "Unable to calculate memory usage from /proc/meminfo." >&2
  exit 1
}
disk_usage=$(df -P / | awk 'NR == 2 { gsub(/%/, "", $5); print $5 }')
process_count=$(ps -e --no-headers | wc -l | tr -d '[:space:]')

if [[ ! $disk_usage =~ ^[0-9]+$ || ! $process_count =~ ^[0-9]+$ ]]; then
  echo "Unable to read disk usage or process count." >&2
  exit 1
fi

timestamp=$(date --iso-8601=seconds)
printf '%s CPU=%s%% MEMORY=%s%% DISK=%s%% PROCESSES=%s\n' \
  "$timestamp" "$cpu_usage" "$memory_usage" "$disk_usage" "$process_count"

alert_if_high() {
  local metric=$1 value=$2 threshold=$3
  if awk -v value="$value" -v threshold="$threshold" 'BEGIN { exit !(value > threshold) }'; then
    local message="$timestamp ALERT: $metric usage/count ($value) exceeds threshold ($threshold)"
    printf '%s\n' "$message" >&2
    printf '%s\n' "$message" >> "$LOG_FILE"
  fi
}

alert_if_high "CPU" "$cpu_usage" "$CPU_THRESHOLD"
alert_if_high "Memory" "$memory_usage" "$MEMORY_THRESHOLD"
alert_if_high "Disk" "$disk_usage" "$DISK_THRESHOLD"
alert_if_high "Process count" "$process_count" "$PROCESS_THRESHOLD"
