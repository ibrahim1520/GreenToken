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
