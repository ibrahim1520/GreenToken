# === PASTE EVERYTHING BELOW THIS LINE ===
cat > make_greentoken.sh <<'SH'
#!/usr/bin/env bash
set -euo pipefail

echo "▶ GreenToken full setup starting…"

mkdir -p contracts scripts frontend/abi frontend/assets data analytics

# .gitignore
cat > .gitignore << 'EOF'
node_modules
.env
.env.local
artifacts
cache
coverage
.DS_Store
EOF

# .env.example
cat > .env.example << 'EOF'
# TESTNET ONLY: never use your main wallet here
PRIVATE_KEY=0xYOUR64HEXPRIVATEKEY
# Preferred Polygon testnet (Amoy, chainId 80002)
RPC_URL_AMOY=https://rpc-amoy.polygon.technology
# Optional (for polygonscan verification)
POLYGONSCAN_API_KEY=
# Legacy (Mumbai deprecated) – only if needed
# RPC_URL_MUMBAI=https://polygon-mumbai-bor-rpc.publicnode.com
EOF

# package.json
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
    "export:amoy": "hardhat run --network amoy scripts/exportData.js",
    "export:mumbai": "hardhat run --network mumbai scripts/exportData.js",
    "deploy:local": "hardhat run --network localhost scripts/deploy.js",
    "serve": "npx http-server ./frontend -p 8080 -c-1"
  },
  "devDependencies": {
    "@nomicfoundation/hardhat-toolbox": "^4.0.0",
    "@openzeppelin/contracts": "^5.0.2",
    "dotenv": "^16.4.5",
    "hardhat": "^2.22.7"
  }
}
EOF

# hardhat.config.js
cat > hardhat.config.js << 'EOF'
require("@nomicfoundation/hardhat-toolbox");
require("dotenv").config();
const { PRIVATE_KEY, RPC_URL_MUMBAI, RPC_URL_AMOY, POLYGONSCAN_API_KEY } = process.env;

module.exports = {
  solidity: { version: "0.8.20", settings: { optimizer: { enabled: true, runs: 200 } } },
  networks: {
    hardhat: {},
    localhost: { url: "http://127.0.0.1:8545" },
    mumbai: { url: RPC_URL_MUMBAI || "", accounts: PRIVATE_KEY ? [PRIVATE_KEY] : [] },
    amoy:   { url: RPC_URL_AMOY   || "https://rpc-amoy.polygon.technology", accounts: PRIVATE_KEY ? [PRIVATE_KEY] : [] }
  },
  etherscan: { apiKey: POLYGONSCAN_API_KEY || "" }
};
EOF

# contracts/GreenToken.sol
cat > contracts/GreenToken.sol << 'EOF'
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract GreenToken is ERC20 {
    struct Record {
        string material;
        uint256 amountGrams;   // store grams as integer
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

        // Mint 1 GTN per gram recycled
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

# scripts/deploy.js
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

  // Write ABI and address for frontend
  const artifact = await hre.artifacts.readArtifact("GreenToken");
  fs.mkdirSync("frontend/abi", { recursive: true });
  fs.writeFileSync("frontend/abi/GreenToken.json", JSON.stringify(artifact.abi, null, 2));
  fs.writeFileSync("frontend/contractAddress.json", JSON.stringify({ address, chainId: Number(net.chainId) }, null, 2));

  // Save deploy metadata for exports/analytics
  fs.mkdirSync("data", { recursive: true });
  fs.writeFileSync("data/deploy.json", JSON.stringify({
    address, chainId: Number(net.chainId), deployBlock: receipt.blockNumber, timestamp: Date.now()
  }, null, 2));
  console.log("Wrote frontend/abi/GreenToken.json, frontend/contractAddress.json, data/deploy.json");
}

main().catch((e) => { console.error(e); process.exit(1); });
EOF

# scripts/exportData.js
cat > scripts/exportData.js << 'EOF'
const hre = require("hardhat");
const fs = require("fs");
const path = require("path");

async function main() {
  const net = await hre.ethers.provider.getNetwork();
  const chainId = Number(net.chainId);
  const deployMetaPath = path.join("data", "deploy.json");
  if (!fs.existsSync(deployMetaPath)) {
    throw new Error("data/deploy.json not found. Deploy first.");
  }
  const meta = JSON.parse(fs.readFileSync(deployMetaPath, "utf8"));
  if (meta.chainId !== chainId) {
    console.warn(`Warning: deploy.json chainId (${meta.chainId}) != current network (${chainId})`);
  }

  const address = meta.address;
  const fromBlock = meta.deployBlock || 0;

  const artifact = await hre.artifacts.readArtifact("GreenToken");
  const iface = new hre.ethers.Interface(artifact.abi);
  const topic = iface.getEventTopic("RecordAdded");

  console.log(`Exporting RecordAdded logs from block ${fromBlock} on chain ${chainId} for ${address}...`);
  const logs = await hre.ethers.provider.getLogs({
    address,
    topics: [topic],
    fromBlock,
    toBlock: "latest",
  });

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
      dateISO: new Date(Number(timestamp) * 1000).toISOString(),
    };
  });

  fs.mkdirSync("data", { recursive: true });
  fs.writeFileSync("data/records.json", JSON.stringify(rows, null, 2));

  // CSV
  const header = "txHash,blockNumber,user,material,amountGrams,timestamp,dateISO";
  const csv = [header].concat(rows.map(r =>
    [r.txHash, r.blockNumber, r.user, JSON.stringify(r.material), r.amountGrams, r.timestamp, r.dateISO].join(",")
  )).join("\n");
  fs.writeFileSync("data/records.csv", csv);

  console.log(`Wrote data/records.json (${rows.length} rows) and data/records.csv`);
}

main().catch((e) => { console.error(e); process.exit(1); });
EOF

# frontend/index.html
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
  <header>
    <h1>GreenToken ♻️</h1>
  </header>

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

  <footer class="muted">Tip: 1 GTN = 1 gram recycled. Switch to Amoy testnet in MetaMask.</footer>

<script>
let provider, signer, userAddress, contract;

const AMOY = {
  chainId: '0x13882', // 80002
  chainName: 'Polygon Amoy',
  nativeCurrency: { name: 'POL', symbol: 'POL', decimals: 18 },
  rpcUrls: ['https://rpc-amoy.polygon.technology'],
  blockExplorerUrls: ['https://amoy.polygonscan.com']
};

async function loadContract() {
  try {
    const addrResp = await fetch('./contractAddress.json');
    if (!addrResp.ok) {
      document.getElementById('contractStatus').textContent =
        'Contract not set. Deploy first to generate frontend/contractAddress.json.';
      return;
    }
    const { address } = await addrResp.json();
    const abi = await (await fetch('./abi/GreenToken.json')).json();
    contract = new ethers.Contract(address, abi, signer);
    document.getElementById('contractStatus').textContent = 'Contract connected at ' + address;
  } catch (e) {
    console.error(e);
    document.getElementById('contractStatus').textContent = 'Failed to load contract files.';
  }
}

async function connect() {
  if (!window.ethereum) {
    alert('MetaMask not found. Install MetaMask first.');
    return;
  }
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
  if (!material || grams <= 0) return alert('Enter material and positive amount.');

  const el = document.getElementById('txStatus');
  el.textContent = 'Sending transaction…';
  try {
    const tx = await contract.addRecord(material, grams);
    el.textContent = 'Waiting for confirmation… ' + tx.hash;
    await tx.wait();
    el.textContent = '✅ Record added and GTN minted!';
  } catch (e) {
    console.error(e);
    el.textContent = '❌ Transaction failed.';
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

# analytics/analytics.wl
cat > analytics/analytics.wl << 'EOF'
(* GreenToken analytics (Wolfram Language) *)
records = Import["data/records.json", "RawJSON"];

If[records === $Failed || Length[records] == 0,
  Print["No records. Run `npm run export:amoy` after users submit actions."];
  Quit[];
];

ds = Dataset[records];

(* totals *)
totalGrams = Total[ds[All, "amountGrams"]];
Print["Total recycled: ", totalGrams, " grams (", N[totalGrams/1000], " kg)"];

(* top recyclers *)
top = Normal @ ds[GroupBy["user"]][All, Total[#"amountGrams"&]] // SortBy[#, -#&]& // Take[#, UpTo[10]]&;
BarChart[Values[top], ChartLabels -> Placed[Keys[top], {0.5, 0}], ImageSize -> Large, PlotLabel -> "Top Recyclers (grams)"]

(* material split *)
mat = Normal @ ds[GroupBy["material"]][All, Total[#"amountGrams"&]];
PieChart[Values[mat], ChartLabels -> Keys[mat], PlotLabel -> "Material Breakdown", ImageSize -> Large]

(* trends over time (daily) *)
daily = Normal @ ds[GroupBy[DateString[FromUnixTime[#["timestamp"]], {"Year","-","Month","-","Day"}]&]][All, Total[#"amountGrams"&]];
DateListPlot[Thread[DateList /@ Keys[daily] -> Values[daily]], PlotLabel -> "Daily grams", ImageSize -> Large]
EOF

# README.md
cat > README.md << 'EOF'
# GreenToken ♻️ – Community Recycling Rewards

**Theme:** Use blockchain to increase transparency, accessibility, or trust in a sustainability solution.  
**Solo, 3 days, terminal-first workflow.** Network: Polygon **Amoy** (Mumbai legacy).

## Features
- 1 GTN token per gram recycled (no decimals).
- Users submit recycling records (material, grams).
- On-chain storage of user records + events.
- Frontend to submit/view; MetaMask + ethers v6.
- Data export script + Wolfram analytics.

## Quick start


