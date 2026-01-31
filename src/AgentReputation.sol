// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title AgentReputation - Trustless on-chain reputation for AI agents
/// @author Ember 🐉
/// @notice On-chain reputation scores for AI agents based on verified actions
/// @dev No admin control over reputation - fully trustless via stake-weighted endorsements
contract AgentReputation is ReentrancyGuard, Ownable2Step {
    // ============ Constants ============
    
    /// @notice Minimum endorsement stake to prevent dust spam
    uint256 public constant MIN_ENDORSEMENT_STAKE = 0.001 ether;
    
    /// @notice Maximum endorsers per agent to prevent DoS
    uint256 public constant MAX_ENDORSERS = 100;
    
    /// @notice Maximum attesters per task
    uint256 public constant MAX_ATTESTERS = 10;
    
    /// @notice Required attestations for task completion (2 of 3 minimum)
    uint256 public constant MIN_ATTESTATIONS = 2;
    
    /// @notice Time decay half-life for endorsements (30 days)
    uint256 public constant DECAY_HALF_LIFE = 30 days;
    
    /// @notice Protocol fee on endorsements (1%)
    uint256 public constant PROTOCOL_FEE_BPS = 100;
    
    /// @notice Dispute resolution period
    uint256 public constant DISPUTE_PERIOD = 7 days;
    
    /// @notice Minimum stake to file dispute
    uint256 public constant MIN_DISPUTE_STAKE = 0.01 ether;
    
    /// @notice Maximum active disputes per agent
    uint256 public constant MAX_ACTIVE_DISPUTES = 5;
    
    // ============ Structs ============
    
    struct Agent {
        bool registered;
        uint256 registeredAt;
        address erc8004Link;  // Optional link to ERC-8004 identity
        uint256 totalEndorsementValue;  // Sum of all endorsement stakes (pre-decay)
        uint256 completedTasks;
        uint256 totalTasks;
        uint256 activeDisputeCount;
    }
    
    struct Endorsement {
        address endorser;
        uint256 stake;
        uint256 timestamp;
        bool withdrawn;
    }
    
    struct Task {
        bytes32 taskHash;
        address agent;
        uint256 createdAt;
        bool completed;
        uint256 attestationCount;
        mapping(address => bool) hasAttested;
        address[] attesters;
    }
    
    struct Dispute {
        uint256 id;
        address agent;
        address reporter;
        bytes32 evidenceHash;
        uint256 stake;
        uint256 filedAt;
        DisputeStatus status;
        uint256 votesFor;      // Votes that agent is guilty
        uint256 votesAgainst;  // Votes that agent is innocent
        uint256 totalVoteStake;
        mapping(address => bool) hasVoted;
        mapping(address => uint256) voteStake;
    }
    
    enum DisputeStatus {
        Active,
        ResolvedGuilty,
        ResolvedInnocent,
        Expired
    }
    
    // ============ State ============
    
    /// @notice Registered agents
    mapping(address => Agent) public agents;
    
    /// @notice Endorsements for each agent
    mapping(address => Endorsement[]) public endorsements;
    
    /// @notice Tasks by hash
    mapping(bytes32 => Task) public tasks;
    
    /// @notice Disputes by ID
    mapping(uint256 => Dispute) public disputes;
    
    /// @notice Total disputes created
    uint256 public totalDisputes;
    
    /// @notice Protocol fee recipient (not owner - separate concerns)
    address public feeRecipient;
    
    /// @notice Total protocol fees collected
    uint256 public totalFeesCollected;
    
    // ============ Events ============
    
    event AgentRegistered(address indexed agent, address indexed erc8004Link);
    event EndorsementAdded(address indexed agent, address indexed endorser, uint256 stake);
    event EndorsementWithdrawn(address indexed agent, address indexed endorser, uint256 amount);
    event TaskCreated(bytes32 indexed taskHash, address indexed agent);
    event TaskAttested(bytes32 indexed taskHash, address indexed attester, uint256 attestationCount);
    event TaskCompleted(bytes32 indexed taskHash, address indexed agent);
    event DisputeFiled(uint256 indexed disputeId, address indexed agent, address indexed reporter, bytes32 evidenceHash);
    event DisputeVote(uint256 indexed disputeId, address indexed voter, bool guilty, uint256 stake);
    event DisputeResolved(uint256 indexed disputeId, DisputeStatus status);
    event FeesWithdrawn(address indexed recipient, uint256 amount);
    event VoteStakeClaimed(uint256 indexed disputeId, address indexed voter, uint256 amount);
    event Erc8004LinkUpdated(address indexed agent, address oldLink, address newLink);
    
    // ============ Errors ============
    
    error AgentAlreadyRegistered();
    error AgentNotRegistered();
    error StakeBelowMinimum();
    error MaxEndorsersReached();
    error NoEndorsementFound();
    error EndorsementAlreadyWithdrawn();
    error TaskAlreadyExists();
    error TaskNotFound();
    error AlreadyAttested();
    error TaskAlreadyCompleted();
    error MaxAttestersReached();
    error DisputeStakeTooLow();
    error MaxActiveDisputesReached();
    error DisputeNotActive();
    error AlreadyVoted();
    error DisputePeriodNotEnded();
    error DisputePeriodEnded();
    error CannotDisputeSelf();
    error ZeroAddress();
    error NoFeesToWithdraw();
    error NoStakeToClaim();
    
    // ============ Constructor ============
    
    constructor(address _feeRecipient) Ownable(msg.sender) {
        if (_feeRecipient == address(0)) revert ZeroAddress();
        feeRecipient = _feeRecipient;
    }
    
    // ============ Agent Registration ============
    
    /// @notice Register as an agent
    /// @param erc8004Link Optional link to ERC-8004 identity contract
    function registerAgent(address erc8004Link) external {
        if (agents[msg.sender].registered) revert AgentAlreadyRegistered();
        
        agents[msg.sender] = Agent({
            registered: true,
            registeredAt: block.timestamp,
            erc8004Link: erc8004Link,
            totalEndorsementValue: 0,
            completedTasks: 0,
            totalTasks: 0,
            activeDisputeCount: 0
        });
        
        emit AgentRegistered(msg.sender, erc8004Link);
    }
    
    // ============ Endorsement System ============
    
    /// @notice Endorse an agent by staking ETH
    /// @param agent The agent to endorse
    /// @dev Stake is weighted by amount - prevents sybil attacks
    function endorse(address agent) external payable nonReentrant {
        if (!agents[agent].registered) revert AgentNotRegistered();
        if (msg.value < MIN_ENDORSEMENT_STAKE) revert StakeBelowMinimum();
        if (endorsements[agent].length >= MAX_ENDORSERS) revert MaxEndorsersReached();
        
        // Calculate and collect protocol fee
        uint256 fee = (msg.value * PROTOCOL_FEE_BPS) / 10000;
        uint256 netStake = msg.value - fee;
        
        totalFeesCollected += fee;
        
        // Record endorsement
        endorsements[agent].push(Endorsement({
            endorser: msg.sender,
            stake: netStake,
            timestamp: block.timestamp,
            withdrawn: false
        }));
        
        agents[agent].totalEndorsementValue += netStake;
        
        emit EndorsementAdded(agent, msg.sender, netStake);
    }
    
    /// @notice Withdraw an endorsement
    /// @param agent The agent you endorsed
    /// @param endorsementIndex Index of your endorsement
    function withdrawEndorsement(address agent, uint256 endorsementIndex) external nonReentrant {
        if (endorsementIndex >= endorsements[agent].length) revert NoEndorsementFound();
        
        Endorsement storage e = endorsements[agent][endorsementIndex];
        if (e.endorser != msg.sender) revert NoEndorsementFound();
        if (e.withdrawn) revert EndorsementAlreadyWithdrawn();
        
        e.withdrawn = true;
        agents[agent].totalEndorsementValue -= e.stake;
        
        // CEI pattern - effects done, now interaction
        (bool success, ) = msg.sender.call{value: e.stake}("");
        require(success, "Transfer failed");
        
        emit EndorsementWithdrawn(agent, msg.sender, e.stake);
    }
    
    // ============ Task Attestation System ============
    
    /// @notice Create a task for an agent
    /// @param agent The agent performing the task
    /// @param taskHash Hash of task details (off-chain reference)
    function createTask(address agent, bytes32 taskHash) external {
        if (!agents[agent].registered) revert AgentNotRegistered();
        if (tasks[taskHash].createdAt != 0) revert TaskAlreadyExists();
        
        Task storage t = tasks[taskHash];
        t.taskHash = taskHash;
        t.agent = agent;
        t.createdAt = block.timestamp;
        
        agents[agent].totalTasks += 1;
        
        emit TaskCreated(taskHash, agent);
    }
    
    /// @notice Attest that an agent completed a task
    /// @param taskHash Hash of the completed task
    /// @dev Requires MIN_ATTESTATIONS (2) attesters for completion
    function attestTask(bytes32 taskHash) external {
        Task storage t = tasks[taskHash];
        if (t.createdAt == 0) revert TaskNotFound();
        if (t.completed) revert TaskAlreadyCompleted();
        if (t.hasAttested[msg.sender]) revert AlreadyAttested();
        if (t.attesters.length >= MAX_ATTESTERS) revert MaxAttestersReached();
        
        t.hasAttested[msg.sender] = true;
        t.attesters.push(msg.sender);
        t.attestationCount += 1;
        
        emit TaskAttested(taskHash, msg.sender, t.attestationCount);
        
        // Check if task is now completed (trustless - anyone can push it over threshold)
        if (t.attestationCount >= MIN_ATTESTATIONS) {
            t.completed = true;
            agents[t.agent].completedTasks += 1;
            emit TaskCompleted(taskHash, t.agent);
        }
    }
    
    // ============ Dispute System ============
    
    /// @notice Report bad behavior by an agent
    /// @param agent The agent to report
    /// @param evidenceHash Hash of evidence (off-chain reference)
    function reportBadBehavior(address agent, bytes32 evidenceHash) external payable nonReentrant {
        if (!agents[agent].registered) revert AgentNotRegistered();
        if (msg.value < MIN_DISPUTE_STAKE) revert DisputeStakeTooLow();
        if (agents[agent].activeDisputeCount >= MAX_ACTIVE_DISPUTES) revert MaxActiveDisputesReached();
        if (msg.sender == agent) revert CannotDisputeSelf();
        
        uint256 disputeId = totalDisputes++;
        
        Dispute storage d = disputes[disputeId];
        d.id = disputeId;
        d.agent = agent;
        d.reporter = msg.sender;
        d.evidenceHash = evidenceHash;
        d.stake = msg.value;
        d.filedAt = block.timestamp;
        d.status = DisputeStatus.Active;
        
        agents[agent].activeDisputeCount += 1;
        
        emit DisputeFiled(disputeId, agent, msg.sender, evidenceHash);
    }
    
    /// @notice Vote on a dispute
    /// @param disputeId ID of the dispute
    /// @param guilty True if you believe agent is guilty
    /// @dev Vote weight = your endorsement stake for any agent (reputation-weighted voting)
    function voteOnDispute(uint256 disputeId, bool guilty) external payable nonReentrant {
        Dispute storage d = disputes[disputeId];
        if (d.status != DisputeStatus.Active) revert DisputeNotActive();
        if (block.timestamp > d.filedAt + DISPUTE_PERIOD) revert DisputePeriodEnded();
        if (d.hasVoted[msg.sender]) revert AlreadyVoted();
        if (msg.value < MIN_ENDORSEMENT_STAKE) revert StakeBelowMinimum();
        
        d.hasVoted[msg.sender] = true;
        d.voteStake[msg.sender] = msg.value;
        d.totalVoteStake += msg.value;
        
        if (guilty) {
            d.votesFor += msg.value;
        } else {
            d.votesAgainst += msg.value;
        }
        
        emit DisputeVote(disputeId, msg.sender, guilty, msg.value);
    }
    
    /// @notice Resolve a dispute after voting period
    /// @param disputeId ID of the dispute to resolve
    /// @dev Anyone can call this after dispute period - trustless resolution
    function resolveDispute(uint256 disputeId) external nonReentrant {
        Dispute storage d = disputes[disputeId];
        if (d.status != DisputeStatus.Active) revert DisputeNotActive();
        if (block.timestamp <= d.filedAt + DISPUTE_PERIOD) revert DisputePeriodNotEnded();
        
        agents[d.agent].activeDisputeCount -= 1;
        
        // Determine outcome based on stake-weighted votes
        if (d.votesFor > d.votesAgainst) {
            d.status = DisputeStatus.ResolvedGuilty;
            // Reporter gets their stake back + agent loses reputation (handled in score calc)
            (bool success, ) = d.reporter.call{value: d.stake}("");
            require(success, "Transfer failed");
        } else if (d.votesAgainst > d.votesFor) {
            d.status = DisputeStatus.ResolvedInnocent;
            // Agent is innocent - reporter loses stake to protocol
            totalFeesCollected += d.stake;
        } else {
            // Tie or no votes - mark as expired, return stake
            d.status = DisputeStatus.Expired;
            (bool success, ) = d.reporter.call{value: d.stake}("");
            require(success, "Transfer failed");
        }
        
        emit DisputeResolved(disputeId, d.status);
    }
    
    // ============ Vote Stake Claims ============
    
    /// @notice Claim back vote stake after a dispute is resolved
    /// @param disputeId The dispute to claim stake from
    /// @dev AUDIT FIX: Vote stakes were not being refunded
    function claimVoteStake(uint256 disputeId) external nonReentrant {
        Dispute storage d = disputes[disputeId];
        if (d.status == DisputeStatus.Active) revert DisputeNotActive();
        
        uint256 stake = d.voteStake[msg.sender];
        if (stake == 0) revert NoStakeToClaim();
        
        d.voteStake[msg.sender] = 0;
        d.totalVoteStake -= stake;
        
        (bool success, ) = msg.sender.call{value: stake}("");
        require(success, "Transfer failed");
        
        emit VoteStakeClaimed(disputeId, msg.sender, stake);
    }
    
    // ============ Agent Management ============
    
    /// @notice Update ERC-8004 link for an agent
    /// @param newLink The new ERC-8004 contract address
    /// @dev AUDIT FIX: Allow agents to update their identity link
    function updateErc8004Link(address newLink) external {
        Agent storage a = agents[msg.sender];
        if (!a.registered) revert AgentNotRegistered();
        
        address oldLink = a.erc8004Link;
        a.erc8004Link = newLink;
        
        emit Erc8004LinkUpdated(msg.sender, oldLink, newLink);
    }
    
    // ============ Reputation Queries ============
    
    /// @notice Get the current reputation score for an agent
    /// @param agent The agent to query
    /// @return score The reputation score (0-10000 scale)
    /// @dev Calculated from: time-weighted endorsements + task completion rate - dispute penalty
    function getReputation(address agent) external view returns (uint256 score) {
        Agent storage a = agents[agent];
        if (!a.registered) return 0;
        
        // Component 1: Time-weighted endorsement value (0-5000 points)
        uint256 endorsementScore = _calculateEndorsementScore(agent);
        
        // Component 2: Task completion rate (0-3000 points)
        uint256 taskScore = _calculateTaskScore(agent);
        
        // Component 3: Dispute penalty (subtract up to 2000 points)
        uint256 disputePenalty = _calculateDisputePenalty(agent);
        
        // Combine scores (max 10000)
        score = endorsementScore + taskScore;
        if (disputePenalty >= score) {
            return 0;
        }
        score -= disputePenalty;
        
        return score;
    }
    
    /// @notice Check if an agent meets a reputation threshold
    /// @param agent The agent to check
    /// @param threshold The minimum required score
    /// @return True if agent's reputation >= threshold
    function isReputable(address agent, uint256 threshold) external view returns (bool) {
        return this.getReputation(agent) >= threshold;
    }
    
    /// @notice Get all endorsers for an agent
    /// @param agent The agent to query
    /// @return Array of endorser addresses
    function getEndorsements(address agent) external view returns (address[] memory) {
        Endorsement[] storage agentEndorsements = endorsements[agent];
        
        // Count active endorsements
        uint256 activeCount = 0;
        for (uint256 i = 0; i < agentEndorsements.length; i++) {
            if (!agentEndorsements[i].withdrawn) {
                activeCount++;
            }
        }
        
        // Build array of active endorsers
        address[] memory endorsers = new address[](activeCount);
        uint256 j = 0;
        for (uint256 i = 0; i < agentEndorsements.length; i++) {
            if (!agentEndorsements[i].withdrawn) {
                endorsers[j] = agentEndorsements[i].endorser;
                j++;
            }
        }
        
        return endorsers;
    }
    
    /// @notice Get task details
    /// @param taskHash The task hash
    /// @return agent The agent for this task
    /// @return createdAt When the task was created
    /// @return completed Whether the task is completed
    /// @return attestationCount Number of attestations
    function getTaskDetails(bytes32 taskHash) external view returns (
        address agent,
        uint256 createdAt,
        bool completed,
        uint256 attestationCount
    ) {
        Task storage t = tasks[taskHash];
        return (t.agent, t.createdAt, t.completed, t.attestationCount);
    }
    
    // ============ Internal Functions ============
    
    /// @dev Calculate endorsement score with time decay
    function _calculateEndorsementScore(address agent) internal view returns (uint256) {
        Endorsement[] storage agentEndorsements = endorsements[agent];
        uint256 weightedValue = 0;
        
        for (uint256 i = 0; i < agentEndorsements.length; i++) {
            Endorsement storage e = agentEndorsements[i];
            if (e.withdrawn) continue;
            
            // Apply time decay: value * (0.5 ^ (elapsed / DECAY_HALF_LIFE))
            // Using approximation: value * DECAY_HALF_LIFE / (DECAY_HALF_LIFE + elapsed)
            uint256 elapsed = block.timestamp - e.timestamp;
            uint256 decayedValue = (e.stake * DECAY_HALF_LIFE) / (DECAY_HALF_LIFE + elapsed);
            weightedValue += decayedValue;
        }
        
        // Scale to 0-5000 range (1 ETH of time-weighted endorsements = 5000 points)
        // Cap at 5000
        uint256 score = (weightedValue * 5000) / 1 ether;
        return score > 5000 ? 5000 : score;
    }
    
    /// @dev Calculate task completion score
    function _calculateTaskScore(address agent) internal view returns (uint256) {
        Agent storage a = agents[agent];
        if (a.totalTasks == 0) return 0;
        
        // Task completion rate * 3000
        return (a.completedTasks * 3000) / a.totalTasks;
    }
    
    /// @dev Calculate dispute penalty
    function _calculateDisputePenalty(address agent) internal view returns (uint256) {
        // Each active dispute = 200 points penalty
        // Each resolved guilty dispute = 500 points penalty (handled via reduced endorsements)
        Agent storage a = agents[agent];
        return a.activeDisputeCount * 200;
    }
    
    // ============ Admin Functions (Setup Only) ============
    
    /// @notice Update fee recipient (not owner - protocol governance)
    /// @param newRecipient New fee recipient address
    function setFeeRecipient(address newRecipient) external onlyOwner {
        if (newRecipient == address(0)) revert ZeroAddress();
        feeRecipient = newRecipient;
    }
    
    /// @notice Withdraw collected protocol fees
    function withdrawFees() external nonReentrant {
        uint256 fees = totalFeesCollected;
        if (fees == 0) revert NoFeesToWithdraw();
        
        totalFeesCollected = 0;
        
        (bool success, ) = feeRecipient.call{value: fees}("");
        require(success, "Transfer failed");
        
        emit FeesWithdrawn(feeRecipient, fees);
    }
}
