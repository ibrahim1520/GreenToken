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
