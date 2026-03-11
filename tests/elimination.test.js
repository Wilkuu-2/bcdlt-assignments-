const { expect } = require("chai");
const { ethers } = require("hardhat");

const entry = 10000; 
const cut   = 500; 

function parseParticipant(part) {
  return {
    voteTarget: part[0], 
    roundNonce: part[1], 
    receivedVotes: part[2], 
    enteredAmount: part[3], 
    eliminated: part[4]
  } 
}

describe("Elimination", function() {
  let Elimination;
  let elimination;
  let owner;
  let participant1;
  let participant2;
  let participant3;
  let participant4;

  beforeEach(async function () {
    [owner, participant1, participant2, participant3, participant4] = await ethers.getSigners();
    Elimination = await ethers.getContractFactory("Elimination");
    elimination = await Elimination.deploy(entry, cut); 
    await elimination.deployed();
  });

 

  it("Should allow a person to enter and withdraw", async function() {
    await elimination.connect(participant1).participate({value: entry});
    var p1Part = parseParticipant(await elimination.participants(participant1.address)); 
    expect(p1Part.enteredAmount).to.equal((10000-cut)/10000 * entry); 
    expect(p1Part.eliminated).to.equal(false); 
    await elimination.connect(participant1).flee(); 
    p1Part = parseParticipant(await elimination.participants(participant1.address)); 
    expect(p1Part.eliminated).to.equal(true); 
    expect(p1Part.enteredAmount).to.equal(0); 
  })

  it("Should not allow a person to participate twice", async function(){
    await elimination.connect(participant1).participate({value: entry});
    await expect(elimination.connect(participant1).participate({value: entry})).to.be.revertedWith("Already a participant");
  })


  it("Should not allow a person to participate when the game is started", async function(){
    await elimination.connect(participant1).participate({value: entry});
    await elimination.connect(participant2).participate({value: entry});
    await elimination.connect(participant3).participate({value: entry});

    await elimination.start(); 

    await expect(elimination.connect(participant4).participate({ value: entry }))
      .to.be.revertedWith("This function can be only called if the game is not started");
  })
  it("Should not allow a person to withdraw when the game is started", async function(){
    await elimination.connect(participant1).participate({value: entry});
    await elimination.connect(participant2).participate({value: entry});
    await elimination.connect(participant3).participate({value: entry});

    await elimination.start(); 

    await expect(elimination.connect(participant1).flee())
      .to.be.revertedWith("This function can be only called if the game is not started");
  })

  

})