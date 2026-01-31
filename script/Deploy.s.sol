// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "../src/AgentReputation.sol";

contract DeployAgentReputation is Script {
    function run() external {
        // Fee recipient is deployer for now (can be changed later)
        address feeRecipient = vm.envAddress("FEE_RECIPIENT");
        
        vm.startBroadcast();
        
        AgentReputation reputation = new AgentReputation(feeRecipient);
        
        console.log("AgentReputation deployed to:", address(reputation));
        console.log("Fee recipient:", feeRecipient);
        
        vm.stopBroadcast();
    }
}
