#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/cache
swiftc -frontend -parse App/*.swift
swiftc -module-cache-path .build/cache App/Model.swift App/Transfer.swift App/Orientation.swift Tests/main.swift -o .build/model-test
.build/model-test
PYTHONPATH="App:.build/Payload/Playdrop.app/python/lib/python3.13/site-packages" python3 -B Tests/test_engine.py
PYTHONPATH="App:.build/Payload/Playdrop.app/python/lib/python3.13/site-packages" python3 -B Tests/test_care.py
