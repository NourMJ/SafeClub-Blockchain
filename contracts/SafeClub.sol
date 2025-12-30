// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

// Import security libraries from OpenZeppelin
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

/**
 * @title SafeClub
 * @dev Secure treasury management for a student club with voting system
 */
contract SafeClub is Ownable, ReentrancyGuard {
     constructor() Ownable(msg.sender) {
    }
    // ===================== DATA STRUCTURES =====================
    
    /// @dev Represents a member of the club
    struct Member {
        address wallet;
        bool isActive;
        uint256 joinDate;
    }
    
    /// @dev Represents a spending proposal
    struct Proposal {
        uint256 id;
        string description;
        address recipient;
        uint256 amount;
        uint256 deadline;
        uint256 votesFor;
        uint256 votesAgainst;
        bool executed;
        address proposer;
    }
    
    // ===================== STATE VARIABLES =====================
    
    /// @dev Treasury balance (in ETH/Wei)
    uint256 public treasuryBalance;
    
    /// @dev List of members
    Member[] public members;
    
    /// @dev Map wallet address to member index
    mapping(address => uint256) public memberIndex;
    
    /// @dev Map wallet to "is member" boolean (for quick lookup)
    mapping(address => bool) public isMember;
    
    /// @dev All proposals
    Proposal[] public proposals;
    
    /// @dev Track who voted on which proposal (proposalId => voterAddress => hasVoted)
    mapping(uint256 => mapping(address => bool)) public hasVoted;
    
    /// @dev Minimum proposal amount (in Wei) - 0.1 ETH = 0.1 * 10^18 Wei
    uint256 public constant MIN_PROPOSAL_AMOUNT = 0.1 ether;
    
    /// @dev Voting period in seconds (7 days)
    uint256 public constant VOTING_PERIOD = 7 days ;
    
    // ===================== EVENTS =====================
    
    /// @dev Emitted when a member is added
    event MemberAdded(address indexed member, uint256 timestamp);
    
    /// @dev Emitted when a member is removed
    event MemberRemoved(address indexed member, uint256 timestamp);
    
    /// @dev Emitted when funds are received
    event FundsReceived(address indexed sender, uint256 amount, uint256 newBalance);
    
    /// @dev Emitted when a proposal is created
    event ProposalCreated(
        uint256 indexed proposalId,
        address indexed proposer,
        uint256 amount,
        address indexed recipient,
        string description,
        uint256 deadline
    );
    
    /// @dev Emitted when someone votes
    event Voted(
        uint256 indexed proposalId,
        address indexed voter,
        bool support,
        uint256 timestamp
    );
    
    /// @dev Emitted when a proposal is executed
    event ProposalExecuted(
        uint256 indexed proposalId,
        uint256 amount,
        address indexed recipient,
        uint256 timestamp
    );
    
    // ===================== MODIFIERS =====================
    
    /// @dev Only members can call this function
    modifier onlyMember() {
        require(isMember[msg.sender], "Only club members can call this");
        _;
    }
    
    /// @dev Only owner (club treasurer) can call this
    modifier onlyTreasurer() {
        require(msg.sender == owner(), "Only treasurer can call this");
        _;
    }
    
    // ===================== MEMBER MANAGEMENT =====================
    
    /**
     * @dev Add a new member (owner only)
     * @param _newMember Address of the new member
     */
    function addMember(address _newMember) external onlyTreasurer {
        require(_newMember != address(0), "Invalid address");
        require(!isMember[_newMember], "Already a member");
        
        isMember[_newMember] = true;
        memberIndex[_newMember] = members.length;
        
        members.push(Member({
            wallet: _newMember,
            isActive: true,
            joinDate: block.timestamp
        }));
        
        emit MemberAdded(_newMember, block.timestamp);
    }
    
    /**
     * @dev Remove a member (owner only)
     * @param _member Address of the member to remove
     */
    function removeMember(address _member) external onlyTreasurer {
        require(isMember[_member], "Not a member");
        
        isMember[_member] = false;
        uint256 idx = memberIndex[_member];
        
        if (idx < members.length) {
            members[idx].isActive = false;
        }
        
        emit MemberRemoved(_member, block.timestamp);
    }
    
    /**
     * @dev Get list of all active members
     * @return List of member addresses
     */
    function getMembers() external view returns (address[] memory) {
        address[] memory activeMembers = new address[](members.length);
        uint256 count = 0;
        
        for (uint256 i = 0; i < members.length; i++) {
            if (members[i].isActive) {
                activeMembers[count] = members[i].wallet;
                count++;
            }
        }
        
        // Resize array to actual count
        address[] memory result = new address[](count);
        for (uint256 i = 0; i < count; i++) {
            result[i] = activeMembers[i];
        }
        return result;
    }
    
    /**
     * @dev Get number of active members
     * @return Number of active members
     */
    function getMemberCount() external view returns (uint256) {
        uint256 count = 0;
        for (uint256 i = 0; i < members.length; i++) {
            if (members[i].isActive) count++;
        }
        return count;
    }
    
    // ===================== TREASURY MANAGEMENT =====================
    
    /**
     * @dev Receive ETH directly to treasury
     * This function is called when someone sends ETH to the contract
     */
    receive() external payable {
        treasuryBalance += msg.value;
        emit FundsReceived(msg.sender, msg.value, treasuryBalance);
    }
    
    /**
     * @dev Withdraw funds (only for contract owner to test)
     * In production, use proposals for all withdrawals
     */
    function emergencyWithdraw() external onlyTreasurer nonReentrant {
        uint256 amount = treasuryBalance;
        treasuryBalance = 0;
        
        (bool success, ) = msg.sender.call{value: amount}("");
        require(success, "Withdrawal failed");
    }
    
    // ===================== PROPOSAL MANAGEMENT =====================
    
    /**
     * @dev Create a new spending proposal (only members)
     * @param _description Description of the spending
     * @param _recipient Address to receive the funds
     * @param _amount Amount in ETH (will be converted to Wei)
     */
    function createProposal(
        string memory _description,
        address _recipient,
        uint256 _amount
    ) external onlyMember {
        require(_recipient != address(0), "Invalid recipient");
        require(_amount >= MIN_PROPOSAL_AMOUNT, "Amount too small");
        require(_amount <= treasuryBalance, "Insufficient treasury balance");
        require(bytes(_description).length > 0, "Description required");
        
        uint256 deadline = block.timestamp + VOTING_PERIOD;
        uint256 proposalId = proposals.length;
        
        proposals.push(Proposal({
            id: proposalId,
            description: _description,
            recipient: _recipient,
            amount: _amount,
            deadline: deadline,
            votesFor: 0,
            votesAgainst: 0,
            executed: false,
            proposer: msg.sender
        }));
        
        emit ProposalCreated(
            proposalId,
            msg.sender,
            _amount,
            _recipient,
            _description,
            deadline
        );
    }
    
    /**
     * @dev Get number of proposals
     * @return Total proposals count
     */
    function getProposalCount() external view returns (uint256) {
        return proposals.length;
    }
    
    /**
     * @dev Get proposal details
     * @param _proposalId ID of the proposal
     * @return The proposal struct
     */
    function getProposal(uint256 _proposalId)
        external
        view
        returns (Proposal memory)
    {
        require(_proposalId < proposals.length, "Invalid proposal ID");
        return proposals[_proposalId];
    }
    
    // ===================== VOTING =====================
    
    /**
     * @dev Vote on a proposal (only members)
     * @param _proposalId ID of the proposal
     * @param _support True to vote FOR, false to vote AGAINST
     */
    function vote(uint256 _proposalId, bool _support) external onlyMember {
        require(_proposalId < proposals.length, "Invalid proposal ID");
        require(!hasVoted[_proposalId][msg.sender], "Already voted");
        require(block.timestamp < proposals[_proposalId].deadline, "Voting closed");
        require(!proposals[_proposalId].executed, "Already executed");
        
        hasVoted[_proposalId][msg.sender] = true;
        
        if (_support) {
            proposals[_proposalId].votesFor++;
        } else {
            proposals[_proposalId].votesAgainst++;
        }
        
        emit Voted(_proposalId, msg.sender, _support, block.timestamp);
    }
    
    /**
     * @dev Get vote count for a proposal
     * @param _proposalId ID of the proposal
     * @return votesFor Number of votes FOR
     * @return votesAgainst Number of votes AGAINST
     */
    function getVoteCount(uint256 _proposalId)
        external
        view
        returns (uint256 votesFor, uint256 votesAgainst)
    {
        require(_proposalId < proposals.length, "Invalid proposal ID");
        return (
            proposals[_proposalId].votesFor,
            proposals[_proposalId].votesAgainst
        );
    }
    
    // ===================== EXECUTION =====================
    
    /**
     * @dev Execute a proposal if voting is complete and approved
     * Rule: votesFor > votesAgainst (simple majority)
     * @param _proposalId ID of the proposal
     */
    function executeProposal(uint256 _proposalId)
        external
        nonReentrant
    {
        require(_proposalId < proposals.length, "Invalid proposal ID");
        
        Proposal storage proposal = proposals[_proposalId];
        
        // Check execution requirements
        require(!proposal.executed, "Already executed");
        require(block.timestamp >= proposal.deadline, "Voting period not ended");
        require(proposal.votesFor > proposal.votesAgainst, "Proposal not approved");
        require(proposal.amount <= treasuryBalance, "Insufficient balance");
        
        // Mark as executed BEFORE sending money (prevent reentrancy)
        proposal.executed = true;
        treasuryBalance -= proposal.amount;
        
        // Send funds with proper error handling
        (bool success, ) = proposal.recipient.call{value: proposal.amount}("");
        require(success, "Transfer failed");
        
        emit ProposalExecuted(_proposalId, proposal.amount, proposal.recipient, block.timestamp);
    }
    
    // ===================== HELPER FUNCTIONS =====================
    
    /**
     * @dev Check if a proposal passed (votesFor > votesAgainst)
     * @param _proposalId ID of the proposal
     * @return True if passed
     */
    function isProposalPassed(uint256 _proposalId)
        external
        view
        returns (bool)
    {
        require(_proposalId < proposals.length, "Invalid proposal ID");
        return proposals[_proposalId].votesFor > proposals[_proposalId].votesAgainst;
    }
    
    /**
     * @dev Check if voting period is still open
     * @param _proposalId ID of the proposal
     * @return True if voting is still open
     */
    function isVotingOpen(uint256 _proposalId)
        external
        view
        returns (bool)
    {
        require(_proposalId < proposals.length, "Invalid proposal ID");
        return block.timestamp < proposals[_proposalId].deadline;
    }
}
