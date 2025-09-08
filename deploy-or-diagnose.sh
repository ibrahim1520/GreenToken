#!/usr/bin/env bash
set -euo pipefail

# 1) Load env and validate key format
if [ ! -f .env ]; then echo "Missing .env"; exit 1; fi
set -o allexport; source .env; set +o allexport
if ! [[ "${PRIVATE_KEY:-}" =~ ^0x[0-9a-fA-F]{64}$ ]]; then
  echo "Bad PRIVATE_KEY. It must be 0x + 64 hex chars. Fix .env and retry."; exit 1
fi
RPC_URL="${RPC_URL_AMOY:-https://rpc-amoy.polygon.technology}"

# 2) Show deployer + balance
node <<'NODE'
require('dotenv').config();
const { ethers } = require('ethers');
const rpc = process.env.RPC_URL_AMOY || 'https://rpc-amoy.polygon.technology';
const pk  = process.env.PRIVATE_KEY;
(async () => {
  const provider = new ethers.JsonRpcProvider(rpc);
  const wallet   = new ethers.Wallet(pk, provider);
  const bal      = await provider.getBalance(wallet.address);
  console.log("Deployer:", wallet.address);
  console.log("Balance (POL):", ethers.formatEther(bal));
})();
NODE

# 3) Compile
npm run build

# 4) Ensure capped gas in scripts/deploy.js (idempotent write)
mkdir -p scripts frontend/abi frontend
cat > scripts/deploy.js <<'JS'
const hre = require("hardhat");
const fs = require("fs");
async function main() {
  await hre.run("compile");
  const GreenToken = await hre.ethers.getContractFactory("GreenToken");

  const fee = await hre.ethers.provider.getFeeData();
  const maxFeePerGas = fee.maxFeePerGas ?? hre.ethers.parseUnits("30", "gwei");
  const maxPriorityFeePerGas = fee.maxPriorityFeePerGas ?? hre.ethers.parseUnits("2", "gwei");

  const greentoken = await GreenToken.deploy({ maxFeePerGas, maxPriorityFeePerGas });
  await greentoken.waitForDeployment();
  const address = await greentoken.getAddress();
  console.log("GreenToken deployed to:", address);

  const artifact = await hre.artifacts.readArtifact("GreenToken");
  fs.mkdirSync("frontend/abi", { recursive: true });
  fs.writeFileSync("frontend/abi/GreenToken.json", JSON.stringify(artifact.abi, null, 2));
  fs.writeFileSync("frontend/contractAddress.json", JSON.stringify({ address }, null, 2));
  console.log("Wrote frontend/abi/GreenToken.json and frontend/contractAddress.json");
}
main().catch((e)=>{ console.error(e); process.exit(1); });
JS

# 5) Deploy
npm run deploy:amoy || {
  echo "--------------------------------------------"
  echo "If you see 'insufficient funds', top up test POL on Amoy and run:"
  echo "  ./deploy-or-diagnose.sh"
  echo "--------------------------------------------"
  exit 1
}
