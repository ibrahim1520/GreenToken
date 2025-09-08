const hre = require("hardhat");
const fs = require("fs");
const path = require("path");

async function main() {
  const [deployer] = await hre.ethers.getSigners();
  const net = await hre.ethers.provider.getNetwork();
  console.log("Deployer:", deployer.address);
  console.log("ChainId:", Number(net.chainId));

  const GreenToken = await hre.ethers.getContractFactory("GreenToken");
  const gt = await GreenToken.deploy();
  const receipt = await gt.deploymentTransaction().wait();

  console.log("GreenToken deployed to:", gt.target);
  console.log("Deployed at block:", receipt.blockNumber);

  // Write frontend artifacts
  const abiSrc = path.join("artifacts", "contracts", "GreenToken.sol", "GreenToken.json");
  const abiJson = JSON.parse(fs.readFileSync(abiSrc, "utf8")).abi;
  fs.mkdirSync(path.join("frontend", "abi"), { recursive: true });
  fs.writeFileSync(path.join("frontend", "abi", "GreenToken.json"), JSON.stringify(abiJson, null, 2));

  // Save address + chain for the frontend & tools
  const meta = {
    address: gt.target,
    chainId: Number(net.chainId),
    deployBlock: receipt.blockNumber,
    timestamp: Date.now(),
  };
  fs.writeFileSync(path.join("frontend", "contractAddress.json"), JSON.stringify({ address: meta.address, chainId: meta.chainId }, null, 2));
  fs.mkdirSync("data", { recursive: true });
  fs.writeFileSync(path.join("data", "deploy.json"), JSON.stringify(meta, null, 2));
  console.log("Wrote frontend/abi/GreenToken.json, frontend/contractAddress.json, data/deploy.json");
}

main().catch((e) => { console.error(e); process.exit(1); });
