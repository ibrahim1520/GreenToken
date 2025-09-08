#!/usr/bin/env bash
set -euo pipefail

echo "==> Loading .env"
if [ ! -f .env ]; then
  echo "ERROR: .env not found. Create it with PRIVATE_KEY and RPC_URL_AMOY first."; exit 1
fi

# Load env (PRIVATE_KEY, RPC_URL_AMOY, etc.)
set -o allexport; source .env; set +o allexport

# Validate PRIVATE_KEY format (must be 0x + 64 hex = 66 chars)
if ! [[ "${PRIVATE_KEY:-}" =~ ^0x[0-9a-fA-F]{64}$ ]]; then
  echo "ERROR: PRIVATE_KEY is missing or invalid. It must be '0x' + 64 hex characters."
  echo "Tip: export from MetaMask (Account details → Export Private Key) and paste into .env"
  exit 1
fi

RPC_URL="${RPC_URL_AMOY:-https://rpc-amoy.polygon.technology}"

echo "==> Ensuring scripts/deploy.js uses capped gas fees (idempotent write)"
mkdir -p scripts frontend/abi frontend
cat > scripts/deploy.js <<'JS'
const hre = require("hardhat");
const fs = require("fs");

async function main() {
  await hre.run("compile");

  const GreenToken = await hre.ethers.getContractFactory("GreenToken");

  // Cap fees to avoid spikes (fallbacks if RPC doesn’t return)
  const fee = await hre.ethers.provider.getFeeData();
  const maxFeePerGas = fee.maxFeePerGas ?? hre.ethers.parseUnits("30", "gwei");
  const maxPriorityFeePerGas = fee.maxPriorityFeePerGas ?? hre.ethers.parseUnits("2", "gwei");

  const greentoken = await GreenToken.deploy({ maxFeePerGas, maxPriorityFeePerGas });
  await greentoken.waitForDeployment();
  const address = await greentoken.getAddress();

  console.log("GreenToken deployed to:", address);

  // Save ABI + address for frontend
  const artifact = await hre.artifacts.readArtifact("GreenToken");
  fs.mkdirSync("frontend/abi", { recursive: true });
  fs.writeFileSync("frontend/abi/GreenToken.json", JSON.stringify(artifact.abi, null, 2));
  fs.writeFileSync("frontend/contractAddress.json", JSON.stringify({ address }, null, 2));
  console.log("Wrote frontend/abi/GreenToken.json and frontend/contractAddress.json");
}

main().catch((e) => { console.error(e); process.exit(1); });
JS

echo "==> Checking deployer address & POL balance on Amoy"
# We use a tiny Node script with ethers (available via hardhat-toolbox) to compute address and balance.
node <<'NODE'
require('dotenv').config();
const { ethers } = require('ethers');

const rpc = process.env.RPC_URL_AMOY || 'https://rpc-amoy.polygon.technology';
const pk  = process.env.PRIVATE_KEY;
if (!/^0x[0-9a-fA-F]{64}$/.test(pk||"")) {
  console.error("BAD_PRIVATE_KEY");
  process.exit(1);
}

(async () => {
  const provider = new ethers.JsonRpcProvider(rpc);
  const wallet   = new ethers.Wallet(pk, provider);
  const bal      = await provider.getBalance(wallet.address);
  const pol      = ethers.formatEther(bal);
  console.log("Deployer:", wallet.address);
  console.log("Balance (POL):", pol);

  // Require at least 0.18 POL to be safe
  const need = ethers.parseEther("0.18");
  if (bal < need) {
    console.error("INSUFFICIENT_FUNDS");
    console.error("Need at least", ethers.formatEther(need), "POL on Amoy for deploy.");
    process.exit(2);
  }
})();
NODE
PRECHECK_STATUS=$?

if [ $PRECHECK_STATUS -eq 2 ]; then
  # Extract address to show explorer link
  ADDR=$(node -e "require('dotenv').config(); const {Wallet}=require('ethers'); process.stdout.write(new (require('ethers').Wallet)(process.env.PRIVATE_KEY).address)")
  echo "--------------------------------------------------------------------------------"
  echo "Insufficient POL on Amoy."
  echo "Top up your deployer address with test POL (aim for >= 0.3):"
  echo "Address: $ADDR"
  echo "Explorer: https://amoy.polygonscan.com/address/$ADDR"
  echo "After funding, re-run:  ./one-shot-deploy.sh"
  echo "--------------------------------------------------------------------------------"
  exit 2
elif [ $PRECHECK_STATUS -ne 0 ]; then
  echo "Precheck failed. Fix errors above."; exit $PRECHECK_STATUS
fi

echo "==> Compiling"
npm run build

echo "==> Deploying to Amoy"
npm run deploy:amoy

echo "==> Deployed address file:"
if [ -f frontend/contractAddress.json ]; then
  cat frontend/contractAddress.json
  echo
  echo "Open your frontend locally:"
  echo "  npx http-server ./frontend -p 8080 -c-1"
  echo "Then open: http://localhost:8080  → Connect MetaMask → Switch to Amoy → test."
else
  echo "Deploy did not produce frontend/contractAddress.json (likely failed). Check errors above."
  exit 1
fi
