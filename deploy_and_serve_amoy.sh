#!/usr/bin/env bash
set -euo pipefail
echo "▶ Amoy deploy starting…"

# Load & validate env
if [ ! -f .env ]; then echo "ERROR: .env missing. cp .env.example .env"; exit 1; fi
set -o allexport; source .env; set +o allexport
if ! [[ "${PRIVATE_KEY:-}" =~ ^0x[0-9a-fA-F]{64}$ ]]; then
  echo "ERROR: PRIVATE_KEY must be 0x + 64 hex (66 chars)."; exit 1
fi

# Require minimum test POL
node <<'NODE'
require('dotenv').config();
const { ethers } = require('ethers');
(async () => {
  const rpc = process.env.RPC_URL_AMOY || 'https://rpc-amoy.polygon.technology';
  const provider = new ethers.JsonRpcProvider(rpc);
  const wallet   = new ethers.Wallet(process.env.PRIVATE_KEY, provider);
  const balWei   = await provider.getBalance(wallet.address);
  console.log("Deployer:", wallet.address);
  console.log("Balance (POL):", ethers.formatEther(balWei));
  if (balWei < ethers.parseEther("0.30")) { console.error("INSUFFICIENT_FUNDS"); process.exit(2); }
})();
NODE
if [ $? -eq 2 ]; then
  ADDR=$(node -e "require('dotenv').config(); const {Wallet}=require('ethers'); process.stdout.write(new Wallet(process.env.PRIVATE_KEY).address)")
  echo "❌ Not enough test POL on Amoy to deploy."
  echo "   Address: $ADDR"
  echo "   Top up at the Amoy faucet, then run this script again."
  exit 2
fi

# Compile + deploy (writes frontend files)
npm run build
npm run deploy:amoy

echo "Artifacts should exist now:"
ls -l frontend/contractAddress.json frontend/abi/GreenToken.json
echo
echo "✅ Deploy complete."
echo "Next: npm run serve  (open the Codespaces forwarded 8080 URL)"
