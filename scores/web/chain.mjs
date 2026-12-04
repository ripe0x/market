// Chain access for the explorer: reads, ENS and the claim transactions for the new Scores
// contract (shared-phrases-0.1.0). viem loads only when a chain feature is used, so viewing,
// listening and exporting work offline and without a wallet. Onchain state is the only source
// of eligibility; nothing here trusts an indexer, and no mint is offered that a read says fails.

const VIEM = 'https://esm.sh/viem@2.21.54';
let viem;
const lib = async () => (viem ??= { ...(await import(VIEM)), ...(await import(`${VIEM}/ens`)), chains: await import(`${VIEM}/chains`) });

/** Network settings: query parameters override the defaults (mainnet, Scores not yet deployed). */
export function config(search = globalThis.location?.search ?? '') {
  const q = new URLSearchParams(search);
  const chainId = Number(q.get('chain') ?? 1);
  return {
    chainId,
    rpc: q.get('rpc') ?? 'https://mainnet.gateway.tenderly.co',
    ensRpc: q.get('ensRpc') ?? 'https://mainnet.gateway.tenderly.co',
    scores: q.get('scores'),
    fromBlock: BigInt(q.get('fromBlock') ?? 0),
    // Local Anvil only: which unlocked test account acts (index or address); default the first.
    account: q.get('account'),
  };
}

// Nonce purposes, per the Scores contract: 0 is a wallet claim, 1 an archive claim.
export const PURPOSE = { wallet: 0, archive: 1 };

const SCORES = [
  'function ownerOf(uint256) view returns (address)',
  'function market() view returns (address)',
  'function renderer() view returns (address)',
  'function archiveClaimant(address order) view returns (address)',
  'function nonces(address signer, uint8 purpose) view returns (uint256)',
  'function claim(address to)',
  'function claimWithSignature(address subject, address recipient, uint256 nonce, uint256 deadline, bytes signature)',
  'function claimExecutedAction(address order, address to)',
  'function claimExecutedActionWithSignature(address order, address recipient, uint256 nonce, uint256 deadline, bytes signature)',
  'function cancelNonce(uint8 purpose)',
  'event Transfer(address indexed from, address indexed to, uint256 indexed tokenId)',
  'error ZeroSubject()', 'error ActionSubject()', 'error NotAction()', 'error NotExecuted()', 'error NotEntitled()',
  'error SignatureExpired()', 'error InvalidSignature()', 'error BadNonce()',
  'error ERC721InvalidSender(address)', 'error ERC721InvalidReceiver(address)', 'error ERC721NonexistentToken(uint256)',
];
const MARKET = ['function isOrder(address) view returns (bool)', 'function actions() view returns (address)'];
const ACTIONS = ['function tokenURI(uint256) view returns (string)'];
const ORDER = ['function state() view returns (uint8)'];
const ORDER_STATES = ['none', 'live', 'executed', 'canceled', 'expired'];

/** Human text for the errors a claim can hit, and for a wallet rejection. */
export function explain(e) {
  if (e?.code === 'WRONG_NETWORK') return e.message;
  const name = e?.cause?.data?.errorName ?? e?.data?.errorName ?? e?.cause?.cause?.data?.errorName;
  const known = {
    ERC721InvalidSender: 'This score is already minted.',
    ERC721InvalidReceiver: 'That recipient cannot receive NFTs.',
    ActionSubject: 'This address is a Market order. Its score is kept for its archive claim.',
    NotEntitled: 'Only the final holder of the executed order can claim this archive.',
    NotExecuted: 'This order has not executed.',
    NotAction: 'This address is not a Market order.',
    SignatureExpired: 'The signature has expired.',
    InvalidSignature: 'The signature does not match this subject, recipient, nonce and deadline.',
    BadNonce: 'This signature was revoked or already used.',
    ZeroSubject: 'The zero address cannot be minted.',
  };
  if (name && known[name]) return known[name];
  if (e?.name === 'UserRejectedRequestError' || e?.code === 4001 || /rejected|denied/i.test(e?.message ?? '')) return 'Request rejected in the wallet.';
  return e?.shortMessage ?? e?.message ?? String(e);
}

export async function connectRead(cfg) {
  const v = await lib();
  const chain = v.defineChain({ id: cfg.chainId, name: `Chain ${cfg.chainId}`, nativeCurrency: { name: 'Ether', symbol: 'ETH', decimals: 18 }, rpcUrls: { default: { http: [cfg.rpc] } } });
  const client = v.createPublicClient({ chain, transport: v.http(cfg.rpc), pollingInterval: cfg.chainId === 31337 ? 300 : 4000 });
  // ENS lives on Ethereum mainnet whatever chain Scores is on; viem's mainnet carries the resolver.
  const ens = v.createPublicClient({ chain: v.chains.mainnet, transport: v.http(cfg.ensRpc) });
  const read = (address, abi, functionName, args = []) => client.readContract({ address, abi: v.parseAbi(abi), functionName, args });
  return { v, chain, client, ens, read, cfg };
}

/** An address or an ENS name (resolved on Ethereum mainnet) to a checksummed address. */
export async function resolve(input, ctx) {
  const s = input.trim();
  const v = ctx?.v ?? await lib();
  if (v.isAddress(s, { strict: false })) return { address: v.getAddress(s), name: null };
  if (!/^[^\s]+\.[^\s]+$/.test(s)) throw Error('Enter an address (0x… 40 hex digits) or an ENS name.');
  let name;
  try { name = v.normalize(s); } catch { throw Error('That is not a valid ENS name.'); }
  const address = await ctx.ens.getEnsAddress({ name });
  if (!address) throw Error(`${name} does not resolve to an address.`);
  return { address, name };
}

/**
 * Everything the page shows about a subject, read from the chain:
 *   deployed, owner (null if unminted), isOrder, orderState, claimant (archive beneficiary,
 *   null until the order has executed with a recorded beneficiary), card (the order's Actions
 *   token metadata). Reads only; it decides nothing about who may mint.
 */
export async function status(ctx, subject) {
  const { cfg, read, v } = ctx;
  if (!cfg.scores) return { deployed: false };
  const id = BigInt(subject);
  let owner = null;
  try { owner = await read(cfg.scores, SCORES, 'ownerOf', [id]); } catch (e) {
    if (!/NonexistentToken|reverted/i.test(e?.message ?? '')) throw e;
  }
  const market = await read(cfg.scores, SCORES, 'market');
  const isOrder = await read(market, MARKET, 'isOrder', [subject]);
  const out = { deployed: true, owner, isOrder, orderState: null, claimant: null, card: null };
  if (isOrder) {
    out.orderState = ORDER_STATES[Number(await read(subject, ORDER, 'state'))];
    // The order's Actions token card, as marketplaces see it.
    try {
      const uri = await read(await read(market, MARKET, 'actions'), ACTIONS, 'tokenURI', [id]);
      out.card = JSON.parse(atob(uri.slice(uri.indexOf(',') + 1)));
    } catch { /* an order without a readable card still renders and claims */ }
    // archiveClaimant reverts NotAction/NotExecuted and returns zero once minted.
    try {
      const c = await read(cfg.scores, SCORES, 'archiveClaimant', [subject]);
      out.claimant = c === v.zeroAddress ? null : c;
    } catch { /* not executed yet, or not an action: no beneficiary to show */ }
  }
  return out;
}

/** The current signing nonce for a signer and purpose (PURPOSE.wallet | PURPOSE.archive). */
export const nonce = (ctx, signer, purpose) => ctx.read(ctx.cfg.scores, SCORES, 'nonces', [signer, purpose]);

/** Minted scores, newest first, from Transfer events out of the zero address. */
export async function minted(ctx, limit = 48) {
  const { v, client, cfg } = ctx;
  if (!cfg.scores) return [];
  const logs = await client.getLogs({ address: cfg.scores, event: v.parseAbiItem('event Transfer(address indexed from, address indexed to, uint256 indexed tokenId)'), args: { from: v.zeroAddress }, fromBlock: cfg.fromBlock });
  return logs.reverse().slice(0, limit).map(l => v.getAddress(v.pad(v.toHex(l.args.tokenId), { size: 20 })));
}

/**
 * A wallet for transactions: the browser wallet if there is one; on a local Anvil chain without
 * one, the chain's first unlocked test account (local development only). On a wrong network it
 * offers to switch and, if that is declined or unsupported, throws a WRONG_NETWORK error.
 */
export async function wallet(ctx) {
  const { v, chain, cfg } = ctx;
  const eth = globalThis.ethereum;
  if (eth) {
    const w = v.createWalletClient({ chain, transport: v.custom(eth) });
    const [account] = await w.requestAddresses();
    const id = await w.getChainId();
    if (id !== cfg.chainId) {
      try { await w.switchChain({ id: cfg.chainId }); }
      catch { const e = Error(`Your wallet is on chain ${id}. Switch it to chain ${cfg.chainId} to claim.`); e.code = 'WRONG_NETWORK'; throw e; }
    }
    return { w, account, local: false };
  }
  if (cfg.chainId === 31337) {
    const w = v.createWalletClient({ chain, transport: v.http(cfg.rpc) });
    const accounts = await w.request({ method: 'eth_accounts' });
    const pick = cfg.account ?? '0';
    const account = /^\d+$/.test(pick) ? accounts[Number(pick)] : accounts.find(a => a.toLowerCase() === pick.toLowerCase());
    if (!account) throw Error('The local chain has no such unlocked account.');
    return { w, account: v.getAddress(account), local: true };
  }
  throw Error('No wallet found. Install a browser wallet to claim; viewing and listening need none.');
}

/**
 * Submit a write and report each state through `onState(state, detail)`:
 *   'awaiting' (simulate passed, wallet about to open), 'pending' (hash), 'confirmed' (hash).
 * A failing simulate throws the decoded revert before the wallet opens, so a mint the reads
 * say would fail is never signed. A reverted receipt throws so the caller never shows success.
 */
async function send(ctx, wal, functionName, args, onState = () => {}) {
  const { v, client, cfg } = ctx;
  const abi = v.parseAbi(SCORES);
  const { request } = await client.simulateContract({ address: cfg.scores, abi, functionName, args, account: wal.account });
  onState('awaiting');
  const hash = await wal.w.writeContract(request);
  onState('pending', hash);
  const receipt = await client.waitForTransactionReceipt({ hash });
  if (receipt.status !== 'success') throw Error('The transaction reverted on chain.');
  onState('confirmed', hash);
  return hash;
}

export const claim = (ctx, wal, to, onState) => send(ctx, wal, 'claim', [to], onState);
export const claimArchive = (ctx, wal, order, to, onState) => send(ctx, wal, 'claimExecutedAction', [order, to], onState);
export const claimSigned = (ctx, wal, c, onState) => send(ctx, wal, 'claimWithSignature', [c.subject, c.recipient, BigInt(c.nonce), BigInt(c.deadline), c.signature], onState);
export const claimArchiveSigned = (ctx, wal, c, onState) => send(ctx, wal, 'claimExecutedActionWithSignature', [c.action, c.recipient, BigInt(c.nonce), BigInt(c.deadline), c.signature], onState);
export const revoke = (ctx, wal, purpose, onState) => send(ctx, wal, 'cancelNonce', [purpose], onState);

const domain = cfg => ({ name: 'Scores', version: '1', chainId: cfg.chainId, verifyingContract: cfg.scores });

/** The subject signs Claim(subject, recipient, nonce, deadline) for anyone to submit. */
export async function signClaim(ctx, wal, recipient, days = 7) {
  const { v, cfg } = ctx;
  const n = await nonce(ctx, wal.account, PURPOSE.wallet);
  const deadline = BigInt(Math.floor(Date.now() / 1000) + days * 86400);
  const message = { subject: wal.account, recipient: v.getAddress(recipient), nonce: n, deadline };
  const signature = await wal.w.signTypedData({
    account: wal.account, domain: domain(cfg),
    types: { Claim: [{ name: 'subject', type: 'address' }, { name: 'recipient', type: 'address' }, { name: 'nonce', type: 'uint256' }, { name: 'deadline', type: 'uint256' }] },
    primaryType: 'Claim', message,
  });
  return { subject: wal.account, recipient: message.recipient, nonce: n.toString(), deadline: deadline.toString(), signature };
}

/** The beneficiary signs ArchiveClaim(action, beneficiary, recipient, nonce, deadline). */
export async function signArchive(ctx, wal, order, recipient, days = 7) {
  const { v, cfg } = ctx;
  const n = await nonce(ctx, wal.account, PURPOSE.archive);
  const deadline = BigInt(Math.floor(Date.now() / 1000) + days * 86400);
  const message = { action: v.getAddress(order), beneficiary: wal.account, recipient: v.getAddress(recipient), nonce: n, deadline };
  const signature = await wal.w.signTypedData({
    account: wal.account, domain: domain(cfg),
    types: { ArchiveClaim: [{ name: 'action', type: 'address' }, { name: 'beneficiary', type: 'address' }, { name: 'recipient', type: 'address' }, { name: 'nonce', type: 'uint256' }, { name: 'deadline', type: 'uint256' }] },
    primaryType: 'ArchiveClaim', message,
  });
  return { action: message.action, beneficiary: wal.account, recipient: message.recipient, nonce: n.toString(), deadline: deadline.toString(), signature };
}
