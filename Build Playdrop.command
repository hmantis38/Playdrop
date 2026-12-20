#!/bin/bash
set -e
cd "$(dirname "$0")"
bash Scripts/build.sh
open -R "$PWD/dist/Playdrop.ipa"
