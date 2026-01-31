// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/AgentReputation.sol";

contract AgentReputationTest is Test {
    AgentReputation public reputation;
    
    address public owner = address(this);
    address public feeRecipient = address(0xFEE);
    address public agent1 = address(0x1);
    address public agent2 = address(0x2);
    address public endorser1 = address(0x10);
    address public endorser2 = address(0x20);
    address public endorser3 = address(0x30);
    address public attester1 = address(0x100);
    address public attester2 = address(0x200);
    address public attester3 = address(0x300);
    address public reporter = address(0x999);
    
    function setUp() public {
        reputation = new AgentReputation(feeRecipient);
        
        // Fund test accounts
        vm.deal(agent1, 10 ether);
        vm.deal(agent2, 10 ether);
        vm.deal(endorser1, 10 ether);
        vm.deal(endorser2, 10 ether);
        vm.deal(endorser3, 10 ether);
        vm.deal(attester1, 10 ether);
        vm.deal(attester2, 10 ether);
        vm.deal(attester3, 10 ether);
        vm.deal(reporter, 10 ether);
    }
    
    // ============ Registration Tests ============
    
    function test_RegisterAgent() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        (bool registered, uint256 registeredAt, address link,,,, ) = reputation.agents(agent1);
        assertTrue(registered);
        assertEq(registeredAt, block.timestamp);
        assertEq(link, address(0));
    }
    
    function test_RegisterAgentWithERC8004Link() public {
        address erc8004 = address(0x8004);
        
        vm.prank(agent1);
        reputation.registerAgent(erc8004);
        
        (,, address link,,,,) = reputation.agents(agent1);
        assertEq(link, erc8004);
    }
    
    function test_RevertWhen_AgentAlreadyRegistered() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(agent1);
        vm.expectRevert(AgentReputation.AgentAlreadyRegistered.selector);
        reputation.registerAgent(address(0));
    }
    
    // ============ Endorsement Tests ============
    
    function test_Endorse() public {
        // Register agent first
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        // Endorse
        vm.prank(endorser1);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        // Check endorsement recorded (minus 1% fee)
        uint256 expectedStake = 0.099 ether; // 0.1 - 1%
        (address endorser, uint256 stake, uint256 timestamp, bool withdrawn) = reputation.endorsements(agent1, 0);
        assertEq(endorser, endorser1);
        assertEq(stake, expectedStake);
        assertEq(timestamp, block.timestamp);
        assertFalse(withdrawn);
    }
    
    function test_EndorseFeeCollection() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 1 ether}(agent1);
        
        // 1% fee = 0.01 ETH
        assertEq(reputation.totalFeesCollected(), 0.01 ether);
    }
    
    function test_RevertWhen_EndorseUnregisteredAgent() public {
        vm.prank(endorser1);
        vm.expectRevert(AgentReputation.AgentNotRegistered.selector);
        reputation.endorse{value: 0.1 ether}(agent1);
    }
    
    function test_RevertWhen_EndorseBelowMinimum() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        vm.expectRevert(AgentReputation.StakeBelowMinimum.selector);
        reputation.endorse{value: 0.0001 ether}(agent1);
    }
    
    function test_WithdrawEndorsement() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        uint256 balanceBefore = endorser1.balance;
        
        vm.prank(endorser1);
        reputation.withdrawEndorsement(agent1, 0);
        
        // Should get back stake (minus the fee that was already taken)
        uint256 expectedReturn = 0.099 ether;
        assertEq(endorser1.balance, balanceBefore + expectedReturn);
        
        // Check marked as withdrawn
        (,,, bool withdrawn) = reputation.endorsements(agent1, 0);
        assertTrue(withdrawn);
    }
    
    function test_RevertWhen_WithdrawNonExistent() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        vm.expectRevert(AgentReputation.NoEndorsementFound.selector);
        reputation.withdrawEndorsement(agent1, 0);
    }
    
    function test_RevertWhen_WithdrawOthersEndorsement() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        vm.prank(endorser2);
        vm.expectRevert(AgentReputation.NoEndorsementFound.selector);
        reputation.withdrawEndorsement(agent1, 0);
    }
    
    function test_RevertWhen_DoubleWithdraw() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        vm.prank(endorser1);
        reputation.withdrawEndorsement(agent1, 0);
        
        vm.prank(endorser1);
        vm.expectRevert(AgentReputation.EndorsementAlreadyWithdrawn.selector);
        reputation.withdrawEndorsement(agent1, 0);
    }
    
    // ============ Task Attestation Tests ============
    
    function test_CreateTask() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        bytes32 taskHash = keccak256("task1");
        reputation.createTask(agent1, taskHash);
        
        (address agent, uint256 createdAt, bool completed, uint256 attestationCount) = 
            reputation.getTaskDetails(taskHash);
        
        assertEq(agent, agent1);
        assertEq(createdAt, block.timestamp);
        assertFalse(completed);
        assertEq(attestationCount, 0);
    }
    
    function test_AttestTask() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        bytes32 taskHash = keccak256("task1");
        reputation.createTask(agent1, taskHash);
        
        vm.prank(attester1);
        reputation.attestTask(taskHash);
        
        (,,, uint256 attestationCount) = reputation.getTaskDetails(taskHash);
        assertEq(attestationCount, 1);
    }
    
    function test_TaskCompletesAt2Attestations() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        bytes32 taskHash = keccak256("task1");
        reputation.createTask(agent1, taskHash);
        
        vm.prank(attester1);
        reputation.attestTask(taskHash);
        
        (,, bool completed,) = reputation.getTaskDetails(taskHash);
        assertFalse(completed);
        
        vm.prank(attester2);
        reputation.attestTask(taskHash);
        
        (,, completed,) = reputation.getTaskDetails(taskHash);
        assertTrue(completed);
        
        // Check agent's completed tasks updated
        (,,,, uint256 completedTasks,,) = reputation.agents(agent1);
        assertEq(completedTasks, 1);
    }
    
    function test_RevertWhen_DoubleAttest() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        bytes32 taskHash = keccak256("task1");
        reputation.createTask(agent1, taskHash);
        
        vm.prank(attester1);
        reputation.attestTask(taskHash);
        
        vm.prank(attester1);
        vm.expectRevert(AgentReputation.AlreadyAttested.selector);
        reputation.attestTask(taskHash);
    }
    
    function test_RevertWhen_AttestCompletedTask() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        bytes32 taskHash = keccak256("task1");
        reputation.createTask(agent1, taskHash);
        
        vm.prank(attester1);
        reputation.attestTask(taskHash);
        vm.prank(attester2);
        reputation.attestTask(taskHash);
        
        vm.prank(attester3);
        vm.expectRevert(AgentReputation.TaskAlreadyCompleted.selector);
        reputation.attestTask(taskHash);
    }
    
    // ============ Dispute Tests ============
    
    function test_ReportBadBehavior() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        bytes32 evidenceHash = keccak256("evidence");
        
        vm.prank(reporter);
        reputation.reportBadBehavior{value: 0.01 ether}(agent1, evidenceHash);
        
        (uint256 id, address agent, address rep, bytes32 evidence, uint256 stake, uint256 filedAt, AgentReputation.DisputeStatus status,,,) = 
            reputation.disputes(0);
        
        assertEq(id, 0);
        assertEq(agent, agent1);
        assertEq(rep, reporter);
        assertEq(evidence, evidenceHash);
        assertEq(stake, 0.01 ether);
        assertEq(filedAt, block.timestamp);
        assertEq(uint256(status), uint256(AgentReputation.DisputeStatus.Active));
    }
    
    function test_RevertWhen_DisputeSelf() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(agent1);
        vm.expectRevert(AgentReputation.CannotDisputeSelf.selector);
        reputation.reportBadBehavior{value: 0.01 ether}(agent1, keccak256("evidence"));
    }
    
    function test_VoteOnDispute() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(reporter);
        reputation.reportBadBehavior{value: 0.01 ether}(agent1, keccak256("evidence"));
        
        vm.prank(endorser1);
        reputation.voteOnDispute{value: 0.01 ether}(0, true);
        
        (,,,,,, AgentReputation.DisputeStatus status, uint256 votesFor, uint256 votesAgainst,) = reputation.disputes(0);
        assertEq(uint256(status), uint256(AgentReputation.DisputeStatus.Active));
        assertEq(votesFor, 0.01 ether);
        assertEq(votesAgainst, 0);
    }
    
    function test_ResolveDisputeGuilty() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(reporter);
        reputation.reportBadBehavior{value: 0.01 ether}(agent1, keccak256("evidence"));
        
        // Vote guilty
        vm.prank(endorser1);
        reputation.voteOnDispute{value: 0.1 ether}(0, true);
        
        // Warp past dispute period
        vm.warp(block.timestamp + 7 days + 1);
        
        uint256 reporterBalanceBefore = reporter.balance;
        
        reputation.resolveDispute(0);
        
        (,,,,,, AgentReputation.DisputeStatus status,,,) = reputation.disputes(0);
        assertEq(uint256(status), uint256(AgentReputation.DisputeStatus.ResolvedGuilty));
        
        // Reporter should get stake back
        assertEq(reporter.balance, reporterBalanceBefore + 0.01 ether);
    }
    
    function test_ResolveDisputeInnocent() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(reporter);
        reputation.reportBadBehavior{value: 0.01 ether}(agent1, keccak256("evidence"));
        
        // Vote innocent
        vm.prank(endorser1);
        reputation.voteOnDispute{value: 0.1 ether}(0, false);
        
        vm.warp(block.timestamp + 7 days + 1);
        
        uint256 feesBefore = reputation.totalFeesCollected();
        
        reputation.resolveDispute(0);
        
        (,,,,,, AgentReputation.DisputeStatus status,,,) = reputation.disputes(0);
        assertEq(uint256(status), uint256(AgentReputation.DisputeStatus.ResolvedInnocent));
        
        // Reporter stake goes to protocol
        assertEq(reputation.totalFeesCollected(), feesBefore + 0.01 ether);
    }
    
    function test_RevertWhen_ResolveBeforePeriod() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(reporter);
        reputation.reportBadBehavior{value: 0.01 ether}(agent1, keccak256("evidence"));
        
        vm.expectRevert(AgentReputation.DisputePeriodNotEnded.selector);
        reputation.resolveDispute(0);
    }
    
    // ============ Reputation Score Tests ============
    
    function test_ReputationScore_Unregistered() public view {
        uint256 score = reputation.getReputation(agent1);
        assertEq(score, 0);
    }
    
    function test_ReputationScore_NewAgent() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        uint256 score = reputation.getReputation(agent1);
        assertEq(score, 0);  // No endorsements or tasks
    }
    
    function test_ReputationScore_WithEndorsements() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        // Endorse with 1 ETH (minus 1% fee = 0.99 ETH)
        vm.prank(endorser1);
        reputation.endorse{value: 1 ether}(agent1);
        
        uint256 score = reputation.getReputation(agent1);
        // Should be close to 5000 * 0.99 = 4950 at t=0
        // With time decay formula, it should be slightly less
        assertGt(score, 4000);
        assertLe(score, 5000);
    }
    
    function test_ReputationScore_WithTasks() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        // Create and complete a task
        bytes32 taskHash = keccak256("task1");
        reputation.createTask(agent1, taskHash);
        
        vm.prank(attester1);
        reputation.attestTask(taskHash);
        vm.prank(attester2);
        reputation.attestTask(taskHash);
        
        // Score should include task completion
        uint256 score = reputation.getReputation(agent1);
        assertEq(score, 3000);  // 100% task completion = 3000 points
    }
    
    function test_ReputationScore_TimeDecay() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 1 ether}(agent1);
        
        uint256 scoreNow = reputation.getReputation(agent1);
        
        // Warp 30 days (half-life)
        vm.warp(block.timestamp + 30 days);
        
        uint256 scoreLater = reputation.getReputation(agent1);
        
        // Score should be roughly half
        assertLt(scoreLater, scoreNow);
        assertGt(scoreLater, scoreNow / 3);  // But not too much less
    }
    
    function test_IsReputable() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 1 ether}(agent1);
        
        assertTrue(reputation.isReputable(agent1, 1000));
        assertFalse(reputation.isReputable(agent1, 10000));
    }
    
    function test_GetEndorsements() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        vm.prank(endorser2);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        address[] memory endorsers = reputation.getEndorsements(agent1);
        assertEq(endorsers.length, 2);
        assertEq(endorsers[0], endorser1);
        assertEq(endorsers[1], endorser2);
    }
    
    function test_GetEndorsements_ExcludesWithdrawn() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        vm.prank(endorser2);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        vm.prank(endorser1);
        reputation.withdrawEndorsement(agent1, 0);
        
        address[] memory endorsers = reputation.getEndorsements(agent1);
        assertEq(endorsers.length, 1);
        assertEq(endorsers[0], endorser2);
    }
    
    // ============ Fee Withdrawal Tests ============
    
    function test_WithdrawFees() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 1 ether}(agent1);
        
        uint256 feeRecipientBalanceBefore = feeRecipient.balance;
        
        reputation.withdrawFees();
        
        assertEq(feeRecipient.balance, feeRecipientBalanceBefore + 0.01 ether);
        assertEq(reputation.totalFeesCollected(), 0);
    }
    
    function test_RevertWhen_NoFeesToWithdraw() public {
        vm.expectRevert(AgentReputation.NoFeesToWithdraw.selector);
        reputation.withdrawFees();
    }
    
    // ============ Admin Tests ============
    
    function test_SetFeeRecipient() public {
        address newRecipient = address(0xBEEF);
        reputation.setFeeRecipient(newRecipient);
        assertEq(reputation.feeRecipient(), newRecipient);
    }
    
    function test_RevertWhen_SetZeroFeeRecipient() public {
        vm.expectRevert(AgentReputation.ZeroAddress.selector);
        reputation.setFeeRecipient(address(0));
    }
    
    function test_RevertWhen_NonOwnerSetsFeeRecipient() public {
        vm.prank(agent1);
        vm.expectRevert();
        reputation.setFeeRecipient(address(0xBEEF));
    }
    
    // ============ Fuzz Tests ============
    
    function testFuzz_Endorse(uint256 amount) public {
        vm.assume(amount >= 0.001 ether && amount <= 100 ether);
        
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.deal(endorser1, amount);
        
        vm.prank(endorser1);
        reputation.endorse{value: amount}(agent1);
        
        uint256 expectedStake = amount - (amount * 100 / 10000);
        (,uint256 stake,,) = reputation.endorsements(agent1, 0);
        assertEq(stake, expectedStake);
    }
    
    function testFuzz_MultipleEndorsements(uint8 numEndorsers) public {
        vm.assume(numEndorsers > 0 && numEndorsers <= 20);
        
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        for (uint8 i = 0; i < numEndorsers; i++) {
            address endorser = address(uint160(1000 + i));
            vm.deal(endorser, 1 ether);
            vm.prank(endorser);
            reputation.endorse{value: 0.01 ether}(agent1);
        }
        
        address[] memory endorsers = reputation.getEndorsements(agent1);
        assertEq(endorsers.length, numEndorsers);
    }
    
    // ============ Invariant Tests ============
    
    function test_Invariant_WithdrawnCannotExceedDeposited() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        vm.prank(endorser1);
        reputation.endorse{value: 0.1 ether}(agent1);
        
        // Withdraw once
        vm.prank(endorser1);
        reputation.withdrawEndorsement(agent1, 0);
        
        // Try to withdraw again
        vm.prank(endorser1);
        vm.expectRevert(AgentReputation.EndorsementAlreadyWithdrawn.selector);
        reputation.withdrawEndorsement(agent1, 0);
    }
    
    function test_Invariant_TaskCompletedOnlyOnce() public {
        vm.prank(agent1);
        reputation.registerAgent(address(0));
        
        bytes32 taskHash = keccak256("task1");
        reputation.createTask(agent1, taskHash);
        
        // Complete with 2 attestations
        vm.prank(attester1);
        reputation.attestTask(taskHash);
        vm.prank(attester2);
        reputation.attestTask(taskHash);
        
        // Try 3rd attestation
        vm.prank(attester3);
        vm.expectRevert(AgentReputation.TaskAlreadyCompleted.selector);
        reputation.attestTask(taskHash);
        
        // Check completedTasks is still 1
        (,,,, uint256 completedTasks,,) = reputation.agents(agent1);
        assertEq(completedTasks, 1);
    }
}
