# Completion and acceptance checks

## Artwork identity

1. Verify the package and approved source hashes before implementation. Keep the approved reference files unchanged throughout the port.
2. Execute the compiled renderer in a local EVM against every address and treatment in `fixtures/golden.jsonl`. Compare complete SVG bytes to the expected strings. Use `tools/oracle.cjs` for additional differential cases and native SVG recovery of contract outputs.
3. Include the numeric regression cases. Verify rest lengths, positions, anchor and bridge selection, source tones and final serialized output. A visually imperceptible difference still fails parity.
4. Check every original address bit, leading zeroes, repeated bytes, every opening byte, silence extremes, tone boundaries, color threshold values and first encountered color ordering. The supplied corpus covers concrete cases and should be extended for any new boundary introduced by the Solidity implementation.
5. Check determinism across repeated calls, sender, block timestamp and chain context. The same subject must produce the same canonical SVG through both Action and Score metadata adapters.
6. Prove or conservatively bound loops, rectangle count, buffer capacity and output size. Inspect all assembly memory writes. Record fixture maxima separately from a universal bound.
7. Measure compiler and optimizer configuration, runtime bytecode size, constructor cost, isolated render gas and full token URI cost including nested Base64 and return data. State which calls are warm or cold and which overhead is included. Historical renderer gas reports do not apply.

## Wallet claim checks

1. A direct EOA claim mints the subject's unique token to its chosen nonzero recipient.
2. A direct deployed contract wallet claim and a valid ERC1271 signed claim work through the intended paths.
3. Invalid, revoked, malformed, expired and replayed signatures fail.
4. Wrong chain, wrong collection, wrong subject and substituted recipient fail.
5. Wallet and archive authorizations cannot be substituted for one another.
6. Zero subject minting, zero recipients, duplicate claims and out of range token IDs fail without corrupting state.
7. A rejected safe receiver reverts the whole claim and preserves eligibility and nonce state. Reentrant receiver behavior cannot duplicate a Score.
8. Transfers change ownership while retaining subject and exact SVG. A Score conveys no Action execution authority.

## Action reservation and archive checks

1. Existing and newly recognized Actions are excluded from ordinary claims.
2. A malicious constructor, initializer or callback cannot claim the action address before reservation becomes effective.
3. An action subject cannot bypass reservation through a direct call or a valid ERC1271 signature.
4. Arbitrary callers cannot reserve unrelated wallets.
5. Successful execution consumes the Action and records the correct beneficiary once.
6. Approved operator and relayer execution preserve the rightful holder's archive entitlement.
7. Failed execution rolls back asset movement, burn and entitlement atomically.
8. Callback transfers and reentrancy cannot redirect the beneficiary or produce duplicate entitlement.
9. Cancellation, expiration and unrelated burn paths create no execution archive and never release the permanent reservation.
10. The recorded beneficiary can claim directly or through an archive specific authorization that fixes the recipient.
11. A rejected archive receiver leaves the claim available. A second or reentrant claim cannot mint a duplicate.
12. Action execution remains independent of the Scores contract, its mint state and receiver behavior. Exercise the real execution paths with Scores absent or otherwise unable to mint.
13. For Actions using this approved renderer, the archive's canonical image is byte identical to the image before execution. The burned Action's original token URI and ownership behavior remains consistent with the target protocol. Preserve legacy artwork and report any actual legacy archive compatibility issue separately.

## Metadata and interface checks

1. Decode returned token URI data into valid JSON, then decode its image URI into the exact SVG. Verify escaping for any user controlled action strings and names.
2. Verify required token existence checks, supported interfaces, zero padding of subject addresses, renderer version and provenance attributes.
3. Verify action state refresh using the repository's actual events and metadata behavior. Do not add image changes for action type or expiration.
4. Inspect representative outputs in the target browser and metadata viewer. Test actual marketplace ingestion when the required deployment and access exist. Report marketplace verification as pending when it has not actually run.

## Frontend and export checks

1. Preview any address, load deterministic batches, compare the exact saved reference, and switch neutral, canonical, black on white and white on black.
2. Show correct claim eligibility, current ownership and transaction states for ordinary and contract wallets. Handle rejection, wrong network, reverts and a claim completed by another transaction.
3. Show archive eligibility only after confirmed success and keep execution separate from archive minting.
4. Export native SVG and reimport it to recover the same subject and reproduce the complete image.
5. Play and stop the approved event mapping after a user gesture. Preserve visible pauses and deterministic note timing.
6. Decode an actual exported PNG and verify 1600 by 2240 dimensions.
7. Decode every frame of an actual 100 frame GIF. Verify 1600 by 2240 dimensions, 200 milliseconds per frame, infinite repeat and pixel agreement with the expected palette raster. Verify progress and cancellation without retaining all full size raw frames at once.

## Release report

Deliver changed files and their purpose, the exact renderer identity, compiled contract artifacts and interfaces, deployment scripts, measured costs, verification commands and results, any migration consequences, and remaining external checks. Separate the completed reference generator, completed Solidity port, actual protocol integration, frontend verification, marketplace ingestion and chain deployment. A plan for a test is not a passing test.

If a real protocol constraint blocks a component, deliver the completed independent work and identify the exact missing invariant. Avoid claiming full completion from mocked lifecycle tests when the actual protocol path remains untested.
