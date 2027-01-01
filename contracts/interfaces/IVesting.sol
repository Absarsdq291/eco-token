// SPDX-License-Identifier: MIT

pragma solidity 0.8.30;

import { IERC20Metadata as IERC20 } from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";

interface IVesting {
    /* ========================== ENUMS AND STRUCTS ========================== */

    /**
     * @dev Vesting Group enum.
     */
    enum VestingGroup {
        TEAM,
        INVESTORS,
        MARKETING
    }

    /**
     * @dev Vesting schedule struct.
     */
    struct VestingSchedule {
        /// @custom:member Cliff period in seconds.
        uint256 cliff;
        /// @custom:member Start time of the vesting period.
        uint256 start;
        /// @custom:member Duration of the vesting period in seconds.
        uint256 duration;
        /// @custom:member Total amount of tokens to be released at the end of the vesting.
        uint256 amountTotal;
    }

    /* ========================== EVENTS ========================== */

    /**
     * @notice Emitted when merkle root for team/advisors vesting allocation is updated.
     * @param newTeamRoot New team merkle root.
     * @param oldTeamRoot Old team merkle root.
     */
    event UpdateTeamRoot(bytes32 indexed newTeamRoot, bytes32 indexed oldTeamRoot);

    /**
     * @notice Emitted when merkle root for investors vesting allocation is updated.
     * @param newInvestorsRoot New investors merkle root.
     * @param oldInvestorsRoot Old investors merkle root.
     */
    event UpdateInvestorsRoot(bytes32 indexed newInvestorsRoot, bytes32 indexed oldInvestorsRoot);

    /**
     * @notice Emitted when marketing wallet address is updated.
     * @param newMarketingWallet New marketing wallet address.
     * @param oldMarketingWallet Old marketing wallet address.
     */
    event UpdateMarketingWallet(address indexed newMarketingWallet, address indexed oldMarketingWallet);

    /**
     * @notice Emitted when unlocked tokens are claimed.
     * @param vestingGroup Vesting group the user belongs to.
     * @param claimed Amount of tokens user claimed.
     * @param totalAmount Total amount of user's tokens locked.
     */
    event Claim(VestingGroup indexed vestingGroup, uint256 indexed claimed, uint256 indexed totalAmount);

    /* ========================== ERRORS ========================== */

    /// @dev Throws when merkle proof is invalid.
    error InvalidProof();

    /// @dev Throws when caller can not claim any tokens.
    error NothingToClaim();

    /// @dev Throws when contract has insufficient balance.
    error InsufficientContractBalance();

    /// @dev Throws when an address is not authorized to claim tokens.
    error Unauthorized();

    /// @dev Throws when an assignment is invalid. For example, `argument == stateVariable`.
    error InvalidAssignment();

    /// @dev Throws when an address is invalid. For example, `address(0)`.
    error InvalidAddress();

    /// @dev Throws when a value is invalid. For example, `0`.
    error InvalidAmount();

    /// @dev Throws when a bytes32 is invalid. For example, `bytes32(0)`.
    error InvalidBytes();

    /// @dev Throws when a VestingGroup is invalid.
    error InvalidVestingGroup();

    /// @dev Throws when a claim exceeds the total allocation of a vesting group.
    error AllocationExceeded();

    /* ========================== FUNCTIONS ========================== */

    /**
     * @notice Parts per million to serve as a basis point.
     */
    function PPM() external view returns (uint256);

    /**
     * @notice Percentage of tokens unlocked at TGE for investors vesting group (in PPM).
     */
    function TGE_INVESTORS_UNLOCK_PPM() external view returns (uint256);

    /**
     * @notice Total allocation amount for marketing vesting group.
     */
    function MARKETING_ALLOCATION() external view returns (uint256);

    /**
     * @notice Token generation event time.
     */
    function TGE_TIME() external view returns (uint256);

    /**
     * @notice ERC20 token contract.
     */
    function ECO_TOKEN() external view returns (IERC20);

    /**
     * @notice Merkle root for team/advisors vesting allocation.
     */
    function teamRoot() external view returns (bytes32);

    /**
     * @notice Merkle root for investors vesting allocation.
     */
    function investorsRoot() external view returns (bytes32);

    /**
     * @notice Address of the marketing wallet for marketing vesting allocation.
     */
    function marketingWallet() external view returns (address);

    /**
     * @notice Mapping of the amount of tokens claimed by an address belonging to a vesting group.
     * @dev Marketing claims are recorded under `address(0)`.
     * @param vestingGroup The group user belongs to.
     * @param user Address of user that claimed the tokens.
     */
    function claimed(VestingGroup vestingGroup, address user) external view returns (uint256);

    /**
     * @notice Mapping of the total amount of tokens claimed by a vesting group.
     * @param vestingGroup The vesting group being queried.
     */
    function totalClaimed(VestingGroup vestingGroup) external view returns (uint256);

    /**
     * @notice Mapping of vesting schedules of different vesting groups.
     * @param vestingGroup The vesting group whose schedule is being queried.
     */
    function vestingSchedules(
        VestingGroup vestingGroup
    ) external view returns (uint256 cliff, uint256 start, uint256 duration, uint256 amountTotal);

    /**
     * @notice Claim vested Eco tokens for team/advisor or investors allocation.
     * @param vestingGroup The Vesting Group user belongs to.
     * @param totalAmount Total allocation amount from Merkle tree.
     * @param proof Merkle proof for verification.
     */
    function claimFromMerkle(VestingGroup vestingGroup, uint256 totalAmount, bytes32[] calldata proof) external;

    /**
     * @notice Claim vested Eco Tokens for Marketing Wallet allocation.
     */
    function claimMarketingAllocation() external;

    /**
     * @notice Pauses all claim operations.
     * @dev Only callable by owner.
     */
    function pause() external;

    /**
     * @notice Unpauses all claim operations.
     * @dev Only callable by owner.
     */
    function unpause() external;

    /**
     * @notice Update team/advisors Merkle root.
     * @param newRoot New team/advisors Merkle root.
     */
    function updateTeamRoot(bytes32 newRoot) external;

    /**
     * @notice Update private investor Merkle root.
     * @param newRoot New investors Merkle root.
     */
    function updateInvestorsRoot(bytes32 newRoot) external;

    /**
     * @notice Updates the marketing wallet address.
     * @param newMarketingWallet The new marketing wallet address.
     */
    function updateMarketingWallet(address newMarketingWallet) external;

    /**
     * @notice Get the amount of claimable tokens for a user in a vesting group.
     * @param vestingGroup The vesting group the user belongs to.
     * @param claimer Address of the user claiming the tokens.
     * @param totalAmount Total allocation amount from Merkle tree.
     * @return Amount of claimable tokens.
     */
    function getClaimable(
        VestingGroup vestingGroup,
        address claimer,
        uint256 totalAmount
    ) external view returns (uint256);
}