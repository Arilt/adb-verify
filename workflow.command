#!/bin/bash
# Double-click entry for macOS Finder.
# Opens Terminal and runs the full workflow from the project root.
cd "$(dirname "$0")" || exit 1
exec bash ./workflow.sh
