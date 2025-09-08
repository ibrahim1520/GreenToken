const hre = require("hardhat");
const fs = require("fs");

async function main() {
  const net = await hre.ethers.provider.getNetwork();
  const chainId = Number(net.chainId);
  const meta = JSON.parse(fs.readFileSync("data/deploy.json", "utf8"));
  if (meta.chainId !== chainId) throw new Error(`Network mismatch: deploy.json=${meta.chainId}, current=${chainId}`);
  const gt = await hre.ethers.getContractAt("GreenToken", meta.address);

  console.log("Seeding:", meta.address, "on", chainId);
  for (const [m,g] of [["Plastic",750],["Paper",1200],["Glass",300]]) {
    const r = await (await gt.addRecord(m,g)).wait(); console.log("Added", m, g, "tx:", r.hash);
  }
}
main().catch(e=>{console.error(e.message||e);process.exit(1);});
