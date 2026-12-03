// Chain access for the explorer: reads, ENS and the three claim transactions. viem loads only when
// a chain feature is used, so viewing, listening and exporting work offline and without a wallet.
// Onchain state is the only source of eligibility; nothing here trusts an indexer.

const VIEM = 'https://esm.sh/viem@2.21.54';
let viem;
const lib = async () => (viem ??= {...(await import(VIEM)), ...(await import(`${VIEM}/ens`)), chains: await import(`${VIEM}/chains`)});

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

const SCORES = [
  'function ownerOf(uint256) view returns (address)',
  'function market() view returns (address)',
  'function archiveClaimant(address) view returns (address)',
  'function claim(address to)',
  'function claimWithSignature(address subject, address recipient, uint256 deadline, bytes signature)',
  'function claimExecutedAction(address order, address to)',
  'function eip712Domain() view returns (bytes1, string, string, uint256, address, bytes32, uint256[])',
  'event Transfer(address indexed from, address indexed to, uint256 indexed tokenId)',
  'error ZeroSubject()', 'error ActionSubject()', 'error NotAction()', 'error NotExecuted()', 'error NotEntitled()',
  'error SignatureExpired()', 'error InvalidSignature()',
  'error ERC721InvalidSender(address)', 'error ERC721InvalidReceiver(address)', 'error ERC721NonexistentToken(uint256)',
];
const MARKET = ['function isOrder(address) view returns (bool)', 'function actions() view returns (address)'];
const ACTIONS = ['function tokenURI(uint256) view returns (string)'];
const ORDER = ['function state() view returns (uint8)'];
const ORDER_STATES = ['none', 'live', 'executed', 'canceled', 'expired'];

/** Human text for the errors a claim can hit. */
export function explain(e) {
  const name = e?.cause?.data?.errorName ?? e?.data?.errorName ?? e?.cause?.cause?.data?.errorName;
  const known = {
    ERC721InvalidSender: 'This score is already minted.',
    ERC721InvalidReceiver: 'That recipient cannot receive NFTs.',
    ActionSubject: 'This address is a Market order. Its score is kept for its archive claim.',
    NotEntitled: 'Only the final holder of the executed order can claim this archive.',
    NotExecuted: 'This order has not executed.',
    NotAction: 'This address is not a Market order.',
    SignatureExpired: 'The signature has expired.',
    InvalidSignature: 'The signature does not match this address, recipient and deadline.',
    ZeroSubject: 'The zero address cannot be minted.',
  };
  if (name && known[name]) return known[name];
  if (e?.name === 'UserRejectedRequestError' || e?.code === 4001 || /rejected|denied/i.test(e?.message ?? '')) return 'Request rejected in the wallet.';
  return e?.shortMessage ?? e?.message ?? String(e);
}

export async function connectRead(cfg) {
  const v = await lib();
  const chain = v.defineChain({id: cfg.chainId, name: `Chain ${cfg.chainId}`, nativeCurrency: {name: 'Ether', symbol: 'ETH', decimals: 18}, rpcUrls: {default: {http: [cfg.rpc]}}});
  const client = v.createPublicClient({chain, transport: v.http(cfg.rpc), pollingInterval: cfg.chainId === 31337 ? 300 : 4000});
  // ENS lives on Ethereum mainnet whatever chain Scores is on; viem's mainnet carries the resolver.
  const ens = v.createPublicClient({chain: v.chains.mainnet, transport: v.http(cfg.ensRpc)});
  const read = (address, abi, functionName, args = []) => client.readContract({address, abi: v.parseAbi(abi), functionName, args});
  return {v, chain, client, ens, read, cfg};
}

/** An address or an ENS name (resolved on Ethereum mainnet) to a checksummed address. */
export async function resolve(input, ctx) {
  const s = input.trim();
  const v = ctx?.v ?? await lib();
  if (v.isAddress(s, {strict: false})) return {address: v.getAddress(s), name: null};
  if (!/^[^\s]+\.[^\s]+$/.test(s)) throw Error('Enter an address (0x… 40 hex digits) or an ENS name.');
  let name;
  try { name = v.normalize(s); } catch { throw Error('That is not a valid ENS name.'); }
  const address = await ctx.ens.getEnsAddress({name});
  if (!address) throw Error(`${name} does not resolve to an address.`);
  return {address, name};
}

/** Everything the page shows about a subject, read from the chain. */
export async function status(ctx, subject) {
  const {cfg, read, v} = ctx;
  if (!cfg.scores) return {deployed: false};
  const id = BigInt(subject);
  let owner = null;
  try { owner = await read(cfg.scores, SCORES, 'ownerOf', [id]); } catch (e) {
    if (!/NonexistentToken|reverted/i.test(e?.message ?? '')) throw e;
  }
  const market = await read(cfg.scores, SCORES, 'market');
  const isOrder = await read(market, MARKET, 'isOrder', [subject]);
  const out = {deployed: true, owner, isOrder, orderState: null, claimant: null};
  if (isOrder) {
    out.orderState = ORDER_STATES[Number(await read(subject, ORDER, 'state'))];
    // The order's Actions token card, as marketplaces see it.
    const uri = await read(await read(market, MARKET, 'actions'), ACTIONS, 'tokenURI', [id]);
    out.card = JSON.parse(atob(uri.slice(uri.indexOf(',') + 1)));
    if (out.orderState === 'executed') {
      const c = await read(cfg.scores, SCORES, 'archiveClaimant', [subject]);
      out.claimant = c === v.zeroAddress ? null : c;
    }
  }
  return out;
}

/** Minted scores, newest first, from Transfer events out of the zero address. */
export async function minted(ctx, limit = 48) {
  const {v, client, cfg} = ctx;
  if (!cfg.scores) return [];
  const logs = await client.getLogs({address: cfg.scores, event: v.parseAbiItem('event Transfer(address indexed from, address indexed to, uint256 indexed tokenId)'), args: {from: v.zeroAddress}, fromBlock: cfg.fromBlock});
  return logs.reverse().slice(0, limit).map(l => v.getAddress(v.pad(v.toHex(l.args.tokenId), {size: 20})));
}

/**
 * A wallet for transactions: the browser wallet if there is one; on a local Anvil chain without
 * one, the chain's first unlocked test account (local development only).
 */
export async function wallet(ctx) {
  const {v, chain, cfg} = ctx;
  const eth = globalThis.ethereum;
  if (eth) {
    const w = v.createWalletClient({chain, transport: v.custom(eth)});
    const [account] = await w.requestAddresses();
    const id = await w.getChainId();
    if (id !== cfg.chainId) {
      try { await w.switchChain({id: cfg.chainId}); } catch { throw Error(`Switch your wallet to chain ${cfg.chainId}.`); }
    }
    return {w, account, local: false};
  }
  if (cfg.chainId === 31337) {
    const w = v.createWalletClient({chain, transport: v.http(cfg.rpc)});
    const accounts = await w.request({method: 'eth_accounts'});
    const pick = cfg.account ?? '0';
    const account = /^\d+$/.test(pick) ? accounts[Number(pick)] : accounts.find(a => a.toLowerCase() === pick.toLowerCase());
    if (!account) throw Error('The local chain has no such unlocked account.');
    return {w, account: v.getAddress(account), local: true};
  }
  throw Error('No wallet found. Install a browser wallet to claim; viewing and listening need none.');
}

async function send(ctx, wal, functionName, args) {
  const {v, client, cfg} = ctx;
  const abi = v.parseAbi(SCORES);
  // Simulate first so a revert is explained before the wallet opens.
  const {request} = await client.simulateContract({address: cfg.scores, abi, functionName, args, account: wal.account});
  const hash = await wal.w.writeContract(request);
  const receipt = await client.waitForTransactionReceipt({hash});
  if (receipt.status !== 'success') throw Error('The transaction reverted.');
  return hash;
}

export const claim = (ctx, wal, to) => send(ctx, wal, 'claim', [to]);
export const claimArchive = (ctx, wal, order, to) => send(ctx, wal, 'claimExecutedAction', [order, to]);
export const claimSigned = (ctx, wal, c) => send(ctx, wal, 'claimWithSignature', [c.subject, c.recipient, BigInt(c.deadline), c.signature]);

/** The subject signs `Claim(subject, recipient, deadline)` for anyone to submit. */
export async function signClaim(ctx, wal, recipient, days = 7) {
  const {v, cfg} = ctx;
  const deadline = BigInt(Math.floor(Date.now() / 1000) + days * 86400);
  const signature = await wal.w.signTypedData({
    account: wal.account,
    domain: {name: 'Scores', version: '1', chainId: cfg.chainId, verifyingContract: cfg.scores},
    types: {Claim: [{name: 'subject', type: 'address'}, {name: 'recipient', type: 'address'}, {name: 'deadline', type: 'uint256'}]},
    primaryType: 'Claim',
    message: {subject: wal.account, recipient: v.getAddress(recipient), deadline},
  });
  return {subject: wal.account, recipient: v.getAddress(recipient), deadline: deadline.toString(), signature};
}
