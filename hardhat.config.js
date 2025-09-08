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
