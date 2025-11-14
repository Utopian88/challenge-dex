// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {CornDEX} from "./CornDEX.sol";
import "hardhat/console.sol";

/**
 * @title Lending Contract
 * @author (Diadaptasi dari SpeedRunEthereum)
 */
contract Lending {
    
    // --- Variabel State ---
    
    // Kontrak token CORN (ERC20)
    IERC20 public i_corn;
    // Kontrak DEX yang digunakan sebagai oracle harga
    CornDEX public i_cornDEX;

    // Mapping untuk melacak jaminan (ETH) pengguna
    mapping(address => uint256) public s_userCollateral;
    // Mapping untuk melacak pinjaman (CORN) pengguna
    mapping(address => uint256) public s_userBorrowed;

    // Rasio jaminan minimal (120%)
    uint256 public constant COLLATERAL_RATIO = 120;
    // Hadiah untuk likuidator (10%)
    uint256 public constant LIQUIDATOR_REWARD = 10;

    // --- Event ---
    event CollateralAdded(address indexed user, uint256 amount, uint256 price);
    event CollateralWithdrawn(address indexed user, uint256 amount, uint256 price);
    event AssetBorrowed(address indexed user, uint256 amount, uint256 price);
    event AssetRepaid(address indexed user, uint256 amount, uint256 price);
    event Liquidation(address indexed user, address indexed liquidator, uint256 collateralLiquidated, uint256 debtPaid, uint256 price);

    // --- Error ---
    error Lending__InvalidAmount();
    error Lending__TransferFailed();
    error Lending__UnsafePositionRatio();
    error Lending__BorrowingFailed();
    error Lending__RepayingFailed();
    error Lending__NotLiquidatable();
    error Lending__InsufficientLiquidatorCorn();

    // --- Constructor ---
    constructor(address cornAddress, address cornDEXAddress) {
        i_corn = IERC20(cornAddress);
        i_cornDEX = CornDEX(cornDEXAddress);
    }

    // --- Checkpoint 2: Fungsi Jaminan ---

    /**
     * @notice Menambahkan ETH sebagai jaminan
     */
    function addCollateral() public payable {
        if (msg.value == 0) {
            revert Lending__InvalidAmount(); // Revert jika tidak ada jaminan yang dikirim
        }
        s_userCollateral[msg.sender] += msg.value; // Update saldo jaminan pengguna
        emit CollateralAdded(msg.sender, msg.value, i_cornDEX.currentPrice()); // Emit event
    }

    /**
     * @notice Menarik ETH jaminan
     * (Termasuk modifikasi dari Checkpoint 6)
     */
    function withdrawCollateral(uint256 amount) public {
        if (amount == 0 || s_userCollateral[msg.sender] < amount) {
            revert Lending__InvalidAmount(); // Revert jika jumlahnya tidak valid
        }

        // Kurangi jaminan pengguna
        uint256 newCollateral = s_userCollateral[msg.sender] - amount;
        s_userCollateral[msg.sender] = newCollateral;

        // --- Modifikasi dari Checkpoint 6 ---
        // Validasi posisi HANYA jika pengguna masih memiliki pinjaman
        if (s_userBorrowed[msg.sender] > 0) {
            _validatePosition(msg.sender);
        }
        // --- Akhir Modifikasi ---

        // Transfer jaminan ke pengguna
        (bool success, ) = payable(msg.sender).call{value: amount}("");
        if (!success) {
            revert Lending__TransferFailed();
        }

        emit CollateralWithdrawn(msg.sender, amount, i_cornDEX.currentPrice()); // Emit event
    }

    // --- Checkpoint 3: Fungsi Pembantu (Helper) ---

    /**
     * @notice Menghitung nilai jaminan ETH dalam CORN
     */
    function calculateCollateralValue(address user) public view returns (uint256) {
        uint256 collateralAmount = s_userCollateral[user]; // Dapatkan jumlah jaminan pengguna
        return (collateralAmount * i_cornDEX.currentPrice()) / 1e18; // Hitung nilai jaminan dalam CORN
    }

    /**
     * @notice (Internal) Menghitung rasio posisi pengguna (Jaminan vs Pinjaman)
     */
    function _calculatePositionRatio(address user) internal view returns (uint256) {
        uint borrowedAmount = s_userBorrowed[user]; // Dapatkan jumlah pinjaman pengguna
        uint collateralValue = calculateCollateralValue(user); // Hitung nilai jaminan pengguna
        if (borrowedAmount == 0) return type(uint256).max; // Kembalikan nilai maks jika tidak ada pinjaman
        return (collateralValue * 1e18) / borrowedAmount; // Hitung rasio posisi
    }

    /**
     * @notice Memeriksa apakah posisi pengguna bisa dilikuidasi
     */
    function isLiquidatable(address user) public view returns (bool) {
        uint256 positionRatio = _calculatePositionRatio(user); // Hitung rasio posisi pengguna
        // (positionRatio * 100) < (COLLATERAL_RATIO * 1e18) adalah cara yang aman untuk membandingkan
        // Contoh: (119 * 1e18) * 100 < 120 * 1e18
        return (positionRatio * 100) < (COLLATERAL_RATIO * 1e18); // Periksa apakah posisi tidak aman
    }

    /**
     * @notice (Internal) Memvalidasi posisi, revert jika tidak aman
     */
    function _validatePosition(address user) internal view {
        if (isLiquidatable(user)) {
            revert Lending__UnsafePositionRatio();
        }
    }

    // --- Checkpoint 4: Fungsi Pinjam & Bayar ---

    /**
     * @notice Meminjam CORN berdasarkan jaminan
     */
    function borrowCorn(uint256 borrowAmount) public {
        if (borrowAmount == 0) {
            revert Lending__InvalidAmount(); // Revert jika jumlah pinjaman nol
        }
        s_userBorrowed[msg.sender] += borrowAmount; // Update saldo pinjaman CORN pengguna
        _validatePosition(msg.sender); // Validasi posisi pengguna sebelum meminjam
        
        bool success = i_corn.transfer(msg.sender, borrowAmount); // Kirim CORN pinjaman ke pengguna
        if (!success) {
            revert Lending__BorrowingFailed(); // Revert jika transfer gagal
        }
        emit AssetBorrowed(msg.sender, borrowAmount, i_cornDEX.currentPrice()); // Emit event
    }

    /**
     * @notice Membayar kembali pinjaman CORN
     */
    function repayCorn(uint256 repayAmount) public {
        if (repayAmount == 0 || repayAmount > s_userBorrowed[msg.sender]) {
            revert Lending__InvalidAmount(); // Revert jika jumlah pembayaran tidak valid
        }
        s_userBorrowed[msg.sender] -= repayAmount; // Kurangi saldo pinjaman pengguna
        
        // Ambil CORN dari pengguna (Pengguna harus approve kontrak ini terlebih dahulu)
        bool success = i_corn.transferFrom(msg.sender, address(this), repayAmount); 
        if (!success) {
            revert Lending__RepayingFailed(); // Revert jika transfer gagal
        }
        emit AssetRepaid(msg.sender, repayAmount, i_cornDEX.currentPrice()); // Emit event
    }

    // --- Checkpoint 5: Fungsi Likuidasi ---

    /**
     * @notice Melikuidasi posisi yang tidak aman
     */
    function liquidate(address user) public {
        if (!isLiquidatable(user)) {
            revert Lending__NotLiquidatable(); // Revert jika posisi tidak bisa dilikuidasi
        }

        uint256 userDebt = s_userBorrowed[user]; // Dapatkan jumlah pinjaman pengguna

        if (i_corn.balanceOf(msg.sender) < userDebt) {
            revert Lending__InsufficientLiquidatorCorn(); // Revert jika likuidator tidak punya cukup CORN
        }

        uint256 userCollateral = s_userCollateral[user]; // Dapatkan saldo jaminan pengguna
        uint256 collateralValue = calculateCollateralValue(user); // Hitung nilai jaminan pengguna

        // 1. Likuidator membayar utang (CORN) pengguna
        i_corn.transferFrom(msg.sender, address(this), userDebt);

        // 2. Hapus utang pengguna
        s_userBorrowed[user] = 0;

        // 3. Hitung jaminan (ETH) yang dibeli (sebanding dengan utang)
        uint256 collateralPurchased = (userDebt * userCollateral) / collateralValue;
        // 4. Hitung hadiah (ETH) untuk likuidator
        uint256 liquidatorReward = (collateralPurchased * LIQUIDATOR_REWARD) / 100;
        uint256 amountForLiquidator = collateralPurchased + liquidatorReward;
        
        // Pastikan kita tidak mengirim lebih banyak jaminan daripada yang dimiliki pengguna
        amountForLiquidator = amountForLiquidator > userCollateral ? userCollateral : amountForLiquidator; 

        // 5. Kurangi jaminan pengguna
        s_userCollateral[user] = userCollateral - amountForLiquidator;

        // 6. Transfer jaminan (ETH) ke likuidator
        (bool success,) = payable(msg.sender).call{ value: amountForLiquidator }("");
        if (!success) {
            revert Lending__TransferFailed();
        }

        emit Liquidation(user, msg.sender, amountForLiquidator, userDebt, i_cornDEX.currentPrice());
    }

    // --- Fallback ---
    receive() external payable {}
}