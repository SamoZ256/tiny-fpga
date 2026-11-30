#!/bin/sh
# Formats SystemVerilog from stdin to stdout for Zed's format on save (see settings.json).
# Uses the newest Verible that Zed's Verilog extension downloaded, with the flags in verible-format.flags.
bin=$(ls -d "$HOME/Library/Application Support/Zed/extensions/work/verilog"/verible-*/bin 2>/dev/null | sort | tail -n 1)
if [ -z "$bin" ]; then
    echo "verible-format.sh: Verible not found; enable the 'verible' language server so Zed's Verilog extension downloads it" >&2
    exit 1
fi
exec "$bin/verible-verilog-format" --flagfile="$(dirname "$0")/verible-format.flags" -
