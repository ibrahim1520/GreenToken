#!/usr/bin/env bash
set -euo pipefail

# 1) Make sure backend is running (http://localhost:4000)
curl -fsS http://localhost:4000/api/health >/dev/null || {
  echo "Backend not responding at http://localhost:4000. Start it first: cd backend && npm start"
  exit 1
}

# 2) Export CSV from backend
mkdir -p data
curl -fsS http://localhost:4000/api/export -o data/records.csv
echo "✓ Exported data/records.csv"

# 3) Run Wolfram analytics
if ! command -v wolframscript >/dev/null 2>&1; then
  echo "ERROR: 'wolframscript' not found. Install Wolfram Engine + WolframScript and retry."
  exit 1
fi

wolframscript -file analytics/analytics.wl
echo "✓ Charts written to analytics/out/"
