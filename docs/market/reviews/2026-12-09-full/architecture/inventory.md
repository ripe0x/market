# Architecture review input inventory

This is a byte inventory of the files and excerpts considered by this workstream. Full source, selected assertions, declaration only inspection and unreviewed helper inventory are distinguished below. Hashing a file does not mean its entire contents were reviewed. Paths are relative to the repository named in `inventory.json`.

Frozen implementation: `cd285bd99e5b248246a61783df9bbe0ff0d9ec08`. Frozen tree: `623e181af53a5ffca1a2c8098612205a683bcc34`. Observed documentation HEAD: `f56a3be7ff0313280e394a9dd2d11619f0db9b66`.

All 39 canonical, renderer, example and market script files match the frozen implementation bytes. There are 32 canonical Solidity files. No tests or scripts were executed.

| File | SHA256 | Scope and coverage |
| --- | --- | --- |
| `CLAUDE.md` | `99f0b2acab3460082fc433c4132fd6776a3bc3d8b8ad895c9aac403b47c9c1d8` | instructions, requirements and specification. Full document read; OWNER later R37 and R38 additions reread |
| `OWNER-REQUIREMENTS.md` | `8a77fd9906cc634f023e538cd2e0a522fc403fa3479830502108f75e74a23d2d` | instructions, requirements and specification. Full document read; OWNER later R37 and R38 additions reread |
| `README.md` | `d1db97ee67f98b14e8eefffe4113d28e6970daced9ff81b672844274696a5773` | instructions, requirements and specification. Full document read; OWNER later R37 and R38 additions reread |
| `contracts/ActionAccount.sol` | `09739f13fe94100686132d9b65ac4a3bb6b0bd020635efc70944fb1acac66455` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/ActionMetadata.sol` | `5ff887ef3061e9ecf5135adba437e4ce4faf5a32936d7ae52088418244a09264` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/BoundedCall.sol` | `b4d31c563e01ea75a94f007016207a7b82f61b439d3fbf6aadee1339239507d5` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/IActionModule.sol` | `5680f2c71096645165a8990492d23f0557736e08de7ef91e22ea8dfc252fcc27` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/IMarket.sol` | `41d425b566afb3aa358b399e227b06382b71ffedec75e6aeacb9fdffa40ffff1` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/IOfferMarket.sol` | `c51c48bd07e4536c2017b1b5b7a1b1aa2ee61acbd2fb5504ed4e7451548be58b` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/IOfferModule.sol` | `a2e7a24d3c471b2097cc39ae8a621e743bea323612e15ce081c4b2d8f5cbd960` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/Market.sol` | `bfea60c8bc9788894da3d8f13841b238326d1fce5b99db0fac416f1face48c10` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/MarketTypes.sol` | `970878a84a8000008623a7d62a3bc6d44b096b23a6c8152a357d333f9b78be1b` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/OfferAccount.sol` | `3869bebf119df570be2ade5fb721ec07b9f799fe88649cd0df8b6fdd45235d9c` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/PayoutRelay.sol` | `16d274f7443467a74e855ec775a09a21ef36f2b39f4cca470aafaad9f395fdb3` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/actions/ActionBase.sol` | `d9d6e5d91ba7a75d1701c6120d572dca17eae022cd48e24bf3f25fe425e10675` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/actions/NFTBidAction.sol` | `c78751ec08d5aab78ac76b2e46741a8c4e280a22ff8d82962f4d9add2d01f288` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/actions/NFTDeliveryAction.sol` | `2edb6ab48a9abfd0df357ac904aad1aca33031ccaaf0b7ff3e63afeecb978c8e` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/actions/NFTFeeRights.sol` | `9a86733059f6e1e10b123b58bca9f7efda429904cd0431e5fc3cddef326ebdce` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/actions/NFTTradeBase.sol` | `ffcee1d2765ca391f40e51f0cd9249a62169e3c2e40658bb380ce7f2a442cbeb` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/actions/ReservedAction.sol` | `7f2f6f904135e845c8b2344b7c3d8002c92c191e0e7b30fb439f2adeb6b86606` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/interfaces/IAccountMetadata.sol` | `05df16f467eeacdda9aed4d16f3733d8b24eca77f6f4dc8f3fc46b16ef718ac2` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/interfaces/IActionAccount.sol` | `c3253b829dde434fde27a17940ce88be9c01d24f3e01fdb039c31c64e88c557a` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/interfaces/IMarketPublic.sol` | `97bf327d4141a7a4ae8382cefec76f0d8db49e350556c5c96a4ff5f029d14aa8` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/interfaces/INFTBidOffer.sol` | `7cdb1269f61048e708f9a98fcd6f7fc66177ff3f05b9f1314d5f290798d83e6c` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/interfaces/INFTFeePolicy.sol` | `dcc52c45adf3f425b7c2f6e6d4cffbe26a7eff80b205a002bdebca05d0433b42` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/interfaces/IOfferAccount.sol` | `1d759cfe79e37e9b7652bf730a2a5e0ce8cfede8329d1f1b4768c490a27548e2` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/metadata/ActionsRenderer.sol` | `33e17c4920246266538c89c6cfc10783779f5f8aafd6e58ea6e32d7772150379` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/metadata/IAddressArtwork.sol` | `b470ca6cb2ceb30e5360ed22ca85a9ab3d269b3dde50875648277a7772802ea5` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/nft/NFTTradeEconomics.sol` | `6afcb33ea747d4433dc8afe239b5b8ab807c47d066efd09f99b49cc13b9a1901` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/offers/NFTBidOffer.sol` | `bc52ca489a6066819eca0c9251a8115c3183472a06e21f36527850a7d9fa832d` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/offers/OfferBase.sol` | `a6833d4632269e1af0685cef0cf3aef4886923cb62f9270fbdac51ba48deca8a` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/reservations/IReservedActionConsent.sol` | `075d91f5d250e668c33fa0399997c8dfea2aaec269f43e0846d148c455923793` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/reservations/IReservedActionDiscovery.sol` | `2e7307a309d5a85c63cd609739d5215f7f6f1e7b38a579d95199ccd00067980e` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/reservations/IReservedActionTarget.sol` | `1e2f095dfaab1cb2cd44cc594c80ae52eee75fc57f7d4149ff7b08fc9bdeb635` | canonical Solidity source. Full source read before substantive requirements documents |
| `contracts/reservations/ReservedActionTarget.sol` | `38b0cac75af1c377f1730ef5862376154e0fe332723ecee6fed1669a862be2ed` | canonical Solidity source. Full source read before substantive requirements documents |
| `docs/DECISIONS.md` | `56bcabbd7c2209be2539c07d6cc8c0752d760326294bf79fba72874937a30bf3` | design decisions. Current decisions D601 through D637 and lines 1 to 110 read; selected historical standard and clone keyword matches consulted; not a full historical review |
| `docs/market/FEE_RIGHTS.md` | `238149edfc12dc07ecdaff86d12707e22a165f05f63e70a12598732485d77d02` | instructions, requirements and specification. Full document read; OWNER later R37 and R38 additions reread |
| `docs/market/OFFERS.md` | `5a7ff60a72acb8d4c06f46f2cd2726b6bbe81e667792cc6be44f508ab9d83d40` | instructions, requirements and specification. Full document read; OWNER later R37 and R38 additions reread |
| `docs/market/README.md` | `b15220b7816d20e0d84414bb7451404e9b61b3701549eefb12739d420cc98e13` | instructions, requirements and specification. Full document read; OWNER later R37 and R38 additions reread |
| `docs/market/SPEC.md` | `f131143ff4b765a88187764f257d72a16167321064a93e1f51009bfae2eae709` | instructions, requirements and specification. Full document read; OWNER later R37 and R38 additions reread |
| `docs/market/STANDARDS.md` | `c2b36bda279e5f5bc44895ef42d396384f76130d489dd1c2553594738f8f667f` | root standards synthesis. Full document read after independent source model; corroborating root synthesis, not independent official specification verification |
| `examples/market/ReservedSwitchConsumer.sol` | `b7c752067575cd6f021367509a742d9deee7f46aa42835b51c67a9d7593ff006` | example integration. Full source read |
| `examples/market/ReservedSwitchboard.sol` | `56f5588e302b8dff8f49a89273d6d3788fa0011a1c5314592da09d22f0504b2c` | example integration. Full source read |
| `foundry.toml` | `fec453ed940230f7f3f0046f993191bfd76dde31dcbb9ab01c6730695ebd00fe` | instructions, requirements and specification. Full document read; OWNER later R37 and R38 additions reread |
| `lib/openzeppelin-contracts/contracts/proxy/Clones.sol` | `06c768a2b794ea59dd6d6c1bfe33cf5098a4a8921aec14cf066576a2bffafce6` | pinned dependency excerpt. Lines 140 to 183 and 245 to 285; clone API keyword matches; not a complete dependency audit |
| `lib/openzeppelin-contracts/contracts/token/ERC721/ERC721.sol` | `ef8e2398c78851bd2ec12bc48d923058c557889d5a3d5ee4919c17ff0fb3517e` | pinned dependency excerpt. Lines 120 to 165 and 235 to 310; not a complete dependency audit |
| `periphery/RepriseRenderer.sol` | `fced934aa7c8b059ba12f7b77ac07e466167c92562a31aa08f6027b4906c6fa8` | required artwork periphery. Full source read; architectural isolation and bounds considered, no visual parity or gas measurement |
| `script/market/Deploy.s.sol` | `2b4e892aa7fa825e5145e48875affe55c8ac692346676ddc991e31da460d3f4d` | deployment and evidence semantics. Full source read; no script execution or runner preparation |
| `script/market/LocalLifecycle.s.sol` | `c61b9e1edaa2f2f4248305133620af3f22b5db71eb860f011bde1869d857f67f` | deployment and evidence semantics. Full source read; no script execution or runner preparation |
| `script/market/Measure.s.sol` | `1b2668813ae1da29b9a78d4188a865be3ba347e935d07e4e9dec8c36381d3f83` | deployment and evidence semantics. Full source read; no script execution or runner preparation |
| `script/market/release_evidence.py` | `29f45543cac133920583b8152af38c709bf0f71b38096cef0415ef84e4829f3d` | deployment and evidence semantics. Full source read; no script execution or runner preparation |
| `test/market/Core.t.sol` | `81d58c948dd81ccc217fe5153ebb3c35101afed84364fb442ea38372ec5da90d` | acceptance test source, not executed. Bodies at lines 36 to 152, 252 to 432, 481 to 552, 703 to 734; test declaration names elsewhere |
| `test/market/FeeRights.t.sol` | `feeddeb3ec3275c54d58f86321e4e85347887cbda63c3b48ec7896c89e729134` | acceptance test source, not executed. Bodies at lines 85 to 442; test declaration names elsewhere |
| `test/market/FeeSnapshots.t.sol` | `54624095b9432a8a1b69df74d5c8b70ec717151a6559de666f058af5c344c179` | acceptance test source, not executed. Bodies at lines 90 to 287; test declaration names elsewhere |
| `test/market/Integration.t.sol` | `5e1555707faf6cb1ffdd6f47115c80371db6d8de9f4e7053a83e049756e48090` | acceptance test source, not executed. Full source read |
| `test/market/Invariant.t.sol` | `8906e9d2071c6f4a3c0b8f42c90716f8e095d68de8626befb01074a1d447a03a` | acceptance test source, not executed. Test and invariant declaration names only; bodies not reviewed by this architecture workstream |
| `test/market/MarketLedger.t.sol` | `f1250bb612d82b7654a2f81e216b8ca716101591950079c6bea4dae6ad8b6a12` | acceptance test source, not executed. Bodies at lines 213 to 300 and 407 to 483; test declaration names elsewhere |
| `test/market/Modules.t.sol` | `c52295ae7cfc8f067f9123ed76d80ebdb29f4e9ab71ddbe1f1fed9c11b3758e5` | acceptance test source, not executed. Test and invariant declaration names only; bodies not reviewed by this architecture workstream |
| `test/market/OfferCalls.t.sol` | `64f297843bbb9bf3603cd0452f508c9136393b52317d99cd961ac436cce90e50` | acceptance test source, not executed. Test and invariant declaration names only; bodies not reviewed by this architecture workstream |
| `test/market/OfferInvariant.t.sol` | `cda135eb6f9066dc750218be2e7256aa36b330ccd5b476d88e724bf4eecad53f` | acceptance test source, not executed. Test and invariant declaration names only; bodies not reviewed by this architecture workstream |
| `test/market/Offers.t.sol` | `48ff4989fa86d13bb299a64ac5efcd25eca531b5d7de307dcc96b0f19fb87779` | acceptance test source, not executed. Bodies at lines 63 to 266 and 390 to 520; test declaration names elsewhere |
| `test/market/RepriseMetadata.t.sol` | `f7da888113a42984946d0ec03501f50d6687d3950ce88e7c101c8b4c543edf05` | acceptance test source, not executed. Test and invariant declaration names only; bodies not reviewed by this architecture workstream |
| `test/market/ReservationConsent.t.sol` | `b6cb3ddce34f088630e2366b185d500ed0b0531827ef6f414abf200e5e3b89f0` | acceptance test source, not executed. Test and invariant declaration names only; bodies not reviewed by this architecture workstream |
| `test/market/ReservationSale.t.sol` | `585cdf9116f49bc3ed473eed8241d6770d20a4f8b580c0a884da60aa886888fa` | acceptance test source, not executed. Test and invariant declaration names only; bodies not reviewed by this architecture workstream |
| `test/market/helpers/CoreFixtures.sol` | `a60ece1ef02849c72db13b202fac676995fdd26135dc01df77e342065e7801e5` | test helper source, not executed. Filename inventory only; source bodies not reviewed by this workstream |
| `test/market/helpers/OfferConsumer.sol` | `e5fe558171910fbc04d425e7164deef0e3e72a4cb6488baffbe65b0ede9f9c5e` | test helper source, not executed. Full source read |
| `test/market/helpers/OfferFixtures.sol` | `4d6cf1d76666e960209ff408c07b60c5cce2f0ef60da5654eaac106adf5f4106` | test helper source, not executed. Filename inventory only; source bodies not reviewed by this workstream |
| `test/market/helpers/ReservationPostconditionFixtures.sol` | `69f229d18d32da5a5ef912ce77c38b60334d69a7fe6c9a05a68ddf4db9f6ba70` | test helper source, not executed. Filename inventory only; source bodies not reviewed by this workstream |
| `test/market/helpers/StaticFeePolicy.sol` | `67cac1b5baa577460609da2e9ed890e8fe30f0b4ca4cfcdc90710e850d1fdbef` | test helper source, not executed. Filename inventory only; source bodies not reviewed by this workstream |
