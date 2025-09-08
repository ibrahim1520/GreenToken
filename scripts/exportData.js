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
