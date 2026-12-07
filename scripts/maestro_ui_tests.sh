#!/bin/bash
set -e -o pipefail

: "${SIMULATOR_MODEL:?SIMULATOR_MODEL must be set}"

DEVICE_INFO=$(xcrun simctl list --json | jq -r \
    --arg name "$SIMULATOR_MODEL" '
    . as $list
    | first(
        .devices | to_entries[]
        | .key as $runtime
        | .value[]
        | select(.isAvailable and .name == $name)
        | . as $device
        | $list.runtimes[]
        | select(.identifier == $runtime and .isAvailable)
        | [$device.udid, .version] | @tsv
    ) // empty
')

if [ -z "$DEVICE_INFO" ]; then
    echo "FATAL: No available simulator named '$SIMULATOR_MODEL' found" >&2
    exit 1
fi

IFS=$'\t' read -r UDID DEVICE_OS <<< "$DEVICE_INFO"
echo "Using simulator $SIMULATOR_MODEL ($UDID), iOS $DEVICE_OS"

xcrun simctl bootstatus "$UDID" -b
tuist run --device "$SIMULATOR_MODEL" --os "$DEVICE_OS" --configuration Debug "Infomaniak Mail"
maestro --device "$UDID" test --config MailUITests/config.yaml MailUITests/
