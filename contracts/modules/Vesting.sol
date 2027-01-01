// SPDX-License-Identifier: MIT

pragma solidity 0.8.30;

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { IERC20Metadata as IERC20 } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { SafeERC20 } from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import { MerkleProof } from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import { Pausable } from "@openzeppelin/contracts/utils/Pausable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import { IVesting } from "../interfaces/IVesting.sol";

/**
 * @title Vesting.
 * @author Absar Salahuddin.
 * @notice Vesting Contract.
 */
contract Vesting is Ownable, ReentrancyGuard, Pausable, IVesting {
    using SafeERC20 for IERC20;
    using MerkleProof for bytes32[];

    /* ========================== STATE VARIABLES ========================== */

    /// @inheritdoc IVesting
    uint256 public constant PPM = 1_000_000;

    /// @inheritdoc IVesting
    uint256 public constant TGE_INVESTORS_UNLOCK_PPM = 100_000;

    /// @inheritdoc IVesting
    uint256 public immutable MARKETING_ALLOCATION;

    /// @inheritdoc IVesting
    uint256 public immutable TGE_TIME;

    /// @inheritdoc IVesting
    IERC20 public immutable ECO_TOKEN;

    /// @dev One month duration in seconds.
    uint256 private constant _ONE_MONTH_TIME = 2_592_000;

    /// @dev Key for marketing claims, so that changing the wallet does not reset them.
    address private constant _MARKETING_KEY = address(0);

    /// @inheritdoc IVesting
    bytes32 public teamRoot;

    /// @inheritdoc IVesting
    bytes32 public investorsRoot;

    /// @inheritdoc IVesting
    address public marketingWallet;

    /// @inheritdoc IVesting
    mapping(VestingGroup => mapping(address => uint256)) public claimed;

    /// @inheritdoc IVesting
    mapping(VestingGroup => VestingSchedule) public vestingSchedules;

    /// @inheritdoc IVesting
    mapping(VestingGroup => uint256) public totalClaimed;

    /* ========================== CONSTRUCTOR ========================== */

    /**
     * @dev Creates a vesting contract.
     * @param ecoToken_ ECO ERC20 token contract address used in vesting distributions.
     * @param tgeTime_ Time at which token was generated.
     * @param teamRoot_ The Merkle root representing all team vesting allocations.
     * @param investorsRoot_ The Merkle root representing all investor vesting allocations.
     * @param marketingWallet_ The marketing wallet address.
     */
    constructor(
        address ecoToken_,
        uint256 tgeTime_,
        bytes32 teamRoot_,
        bytes32 investorsRoot_,
        address marketingWallet_
    ) Ownable(msg.sender) {
        if (tgeTime_ == 0) {
            revert InvalidAmount();
        }

        if (teamRoot_ == bytes32(0) || investorsRoot_ == bytes32(0)) {
            revert InvalidBytes();
        }

        if (ecoToken_ == address(0) || marketingWallet_ == address(0)) {
            revert InvalidAddress();
        }

        uint256 ecoTokenDecimals = IERC20(ecoToken_).decimals();

        MARKETING_ALLOCATION = 120_000_000_000 * 10 ** ecoTokenDecimals;
        ECO_TOKEN = IERC20(ecoToken_);
        TGE_TIME = tgeTime_;

        _updateTeamRoot(teamRoot_);
        _updateInvestorsRoot(investorsRoot_);
        _updateMarketingWallet(marketingWallet_);

        vestingSchedules[VestingGroup.TEAM] = VestingSchedule(
            3 * _ONE_MONTH_TIME,
            tgeTime_,
            6 * _ONE_MONTH_TIME,
            50_000_000_000 * 10 ** ecoTokenDecimals
        );
        vestingSchedules[VestingGroup.INVESTORS] = VestingSchedule(
            0,
            tgeTime_,
            3 * _ONE_MONTH_TIME,
            225_000_000_000 * 10 ** ecoTokenDecimals
        );
        vestingSchedules[VestingGroup.MARKETING] = VestingSchedule(
            0,
            tgeTime_,
            6 * _ONE_MONTH_TIME,
            MARKETING_ALLOCATION
        );
    }

    /* ========================== FUNCTIONS ========================== */

    /**
     * @inheritdoc IVesting
     */
    function claimFromMerkle(
        VestingGroup vestingGroup,
        uint256 totalAmount,
        bytes32[] calldata proof
    ) external nonReentrant {
        if (vestingGroup == VestingGroup.MARKETING) {
            revert InvalidVestingGroup();
        }

        bytes32 leaf = keccak256(abi.encode(msg.sender, totalAmount));
        bytes32 root = vestingGroup == VestingGroup.TEAM ? teamRoot : investorsRoot;

        if (!proof.verifyCalldata(root, leaf)) {
            revert InvalidProof();
        }

        _claim(vestingGroup, msg.sender, totalAmount);
    }

    /**
     * @inheritdoc IVesting
     */
    function claimMarketingAllocation() external nonReentrant {
        if (msg.sender != marketingWallet) {
            revert Unauthorized();
        }

        _claim(VestingGroup.MARKETING, _MARKETING_KEY, MARKETING_ALLOCATION);
    }

    /**
     * @inheritdoc IVesting
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @inheritdoc IVesting
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @inheritdoc IVesting
     */
    function updateTeamRoot(bytes32 newRoot) external onlyOwner {
        _updateTeamRoot(newRoot);
    }

    /**
     * @inheritdoc IVesting
     */
    function updateInvestorsRoot(bytes32 newRoot) external onlyOwner {
        _updateInvestorsRoot(newRoot);
    }

    /**
     * @inheritdoc IVesting
     */
    function updateMarketingWallet(address newMarketingWallet) external onlyOwner {
        _updateMarketingWallet(newMarketingWallet);
    }

    /**
     * @inheritdoc IVesting
     */
    function getClaimable(
        VestingGroup vestingGroup,
        address claimer,
        uint256 totalAmount
    ) public view returns (uint256) {
        VestingSchedule memory vestingSchedule = vestingSchedules[vestingGroup];

        uint256 cliffEnd = vestingSchedule.start + vestingSchedule.cliff;

        if (block.timestamp < cliffEnd) {
            return 0;
        }

        uint256 vestingEnd = cliffEnd + vestingSchedule.duration;
        uint256 linearVested;

        if (block.timestamp >= vestingEnd) {
            linearVested = totalAmount;
        } else {
            uint256 elapsed = block.timestamp - cliffEnd;
            uint256 elapsedMonths = elapsed / _ONE_MONTH_TIME;
            uint256 vestingDurationMonths = vestingSchedule.duration / _ONE_MONTH_TIME;

            bool isInvestor = vestingGroup == VestingGroup.INVESTORS;

            if (isInvestor) {
                uint256 tgeAmountUnlocked = (totalAmount * TGE_INVESTORS_UNLOCK_PPM) / PPM;

                linearVested += tgeAmountUnlocked;
                totalAmount -= tgeAmountUnlocked;
            }

            linearVested += (totalAmount * elapsedMonths) / vestingDurationMonths;
        }

        if (vestingGroup == VestingGroup.MARKETING) {
            claimer = _MARKETING_KEY;
        }

        uint256 alreadyClaimed = claimed[vestingGroup][claimer];

        // A root update can lower an allocation below what was already claimed.
        return linearVested > alreadyClaimed ? linearVested - alreadyClaimed : 0;
    }

    /**
     * @dev Claim vested Eco tokens.
     * @param vestingGroup The Vesting Group user belongs to.
     * @param account Address under which the claim is recorded.
     * @param totalAmount Total allocation amount from Merkle tree.
     */
    function _claim(VestingGroup vestingGroup, address account, uint256 totalAmount) private whenNotPaused {
        uint256 claimable = getClaimable(vestingGroup, account, totalAmount);

        if (claimable == 0) {
            revert NothingToClaim();
        }

        uint256 newTotal = totalClaimed[vestingGroup] + claimable;

        if (newTotal > vestingSchedules[vestingGroup].amountTotal) {
            revert AllocationExceeded();
        }

        totalClaimed[vestingGroup] = newTotal;
        claimed[vestingGroup][account] += claimable;

        ECO_TOKEN.safeTransfer(msg.sender, claimable);

        emit Claim({ vestingGroup: vestingGroup, claimed: claimable, totalAmount: totalAmount });
    }

    /**
     * @dev Update team/advisors Merkle root.
     * @param newRoot New team/advisors Merkle root.
     */
    function _updateTeamRoot(bytes32 newRoot) private {
        if (newRoot == bytes32(0)) {
            revert InvalidBytes();
        }

        if (newRoot == teamRoot) {
            revert InvalidAssignment();
        }

        emit UpdateTeamRoot({ newTeamRoot: newRoot, oldTeamRoot: teamRoot });

        teamRoot = newRoot;
    }

    /**
     * @dev Update private investor Merkle root.
     * @param newRoot New investors Merkle root.
     */
    function _updateInvestorsRoot(bytes32 newRoot) private {
        if (newRoot == bytes32(0)) {
            revert InvalidBytes();
        }

        if (newRoot == investorsRoot) {
            revert InvalidAssignment();
        }

        emit UpdateInvestorsRoot({ newInvestorsRoot: newRoot, oldInvestorsRoot: investorsRoot });

        investorsRoot = newRoot;
    }

    /**
     * @dev Updates the marketing wallet address.
     * @param newMarketingWallet The new marketing wallet address.
     */
    function _updateMarketingWallet(address newMarketingWallet) private {
        if (newMarketingWallet == address(0)) {
            revert InvalidAddress();
        }

        if (marketingWallet == newMarketingWallet) {
            revert InvalidAssignment();
        }

        emit UpdateMarketingWallet({ newMarketingWallet: newMarketingWallet, oldMarketingWallet: marketingWallet });

        marketingWallet = newMarketingWallet;
    }
}
