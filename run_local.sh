#!/usr/bin/env bash
set -euo pipefail

echo "▶ Ensuring Hardhat node on :8545…"
if ! curl -s -m 1 -X POST -H "Content-Type: application/json" \
  --data '{"jsonrpc":"2.0","method":"eth_chainId","params":[],"id":1}' \
  http://127.0.0.1:8545 > /dev/null; then
  mkdir -p data
  nohup npx hardhat node > data/hardhat-node.log 2>&1 & echo $! > data/hardhat-node.pid
  sleep 3
fi

echo "▶ Compile & deploy to localhost…"
npx hardhat compile
npx hardhat run --network localhost scripts/deploy.js

echo "▶ Seed sample records…"
npx hardhat run --network localhost scripts/seed.js || true

echo "▶ Export logs to CSV/JSON…"
npx hardhat run --network localhost scripts/exportData.js || true

echo "▶ Serve UI at http://127.0.0.1:8080  (use the Codespaces forwarded URL if applicable)"
npx http-server ./frontend -p 8080 -c-1
