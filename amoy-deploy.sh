#!/usr/bin/env bash
set -euo pipefail
if [ ! -f .env ]; then echo "ERROR: .env missing. cp .env.example .env and set PRIVATE_KEY"; exit 1; fi
set -o allexport; source .env; set +o allexport
if ! [[ "${PRIVATE_KEY:-}" =~ ^0x[0-9a-fA-F]{64}$ ]]; then
  echo "ERROR: PRIVATE_KEY must be 0x + 64 hex chars (66 total). Fix .env and retry."; exit 1
fi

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
  const need = ethers.parseEther("0.30");
  if (balWei < need) process.exit(2);
})();
NODE
if [ $? -eq 2 ]; then
  ADDR=$(node -e "require('dotenv').config(); const {Wallet}=require('ethers'); process.stdout.write(new Wallet(process.env.PRIVATE_KEY).address)")
  echo "Insufficient POL on Amoy."
  echo "Address:  $ADDR"
  echo "Explorer: https://amoy.polygonscan.com/address/$ADDR"
  echo "Faucet:   https://faucet.polygon.technology/ (choose Amoy)"
  exit 2
fi

npm install
npm run build
npm run deploy:amoy

echo "Done. Frontend artifacts at frontend/contractAddress.json and frontend/abi/GreenToken.json"
