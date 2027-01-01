// SPDX-License-Identifier: MIT

pragma solidity 0.8.30;

import { Test } from "forge-std/Test.sol";

import { Pausable } from "@openzeppelin/contracts/utils/Pausable.sol";

import { IVesting } from "../contracts/interfaces/IVesting.sol";
import { Vesting } from "../contracts/modules/Vesting.sol";
import { Eco } from "../contracts/Eco.sol";

contract VestingTest is Test {
    /* ========================== STATE VARIABLES ========================== */

    uint256 public constant ONE_MONTH_TIME = 2_592_000;

    uint public constant PPM = 1000000;

    uint public constant INVESTORS_UNLOCKED_TGE = 100000;

    Vesting public vesting;
    Eco public eco;

    address owner = address(0xBEEF);
    address liquidityPoolWallet = address(0x1111);
    address marketingWallet = address(0x3333);
    address devWallet = address(0x4444);
    address communityWallet = address(0x5555);
    address preVestingWallet = address(0x6666);

    string projectRootPath = vm.projectRoot();

    string teamDataPath = string.concat(projectRootPath, "/docs/merkle-test/TeamData.json");
    string teamData = vm.readFile(teamDataPath);

    string investorsDataPath = string.concat(projectRootPath, "/docs/merkle-test/InvestorsData.json"); 
    string investorsData = vm.readFile(investorsDataPath);

    string teamProofPath = string.concat(projectRootPath, "/docs/merkle-test/TeamMerkleProofs.json");
    string teamProofsObject = vm.readFile(teamProofPath);

    string investorsProofPath = string.concat(projectRootPath, "/docs/merkle-test/InvestorsMerkleProofs.json"); 
    string investorsProofsObject = vm.readFile(investorsProofPath);

    address[] teamAddrs;
    address[] investorsAddrs;

    uint256[] teamAmounts;
    uint256[] investorsAmounts;

    bytes32[][] teamProofs;
    bytes32[][] investorsProofs;

    uint256 marketingAmount = 120_000_000_000 * 10 ** 18;

    bytes32 teamRoot = vm.envBytes32("TEAM_ROOT_TEST");
    bytes32 investorsRoot = vm.envBytes32("INVESTORS_ROOT_TEST");

    /* ========================== SETUP ========================== */

    function setUp() external {
        (teamAddrs, teamAmounts, teamProofs) = getData(teamData, teamProofsObject);
        (investorsAddrs, investorsAmounts, investorsProofs) = getData(investorsData, investorsProofsObject);

        eco = new Eco(
            owner,
            liquidityPoolWallet,
            marketingWallet,
            devWallet,
            communityWallet,
            preVestingWallet
        );

        vm.prank(owner);
        vesting = new Vesting(address(eco), block.timestamp, teamRoot, investorsRoot, marketingWallet);

        vm.prank(preVestingWallet);
        eco.transfer(address(vesting), 420_000_000_000 * 10 ** 18);
    }

    /* ========================== TESTS ========================== */
    function testClaimTeamMembers() public {
        vm.warp(block.timestamp + ((7 * ONE_MONTH_TIME) + (ONE_MONTH_TIME - 1)));

        for (uint256 i = 0; i < teamAddrs.length; i++) {
            vm.prank(teamAddrs[i]);
            vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, teamAmounts[i], teamProofs[i]);

            assertEq((teamAmounts[i] * 4) / 6, eco.balanceOf(teamAddrs[i]));
        }
    }

    function testClaimInvestors() public {
        vm.warp(block.timestamp + ((ONE_MONTH_TIME)));

        for (uint256 i = 0; i < investorsAddrs.length; i++) {
            vm.prank(investorsAddrs[i]);
            vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, investorsAmounts[i], investorsProofs[i]);

            uint256 tgeAmount = investorsAmounts[i] * (INVESTORS_UNLOCKED_TGE) / PPM;
            uint256 claimedAmountExpected = tgeAmount;
            claimedAmountExpected += (investorsAmounts[i] - tgeAmount) * 1 / 3;

            assertEq(claimedAmountExpected, eco.balanceOf(investorsAddrs[i]));
        }
    }

    function testClaimMarketing() public {
        uint256 marketingEcoBefore = eco.balanceOf(marketingWallet);

        vm.warp(block.timestamp + ((ONE_MONTH_TIME)));

        vm.prank(marketingWallet);
        vesting.claimMarketingAllocation();

        uint256 marketingEcoAfter = eco.balanceOf(marketingWallet);

        assertEq((marketingAmount * 1) / 6, marketingEcoAfter - marketingEcoBefore);
    }

    function testTeamClaimExactlyAtCliffEnd() public {
        vm.warp(vesting.TGE_TIME() + 3 * ONE_MONTH_TIME);

        vm.prank(teamAddrs[0]);
        vm.expectRevert(IVesting.NothingToClaim.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, teamAmounts[0], teamProofs[0]);
    }

    function testInvestorClaimExactlyAtTGE() public {
        vm.warp(vesting.TGE_TIME());

        vm.prank(investorsAddrs[0]);
        vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, investorsAmounts[0], investorsProofs[0]);

        uint256 tgeAmount = investorsAmounts[0] * INVESTORS_UNLOCKED_TGE / PPM;
        assertEq(eco.balanceOf(investorsAddrs[0]), tgeAmount);
    }

    function testTeamClaimWithInvalidProof() public {
        vm.warp(block.timestamp + ((7 * ONE_MONTH_TIME) + (ONE_MONTH_TIME - 1)));

        vm.prank(teamAddrs[0]);
        vm.expectRevert(IVesting.InvalidProof.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, teamAmounts[0], teamProofs[1]);
    }

    function testTeamClaimWithInvalidAddress() public {
        vm.warp(block.timestamp + ((7 * ONE_MONTH_TIME) + (ONE_MONTH_TIME - 1)));

        vm.prank(teamAddrs[1]);
        vm.expectRevert(IVesting.InvalidProof.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, teamAmounts[0], teamProofs[0]);
    }

    function testTeamClaimWithInvalidAmount() public {
        vm.warp(block.timestamp + ((7 * ONE_MONTH_TIME) + (ONE_MONTH_TIME - 1)));

        vm.prank(teamAddrs[0]);
        vm.expectRevert(IVesting.InvalidProof.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, 0, teamProofs[0]);
    }

    function testInvestorClaimWithInvalidProof() public {
        vm.warp(block.timestamp + ((ONE_MONTH_TIME)));

        vm.prank(investorsAddrs[0]);
        vm.expectRevert(IVesting.InvalidProof.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, investorsAmounts[0], investorsProofs[1]);
    }

    function testInvestorClaimWithInvalidAddress() public {
        vm.warp(block.timestamp + ((ONE_MONTH_TIME)));

        vm.prank(investorsAddrs[1]);
        vm.expectRevert(IVesting.InvalidProof.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, investorsAmounts[0], teamProofs[0]);
    }

    function testInvestorClaimWithInvalidAmount() public {
        vm.warp(block.timestamp + ((ONE_MONTH_TIME)));

        vm.prank(investorsAddrs[0]);
        vm.expectRevert(IVesting.InvalidProof.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, 1, teamProofs[0]);
    }

    function testUnauthorizedMarketing() public {
        vm.expectRevert(IVesting.Unauthorized.selector);
        vesting.claimMarketingAllocation();
    }

    function testTeamNothingToClaim() public {
        vm.warp(block.timestamp + ((3 * ONE_MONTH_TIME)));

        vm.prank(teamAddrs[0]);
        vm.expectRevert(IVesting.NothingToClaim.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, teamAmounts[0], teamProofs[0]);
    }

    function testInvestorsNothingToClaim() public {
        vm.prank(investorsAddrs[0]);
        vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, investorsAmounts[0], investorsProofs[0]);

        vm.prank(investorsAddrs[0]);
        vm.expectRevert(IVesting.NothingToClaim.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, investorsAmounts[0], investorsProofs[0]);
    }

    function testMarketingNothingToClaim() public {
        vm.prank(marketingWallet);
        vm.expectRevert(IVesting.NothingToClaim.selector);
        vesting.claimMarketingAllocation();
    }

    function testTeamClaimsMarketingAllocationUsingTeamMerkleProof() public {
        vm.warp(block.timestamp + ((ONE_MONTH_TIME)));

        vm.prank(teamAddrs[0]);
        vm.expectRevert(IVesting.InvalidVestingGroup.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.MARKETING, teamAmounts[0], teamProofs[0]);
    }

    function testInvestorClaimsMarketingAllocationUsingInvestorMerkleProof() public {
        vm.warp(block.timestamp + ((6 * ONE_MONTH_TIME)));

        vm.prank(investorsAddrs[0]);
        vm.expectRevert(IVesting.InvalidVestingGroup.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.MARKETING, investorsAmounts[0], investorsProofs[0]);
    }

    function testTeamClaimInvestorsAllocationUsingTeamProof() public {
        vm.warp(block.timestamp + ((6 * ONE_MONTH_TIME)));

        vm.prank(teamAddrs[0]);
        vm.expectRevert(IVesting.InvalidProof.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, teamAmounts[0], teamProofs[0]);
    }

    function testTeamClaimWhenPaused() public {
        vm.prank(owner);
        vesting.pause();

        for (uint256 i = 0; i < teamAddrs.length; i++) {
            vm.prank(teamAddrs[i]);
            vm.expectRevert(Pausable.EnforcedPause.selector);
            vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, teamAmounts[i], teamProofs[i]);
        }
    }

    function testInvestorsClaimWhenPaused() public {
        vm.prank(owner);
        vesting.pause();

        for (uint256 i = 0; i < investorsAddrs.length; i++) {
            vm.prank(investorsAddrs[i]);
            vm.expectRevert(Pausable.EnforcedPause.selector);
            vesting.claimFromMerkle(IVesting.VestingGroup.INVESTORS, investorsAmounts[i], investorsProofs[i]);
        }
    }

    function testMarketingClaimWhenPaused() public {
        vm.prank(owner);
        vesting.pause();

        vm.prank(marketingWallet);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        vesting.claimMarketingAllocation();
    }

    function testMarketingCannotClaimAgainAfterWalletChange() public {
        vm.warp(block.timestamp + ((ONE_MONTH_TIME)));

        vm.prank(marketingWallet);
        vesting.claimMarketingAllocation();

        vm.prank(owner);
        vesting.updateMarketingWallet(address(0x7777));

        vm.prank(address(0x7777));
        vm.expectRevert(IVesting.NothingToClaim.selector);
        vesting.claimMarketingAllocation();
    }

    function testTeamClaimAboveGroupAllocation() public {
        uint256 amount = 60_000_000_000 * 10 ** 18;

        // Single leaf tree: the root is the leaf and the proof is empty.
        vm.prank(owner);
        vesting.updateTeamRoot(keccak256(abi.encode(address(this), amount)));

        vm.warp(block.timestamp + ((9 * ONE_MONTH_TIME)));

        vm.expectRevert(IVesting.AllocationExceeded.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, amount, new bytes32[](0));
    }

    function testTeamClaimAfterAllocationLowered() public {
        vm.prank(owner);
        vesting.updateTeamRoot(keccak256(abi.encode(address(this), 600 ether)));

        vm.warp(block.timestamp + ((9 * ONE_MONTH_TIME)));
        vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, 600 ether, new bytes32[](0));

        vm.prank(owner);
        vesting.updateTeamRoot(keccak256(abi.encode(address(this), 100 ether)));

        vm.expectRevert(IVesting.NothingToClaim.selector);
        vesting.claimFromMerkle(IVesting.VestingGroup.TEAM, 100 ether, new bytes32[](0));
    }

    /* ========================== HELPERS ========================== */

    function getData(
        string memory data, 
        string memory proofsObject
    ) public pure returns (address[] memory, uint256[] memory, bytes32[][] memory) {
        string[] memory dataKeys = vm.parseJsonKeys(data, "");
        uint256 dataLength = dataKeys.length;
        address[] memory addrs = new address[](dataLength);
        uint256[] memory amounts = new uint256[](dataLength);
        bytes32[][] memory proofs = new bytes32[][](dataLength);
        string memory key;
        for (uint256 i = 0; i < dataLength; i++) {
            key = string.concat(".dataValue", vm.toString(i+1), ".addr");
            addrs[i] = vm.parseJsonAddress(data, key);
            key = string.concat(".dataValue", vm.toString(i+1), ".amount");
            amounts[i] = (vm.parseJsonUint(data, key)) * 10 ** 18;
            key = string.concat(".", vm.toString(i));
            proofs[i] = vm.parseJsonBytes32Array(proofsObject, key);
        }

        return (addrs, amounts, proofs);
    }
}