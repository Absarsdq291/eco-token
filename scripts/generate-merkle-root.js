const { MerkleTree } = require('merkletreejs');
const fs = require("fs");
const { updateEnv } = require("./config/utils/env");

const rawDataTeam = fs.readFileSync('docs/merkle-test/TeamData.json', 'utf-8');
const teamData = JSON.parse(rawDataTeam);

const rawDataInvestors = fs.readFileSync('docs/merkle-test/InvestorsData.json', 'utf8');
const investorData = JSON.parse(rawDataInvestors);

let teamFilePath = "docs/merkle-test/TeamMerkleProofs.json";
let investorFilePath = "docs/merkle-test/InvestorsMerkleProofs.json";
let envPath = ".env";

const generateMerkleRoot = () => {

    const teamLeaves = Object.values(teamData).map((entry) => 
        hashLeaf(
            entry.addr, 
            ethers.parseUnits(entry.amount, 18)
    ));
    const investorLeaves = Object.values(investorData).map((entry) => 
        hashLeaf(
            entry.addr, 
            ethers.parseUnits(entry.amount, 18)
    ));

    const teamTree = new MerkleTree(teamLeaves, hre.ethers.keccak256, { sortPairs: true });
    const investorTree = new MerkleTree(investorLeaves, hre.ethers.keccak256, { sortPairs: true });

    const teamRoot = teamTree.getHexRoot();
    const investorRoot = investorTree.getHexRoot();

    console.log("team root = ", teamRoot);
    console.log("investor root = ", investorRoot);

    let teamProofs = {};
    let investorProofs = {};

    teamLeaves.forEach((leaf, index) => {
        const proof = teamTree.getHexProof(leaf);
        console.log("Proof: ", proof);
        teamProofs[index] = proof;
    })

    investorLeaves.forEach((leaf, index) => {
        const proof = investorTree.getHexProof(leaf);
        console.log("Proof: ", proof);
        investorProofs[index] = proof;
    })

    let envContent = '';
    if (fs.existsSync(envPath)) {
        envContent = fs.readFileSync(envPath, 'utf8');
    }

    updateEnv("TEAM_ROOT_TEST", teamRoot);
    updateEnv("INVESTORS_ROOT_TEST", investorRoot);

    fs.writeFileSync(teamFilePath, JSON.stringify(teamProofs, null, 2));
    fs.writeFileSync(investorFilePath, JSON.stringify(investorProofs, null, 2));
}

const hashLeaf = (address, amount) => {
    return hre.ethers.keccak256(
        hre.ethers.AbiCoder.defaultAbiCoder().encode(["address", "uint256"], [address, amount])
    );
};

generateMerkleRoot();
