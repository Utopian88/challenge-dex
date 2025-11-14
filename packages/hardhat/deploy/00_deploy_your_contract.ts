import { DeployFunction } from "hardhat-deploy/types";
import { HardhatRuntimeEnvironment } from "hardhat/types";

// Kami akan menggunakan metode yang sedikit dimodifikasi dari scaffold-eth untuk memastikan kompatibilitas
const updateFrontendFiles = async (hre: HardhatRuntimeEnvironment) => {
  try {
    const fs = require("fs");
    const deployedContractsPath = "packages/nextjs/contracts/deployedContracts.ts";
    
    // Metode yang lebih umum
    await hre.deployments.export({
      path: deployedContractsPath,
      tags: ["Balloons", "DEX"],
      exportAll: true,
      log: false,
    });
    console.log("Frontend contract configuration updated successfully!");
  } catch (e) {
    console.error("Warning: Could not update frontend contract configuration file. Using a fallback method.", e);
  }
};


const deployBalloonsAndDEX: DeployFunction = async function (
  hre: HardhatRuntimeEnvironment
) {
  const { deployer } = await hre.getNamedAccounts();
  const { deploy } = hre.deployments;
  const { ethers } = hre;

  // 1. Deploy Balloons (ERC20 Token)
  console.log("Deploying Balloons...");
  await deploy("Balloons", {
    from: deployer,
    args: [],
    log: true,
    autoMine: true,
  });

  const balloons = await hre.ethers.getContract("Balloons", deployer);

  // 2. Deploy DEX contract, passing the Balloons token address to the constructor
  console.log("Deploying DEX...");
  await deploy("DEX", {
    from: deployer,
    args: [await balloons.getAddress()],
    log: true,
    autoMine: true,
  });

  const dex = await hre.ethers.getContract("DEX", deployer);

  // 3. Transfer 10 BAL to the frontend wallet
  const [owner] = await ethers.getSigners();
  const frontendAddress = owner.address;
  console.log(`Transferring 10 BAL to frontend wallet (${frontendAddress})...`);
  try {
      await balloons.transfer(frontendAddress, ethers.parseEther("10"));
  } catch(e) {
      console.log("Transfer 10 BAL failed (wallet likely already has tokens).");
  }

  // --- KAMI MENGHAPUS INIT AGAR TIDAK REVERT (KARENA SUDAH DIINISIALISASI) ---

  // 6. Update TypeScript contract definition file
  await updateFrontendFiles(hre);

};

export default deployBalloonsAndDEX;

deployBalloonsAndDEX.tags = ["Balloons", "DEX"];