#!/usr/bin/env bash
set -e

mkdir -p contracts scripts frontend/abi frontend/assets data

cat > .gitignore << 'EOF'
node_modules
.env
.env.local
artifacts
cache
coverage
package-lock.json
.DS_Store
EOF

cat > package.json << 'EOF'
{
  "name": "greentoken",
  "version": "1.0.0",
  "description": "GreenToken: Community Recycling Rewards (Hack 4 Humanity)",
  "license": "MIT",
  "scripts": {
    "build": "hardhat compile",
    "deploy:mumbai": "hardhat run --network mumbai scripts/deploy.js",
    "deploy:amoy": "hardhat run --network amoy scripts/deploy.js",
    "export:mumbai": "hardhat run --network mumbai scripts/exportData.js",
    "export:amoy": "hardhat run --network amoy scripts/exportData.js",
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

cat > hardhat.config.js << 'EOF'
require("@nomicfoundation/hardhat-toolbox");
require("dotenv").config();

const {
  PRIVATE_KEY,
  RPC_URL_MUMBAI,
  RPC_URL_AMOY,
  POLYGONSCAN_API_KEY
} = process.env;

module.exports = {
  solidity: "0.8.20",
  networks: {
    hardhat: {},
    mumbai: { url: RPC_URL_MUMBAI || "", accounts: PRIVATE_KEY ? [PRIVATE_KEY] : [] },
    amoy: { url: RPC_URL_AMOY || "https://rpc-amoy.polygon.technology", accounts: PRIVATE_KEY ? [PRIVATE_KEY] : [] }
  },
  etherscan: { apiKey: POLYGONSCAN_API_KEY || "" }
};
EOF

cat > .env.example << 'EOF'
PRIVATE_KEY=0xYOUR_PRIVATE_KEY_WITHOUT_QUOTES
RPC_URL_MUMBAI=https://polygon-mumbai-bor-rpc.publicnode.com
RPC_URL_AMOY=https://rpc-amoy.polygon.technology
POLYGONSCAN_API_KEY=
EOF

cat > contracts/GreenToken.sol << 'EOF'
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract GreenToken is ERC20 {
    struct Record { string material; uint256 amountGrams; uint256 timestamp; }
    mapping(address => Record[]) private _records;

    event RecordAdded(address indexed user, string material, uint256 amountGrams, uint256 tokensMinted, uint256 timestamp);
    event TokensRewarded(address indexed user, uint256 amount, uint256 newBalance);

    constructor() ERC20("GreenToken", "GTN") {}

    function decimals() public pure override returns (uint8) { return 0; }

    function addRecord(string calldata material, uint256 amountGrams) external {
        require(bytes(material).length > 0, "material required");
        require(amountGrams > 0, "amount > 0");
        _records[msg.sender].push(Record(material, amountGrams, block.timestamp));
        _mint(msg.sender, amountGrams);
        emit RecordAdded(msg.sender, material, amountGrams, amountGrams, block.timestamp);
        emit TokensRewarded(msg.sender, amountGrams, balanceOf(msg.sender));
    }

    function getUserRecords(address user) external view returns (Record[] memory) { return _records[user]; }
    function getUserTokens(address user) external view returns (uint256) { return balanceOf(user); }
}
EOF

cat > scripts/deploy.js << 'EOF'
const hre = require("hardhat");
const fs = require("fs");
async function main() {
  await hre.run("compile");
  const GreenToken = await hre.ethers.getContractFactory("GreenToken");
  const greentoken = await GreenToken.deploy();
  await greentoken.waitForDeployment();
  const address = await greentoken.getAddress();
  console.log("GreenToken deployed to:", address);
  const artifact = await hre.artifacts.readArtifact("GreenToken");
  fs.mkdirSync("frontend/abi", { recursive: true });
  fs.writeFileSync("frontend/abi/GreenToken.json", JSON.stringify(artifact.abi, null, 2));
  fs.writeFileSync("frontend/contractAddress.json", JSON.stringify({ address }, null, 2));
  console.log("Wrote frontend/abi/GreenToken.json and frontend/contractAddress.json");
}
main().catch((err)=>{ console.error(err); process.exit(1); });
EOF

cat > scripts/exportData.js << 'EOF'
const hre = require("hardhat");
const fs = require("fs");
async function main() {
  const addrJson = JSON.parse(fs.readFileSync("frontend/contractAddress.json","utf-8"));
  const abi = JSON.parse(fs.readFileSync("frontend/abi/GreenToken.json","utf-8"));
  const contract = new hre.ethers.Contract(addrJson.address, abi, (await hre.ethers.getSigners())[0]);
  const filter = contract.filters.RecordAdded();
  const events = await contract.queryFilter(filter, 0, "latest");
  const rows = events.map((ev)=> {
    const { user, material, amountGrams, tokensMinted, timestamp } = ev.args;
    return { txHash: ev.transactionHash, logIndex: ev.logIndex, user, material,
             amountGrams: Number(amountGrams), tokensMinted: Number(tokensMinted), timestamp: Number(timestamp) };
  });
  fs.writeFileSync("data/records.json", JSON.stringify(rows, null, 2));
  const header = "txHash,logIndex,user,material,amountGrams,tokensMinted,timestamp\n";
  const csv = header + rows.map(r => [r.txHash, r.logIndex, r.user, `"${r.material.replaceAll('"','""')}"`, r.amountGrams, r.tokensMinted, r.timestamp].join(",")).join("\n");
  fs.writeFileSync("data/records.csv", csv);
  console.log(`Wrote data/records.json and data/records.csv (${rows.length} rows)`);
}
main().catch((e)=>{ console.error(e); process.exit(1); });
EOF

cat > frontend/index.html << 'EOF'
<!DOCTYPE html><html lang="en"><head>
<meta charset="utf-8"/><meta name="viewport" content="width=device-width, initial-scale=1"/>
<title>GreenToken: Community Recycling Rewards</title>
<style>
  body{font-family:system-ui,Segoe UI,Roboto,Ubuntu,Arial;margin:24px;background:#0b1220;color:#e6edf3}
  .card{background:#111827;border:1px solid #223;border-radius:14px;padding:16px;margin:12px 0;box-shadow:0 6px 18px rgba(0,0,0,.25)}
  input,select,button{padding:10px 12px;border-radius:10px;border:1px solid #334;background:#0f172a;color:#e6edf3}
  .row{display:flex;gap:12px;flex-wrap:wrap;align-items:center}
  .muted{color:#9aa4b2}
  table{width:100%;border-collapse:collapse;margin-top:10px}
  th,td{padding:10px;border-bottom:1px solid #223;text-align:left}
  .ok{color:#10b981}.warn{color:#f59e0b}.err{color:#ef4444}
</style>
</head><body>
<h1>♻️ GreenToken</h1>
<div class="muted">Earn 1 GTN token per gram recycled. (Use Polygon Amoy testnet.)</div>

<div class="card">
  <div class="row">
    <button id="btnConnect">🔌 Connect MetaMask</button>
    <button id="btnAmoy">Switch to Amoy (80002)</button>
    <button id="btnMumbai">Switch to Mumbai (80001)</button>
    <span id="account" class="muted"></span>
  </div>
  <div class="muted" id="netInfo"></div>
</div>

<div class="card">
  <h3>Submit Recycling</h3>
  <div class="row">
    <select id="material">
      <option>Plastic</option><option>Glass</option><option>Paper</option>
      <option>Metal</option><option>Electronics</option><option>Other</option>
    </select>
    <input id="amountKg" type="number" step="0.001" min="0.001" placeholder="Amount (kg, e.g., 1.25)"/>
    <button id="btnSubmit">Submit & Earn</button>
  </div>
  <div id="txStatus" class="muted" style="margin-top:8px;"></div>
</div>

<div class="card">
  <div class="row">
    <button id="btnMyBalance">Show My GTN Balance</button>
    <button id="btnMyRecords">Show My Records</button>
  </div>
  <div id="out" style="margin-top:10px;"></div>
</div>

<div class="card muted">
  Contract address: <code id="contractAddr">(deploy then refresh)</code><br/>ABI: <code>/abi/GreenToken.json</code>
</div>

<script src="https://cdn.jsdelivr.net/npm/ethers@6.12.1/dist/ethers.umd.min.js"></script>
<script>
(async () => {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const providerExists = () => typeof window.ethereum !== 'undefined';
  let provider, signer, me, ABI=null, CONTRACT_ADDRESS=null, contract;

  try {
    const addr = await fetch('./contractAddress.json').then(r=>r.json());
    CONTRACT_ADDRESS = addr.address; $('contractAddr').textContent = CONTRACT_ADDRESS;
    ABI = await fetch('./abi/GreenToken.json').then(r=>r.json());
  } catch (e) { $('contractAddr').textContent='(deploy contract first)'; }

  async function initEthers() {
    if (!providerExists()) throw new Error('Install MetaMask');
    provider = new ethers.BrowserProvider(window.ethereum);
    const accounts = await provider.send('eth_requestAccounts', []);
    me = ethers.getAddress(accounts[0]);
    signer = await provider.getSigner();
    $('account').textContent = `Account: ${me}`;
    const net = await provider.getNetwork();
    $('netInfo').innerHTML = `Chain <code>${Number(net.chainId)}</code>`;
    if (CONTRACT_ADDRESS && ABI) contract = new ethers.Contract(CONTRACT_ADDRESS, ABI, signer);
  }

  async function switchNetwork(chainHex, params) {
    try { await window.ethereum.request({ method:'wallet_switchEthereumChain', params:[{ chainId: chainHex }] }); }
    catch (e) { if (e.code === 4902 && params) await window.ethereum.request({ method:'wallet_addEthereumChain', params:[params] }); else throw e; }
    await initEthers();
  }

  $('btnConnect').onclick = initEthers;
  $('btnAmoy').onclick = () => switchNetwork('0x13882', { chainId:'0x13882', chainName:'Polygon Amoy',
    nativeCurrency:{ name:'POL', symbol:'POL', decimals:18 }, rpcUrls:['https://rpc-amoy.polygon.technology'],
    blockExplorerUrls:['https://amoy.polygonscan.com'] });
  $('btnMumbai').onclick = () => switchNetwork('0x13881', { chainId:'0x13881', chainName:'Polygon Mumbai',
    nativeCurrency:{ name:'MATIC', symbol:'MATIC', decimals:18 }, rpcUrls:['https://polygon-mumbai-bor-rpc.publicnode.com'],
    blockExplorerUrls:['https://mumbai.polygonscan.com'] });

  $('btnSubmit').onclick = async () => {
    try {
      if (!contract) return alert('Contract not set. Deploy first then refresh.');
      const material = $('material').value; const kg = parseFloat($('amountKg').value);
      if (!kg || kg<=0) return alert('Enter positive kg');
      const grams = Math.round(kg*1000);
      $('txStatus').textContent='Sending...';
      const tx = await contract.addRecord(material, grams);
      $('txStatus').innerHTML = `⏳ Pending <small><code>${tx.hash}</code></small>`;
      const r = await tx.wait();
      $('txStatus').innerHTML = `✅ Confirmed in block ${r.blockNumber}. Earned ${grams} GTN.`;
    } catch(e) { $('txStatus').innerHTML = `<span class="err">${e.message||e}</span>`; }
  };

  $('btnMyBalance').onclick = async () => {
    try { if (!contract) return alert('Contract not set.'); if (!me) await initEthers();
      const bal = await contract.getUserTokens(me);
      $('out').innerHTML = `<div class="ok">Your balance: <b>${bal.toString()} GTN</b></div>`;
    } catch(e){ $('out').innerHTML = `<span class="err">${e.message||e}</span>`; }
  };

  $('btnMyRecords').onclick = async () => {
    try { if (!contract) return alert('Contract not set.'); if (!me) await initEthers();
      const recs = await contract.getUserRecords(me);
      if (!recs.length) return $('out').innerHTML = '<span class="warn">No records yet.</span>';
      let html = '<table><thead><tr><th>#</th><th>Material</th><th>Grams</th><th>KG</th><th>Time (UTC)</th></tr></thead><tbody>';
      recs.forEach((r,i)=>{ const g=Number(r.amountGrams); const kg=(g/1000).toFixed(3); const ts=new Date(Number(r.timestamp)*1000).toISOString().replace('T',' ').replace('Z',' UTC');
        html += `<tr><td>${i+1}</td><td>${r.material}</td><td>${g}</td><td>${kg}</td><td>${ts}</td></tr>`; });
      html += '</tbody></table>'; $('out').innerHTML = html;
    } catch(e){ $('out').innerHTML = `<span class="err">${e.message||e}</span>`; }
  };

  if (providerExists()) { try { await initEthers(); } catch(_) {} window.ethereum?.on?.('chainChanged', ()=>location.reload()); window.ethereum?.on?.('accountsChanged', ()=>location.reload()); }
})();
</script>
</body></html>
EOF
