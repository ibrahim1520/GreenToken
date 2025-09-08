#!/usr/bin/env bash
set -euo pipefail

echo "▶ GreenToken: one-click setup starting…"

mkdir -p contracts scripts frontend/abi frontend/assets data analytics

# --- .gitignore
cat > .gitignore << 'EOF'
node_modules
.env
.env.local
artifacts
cache
coverage
.DS_Store
EOF

# --- .env.example
cat > .env.example << 'EOF'
# TESTNET ONLY. Never use your main wallet here.
PRIVATE_KEY=0xYOUR64HEXPRIVATEKEY
RPC_URL_AMOY=https://rpc-amoy.polygon.technology
POLYGONSCAN_API_KEY=
# (Optional legacy) RPC_URL_MUMBAI=https://polygon-mumbai-bor-rpc.publicnode.com
EOF

# --- package.json (adds http-server + deploy:local)
cat > package.json << 'EOF'
{
  "name": "greentoken",
  "version": "1.0.0",
  "description": "GreenToken: Community Recycling Rewards (Hack 4 Humanity)",
  "license": "MIT",
  "scripts": {
    "build": "hardhat compile",
    "deploy:amoy": "hardhat run --network amoy scripts/deploy.js",
    "deploy:mumbai": "hardhat run --network mumbai scripts/deploy.js",
    "deploy:local": "hardhat run --network localhost scripts/deploy.js",
    "export:amoy": "hardhat run --network amoy scripts/exportData.js",
    "export:mumbai": "hardhat run --network mumbai scripts/exportData.js",
    "serve": "http-server ./frontend -p 8080 -c-1"
  },
  "devDependencies": {
    "@nomicfoundation/hardhat-toolbox": "^4.0.0",
    "@openzeppelin/contracts": "^5.0.2",
    "dotenv": "^16.4.5",
    "hardhat": "^2.22.7",
    "http-server": "^14.1.1"
  }
}
EOF

# --- hardhat.config.js (safe if PRIVATE_KEY missing)
cat > hardhat.config.js << 'EOF'
require("@nomicfoundation/hardhat-toolbox");
require("dotenv").config();

const PK = (process.env.PRIVATE_KEY || "").trim();
const HEX64 = /^0x[0-9a-fA-F]{64}$/;
const ACCOUNTS = HEX64.test(PK) ? [PK] : [];

module.exports = {
  solidity: { version: "0.8.20", settings: { optimizer: { enabled: true, runs: 200 } } },
  networks: {
    hardhat: {},
    localhost: { url: "http://127.0.0.1:8545" },
    mumbai:   { url: process.env.RPC_URL_MUMBAI || "", accounts: ACCOUNTS },
    amoy:     { url: process.env.RPC_URL_AMOY   || "https://rpc-amoy.polygon.technology", accounts: ACCOUNTS }
  },
  etherscan: { apiKey: process.env.POLYGONSCAN_API_KEY || "" }
};
EOF

# --- contracts/GreenToken.sol
cat > contracts/GreenToken.sol << 'EOF'
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract GreenToken is ERC20 {
    struct Record {
        string material;
        uint256 amountGrams;   // integer grams
        uint256 timestamp;
    }

    mapping(address => Record[]) private _records;

    event RecordAdded(address indexed user, string material, uint256 amountGrams, uint256 timestamp);
    event TokensRewarded(address indexed user, uint256 amount, uint256 newBalance);

    constructor() ERC20("GreenToken", "GTN") {}

    // 1 GTN = 1 gram -> whole-number tokens
    function decimals() public pure override returns (uint8) { return 0; }

    function addRecord(string calldata material, uint256 amountGrams) external {
        require(bytes(material).length > 0, "material required");
        require(amountGrams > 0, "amount > 0");

        _records[msg.sender].push(Record({
            material: material,
            amountGrams: amountGrams,
            timestamp: block.timestamp
        }));

        _mint(msg.sender, amountGrams);

        emit RecordAdded(msg.sender, material, amountGrams, block.timestamp);
        emit TokensRewarded(msg.sender, amountGrams, balanceOf(msg.sender));
    }

    function getUserRecords(address user) external view returns (Record[] memory) {
        return _records[user];
    }

    function getUserTokens(address user) external view returns (uint256) {
        return balanceOf(user);
    }
}
EOF

# --- scripts/deploy.js
cat > scripts/deploy.js << 'EOF'
const hre = require("hardhat");
const fs = require("fs");

async function main() {
  await hre.run("compile");

  const GreenToken = await hre.ethers.getContractFactory("GreenToken");

  const fee = await hre.ethers.provider.getFeeData();
  const maxFeePerGas = fee.maxFeePerGas ?? hre.ethers.parseUnits("20","gwei");
  const maxPriorityFeePerGas = fee.maxPriorityFeePerGas ?? hre.ethers.parseUnits("1","gwei");
  const gasLimit = 2_500_000n;

  const contract = await GreenToken.deploy({ maxFeePerGas, maxPriorityFeePerGas, gasLimit });
  await contract.waitForDeployment();

  const address = await contract.getAddress();
  const tx = contract.deploymentTransaction();
  const receipt = await tx.wait();
  const net = await hre.ethers.provider.getNetwork();

  console.log("GreenToken deployed to:", address);
  console.log("ChainId:", Number(net.chainId), "Deployed at block:", receipt.blockNumber);

  const artifact = await hre.artifacts.readArtifact("GreenToken");
  fs.mkdirSync("frontend/abi", { recursive: true });
  fs.writeFileSync("frontend/abi/GreenToken.json", JSON.stringify(artifact.abi, null, 2));
  fs.writeFileSync("frontend/contractAddress.json", JSON.stringify({ address, chainId: Number(net.chainId) }, null, 2));

  fs.mkdirSync("data", { recursive: true });
  fs.writeFileSync("data/deploy.json", JSON.stringify({
    address, chainId: Number(net.chainId), deployBlock: receipt.blockNumber, timestamp: Date.now()
  }, null, 2));
  console.log("Wrote frontend/abi/GreenToken.json, frontend/contractAddress.json, data/deploy.json");
}

main().catch((e) => { console.error(e); process.exit(1); });
EOF

# --- scripts/exportData.js
cat > scripts/exportData.js << 'EOF'
const hre = require("hardhat");
const fs = require("fs");
const path = require("path");

async function main() {
  const net = await hre.ethers.provider.getNetwork();
  const chainId = Number(net.chainId);
  const deployMetaPath = path.join("data", "deploy.json");
  if (!fs.existsSync(deployMetaPath)) throw new Error("data/deploy.json not found. Deploy first.");
  const meta = JSON.parse(fs.readFileSync(deployMetaPath, "utf8"));
  const address = meta.address;
  const fromBlock = meta.deployBlock || 0;

  const artifact = await hre.artifacts.readArtifact("GreenToken");
  const iface = new hre.ethers.Interface(artifact.abi);
  const topic = iface.getEventTopic("RecordAdded");

  const logs = await hre.ethers.provider.getLogs({ address, topics:[topic], fromBlock, toBlock:"latest" });
  const rows = logs.map((log) => {
    const parsed = iface.parseLog(log);
    const { user, material, amountGrams, timestamp } = parsed.args;
    return {
      txHash: log.transactionHash,
      blockNumber: log.blockNumber,
      user,
      material,
      amountGrams: Number(amountGrams),
      timestamp: Number(timestamp),
      dateISO: new Date(Number(timestamp) * 1000).toISOString()
    };
  });

  fs.mkdirSync("data", { recursive: true });
  fs.writeFileSync("data/records.json", JSON.stringify(rows, null, 2));
  const header = "txHash,blockNumber,user,material,amountGrams,timestamp,dateISO";
  const csv = [header].concat(rows.map(r =>
    [r.txHash, r.blockNumber, r.user, JSON.stringify(r.material), r.amountGrams, r.timestamp, r.dateISO].join(",")
  )).join("\n");
  fs.writeFileSync("data/records.csv", csv);

  console.log(`Wrote data/records.json (${rows.length}) and data/records.csv`);
}
main().catch((e)=>{ console.error(e); process.exit(1); });
EOF

# --- frontend/index.html
cat > frontend/index.html << 'EOF'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8"/>
  <title>GreenToken – Community Recycling Rewards</title>
  <meta name="viewport" content="width=device-width,initial-scale=1"/>
  <style>
    body { font-family: system-ui, Arial, sans-serif; margin: 24px; max-width: 900px; }
    header { display:flex; align-items:center; gap:12px; margin-bottom: 16px; }
    h1 { margin:0; }
    .card { border:1px solid #e5e7eb; border-radius:12px; padding:16px; margin:12px 0; box-shadow:0 2px 10px rgba(0,0,0,.04); }
    label { display:block; margin:8px 0 4px; font-weight:600; }
    input, select, button { padding:10px; border-radius:10px; border:1px solid #d1d5db; width:100%; }
    button { cursor:pointer; }
    .row { display:grid; grid-template-columns: 1fr 1fr; gap:12px; }
    table { width:100%; border-collapse: collapse; }
    th, td { border-bottom:1px solid #eee; padding:8px; text-align:left; }
    .muted { color:#6b7280; }
    .ok { color:#16a34a; }
    .warn { color:#b45309; }
    .err { color:#dc2626; }
    .hidden { display:none; }
  </style>
  <script src="https://cdn.jsdelivr.net/npm/ethers@6.10.0/dist/ethers.umd.min.js"></script>
</head>
<body>
  <header><h1>GreenToken ♻️</h1></header>

  <div class="card">
    <div class="row">
      <button id="btnConnect">1) Connect MetaMask</button>
      <button id="btnSwitch">2) Switch to Polygon Amoy</button>
    </div>
    <p id="status" class="muted">Not connected.</p>
    <p id="contractStatus" class="warn"></p>
  </div>

  <div class="card">
    <h3>Submit Recycling Action</h3>
    <label>Material</label>
    <input id="inpMaterial" placeholder="Plastic / Paper / Glass / Metal"/>
    <div class="row">
      <div>
        <label>Amount</label>
        <input id="inpAmount" type="number" min="0" step="0.001" placeholder="e.g. 1.25"/>
      </div>
      <div>
        <label>Unit</label>
        <select id="selUnit">
          <option value="kg" selected>kg</option>
          <option value="g">g</option>
        </select>
      </div>
    </div>
    <button id="btnSubmit">Add Record + Mint GTN</button>
    <p id="txStatus" class="muted"></p>
  </div>

  <div class="card">
    <div class="row">
      <button id="btnMyBalance">Show My GTN Balance</button>
      <button id="btnMyRecords">Show My Records</button>
    </div>
    <p id="balance" class="ok"></p>
    <div id="recordsWrap" class="hidden">
      <h3>My Records</h3>
      <table id="recordsTable">
        <thead><tr><th>Material</th><th>Amount (g)</th><th>Time</th></tr></thead>
        <tbody></tbody>
      </table>
    </div>
  </div>

  <footer class="muted">1 GTN = 1 gram. Switch to Amoy testnet in MetaMask.</footer>

<script>
let provider, signer, userAddress, contract;

const AMOY = {
  chainId: '0x13882',
  chainName: 'Polygon Amoy',
  nativeCurrency: { name: 'POL', symbol: 'POL', decimals: 18 },
  rpcUrls: ['https://rpc-amoy.polygon.technology'],
  blockExplorerUrls: ['https://amoy.polygonscan.com']
};

async function loadContract() {
  try {
    const addrResp = await fetch('./contractAddress.json');
    if (!addrResp.ok) {
      document.getElementById('contractStatus').textContent = 'No contract found. Deploy first.';
      return;
    }
    const { address } = await addrResp.json();
    const abi = await (await fetch('./abi/GreenToken.json')).json();
    contract = new ethers.Contract(address, abi, signer);
    document.getElementById('contractStatus').textContent = 'Contract: ' + address;
  } catch (_) {
    document.getElementById('contractStatus').textContent = 'Failed to load contract files.';
  }
}

async function connect() {
  if (!window.ethereum) return alert('Install MetaMask first.');
  provider = new ethers.BrowserProvider(window.ethereum);
  await provider.send('eth_requestAccounts', []);
  signer = await provider.getSigner();
  userAddress = await signer.getAddress();
  const network = await provider.getNetwork();
  document.getElementById('status').textContent = `Connected: ${userAddress} | ChainId ${Number(network.chainId)}`;
  await loadContract();
  window.ethereum?.on?.('accountsChanged', () => location.reload());
  window.ethereum?.on?.('chainChanged', () => location.reload());
}

async function switchToAmoy() {
  try {
    await window.ethereum.request({ method: 'wallet_switchEthereumChain', params: [{ chainId: AMOY.chainId }] });
  } catch (err) {
    await window.ethereum.request({ method: 'wallet_addEthereumChain', params: [AMOY] });
    await window.ethereum.request({ method: 'wallet_switchEthereumChain', params: [{ chainId: AMOY.chainId }] });
  }
}

function toGrams(amount, unit) {
  const n = Number(amount || 0);
  if (!isFinite(n) || n <= 0) return 0;
  return unit === 'kg' ? Math.round(n * 1000) : Math.round(n);
}

async function addRecord() {
  if (!contract) return alert('Contract not connected. Deploy first.');
  const material = document.getElementById('inpMaterial').value.trim();
  const amount = document.getElementById('inpAmount').value;
  const unit = document.getElementById('selUnit').value;
  const grams = toGrams(amount, unit);
  if (!material || grams <= 0) return alert('Enter material and a positive amount.');

  const el = document.getElementById('txStatus');
  el.textContent = 'Sending tx…';
  try {
    const tx = await contract.addRecord(material, grams);
    el.textContent = 'Waiting… ' + tx.hash;
    await tx.wait();
    el.textContent = '✅ Added & minted!';
  } catch (e) {
    console.error(e);
    el.textContent = '❌ Failed.';
  }
}

async function showBalance() {
  if (!contract) return alert('Contract not connected.');
  const bal = await contract.getUserTokens(userAddress);
  document.getElementById('balance').textContent = `My GTN balance: ${bal.toString()} GTN`;
}

async function showRecords() {
  if (!contract) return alert('Contract not connected.');
  const recs = await contract.getUserRecords(userAddress);
  const tbody = document.querySelector('#recordsTable tbody');
  tbody.innerHTML = '';
  for (const r of recs) {
    const tr = document.createElement('tr');
    const dt = new Date(Number(r.timestamp) * 1000).toLocaleString();
    tr.innerHTML = `<td>${r.material}</td><td>${r.amountGrams}</td><td>${dt}</td>`;
    tbody.appendChild(tr);
  }
  document.getElementById('recordsWrap').classList.remove('hidden');
}

document.getElementById('btnConnect').onclick = connect;
document.getElementById('btnSwitch').onclick = switchToAmoy;
document.getElementById('btnSubmit').onclick = addRecord;
document.getElementById('btnMyBalance').onclick = showBalance;
document.getElementById('btnMyRecords').onclick = showRecords;
</script>
</body>
</html>
EOF

# --- Install deps
echo "▶ Installing Node dev dependencies…"
npm install

# --- Build once (fast check)
npm run build

# --- Decide path: Amoy if valid PRIVATE_KEY; else Localhost
VALID_PK="no"
if [ -f .env ]; then
  if grep -Eq '^PRIVATE_KEY=0x[0-9a-fA-F]{64}$' .env; then
    VALID_PK="yes"
  fi
fi

if [ "$VALID_PK" = "yes" ]; then
  echo "▶ .env with valid PRIVATE_KEY found. Checking Amoy balance…"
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
  })().catch(e => { console.error(e); process.exit(1); });
NODE

  # Try deploy to Amoy (may fail if funds too low)
  set +e
  npm run deploy:amoy
  DEPLOY_STATUS=$?
  set -e
  if [ $DEPLOY_STATUS -ne 0 ]; then
    echo "⚠️ Amoy deploy failed (likely insufficient POL). Falling back to LOCAL deployment."
    AMOY=false
  else
    AMOY=true
  fi
else
  echo "⚠️ No valid PRIVATE_KEY in .env. Using LOCAL deployment."
  AMOY=false
fi

if [ "$AMOY" = "false" ]; then
  echo "▶ Starting local Hardhat node in background… (logs: data/hardhat-node.log)"
  nohup npx hardhat node > data/hardhat-node.log 2>&1 &
  NODE_PID=$!
  # wait for RPC to be up
  for i in {1..20}; do
    if curl -s -m 1 -X POST -H "Content-Type: application/json" --data '{"jsonrpc":"2.0","method":"eth_chainId","params":[],"id":1}' http://127.0.0.1:8545 >/dev/null 2>&1; then
      break
    fi
    sleep 1
  done
  echo "▶ Deploying to localhost…"
  npm run deploy:local
fi

# --- Start frontend (blocking)
echo "▶ Starting frontend at http://127.0.0.1:8080  (Ctrl+C to stop)"
npm run serve
