// packages/hardhat/scripts/verify-contract.js

const { ethers } = require("hardhat");

// ALAMAT KONTRAK DEX BARU ANDA
const CONTRACT_ADDRESS_TO_VERIFY = "0xb0494e4c1a3F9D812cCAbE4fDc31E521eD95258E"; 

async function main() {
  console.log(`Verifying contract at ${CONTRACT_ADDRESS_TO_VERIFY} on Etherscan...`);
  
  // Karena DEX memiliki argumen konstruktor (alamat token), kita perlu mendapatkannya.
  // Kami berasumsi kontrak Token Balloons ada di alamat yang sama dengan DEX.
  const tokenAddress = await ethers.getContract("Balloons").then(c => c.address);

  // Verifikasi Kontrak DEX
  try {
    await hre.run("verify:verify", {
      address: CONTRACT_ADDRESS_TO_VERIFY,
      constructorArguments: [tokenAddress],
    });
    console.log("DEX Contract verified successfully!");
  } catch (e) {
    if (e.message.toLowerCase().includes("already verified")) {
      console.log("DEX Contract already verified!");
    } else {
      console.error("Verification failed:", e.message);
    }
  }
}

main()
  .then(() => process.exit(0))
  .catch(error => {
    console.error(error);
    process.exit(1);
  });