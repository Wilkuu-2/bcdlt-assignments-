// SPDX-License-Identifier: MIT 
pragma solidity ^0.8.31;

/// 
/// Elimination 
///   A simple voting elimination game.
///   A host is used to coordinate the start of the game and take out the spoils, but otherwise the 
/// 
/// Copyright 2026 Jakub Stachurski and Luc Haaier
contract Elimination {
    address payable public host;        // Creator of the contract 
    uint256 public minimumCost;         // Minimum entry cost 
    uint256 public prizePool = 0;       // The sum of all entries (entry * (10000 - houseCut)) / 10000; 
    uint256 public houseCut;            // The cut that gets taken from every entry in 100ths of a % (so HC of 5% = 500)
    uint64 public currentRound;         // The current round of voting 
    bool public started = false;        // True if the game is started 
    
    /// The storage struct for the participants
    struct Participant { 
        address voteTarget;             // The address the user voted for 
        uint64  roundNonce;             // The last round the user voted in 
        uint256 receivedVotes;          // Temporary vote count per user
        uint256 enteredAmount;          // The amount at which the user is entered - cut (used for flee, for the most part)
        bool    eliminated;             // Whethever the user is eliminated
    }

    mapping (address => Participant) public participants;
    address[] public participantAddresses; 

    constructor(uint256  _minimumCost, uint256 _houseCut)  {
        host = payable(msg.sender); 
        minimumCost =  _minimumCost;
        houseCut = _houseCut; 
    }

    /// Checks whether the sender is an participant
    modifier ParticipantGuard(bool _isParticipant) {
        require((participants[msg.sender].enteredAmount > 0) == _isParticipant, _isParticipant ? "Not a participant" : "Already a participant");
        _;
    }
     modifier EliminationGuard(bool _isEliminated) {
        require(participants[msg.sender].eliminated == _isEliminated, _isEliminated ? "Not eliminated yet" : "Already eliminated, cannot participate for now");
        _;
    }
    /// Checks if the games is started or not 
    modifier InGame(bool _inGame) {
        require(started == _inGame, string.concat("This function can be only called if the game is ", (_inGame ? "started" : "not started")));
        _;
    }

    /// Forbids delegation 
    modifier DelegationGuard() {
        require(msg.sender == tx.origin, "Delegation is not allowed."); 
        _;
    }

    /// Checks if the sender is host
    modifier HostGuard(bool _isHost) {
        require((msg.sender == host) == _isHost, _isHost ? "Only the host can use this" : "Host cannot use this!");
        _;
    }

    /// Events 
    // A participant is added 
    event NewParticipant(address newcomer);
    // The game is started 
    event GameStarted(); 
    // The game is ended
    event GameEnded(address winner); 
    // The vote has ended and a person is eliminated 
    event VoteEnded(uint64 index, address elimination);
    // The participant voted  
    event Voted(address voter, address target); 
    // The participant fled before the game started. 
    event ParticipantFled(address flee); 

    /// Participates in the Elimination game
    function participate() public payable InGame(false) HostGuard(false) ParticipantGuard(false) DelegationGuard {
        require(msg.value >= minimumCost, "Not enough to participate"); 
        Participant storage participant = participants[msg.sender];
        participant.enteredAmount = (msg.value * (10000-houseCut)) /10000;
        participant.roundNonce = 0; 
        participant.eliminated = false; 
        prizePool +=  participant.enteredAmount; 
        participantAddresses.push(msg.sender); 
        emit NewParticipant(msg.sender); 
    } 

    /// Unparticipate in the Elimination game 
    /// The house edge is kept by the contract.
    function flee() public InGame(false) ParticipantGuard(true) DelegationGuard {
        Participant storage participant = participants[msg.sender];
        prizePool -= participant.enteredAmount; 
        participant.enteredAmount = 0; 
        participant.eliminated = true;
        // TODO: Remove from the participantAddress!
        emit ParticipantFled(msg.sender);
    } 

    /// Vote on a participant to be eliminated. 
    /// If you are the last person to vote, you pay the additional gas fee of counting votes and the eliminating the loser. 
    /// The eliminated person is chosen by simple majority vote. 
    function vote(address _target) public ParticipantGuard(true) InGame(true) EliminationGuard(false) {
        require(participants[_target].enteredAmount > 0, "Target not participating") ; 
        require(participants[msg.sender].roundNonce < currentRound, "You have already voted");
        require(_target != msg.sender, "You cannot vote on yourself");
        // Actual voting procedure
        Participant storage participant = participants[msg.sender];
        participant.roundNonce = currentRound; 
        participant.voteTarget = _target; 
        emit Voted(msg.sender, _target);

        // Additional procedure for continuing to the next vote
        (bool doElim, address[] memory voters, uint256 votersCount) = checkIfVoteDone();
        if (doElim) {
            countVotesAndEliminate();
            endGameIfOneLeft(voters, votersCount); 
        }
    }

    /// Checks if everyone voted and returns all the non-eliminated voters as of now. 
    function checkIfVoteDone() private view returns (bool, address[] memory, uint256) {
        // Checks if everyone that could vote, voted.  
        // TODO: X Blocks deadline to stop inactive voters from stalling the game
        bool doElim = true; 
        address[] memory voters = new address[](participantAddresses.length); 
        uint256 votersCount = 0; 

        for (uint256 i = 0; i < participantAddresses.length; i++) 
        {
            Participant storage p = participants[participantAddresses[i]];   
            if(p.eliminated == false){
                voters[votersCount] = participantAddresses[i];  
                votersCount ++; 
                if ( p.roundNonce < currentRound){
                    // Break out of someone has not voted yet. 
                    doElim = false;
                    break;
                }
            }
        }
        return (doElim, voters, votersCount);
    } 

    /// Count all votes 
    function countVotesAndEliminate() private returns (address) {
        address leaderAddress = participantAddresses[0];
        Participant storage leader = participants[participantAddresses[0]];
       
        // Reset all the received votes from last round.
        for (uint256 i = 0; i < participantAddresses.length; i++) 
        {
            Participant storage p = participants[participantAddresses[i]];  
            p.receivedVotes = 0;    
        }

        /// Count all the votes and keep up a leader which has recieved the most votes. 
        /// The leader method makes it so we do not need another loop.
        for (uint256 i = 0; i < participantAddresses.length; i++) 
        {
            Participant storage p = participants[participantAddresses[i]];  
            if (p.eliminated) {
                continue;
            }
            Participant storage t = participants[p.voteTarget]; 
            t.receivedVotes += 1;
            if (t.receivedVotes > leader.receivedVotes) {
                leader = t;
                leaderAddress = p.voteTarget;  
                if (leaderAddress == address(0x0)){
                    revert(); 
                }
            }     
        }
        // Eliminate the leader and emit an event for next vote. 
        leader.eliminated = true; 
        emit VoteEnded(currentRound, leaderAddress);
        currentRound += 1;
        return leaderAddress; 
    }

    function endGameIfOneLeft(address[] memory voters, uint256 votersCount) private {
            if (votersCount < 2) {
                for(uint256 i = 0; i < votersCount; i++) {
                    Participant storage p = participants[voters[i]];
                    if(p.eliminated == false){
                        payable(voters[i]).call{value: prizePool}("");
                        prizePool = 0; 
                        currentRound = 0; 
                        participantAddresses = new address[](0);
                         // Clear the participants mapping and array
                        for (uint256 j = 0; i < participantAddresses.length; j++) {
                            address participant = participantAddresses[j];
                            delete participants[participant];
                        }
                        emit GameEnded(voters[i]);
                    } 
                    
                }
            }
    }     
    // Host only functions -- 
    /// Withdraw earned money.
    function takeOut(uint256 _amount) public HostGuard(true) returns (bool, bytes memory) { 
        require(address(this).balance > (_amount + prizePool), "Not enough eth to withdraw"); 
        return host.call{value: _amount}(""); 
    } 

    // Start the game 
    function start() public HostGuard(true) InGame(false) {
        // TODO: Move to a vote-to-start system. 
        started = true; 
        emit GameStarted(); 
        currentRound = 1; 
    }
}