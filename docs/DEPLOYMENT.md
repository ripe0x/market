> Historical reference: this document describes the earlier implementation. The canonical Market release and its current verification are documented in [docs/market](market/README.md). Addresses and verification records below retain their original scope.

# Deployment and integration reference

## Where Market is deployed

| Chain | Chain ID | Status |
| --- | --- | --- |
| Local simulation | 31337 | Unified action candidate implemented here; **not deployed** to any public chain |
| Ethereum Sepolia | 11155111 | **D524 deployed 2026-12-07**, blocks 12,291,943 to 12,291,950, from `main` `f5ccdcd`, with a real-transaction lifecycle. Addresses in the D524 table below. **D517 deployed 2026-12-02**, blocks 12,259,231 to 12,259,237, from `main` `a85abb4`, still live. **D516 (`sales-v1`) deployed 2026-12-01**, blocks 12,252,706 to 12,252,713, from `main` `b8f882a`, still live. Earlier releases (D514, D513, D512, pre-D512, legacy order-only) remain live on Sepolia. |
| Ethereum mainnet | 1 | **Deployed 2026-12-07**, blocks 26,583,073 to 26,583,182, from `main` `f5ccdcd`; same addresses as the Sepolia D524 table. See the mainnet section below. |

## Neutral Reprise art (D525): prepared, not broadcast

Two steps, each its own owner decision. Planned addresses depend on the exact bytecode; re-run the dry run from the final `main` and compare.

```bash
# 1. Deploy RepriseRenderer and its ActionsRenderer card (any signer). Dry run, then add --account ripe0x --broadcast --slow.
forge script script/Deploy.s.sol --sig "neutralArt()" --rpc-url https://mainnet.gateway.tenderly.co --sender 0xCB43078C32423F5348Cab5885911C3B5faE217F9
# 2. Repoint ActionsMetadata and refresh (metadata admin 0xCB43…17F9). Changes every existing Actions token's image.
forge script script/Deploy.s.sol --sig "useNeutralArt()" --rpc-url https://mainnet.gateway.tenderly.co --sender 0xCB43078C32423F5348Cab5885911C3B5faE217F9
```

Dry run of step 1 on mainnet, 2026-12-08, from branch `claude/mystifying-mirzakhani-a547ff`: RepriseRenderer `0xba67Ff5Eda4725Bd3dCBA584E8319fDAA43AE601`, card `0xbb00C2cFa68B96a7af45C8B1879c228a480850a3`, 6,583,541 gas estimated. `test/fork/RepriseMainnet.t.sol` runs both steps on a fork of block 26,585,426. Readback after a real broadcast: both have code of the local runtime size, `card.actions()` is `0xF369…cB9F`, `card.score()` is RepriseRenderer, `ActionsMetadata.renderer()` is the card, and a `tokenURI` image equals `RepriseRenderer.svg(order)`. Rollback: `setRenderer(0xc81c9c2e51162c94A563f21c30273Cf32D843677)` restores the score art while ActionsMetadata is not frozen.

## Mainnet deployment, 2026-12-07

Deployed from `main` `f5ccdcd` (source identical to `a8d925b`) by `forge script script/Deploy.s.sol --rpc-url https://mainnet.gateway.tenderly.co --account ripe0x --sender 0xCB43078C32423F5348Cab5885911C3B5faE217F9 --broadcast --slow`, after a dry run from the same signer that planned the same nine transactions and addresses. The signer is an EIP-7702 delegated account (delegate `0x612373d7003d694220f7800eeaf8e3924c0951d3`). All nine receipts succeeded: 14,832,737 gas, 0.002742831 ETH. Then `--sig "useScoreArt()"` set the renderer (`0x926fddf596ad18e9bb42efb73fd974c1afeda1851dd5e2025ad570ecaa9a98cd`, block 26,583,181) and refreshed metadata (`0x8eba9dd152749ead551a618df87d6164e36fe1a2a58fc4e33b2aa3c60ca43321`, block 26,583,182). Addresses are the same as the Sepolia table below (CREATE2, same salt and init code).

| Contract | Transaction | Block | Gas used |
| --- | --- | --- | --- |
| ActionsMetadata | `0xe0f9e027f03bf08d178f02c632432b29f12b683c5595d3bf6850c4af4570b977` | 26,583,073 | 339,695 |
| Market | `0x62ac17e8ea250382813c425220b0797b1616ee782e28dd1e93a6458eda4d4a71` | 26,583,074 | 4,457,741 |
| FeeConfig | `0xa9bac7ef649041891848c9779a694d754f9dc7e3da46c6d7c798a7840b73051d` | 26,583,075 | 308,188 |
| ExchangeAction | `0x957ef9d247767e5076f34f799f74e965c640eb059d8cb8a88b88e14e87d6b20a` | 26,583,076 | 3,687,850 |
| ReservedAction | `0x34f6fbd73101463c309a78984c5cc7798ac6788ada8b5e793fe7ef02ad9b0f97` | 26,583,077 | 1,170,932 |
| FillVerifier | `0x0f7a6a801cf23f0e0a153360b9b73e1dab4b57428c6daf4426e06e1741fb4a3f` | 26,583,078 | 282,870 |
| ScoreRenderer | `0x62cf6ab76fad86e34dbeebcd1307496f7e84079cb17317470fba1a8d54f780e9` | 26,583,079 | 1,956,120 |
| Scores | `0x1e666aee09769bf4b6ac63845aa23b561ed2e7cab8e2b710cbc106dd9092fc49` | 26,583,080 | 2,001,874 |
| ActionsRenderer | `0xc08967f1bfe0dfe0696d73f46f39c199a7d5fc8da35f7562b69397a5d7dc3809` | 26,583,081 | 627,467 |

Read back: all eleven contracts have code of the locally built runtime size; `Market.actions`/`implementation`, `Actions.market`/`metadata`, `ExchangeAction.market`/`fees`/`actions`, `ReservedAction.market`, `Scores.market`/`renderer` link as expected; `ActionsMetadata` renderer `0xc81c…3677`, admin `0xCB43…17F9`, not frozen; FeeConfig 100 bps to `0xD4ba…7e72` (a contract on mainnet; a 0.001 ETH send to it simulates at 22,372 gas), admin `0xCB43…17F9`; Market, Actions, ExchangeAction, ReservedAction and Scores hold 0 ETH. No canary: the owner chose to skip it. All eleven verified on Etherscan on 2026-12-08 (exact match, solc `v0.8.30+commit.73712a01`, via-IR, 200 runs, prague). Each was submitted as standard JSON holding only the sources its metadata lists, after a local solc run of that input reproduced the deployed creation code byte for byte; constructor arguments are the deployed init code after that creation code. A first submission with the whole project as input (138 sources) failed: Etherscan rejected Foundry's extra input keys (`allowPaths`, `basePath`, `includePaths`) and then timed out. The client manifest `deployments/scores-mainnet.json` lists all eleven (market-client `bd9ffcc`); no mainnet indexer yet.

## Scores and audit fixes release addresses, 2026-12-07 (D518 to D524)

Deployed on Sepolia from `main` `f5ccdcd` (source tree identical to `a8d925b`) by `forge script script/Deploy.s.sol --rpc-url https://sepolia.gateway.tenderly.co --account ripe0x --broadcast --slow -g 750`, signer `0xCB43078C32423F5348Cab5885911C3B5faE217F9`, after a dry run from the same signer that planned the same seven transactions and addresses. All seven receipts succeeded; 99,850,565 gas in total at 34 wei. Read back on 2026-12-07: all nine new contracts have code of the locally built runtime size; `Market.actions`/`implementation`, `Actions.market`/`metadata`, `ExchangeAction.market`/`fees`/`actions`, `ReservedAction.market`, `ActionsRenderer` and `Scores` link as expected; `ActionsMetadata` admin `0xCB43…17F9`; FeeConfig 100 bps to `0xD4ba…7e72`. The renderer was set by the lifecycle run below, not by the deploy. Not verified on Etherscan. No client manifest or indexer release exists for these addresses yet. Not deployed on mainnet.

| Contract | Address | Transaction | Block | Gas used |
| --- | --- | --- | --- | --- |
| ActionsMetadata | `0x6B9fc9054dC21Cc87a98ba16112742798827D0bc` | `0x37afe07d63aff3ade7257c2f14166416e2f1cf3a5758b50c46088e9b9ea85dff` | 12,291,943 | 2,178,883 |
| Market (creates Order implementation `0x9A9feC253Fd2451847687933d3b6bF1bcdC3E804` and Actions `0xF3698794d6b724b04Ab16522318C6f4Bc96cCb9F`) | `0x899bD447D8f1f4768100fFE80B565141bbf39809` | `0xaec7f3c7f3e1a8496d893fd596f422d18f721ef1e2233a1e37c67fef8ca27221` | 12,291,944 | 31,357,869 |
| ExchangeAction | `0x06f36D80842448c50A9c130a7fB8f98A2DeaAEB5` | `0x63307f8261331d4b60e53499f55036b464325891f9765161a45485ce2d234d5c` | 12,291,945 | 26,130,484 |
| ReservedAction | `0x04f79A9769Fd5D0e9A19686EFc6577939B2639E4` | `0x7fc3d93993aac7d087249180c4d33be46aae0450037d65c38a922cf8824256b2` | 12,291,947 | 8,178,998 |
| ScoreRenderer | `0xEed8BC155D56a1E78ABACfd7c4c86100996D8dD2` | `0xa264442e3158e91cf9ed1df858c3c5abd146e58114ab0c938f87b02f11e9db5b` | 12,291,948 | 13,802,080 |
| Scores | `0xD97F36B7744ae60e7BcE049Ba6df7fcc1D11bB64` | `0x62090b46e9287706f6a60ec9c469a85a5ce037e0245d77766d95399958f4f2c8` | 12,291,949 | 13,905,486 |
| ActionsRenderer | `0xc81c9c2e51162c94A563f21c30273Cf32D843677` | `0x5ece6bf05fcef82bf8b696dd4ce238f373b0a40dc06526eb602e09c2da04c033` | 12,291,950 | 4,296,765 |

Reused, unchanged: FeeConfig `0xab7494a3Af234eEFC55C6de6D824A9c1ffc7B179`, FillVerifier `0x255445e486aFe67a7265470cfA802f0EcFb8c07B`.

### Sepolia lifecycle on this release, 2026-12-07

[`script/SepoliaLifecycle.s.sol`](../script/SepoliaLifecycle.s.sol), signer `0xCB43…17F9` with a `ControlledWallet` (`0xaEFb69Afcf8886e5329a87cde9dd2CCe03991925`) as the second party, test collections TestNFT `0x25181a4cff1b98d2702eb5075c6195ab5096f34a` and RoyaltyNFT `0xe65983f20e775317e30e4db4aaaf4266a0bf063a` (5% royalty), and a fresh Artwork `0x507b33e1cf9bc30ed9c7bb853d29594a0ce1149e`. 61 transactions, blocks 12,292,077 to 12,292,800, 46,181,509 gas, all status 1. Broadcast files: `broadcast/SepoliaLifecycle.s.sol/11155111/{run,expiringOnly,finish}-latest.json`.

| Step | What ran | Read back after |
| --- | --- | --- |
| 0 | `ActionsMetadata.setRenderer(ActionsRenderer)`, `Actions.refreshMetadata` | `renderer()` is `0xc81c…3677` |
| 1 | 0.01 ETH sale with royalty, BuyAndClaim, buyer overpays 0.001 | RoyaltyNFT #1 owned by the wallet |
| 2 | Bid with 0.002, top-up 0.002, filled twice | |
| 3 | Resale: underlying listed at 0.008, its Actions token listed at 0.002, bought, then claimed | RoyaltyNFT #2 owned by the wallet |
| 4 | List at 0.005, `setAsk` 0.004, Buy, then Claim | TestNFT #3 owned by the wallet |
| 5 | Reserved Artwork palette, price 0.003, target value 0.001, `withdrawCredit` | |
| 6 | Cancel and release | TestNFT #4 back with the signer |
| 7 | Scores `claim`, `claimExecutedAction` | signer holds 1 Scores NFT |
| 8 | `expiringOnly`: an expiring sale (`0xc0a8…9ad4`, TestNFT #5); an inner sale (`0x3D80…672e`, TestNFT #6) sent 0.001 ETH; an outer sale (`0xaEE3…df70F`) of the inner order's Actions token | inner order holds 0.001 ETH |
| finish | `finalizeExpiry` and `release` on the expiring sale; `cancel` and `release` on the outer sale, which finalizes the inner one; `forwardSurplus` on the inner; `withdrawSurplus(signer, 0.001 ETH)` on the outer | TestNFT #5 and #6 back with the signer; expiring and inner state Expired, outer Cancelled; all three hold 0 ETH; the inner order's Actions token no longer exists (`ERC721NonexistentToken`) |

The first run stalled at nonce 6050 (`TestNFT.approve`, fee cap 498 wei against a base fee of about 640,000 wei). It was replaced at the same nonce with the same call at a 0.05 gwei cap (`0x65f84ac3a999209dec208fda681628c6ef7c2a43f34a55fbaa847680adc51b06`), the run resumed through step 7, and step 8, whose five-minute deadline had passed, ran again as `expiringOnly`. Pass `--with-gas-price` on Sepolia: Forge prices from a near-zero base fee that can rise a thousandfold within minutes.

## Executed records release addresses, 2026-12-02 (D517)

An executed order keeps its Actions token as a record (D517). Deployed on Sepolia from `main` `a85abb4` by `forge script script/Deploy.s.sol --rpc-url https://sepolia.gateway.tenderly.co --account ripe0x --broadcast --slow -g 750`, signer `0xCB43078C32423F5348Cab5885911C3B5faE217F9`, after a dry run from the same signer that planned the same seven transactions and addresses. All seven receipts succeeded; 79,908,712 gas in total at 10 wei. Read back on 2026-12-02: every contract has code of the locally built runtime size; the CREATE2 addresses match the ones computed from the local init code, and Market's on-chain init code equals the build byte for byte; `Market.actions`/`implementation`, `Actions.market`/`metadata`, `Order.market`/`actions`, `ExchangeAction.market`/`fees`/`actions`, `ReservedAction.market`, `ActionsMetadata.renderer` and `ActionsRenderer.actions`/`exchange`/`reserved` link as expected; `ActionsMetadata` admin `0xCB43…17F9`, not frozen; FeeConfig 100 bps to `0xD4ba…7e72`, admin `0xCB43…17F9`. All seven new contracts verified on Etherscan. Market verified only with the deploy's full 51-source compiler input: under via-IR its bytecode depends on the other sources in the compile, so `forge verify-contract`, which sends Market's 24 sources, does not match. Not deployed on mainnet.

| Contract | Address | Transaction | Block | Gas used |
| --- | --- | --- | --- | --- |
| ActionsMetadata | `0xE86c1AD2eCFb7CD5501d4F88Be5916C3A73BBeC3` | `0x6e16cbb8f8133878a0dbd18c512b8355e41c5d66bff4b160e20184fcc5519433` | 12,259,231 | 2,178,883 |
| Market (creates Order implementation `0x5d248d941a37b33e71828c2856B0945FC41df570` and Actions `0xc90Edc0616A3C6Bc588609dC5c90A4A19A46F427`) | `0x386f2362135191404232Dc871f81feEDa4ee2D4D` | `0x917ced79150a73df5dea003b7e2343ff033885fd6befbbd917068a1b1363052b` | 12,259,232 | 28,937,454 |
| ExchangeAction | `0x95d6723D88ce1968cab87139f6dA5DF9550c866C` | `0x54d3e607f11f7d203e4c61fbb5ee4e7939fe460b69e136909a7e907764a4bb50` | 12,259,233 | 23,469,726 |
| ReservedAction | `0x2Bbd7F87C3F8Bc095ed19C9De19d43886F3a5a30` | `0x5c57fed55697a31baec9c2e87a5214f5c0d11f8eb858f1a92c7a6a95a2df3d0f` | 12,259,234 | 8,426,866 |
| ActionsRenderer | `0xF1100C4Edf5773eCD6e8eCcB61F3B585495d857b` | `0xcef84f02255885cd3bd028e25faf27904e933535ba408b14a9376b54166ca268` | 12,259,235 | 16,750,036 |
| `ActionsMetadata.setRenderer` | | `0x0a3bbd2ac652e432772ad84b4b27454b38ae6c60cc817327673ff3183c06e56a` | 12,259,236 | 129,038 |
| `Actions.refreshMetadata` | | `0xe25389bf65b22117ea6d489cd9119d7bd58461883d33e58bfa7001c2d4a0e6e0` | 12,259,237 | 16,709 |

Reused, unchanged: FeeConfig `0xab7494a3Af234eEFC55C6de6D824A9c1ffc7B179`, FillVerifier `0x255445e486aFe67a7265470cfA802f0EcFb8c07B`, example Artwork `0x4B5fd42434f16198f6F2fDd0916E99150FB87a36`. No client manifest, indexer release or client port exists for these addresses yet.

## Sales release addresses, 2026-12-01 (D516, `sales-v1`)

Deployed on Sepolia from `main` `b8f882a` (source tree identical to `4192432`) by `forge script script/Deploy.s.sol --rpc-url https://sepolia.gateway.tenderly.co --account ripe0x --broadcast --slow -g 750`, signer `0xCB43078C32423F5348Cab5885911C3B5faE217F9`. All seven receipts succeeded; 78,771,362 gas in total at 10 wei. Read back: every runtime code hash matches the client manifest `deployments/sales-sepolia.json`; `Market.actions`, `Market.implementation`, `Actions.market`, `ExchangeAction.market`/`fees`/`actions`, `ReservedAction.market` and `ActionsMetadata.renderer` link as expected; FeeConfig 100 bps to `0xD4ba…7e72`, admin `0xCB43…17F9`. All seven new contracts verified on Etherscan. Not deployed on mainnet.

| Contract | Address | Transaction | Block | Gas used |
| --- | --- | --- | --- | --- |
| ActionsMetadata | `0x171E85A8Ac821Ea68E074469114B8d932C678e2C` | `0x516e3980ccf045b0a30bf70bee850983748275ee783b8eb899c563c6892d5044` | 12,252,706 | 2,178,883 |
| Market (creates Order implementation `0xb43275e62b144dbeb5F482c474a69E77B3EEB9b5` and Actions `0x7fE44988eE720c086d24FB03294bDC22832e2447`) | `0x32327f3ae9a71D67684F9B1C0DeDBa24527a9f3A` | `0x85d0c5b5f9285f26dc6d1ca9c32b67ca063de437698fd83ed332a0e82b71fb56` | 12,252,708 | 28,258,234 |
| ExchangeAction | `0xcCc28C9978F26b3fEA2Fe3af92A1755f90662cD3` | `0x9c6447dd2534bb8fc4cf6e39178bb98653cd61c0c9d6b51457d12eb515c77a43` | 12,252,709 | 23,727,800 |
| ReservedAction | `0xE2281aFd2Cfe08326A891ACa1C74e7729D32C236` | `0x4f49d91a14d6d37cdb9aba4f0daf412be3942b05a2b22985764f31e75a518bcb` | 12,252,710 | 8,426,866 |
| ActionsRenderer | `0xD3c38E0920d8a90f69e437dFE7445D3054D945a6` | `0x40d9253faf83f4a02c6e6974ddc8be03d2200be996047bb5f10d4de4e6c018c2` | 12,252,711 | 16,033,832 |
| `ActionsMetadata.setRenderer` | | `0x2c5b285c1269f920fc80dabdd8ff7624a0c65762a2b97545eca4d2dfad85e351` | 12,252,712 | 129,038 |
| `Actions.refreshMetadata` | | `0x4d58f18f05a81bc017f21fabc25bac658988d616fd42a6ed4d8dc827efdf0989` | 12,252,713 | 16,709 |

Reused, unchanged: FeeConfig `0xab7494a3Af234eEFC55C6de6D824A9c1ffc7B179`, FillVerifier `0x255445e486aFe67a7265470cfA802f0EcFb8c07B`, example Artwork `0x4B5fd42434f16198f6F2fDd0916E99150FB87a36`. Sepolia charges about 5 times Forge's gas model for contract creation, hence `-g 750`.

## Unified action candidate addresses, 2026-11-28 (D513)

Source: branch `claude/activation-pull` (commit recorded in STATUS.md). Salt `keccak256("market.actions.v1")`, standard CREATE2 deployer `0x4e59b44847b379578588920cA78FbF26c0B4956C`, FeeConfig admin `0xCB43078C32423F5348Cab5885911C3B5faE217F9`, fee recipient `0xD4ba7cA95f3983514DDa317C4428CDb8F59c7e72`. Computed by `forge script script/Deploy.s.sol` (simulation). **Deployed on Sepolia 2026-11-28** (blocks 12,233,732 to 12,233,733, signer `0xCB43078C32423F5348Cab5885911C3B5faE217F9`); all nine on-chain code hashes and all eleven contract links read back and match the client manifest. Not deployed on mainnet. These addresses run different code from every earlier table; never attach the new ABI (`onActivate`, `createAndActivateMany`) to an earlier address.

| Contract | Computed address | keccak of compiler runtime (immutables unfilled) |
| --- | --- | --- |
| Market | `0xeC1bFe59b151b1A0B60867C2B769040d25291f50` | `0x4593667301d3eb11a3e3da5ca288f695ff30799fde533d9fc7fe523dbd311366` |
| Order implementation (created by Market) | `0x2398B2C1288F9aF1d972681d232766bBB0c26198` | `0x0736b0345002aabae0cf24de3cf05cc055c7794dde64b124c7307c0f23c38c34` |
| Actions (created by Market) | `0xF30782E3965CAC7e4416934521d41F068FdEadBB` | `0x4de729239b833e4d542b0edb139549a856623ed6d7ffc2dcffc55e4c0d754e1b` |
| FeeConfig | `0xab7494a3Af234eEFC55C6de6D824A9c1ffc7B179` | `0xb22a316734ba058e071db380bef6d9da389f8ebbf771f14341eb65f7853fa3dd` |
| ExchangeAction | `0xb4e4548adF6389304A96E9578B909B96f9098021` | `0xf2e7c99400dbed91f39214970bb7716504961e7f70616b196d2c5ee7f04c814f` |
| CoveredNFTPurchase | `0x37C141730434Cd962c86367FeD39735566E1b7f7` | `0xffe50982e842d833543321b3dbb17d8a01819ebc7cb9b224d06ff6a4192f5409` |
| ReservedAction | `0xE0e06dAf674b188E285757c4cC695FfE23fa7acF` | `0xeb66c08278b38b8baa835d85301e5030a511e6b56f05bc6c7c91aaf6a64c5dbe` |
| AcquireAndExecute | `0xB91C31CBfE913499e78B7F0ebdD87fF7d78b7FA1` | `0x9d70edb4b8ba04a5f0986ae0ee0b65f24cd1d349f40a596c87d09fa27159bc7b` |
| FillVerifier | `0x255445e486aFe67a7265470cfA802f0EcFb8c07B` | `0x5c467510a657e1ae31365a293d1afc917aaa5a7e5fc5d2315c3160015d37734b` |

FeeConfig and FillVerifier are unchanged and already on Sepolia; the deploy script skips them.

Superseded by D513 (D512 candidate, deployed on Sepolia 2026-11-25 at blocks 12,211,840 to 12,211,844, still live there): Market `0x54c0c040d5197FEdE18fDc5A0De5196956553113`, Order implementation `0x17743de18585b9C52f2493751420e3a30a867034`, Actions `0xa51f16052f65684c2460e78D364C19fAEF090b55`, ExchangeAction `0x9Af710E45D873d82920056044D4cb165A213A9E9`, CoveredNFTPurchase `0x73416c9c0eD2F1e3c4dE1796fDdc10F46E10f027`, ReservedAction `0x7d7b12c86AcE74756F80134d71196a840a6bF88c`, AcquireAndExecute `0xecdf2023D9EF0a4177d3a565360156103529439a`.

Contracts with immutables have different onchain code hashes; the client generates those from a deployed local instance. `script/rehearse.sh` deploys the set and runs `script/ActionsLifecycle.s.sol` on a throwaway local Anvil. The earlier rights candidate and order-only tables below are historical.

Superseded by D512 (deployed on Sepolia 2026-11-25 at blocks 12,211,383 to 12,211,389, still live there): Market `0xE1a93Fae037fB7c609c17c88392d3BD24d4c9762`, Order implementation `0xC3052D0bc6130B6215EbC917cE2fF373ff23e96b`, Actions `0x63A21B9aB7A8eea6F40cE35a5F7173426A55f575`, ExchangeAction `0xE2dB9EcB01D48b3332302E189eA27DE8e6d05b46`, CoveredNFTPurchase `0x11A989E25B23D565D332469fa0Ceb06C171ca053`, ReservedAction `0x138294386660f95c5A61B5AF78A1c802322aB82b`, AcquireAndExecute `0xDFE0B731734BB27A80a229712b233c3B1431E00d`. FeeConfig and FillVerifier are unchanged and shared.

## Scripts

| Script | What it does | Sends transactions |
| --- | --- | --- |
| [`script/Deploy.s.sol`](../script/Deploy.s.sol) | `run()`: Market (which creates the Order implementation and Actions), FeeConfig, ExchangeAction, CoveredNFTPurchase, ReservedAction, AcquireAndExecute, FillVerifier through the standard CREATE2 deployer. `examples()`: the Artwork reservation target. Skips addresses already holding code. | Only with `--broadcast` |
| [`script/ActionsLifecycle.s.sol`](../script/ActionsLifecycle.s.sol) | Local simulated lifecycles: sale, bid, covered purchase with resale and atomic acquire, reserved Artwork change, recovery. | No public broadcast path |
| [`script/SepoliaLifecycle.s.sol`](../script/SepoliaLifecycle.s.sol) | `run()`: every flow against a deployed release, from the signer plus a `ControlledWallet`, ending with two sales that expire in five minutes. `expiringOnly(wallet, nft)`: that last step alone. `finish(expiring, inner, outer)`: after the deadline, expiry release, nested release, forward and withdraw. | Only with `--broadcast`; needs the metadata admin as signer |
| [`script/rehearse.sh`](../script/rehearse.sh) | Deploys `run()` and `examples()` on a throwaway Anvil (plain, or a fork of the RPC given) from Anvil's unlocked account, then runs the lifecycle simulation. | Only to the local node |

```bash
forge script script/Deploy.s.sol --rpc-url https://mainnet.gateway.tenderly.co --sender 0xCB43078C32423F5348Cab5885911C3B5faE217F9   # simulation only
```

```bash
script/rehearse.sh https://mainnet.gateway.tenderly.co
```

## Release path for the unified action candidate

Deploy only from an up-to-date `main`, with the Foundry keystore `ripe0x` (`--account ripe0x`) and Tenderly's public gateways. Never put a private key in a command, file or environment variable. Each public broadcast needs the owner's explicit approval immediately before it, with the decoded target, chain, signer, actions, value and gas shown.

| Gate | Status |
| --- | --- |
| Frozen candidate, whole suite, fork tests, invariants 1000 x 128, static analysis | Done at `45492b9` / `9f50355` (STATUS.md) |
| Merged to `main` | Done 2026-11-25, merge commit `c671b3c` |
| Owner-approved outcome numbers and one-screen economic scorecard | Draft in [RELEASE.md](RELEASE.md); needs owner approval |
| Independent external audit, findings resolved | Not done |
| Mainnet-fork rehearsal of `Deploy.run()` and lifecycle; read-only mainnet dry run | Done 2026-11-25, same addresses, 14,341,828 gas (STATUS.md) |
| Sepolia deployment with `ripe0x`, postflight readback of every address and relationship, real-transaction lifecycle, indexer and web against it, real wallet extension | Deployed and read back 2026-11-25 (start block 12,211,383; deploy with `-g 900`, see STATUS.md). Lifecycle, indexer, web and wallet not done |
| Mainnet deployment, readback, small-value canary lifecycle compared with the scorecard | Not done; needs owner approval |

Postflight for each deployment: code exists at every computed address; `Market.implementation()`, `Market.actions()`, `Actions.market()`, the Order implementation's `market()` and `actions()`, each action's `market()`, `ExchangeAction.fees()` and `actions()`, `AcquireAndExecute.market()`, `actions()`, `exchange()` and `covered()`; `FeeConfig.admin()`, `recipient()`, `feeBps()`; runtime code hashes match the client manifest. Record transaction hashes, blocks and gas here.

The core has no admin, caps or pause. A canary therefore limits only its own use (small orders by the owner); anyone can use the deployment at full size from its first block.

---

# Historical releases (superseded; not the current code)

Everything below describes earlier designs and their Sepolia releases. Their addresses, scripts and commands do not apply to the unified action contracts.

## Transferable rights candidate addresses (superseded)

Current compiled source: `cf7f48d8fae716740c59f882dcc2761497c2a63b`. All addresses below are computed candidates and remain undeployed publicly. The client rights manifests contain their runtime hashes and relationships; Sepolia startBlock is null.

| Contract | Current computed candidate |
| --- | --- |
| market | `0x5796242872BCAA3Fb0e16a4388c70f2e80aB966c` |
| orderImplementation | `0xaCbCDc61A784784a6290cFD03B4bE69276D25DE2` |
| rightImplementation | `0x6fBf0eB3B39e5841c5a42B78419585d079413C27` |
| rights | `0x342589F108327aF8809D02F52304852BF6C76382` |
| feeConfig | `0x89Af00fB84a9352408B8249e9cb8438533751783` |
| nftSale | `0x14EBFFd2Df1BF321dD782fE41D1c436805A6b7ad` |
| nftBid | `0xB2A1649B4DFD9f02cdc8bFEdeAa45a33F8b5C8e5` |
| coveredNFTPurchase | `0xE0eF13aD270d514580D01cEd6f5716A3D7B8B569` |
| fillVerifier | `0x84042d827d30DB1eF9cE21477ebb6c83CDB04430` |

### Superseded metadata-only candidate, 2026-11-17

The new `Market` creates an `Order` implementation, a `Right` implementation and canonical `Rights` ERC721. The supported deployment script also creates `CoveredNFTPurchase`, updated `NFTSale` and `NFTBid`, `FeeConfig` and `FillVerifier`; its `examples()` path adds `PaintAction` and `ReservedPaint`. **No redesigned address is deployed on Sepolia or mainnet.** Run `forge script script/Deploy.s.sol --rpc-url https://mainnet.gateway.tenderly.co` without `--broadcast` to calculate candidate addresses only after the final bytecode is frozen. The result may change with any source or compiler input change; do not use the old table as an address source.

`Market.rights()` and `Market.rightImplementation()` identify the canonical token and backing implementation. `Market.rightAddress(issuer, handler, configHash, deadline, residual, salt)` predicts an individual backing account; verify `Market.isRight(account)` before relying on it. `Rights.accountOf(tokenId)` authenticates a Market-created account. Each right publishes its config in `RightCreated`; its activation terms, deadline, state and residual beneficiary can be read from the account.

The previous metadata-only bytecode had these **superseded, computed, undeployed** candidate addresses. The client manifest records the exact source pin, runtime hashes and relationships. A documentation-only commit does not change these addresses.

| Contract | Computed candidate |
| --- | --- |
| market | `0x2EEd41b789fC4D812fB7d2b19a40FF21851Ada95` |
| orderImplementation | `0x5c6faF50236c460849314c302198Ed382E65f6Ee` |
| rightImplementation | `0x038E2C2b4448021525dd3EB0e3385b447e43e4e5` |
| rights | `0x7d3AB35412fF49921A60eAf921a1f6A3c5F83b5b` |
| feeConfig | `0xa4c8dC554170d3016aeC36441F5F465BbAb816B0` |
| nftSale | `0x60C4c83bB2EAdd73D2669dC180587FB4e4a9393C` |
| nftBid | `0xea19021Fd9d418874e146C1dA167C234D08f33f4` |
| coveredNFTPurchase | `0xe9f8bf0e002Ef25dCa9c5490186191aB93E2184c` |
| fillVerifier | `0x9e301ffeE4900D6e1436911c0eD5bDd6DF0499C0` |

### Rights candidate: Sepolia preparation and release gate

The current production source is frozen at `cf7f48d8fae716740c59f882dcc2761497c2a63b`, superseding metadata-only source `91b22d3`. The client pins the final protocol revision in `contracts/market` and records its exact commit, resulting addresses and runtime hashes in `deployments/rights-sepolia.json`. That manifest is a **candidate** with `startBlock: null`; its addresses are calculations, not a claim that code exists on Sepolia. `deployments/legacy-sepolia.json` remains the verified order-only production release at block 12,150,229. The client defaults to legacy on public Sepolia; selecting `rights-v1` does not make the candidate live. Regenerate the rights manifests only from the frozen source and inspect the diff; generation starts a private Anvil, not a public transaction.

1. Freeze the source and client revision. Verify the submodule points to the intended protocol commit, compiler settings, planned CREATE2 addresses, fee admin and recipient. Run the client `pnpm --filter @market/protocol gen`, then compare its rights manifests with the simulated deployment output. Never rewrite the legacy manifest from the new build.
2. Rehearse the *same* `Deploy.run()` path on a disposable local Sepolia fork. Check chain endpoint, the `ripe0x` signer identity, existing code at each predicted address, decoded constructor arguments, gas funding, receipts and post-state. Run a separate signer-specific Sepolia dry run after the build is warm, with no broadcast:

   ```bash
   forge script script/Deploy.s.sol:Deploy --sig 'run()' \
     --rpc-url https://sepolia.gateway.tenderly.co --account ripe0x
   ```

3. Compare the dry run to the candidate manifest. Confirm every predicted runtime code hash and relationship: `Market.implementation`, `Market.rightImplementation`, `Market.rights`, `Rights.market`, the Right implementation's Market/Rights bindings, `CoveredNFTPurchase.market`, `FeeConfig.market`, and each trading handler's `fees` and canonical rights collection. Confirm fee rate, fee recipient and admin. A partial deployment requires receipt and nonce reconciliation before any continuation.
4. **Stop for explicit owner authorization immediately before each public broadcast.** Present the actual target, Sepolia chain, `ripe0x` signer, decoded deployment actions, native value, gas estimate and consequence. The authorized broadcast would use the same script and signer with `--broadcast --slow --verify`; no such command has run for rights. After each receipt, read code hashes and relationships from chain and record transaction hashes, block numbers and gas. A failed verification service is separate from transaction success.
5. Only after those readbacks, set `deployments/rights-sepolia.json` to `status: "deployed"` with the actual Market deployment block. Start the rights indexer with `PONDER_RELEASE_ID=rights-v1`, `PONDER_CHAIN_ID=11155111`, an isolated `DATABASE_SCHEMA=market_rights_v1`, and the Tenderly public Sepolia RPC. Wait for `/api/status` to report the exact `deploymentId`, `releaseId`, chain ID, ready state and indexed head; verify right events and token ownership against chain. Keep the legacy indexer and `market_v1` schema intact.
6. Select the rights release in a separate web deployment using `NEXT_PUBLIC_MARKET_RELEASE=rights-v1` and `NEXT_PUBLIC_CHAIN_ID=11155111`, pointing to the isolated rights indexer. Verify the UI's runtime hash guard and a signed user walkthrough: issue and activate a covered right, list, buy, resell, exercise, release credits; cancel a separate listing, expire and recover another right. Inspect token and backing ownership, deadlines, ETH splits and receipts at each step. Preserve a working legacy URL and indexer while this candidate is evaluated. Public walkthrough transactions also need their own explicit owner authorization.

The signed local rehearsal is reproducible with `pnpm --filter @market/protocol rehearse:rights` in the client. Its `packages/protocol/evidence/rights-local.json` records 47 actual Anvil transactions at chain 31337, 46 successes and one intended reverted AtomicWallet issuance that left no created right or NFT deposit. The 0.2/0.3 ETH premium sales sent 0.198/0.297 ETH to their respective sellers and 0.005 ETH total trading fees; 1 ETH exercise credited 0.95 ETH proceeds and 0.05 ETH royalty. These are local receipts with nonzero gas prices, not Sepolia transactions. The protocol's Foundry lifecycle script below is a separate simulation.

## Historical order-only addresses (superseded for new rights)

## Addresses

The top-level contracts in the 2026-11-16 release used the standard CREATE2 deployer `0x4e59b44847b379578588920cA78FbF26c0B4956C` with salt `keccak256("market.v1")`; `Market` itself created the `Order` implementation. Their addresses depended on their bytecode and constructor arguments. **Any source change, including a comment, can change metadata and therefore an address.** The current `forge script script/Deploy.s.sol` prints new right-enabled addresses, not the historical table below. `foundry.toml` fixes remappings (`auto_detect_remappings = false`) because they affect metadata; before that fix, a checkout with OpenZeppelin's nested submodules compiled to different addresses (found 2026-11-10).

The 2026-11-16 order-only release used these addresses on Sepolia. They are **not** the current source's addresses. The creation-time core change (D306) had altered `Market`'s bytecode and the fee terms moved into `FeeConfig` (D309). The earlier addresses remain here solely for historical readback and reproduction of that deployment.

| Contract | Address | Constructor |
| --- | --- | --- |
| `Market` | `0x7c91e34703ae3E32812bad1f7251CD0976A31FD4`. Before D306: `0x8210144750E6237740bf71b819f87A834905445d` | none |
| `Order` implementation (created by Market) | `0x1c8Af1349Fa2b41903291675DCf5e9dfc2A8fB83`. Before: `0xB11Fb472aC4DCd74296A18b82195B2127A7e0f87` | none |
| `FeeConfig` | `0x9A181B2129540Df9502a30e08a4E4e34Cd7406fF` | `Market` address, `FEE_ADMIN`, `FEE_TO` (in `script/Deploy.s.sol`) |
| `NFTSale` | `0xfEf3a72600a453F82650343525751811120da2c8`. Before: `0x72649226f648d8a33f8eee78B71e5D9d9e18D9C7` | `FeeConfig` address |
| `NFTBid` | `0x8dbB30441bB0ca607bC17A3ea763C8f66B30017E`. Before: `0x0FeE65df72d3194b07235D275b60269E15FC1445` | `FeeConfig` address |
| `FillVerifier` (optional) | Unchanged: `0x9e301ffeE4900D6e1436911c0eD5bDd6DF0499C0` | none |

Example, deployed separately (`forge script script/Deploy.s.sol --sig "examples()"`), not part of the supported release:

| Contract | Address | Constructor |
| --- | --- | --- |
| `PaintAction` | `0x2e8341791F5c1c44313dd2c3e43dF6476756B237` | none |

The historical order-only deployment's orders are 149-byte ERC-1167 clones of their implementation. Their terms are the last 104 bytes of their code; read them with `owner()`, `handler()`, `handlerCodehash()` and `configHash()`. Their full config is in `Market.Created`.

## Deployment record

### Sepolia, 2026-11-06 (earlier candidate, PR #4 before the simplification review)

Signer `0xCB43078C32423F5348Cab5885911C3B5faE217F9`, the owner's account (confirmed by the owner on 2026-11-10). It is not recorded in any local keystore's address field. These transactions were missing from the documentation until 2026-11-10, which then said nothing had been broadcast. Transaction data read from Sepolia on 2026-11-10.

| Block | Nonce | Transaction | Result | Gas used | Contract deployed |
| --- | --- | --- | --- | --- | --- |
| 12,078,283 | 5832 | `0xc216fbee9d3b87b6aeac0f91deec301a9aa65002193f8f40917166f55f44a52e` | **Reverted** (out of gas, nothing deployed) | 750,254 | none |
| 12,078,304 | 5833 | `0x728d014dc1e88e3fc6b4454a57f8db805472d1bd06d93495b7c0c04cbe406c80` | Success | 5,683,482 | `Market` `0x8210…445d` and implementation `0xB11F…0f87` (current, Sourcify exact match) |
| 12,078,305 | 5834 | `0x1e617be2f4cd5f05fd66e3e16e1eb2440be4051c8f9b266e628cb5fc5ab98137` | Success | 4,631,969 | old `NFTSale` `0x5fBD07DfdC29Daf4f06410Bf09f6E6aab2e41d99` (obsolete: no S1 fix) |
| 12,078,306 | 5835 | `0x1e7227fbee745c29a4bd158a08ce9466795423d8be33d8cba531fb2533d82917` | Success | 5,517,086 | old `NFTBid` `0xdc069eEA8618fFBF21f0f0ccc8fB297505BDBe34` (obsolete) |
| 12,078,307 | 5836 | `0x7a8ee03ed8b5dfcb49d048223c8cee9e42f14c2a861a17d4fd9228d97161c888` | Success | 1,847,814 | `FillVerifier` `0x9e30…99C0` (current, Sourcify exact match) |
| 12,078,308 to 12,078,313 | 5837 to 5842 | `0x63c8e131…89d6`, `0xcb9dd00e…b678`, `0xd4f1f978…c9bd`, `0x765389ab…9ea0`, `0x2c3e5ef6…e787`, `0x2c82fcd3…1573` | Success | 2,729,820 to 567,402 | old `PaintAction`, `DutchAuction`, `TokenExchange`, `AcquisitionBid`, `RisingStrategy`, `CapitalShareStrategy` (all obsolete; the last four removed in D301) |

No lifecycle transactions followed from this account. The obsolete contracts cannot be removed; they have no owner and hold nothing, but `TokenExchange` and `AcquisitionBid` keep the approval-to-order pattern (A1). Do not use any address in this section except `Market`, the implementation and `FillVerifier`.

### Fee release, Sepolia, 2026-11-16

Deployed from code identical to `main` at `d6b2073` (the merge of PR #13): the owner ran the broadcast from the `feat/settable-fee` worktree at `58d83a2`, whose `src`, `handlers`, `periphery`, `script` and `foundry.toml` have no diff from `main`, and every address matched the dry run from `main`. Signer `ripe0x` (`0xCB43…17F9`), `https://sepolia.gateway.tenderly.co`, one broadcast of 4 transactions, 21,064,711 gas at about 0.51 gwei, 0.000000010760487326 ETH. `FillVerifier` was already deployed and skipped.

| Contract | Address | Transaction | Block | Gas | Verified |
| --- | --- | --- | --- | --- | --- |
| `Market` | `0x7c91e34703ae3E32812bad1f7251CD0976A31FD4` | [`0x387a6ddc…`](https://evm.now/tx/0x387a6ddc8ccc24f117796329a534f90b6cd88ac23b35366efba256dba614ae47?chainId=11155111) | 12,150,229 | 5,810,324 | Etherscan, Sourcify |
| `Order` implementation | `0x1c8Af1349Fa2b41903291675DCf5e9dfc2A8fB83` | same | 12,150,229 | | Etherscan, Sourcify |
| `FeeConfig` | `0x9A181B2129540Df9502a30e08a4E4e34Cd7406fF` | [`0xbc6b2ed1…`](https://evm.now/tx/0xbc6b2ed1ff5e3b668de461c4ac2b3fe2e989a22cf750af2dc49fe421d376e931?chainId=11155111) | 12,150,230 | 3,606,867 | Etherscan, Sourcify |
| `NFTSale` | `0xfEf3a72600a453F82650343525751811120da2c8` | [`0x02a1f378…`](https://evm.now/tx/0x02a1f378eec3387e7dccff2f8e17804ff66d5f640f731243af8a8ebd53f3a4f2?chainId=11155111) | 12,150,232 | 5,670,451 | Etherscan, Sourcify |
| `NFTBid` | `0x8dbB30441bB0ca607bC17A3ea763C8f66B30017E` | [`0x414e1052…`](https://evm.now/tx/0x414e105255574c52be75a10200566391654649ee86223d7f257b0d5a146cb018?chainId=11155111) | 12,150,233 | 5,977,069 | Etherscan, Sourcify |

Read back after the broadcast: runtime sizes 1,359, 2,133, 1,902, 3,520 and 3,718 bytes; `Market.implementation()` is the `Order` above; `FeeConfig` admin `0xCB43078C32423F5348Cab5885911C3B5faE217F9`, no pending admin, recipient `0xD4ba7cA95f3983514DDa317C4428CDb8F59c7e72`, `feeBps` 100, `MAX_FEE_BPS` 100, `market` the `Market` above; both handlers' `fees()` is this `FeeConfig`. Sourcify: exact match for all five. Etherscan: four verified in the broadcast; `NFTSale` failed because Etherscan had not indexed it yet and passed on a `forge verify-contract` rerun. `test/fork/SepoliaLive.t.sol` pins block 12,150,234 and runs against these contracts (STATUS.md).

### Arena on the fee release, Sepolia, 2026-11-16

`script/Arena.s.sol` (code identical to `main` at `d6b2073`), arena id 2, start `1794868140`, signer `ripe0x` (`0xCB43…17F9`), Tenderly gateway, each step dry-run first and read back after. Sale order `0xf1eD6996380e0875D8Fa6dC42922178B9081B41c`, bid order `0x5052eD8e7A5274573a73b68b27b42A36abf556a6`; `FeeConfig` locked both at 1%. All 31 transactions succeeded, 28,213,907 gas.

| Broadcast | Nonces | Blocks | Gas | Result |
| --- | --- | --- | --- | --- |
| `setup` | 5905 to 5923 | 12,150,281 to 12,150,299 | 26,168,376 | Parties, collection (5% royalty), matcher, adversary; falling sale and funded rising bid (0.012 ETH, 2 fills) |
| `attack` | 5924 | 12,150,315 | 691,002 | [`0x2600f8c6…`](https://evm.now/tx/0x2600f8c60f986b02f667113f513abc626067ccbb39e843d44297f65d4a616bb0?chainId=11155111): the same 15 attacks as the 2026-11-10 arena, all refused with the same errors (`NotAFill` ×4, `ERC721IncorrectOwner` ×2, `Unauthorized` ×6, `WrongConfig`, `Underpaid`, `OrderClosed`, `ERC721InsufficientApproval`) |
| `settle` | 5925, 5926 | 12,150,385, 12,150,386 | 1,044,305 | [`0xe0eb49e7…`](https://evm.now/tx/0xe0eb49e7a02adcd8277b4446a25955c5319bd36da83768a701ac514f8b2dfcbe?chainId=11155111): matcher buys token 1 from the sale and sells it into the bid; [`0xeb5354a4…`](https://evm.now/tx/0xeb5354a4d8c98eb4abab232f1092815a563eb87d2082b6223886c7094d0e5241?chainId=11155111): holder sells token 2 into the bid, its last fill, which closes it |
| `cleanup` | 5927 to 5935 | 12,150,430 to 12,150,438 | 310,224 | Closed bid's owner tries `transferFrom(holder, …)` (`ERC721InsufficientApproval`) and `NFTBid.onFill` (`NotAFill`), both refused; holder revokes; bid recovered; every party returns its ETH |

Payouts from the `Sold` and `Bought` events, in ETH:

| Trade | Price | Royalty 5% | Fee 1% | Seller |
| --- | --- | --- | --- | --- |
| Sale, token 1 to the matcher | 0.00358 | 0.000179 | 0.0000358 | 0.0033652 |
| Bid, token 1 from the matcher | 0.004853333333333333 | 0.000242666666666666 | 0.000048533333333333 | 0.004562133333333334 |
| Bid, token 2 from the holder | 0.00488 | 0.000244 | 0.0000488 | 0.0045872 |

Read back after cleanup: every arena contract and both orders hold 0 ETH. The fee recipient `0xD4ba…7e72` went from 0 to 0.000133133333333333 ETH, exactly the three fees. The signer's balance fell by 0.001184529648727723 ETH: that fee plus 0.00105139631539439 of gas (settle was sent at 1 gwei). The matcher kept 0.000982133333333334 of spread before sweeping it back.

### This release, Sepolia, 2026-11-10

Deployed from `main` at `865829a` (contract code identical to `v0.1.0-rc.1`) with the `ripe0x` keystore (`0xCB43…17F9`) through `https://sepolia.gateway.tenderly.co`, one confirmed broadcast at a time, each dry-run first and read back after. Gas price about 67 wei, so the whole sequence cost about 0.000000002 ETH in gas; the account's only real spend was 0.000300611 ETH of royalties to the lifecycle's fixed receiver.

| Contract | Address | Transaction | Block | Gas | Verified |
| --- | --- | --- | --- | --- | --- |
| `Market` (2026-11-06) | `0x8210144750E6237740bf71b819f87A834905445d` | [`0x728d014d…`](https://evm.now/tx/0x728d014dc1e88e3fc6b4454a57f8db805472d1bd06d93495b7c0c04cbe406c80?chainId=11155111) | 12,078,304 | 5,683,482 | Etherscan, Sourcify |
| `Order` implementation | `0xB11Fb472aC4DCd74296A18b82195B2127A7e0f87` | same | 12,078,304 | | Etherscan, Sourcify |
| `FillVerifier` (2026-11-06) | `0x9e301ffeE4900D6e1436911c0eD5bDd6DF0499C0` | [`0x7a8ee03e…`](https://evm.now/tx/0x7a8ee03ed8b5dfcb49d048223c8cee9e42f14c2a861a17d4fd9228d97161c888?chainId=11155111) | 12,078,307 | 1,847,814 | Etherscan, Sourcify |
| `NFTSale` | `0x72649226f648d8a33f8eee78B71e5D9d9e18D9C7` | [`0xc424a795…`](https://evm.now/tx/0xc424a7950f8348ebdf29b44a333e1373e0ab04be5d0cfbf93523bd9574b0f6d2?chainId=11155111) | 12,106,757 | 5,143,988 | Etherscan, Sourcify |
| `NFTBid` | `0x0FeE65df72d3194b07235D275b60269E15FC1445` | [`0xe2fb732d…`](https://evm.now/tx/0xe2fb732d967b5d18fa34c8819083366e366428d8af9459cdf8ff53114ba4c6ef?chainId=11155111) | 12,106,759 | 5,517,086 | Etherscan, Sourcify |
| `PaintAction` (example) | `0x2e8341791F5c1c44313dd2c3e43dF6476756B237` | [`0xc6ff1739…`](https://evm.now/tx/0xc6ff1739a593b61ab1882488475316378556fc2d98913c1523e7679dcda4c6cf?chainId=11155111) | 12,106,877 | 2,018,291 | Etherscan, Sourcify |

Lifecycle (`script/Lifecycle.s.sol`), 24 transactions, nonces 5846 to 5869, blocks 12,106,905 to 12,106,936, all successful, 17,031,189 gas; then `recover`, nonces 5870 and 5871. Read back after each:

| Step | Order | Result | Key transaction |
| --- | --- | --- | --- |
| Test collection, ERC2981 5% | `0xdf84FCfdF99E7330596dF611E24D1091283E0680` | Tokens 1 to 4 minted | [`0x84833eb3…`](https://evm.now/tx/0x84833eb36a387140b62d3461905f4e35ac13d91efcea04ff7159dda8f06a27dc?chainId=11155111) |
| Fixed-price sale, 0.002 ETH | `0xeb454891c38a45dd08379c41fe1e16aa3d82ba04` | Filled and closed; royalty paid; order holds nothing | [`0xc12aca74…`](https://evm.now/tx/0xc12aca7460b660b5f0430ebdebcda87e949bac0820108db3d6d393e8c6f18a42?chainId=11155111) |
| Falling sale, cancelled | `0xc605656e66d536b91aded9de72f37f6b93ae5a8a` | Closed; token 2 recovered by the owner through `execute` | [`0xd0420264…`](https://evm.now/tx/0xd0420264ad42392020d38d957517a8e2bf422b8caa4f02aa323cc232937e5e27?chainId=11155111) |
| Persistent rising bid, funded 0.004, topped up 0.003 | `0x4afaab884c903a220d8bd7abb2af20a5f33fd118` | Two fills, tokens 3 and 4 to the vault, approval revoked; then closed and 0.002987777777777779 ETH recovered, balance 0 | [`0x6feac3c2…`](https://evm.now/tx/0x6feac3c2cd55d102c18c765d646fadcdc73c3a8594a98edd7842423df107ddb0?chainId=11155111), recover [`0x13fc2e53…`](https://evm.now/tx/0x13fc2e5310cdefdc1a99df064d27c5a3a42b175dde199ebcbd26ae0c06878be5?chainId=11155111) |
| PaintAction, 0.001 ETH | `0x79b774a5deebc99ece38d30d204a1d473e38da8a` | Artwork `0x3aEE…5d0E` token 1 painted color 2; painter role resigned; order closed | [`0x18b5113a…`](https://evm.now/tx/0x18b5113ad345c966f0287b1cdf6597ee73db2176e7d7091cc6a5041caf62bc62?chainId=11155111) |

Verification note: `--verify` in the broadcast failed each time because Etherscan had not yet indexed the new code; rerunning `forge verify-contract` a minute later passed.

### Arena, Sepolia, 2026-11-10 to 2026-11-11

`script/Arena.s.sol` from `main` (PR #8, `9d0ebe9`), arena id 1, start `1794347604`, signer `ripe0x` (`0xCB43…17F9`), Tenderly gateway, each broadcast dry-run first and read back after. Separate contracts play seller, bidder, holder and royalty receiver (`artist`), so no role shares an address. All 29 transactions succeeded, 27,620,660 gas. The signer's balance fell by 0.000006411880960076 ETH, all gas; every arena contract and both orders end at 0 ETH.

| Broadcast | Nonces | Blocks | Gas | Result |
| --- | --- | --- | --- | --- |
| `setup` | 5872 to 5890 | 12,107,429 to 12,107,457 | 25,948,102 | Parties, `ArenaNFT` `0x9ab3…Fa40` (5% royalty to the artist), matcher, adversary and attack helpers; tokens 1 (seller), 2 and 3 (holder); falling sale `0x26c3dba049D6d6120405f532a31000F996494b4E` (0.01 to 0.001 ETH over 30 minutes) and funded rising bid `0x4968893dcBe9A7123Be8813A9FE3793f0CE0E0a1` (0.002 to 0.006 ETH, any token, 2 fills, 0.012 ETH); the holder approves `NFTBid` |
| `attack` | 5891 | 12,107,543 | 641,008 | [`0xf4d81a25…`](https://evm.now/tx/0xf4d81a251dbc5a53418572ddcc74e02e07e42554414e595d94227c82e51bb405?chainId=11155111): 15 attacks in one transaction, all refused (below) |
| `settle` | 5892, 5893 | 12,107,578, 12,107,579 | 783,604 | [`0x82b91f51…`](https://evm.now/tx/0x82b91f51e13b946ccb887a0316ccbc87885682e8758534b4020812a19cbfa90b?chainId=11155111): the independent matcher buys token 1 from the sale and sells it into the bid in one transaction; [`0xb7871b65…`](https://evm.now/tx/0xb7871b65fbe74f9c6f28a90017a462cb02cd270f9e5c4809a2ea04dadac4fb64?chainId=11155111): the holder sells token 2 into the bid, its last fill, which closes it |
| `cleanup` | 5894 to 5900 | 12,113,030 to 12,113,037 | 247,946 | The closed bid's owner tries to take the holder's token 3 (refused, below); the holder revokes its approval; every party and the adversary return their ETH |

Attacks, each recorded by an `Attempt` event with its revert data:

| # | Attack | Refused with |
| --- | --- | --- |
| 1 | `NFTSale.onFill` called directly | `NotAFill` |
| 2 | `NFTBid.onFill` called directly, naming the holder | `NotAFill` |
| 3 | Counterfeit order makes `NFTSale` announce a `Sold` (S1) | `NotAFill` |
| 4 | Closed rogue clone of the bid uses the holder's approval to `NFTBid` | `NotAFill` |
| 5 | Funded rogue clone filled for the holder's token | `ERC721IncorrectOwner` |
| 6 | Live bid filled naming the holder's token | `ERC721IncorrectOwner` |
| 7 | `execute` on someone else's active sale | `Unauthorized` |
| 8 | `close` someone else's sale | `Unauthorized` |
| 9 | Fill a sale with tampered config | `WrongConfig` |
| 10 | Underpay a live sale | `Underpaid` |
| 11 | Hostile handler reaches the live bid | `Unauthorized` |
| 12 | `execute` on the `Order` implementation | `Unauthorized` |
| 13 | Fill a closed order | `OrderClosed` |
| 14 | `execute` a closed order as non-owner | `Unauthorized` |
| 15 | Pull the holder's token directly | `ERC721InsufficientApproval` |
| 16 | Closed bid's owner `execute`s `transferFrom(holder, …, 3)` (cleanup, [`0xcf8b8e29…`](https://evm.now/tx/0xcf8b8e29349cacb2d0983d96a0e83305ebfa0963919030043080b29a02c3bfdf?chainId=11155111)) | `ERC721InsufficientApproval` |
| 17 | Closed bid's owner `execute`s `NFTBid.onFill` for token 3 (cleanup, [`0xb3e5d77c…`](https://evm.now/tx/0xb3e5d77ce37fca041a2a0755b213f911eb89aa7a03ba94cb9df828f0bb21ac02?chainId=11155111)) | `NotAFill` |

Settlement ran after both schedules ended: ask 0.001 ETH, bid 0.006 ETH per token. Read back at block 12,107,579:

| Account | ETH change | From |
| --- | --- | --- |
| Seller | +0.00095 | Ask less 5% royalty |
| Holder | +0.0057 | Bid less 5% royalty |
| Artist | +0.00065 | Royalties on all three payments |
| Matcher, to the signer | +0.0047 | Spread; overpayment of 0.00114 refunded |
| Bid order | −0.012 | Two fills; empty and closed |

The four gains sum to 0.012 ETH. Tokens 1 and 2 belong to the bidder, token 3 to the holder; both orders are closed. After cleanup: holder's approval to `NFTBid` false, all balances 0. The same flows and attacks pass against forked Sepolia state in `test/fork/SepoliaLive.t.sol` (block 12,107,304, 6 tests).

## Focused improvement candidate, 2026-11-18

The compiled production source is `cf7f48d8fae716740c59f882dcc2761497c2a63b`. The client pins complete protocol revision `c211808cf3dd6ed36f41e92d885e6f866a4b9436`, which includes the final historical fork-test repair and these unchanged production files. Later documentation commits do not alter its bytecode. Comments changed Solidity metadata and deterministic addresses. The prior rights candidate is superseded and remains undeployed. New Market candidate: `0x5796242872BCAA3Fb0e16a4388c70f2e80aB966c`. The full computed address/hash table is in [the verification record](verification/2026-11-18-improvements.md); the client machine-readable rights manifests carry this source pin and separate local/candidate status. Sepolia candidate startBlock remains null.

Use the existing same-signer Deploy.s.sol simulation, verification and postflight relationship runbook above with this final pin. Preserve the legacy deployment and its indexer schema. The updated local signed rehearsal uses the same deployment path and records 56 transactions, both listing/right expiry cases, actual payment release and manual-config recovery after burn. Public deployment, hosted indexer setup, cutover and real-asset transactions require separate authorization.
