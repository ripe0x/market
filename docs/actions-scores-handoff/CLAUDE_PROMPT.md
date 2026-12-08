Implement the approved Actions and Scores system in this repository. The complete handoff is in `docs/actions-scores-handoff`. If the folder was placed elsewhere, locate its `START_HERE.md` and use that path. Preserve this repository's existing instructions and conventions.

The artwork is approved. Carry this through contracts, metadata, the existing application, tests and deployment preparation. Do not stop at a plan, scaffold or another visual prototype.

Read `START_HERE.md`, `RELEASE.json` and every document under `spec/`. Run the supplied package verification before changing integration code. Inspect the actual Actions contracts, action factory or registry, execution and burn paths, metadata pipeline, deployment configuration, account validation and frontend. Write a concise map of the integration points you find, then implement against those real interfaces.

1. Port the approved renderer to Solidity.

Use `reference/phrase-engine.js`, version `shared-phrases-0.1.0`, and its frozen `reference/score-engine.js` dependency as the exact reference. Preserve the bars, spacing, recurring phrases, rests, colors, margins, address encoding and serialization. Use the canonical treatment for token metadata. Keep action type, holder, expiration and chain ID from changing the image.

Read `spec/NUMERIC_PORT.md` before choosing fixed point arithmetic. The approved JavaScript has rounding boundaries that a naive rational conversion can change. Preserve its outputs with the supplied compatibility evidence and tests. Compare actual local EVM SVG bytes against `fixtures/golden.jsonl` and the oracle. Never adjust the approved generator or expected fixtures to make a contract test pass.

The historical Solidity source in `reuse/` is reference material only. Build a bounded implementation appropriate for onchain generation, and measure runtime size, render gas, SVG size and complete token URI cost. Optimize implementation while keeping the artwork fixed.

2. Integrate existing Actions.

Render each Action's unique action address through the shared immutable renderer. Preserve the protocol's current transfer, execution, authorization and burn semantics. Successful execution still consumes the Action. Keep action data in JSON metadata and leave the SVG free of labels or additional marks. Preserve established artwork for any already deployed tokens unless an actual migration has been authorized.

3. Implement permanent Scores for addresses.

Use `uint256(uint160(subject))` as the Score token ID, with one Score per subject in this deployed collection. The subject controls its initial claim and recipient. Support direct wallet claims and authenticated signed claims, including deployed contract wallets through the repository's appropriate signature validator. Bind signatures to their purpose, subject, recipient, nonce, deadline, chain and destination collection. Transfers change ownership without changing the subject or artwork.

Anyone may preview an address. Preview access grants no right to mint another address's Score. Add no new mint fee or Score burn function.

4. Implement optional Action archives.

Recognized action addresses must be reserved from ordinary wallet claims before any constructor, initializer or callback could claim their Score. Use the real trusted action registry or factory, including recognition of existing Actions.

Successful execution records the rightful consumed Action holder as the archive beneficiary. An operator, relayer or transaction sender must not capture that entitlement. Cancellation, expiration and unrelated burns create no execution archive.

Provide a separate archive claim, authorized by the recorded beneficiary, that mints the permanent Score of the action address to the chosen recipient. Action execution must remain independent of Score minting and receiver hooks. Reverted execution or a rejected safe mint must preserve the correct eligibility. Use the lifecycle and authorization tests in `spec/ACCEPTANCE.md`.

5. Finish the application and release work.

Integrate preview, self claim, eligible archive claim, already minted ownership and clear transaction states into the existing application. Preserve playback from the approved event mapping, native SVG recovery, all four explorer treatments, PNG export at 1600 by 2240, and the 100 frame GIF at the same size with 200 milliseconds per frame and infinite repeat. Keep music offchain and the onchain image fully self contained.

Run the contract parity, lifecycle, signature, metadata and frontend checks. Prepare deployment and verification scripts using this repository's existing tooling. Report the exact renderer version, completed tests, measured contract costs, changed files, remaining external checks and any migration implications. Distinguish local EVM validation from marketplace ingestion and an actual chain deployment.

Proceed autonomously through implementation, local testing and fixes. Do not broadcast transactions or change existing token artwork beyond the repository's established authorization. If a real protocol constraint blocks part of the integration, complete the safe independent work and identify the precise missing invariant or decision. Do not substitute mock production behavior or weaken a requirement to make the task appear complete.
