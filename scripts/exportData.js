
const hre = require("hardhat");
const fs = require("fs");
const path = require("path");

async function main() {
  const { ethers } = hre;

  const metaPath = path.join("data", "deploy.json");
  if (!fs.existsSync(metaPath)) {
    throw new Error("data/deploy.json not found. Deploy first on this network.");
  }
  const meta = JSON.parse(fs.readFileSync(metaPath, "utf8"));

  const net = await ethers.provider.getNetwork();
  const chainId = Number(net.chainId);
  if (meta.chainId && meta.chainId !== chainId) {
    throw new Error(
      `Network mismatch: deploy.json has chainId ${meta.chainId}, current network is ${chainId}.
Run export on the same network you deployed:
  - Localhost: npx hardhat run --network localhost scripts/exportData.js
  - Amoy:      npm run export:amoy`
    );
  }

  const address = meta.address;
  const fromBlock = meta.deployBlock || 0;

  const artifact = await hre.artifacts.readArtifact("GreenToken");
  const iface = new ethers.Interface(artifact.abi);
  const topic0 = ethers.id("RecordAdded(address,string,uint256,uint256)");

  const logs = await ethers.provider.getLogs({
    address,
    topics: [topic0],
    fromBlock,
    toBlock: "latest",
  });

  const rows = logs.map((log) => {
    const parsed = iface.parseLog({ data: log.data, topics: log.topics });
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

  const header = "txHash,blockNumber,user,material,amountGrams,timestamp,dateISO";
  const csv = [header]
    .concat(
      rows.map((r) =>
        [r.txHash, r.blockNumber, r.user, JSON.stringify(r.material), r.amountGrams, r.timestamp, r.dateISO].join(",")
      )
    )
    .join("\n");
  fs.writeFileSync("data/records.csv", csv);

  console.log(`Wrote data/records.json (${rows.length}) and data/records.csv`);
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
