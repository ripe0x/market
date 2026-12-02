# Actions token card directions (design phase)

Design exploration for the next `ActionsRenderer`. No Solidity is changed here.

`render.py` writes, for each direction and state, the exact SVG string a Solidity renderer
would return, plus the proposed metadata JSON. It mirrors Solidity: integer math only,
`toString`-style helpers (`_eth`, `_left`, `_short` as in today's renderer), integer HSL to hex,
and `keccak256(abi.encodePacked(address))` for identity. Run it with plain Python 3:

```bash
python3 design/actions-cards/render.py
```

Output in `out/`: `<direction>/<state>.svg`, `metadata/<state>.json`, and `report.json` (SVG
bytes, estimated tokenURI gas, lowest text contrast per card and across a hue sweep).

## Directions

`today` (port of the deployed renderer, used for calibration), `instrument`, `aurora`, `seal`,
`terminal`, `poster`.

## States and sample data

Listing states use the real Sepolia order `0xDfDbeDCF44bc1E69fb4FD9Bd892bdEb66394fA81`
(sales-v1 Market `0x3232…9f3A`), which holds Shapes #1135
(`0x6C2F9c00F44FBBF141dD166979903004b80D5f99`). It was created by `0x4fa5…569c` at block
12,252,982 with a fixed 0.01 ETH config price, no deadline and a 100 bps fee snapshot. It was
bought (`Buy`, 0.01 ETH) by `0xCB43…17F9` at block 12,253,039, and has no asking price now.
The values were read through the Blockscout API because Tenderly's gateway was blocked from
the design workspace. The config's `maxRoyaltyBps` was not confirmed, so the real samples show
no royalty limit. The other states are synthetic and labelled in `STATES`.

## Gas model

Calibrated with a throwaway Foundry probe on `main` `b8f882a`. It was not committed and
changed no contract.

- deployed `tokenURI` for a fixed-price listing: 272,742 gas (2,029-byte URI)
- OZ `Base64.encode`: about 58 gas per input byte, 2 to 24 KB; paid twice (SVG, then JSON)
- `Strings.toString` with its arithmetic: about 2,200 gas; `keccak256` of one word: about 300
- accumulating `out = abi.encodePacked(out, piece)` is quadratic: 160 text elements cost
  2.37M gas. Build sections separately and join them once.

The estimates in `report.json` are ±30% until the chosen renderer is measured.
