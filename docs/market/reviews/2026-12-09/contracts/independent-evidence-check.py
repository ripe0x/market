"""Read-only local fingerprint checks for the independent contracts review.

The coordinated validation lane produced the compiler output. This program
checks its source-qualified contents without compiling or executing contracts.
It invokes only local Git and cast hashing/version commands. Its only write is
the result JSON beside this file.
"""

from pathlib import Path, PurePosixPath
from datetime import datetime, timezone
import gzip
import hashlib
import json
import subprocess


ROOT = Path('/workspace/scratch/246ae0077e80/market-independent-review-20261209/contracts')
BUILD = Path('/workspace/scratch/246ae0077e80/market-independent-review-20261209/closure/out/build-info/bd69d33b74319960.json')
TOOLS = Path('/workspace/scratch/246ae0077e80/market-tools')
OUTPUT = Path(__file__).resolve().parent / 'independent-checks.json'
AUDIT = '0a33221f986c96d1e70847baf6399226d17fecc5'
AUDIT_TREE = 'd3d72324501779c24397284e60a0421d9c682c87'
SOURCE = '58a03e808a9b6e256af3f72f6f89f3083e8f51d1'
SOURCE_TREE = 'b8764717da16c512148ad2c7a73b45b131d181b7'
PINS = {
    'lib/openzeppelin-contracts': 'cab19933c33c2ad1d4c7a84864a3601dddfd16f3',
    'lib/forge-std': 'f3dae6e6ee381f25eb6a246f7da9b85c91a68219',
}
COMPONENTS = {
    ('contracts/Market.sol', 'Market'): 32,
    ('contracts/ActionAccount.sol', 'ActionAccount'): 64,
    ('contracts/PayoutRelay.sol', 'PayoutRelay'): 0,
    ('contracts/actions/NFTDeliveryAction.sol', 'NFTDeliveryAction'): 96,
    ('contracts/actions/NFTBidAction.sol', 'NFTBidAction'): 96,
    ('contracts/actions/ReservedAction.sol', 'ReservedAction'): 32,
    ('contracts/metadata/ActionsRenderer.sol', 'ActionsRenderer'): 32,
    ('periphery/RepriseRenderer.sol', 'RepriseRenderer'): 0,
    ('scores/ScoreRenderer.sol', 'ScoreRenderer'): 0,
    ('examples/market/ReservedSwitchboard.sol', 'ReservedSwitchboard'): 0,
}


def run(argv, cwd=ROOT):
    return subprocess.check_output([str(a) for a in argv], cwd=cwd)


def git(*args, cwd=ROOT):
    return run(['git', *args], cwd).decode().strip()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), ensure_ascii=True, allow_nan=False).encode()


assert git('rev-parse', 'HEAD') == AUDIT
assert git('rev-parse', 'HEAD^{tree}') == AUDIT_TREE
assert git('rev-parse', SOURCE + '^{tree}') == SOURCE_TREE
assert git('status', '--porcelain') == ''
for directory, pin in PINS.items():
    assert git('rev-parse', 'HEAD', cwd=ROOT / directory) == pin
    assert git('status', '--porcelain', cwd=ROOT / directory) == ''
    assert git('ls-tree', SOURCE, directory).split()[2] == pin

evidence = ROOT / 'docs/market/verification'
release = json.loads((evidence / 'release-build.json').read_bytes())
manifest = json.loads((evidence / 'local-deployment.json').read_bytes())['manifest']
compiler_raw = gzip.decompress((evidence / 'compiler-input.json.gz').read_bytes())
forge_raw = gzip.decompress((evidence / 'forge-input.json.gz').read_bytes())
compiler_input = json.loads(compiler_raw)
forge_input = json.loads(forge_raw)
build_raw = BUILD.read_bytes()
build = json.loads(build_raw)
fresh_input = {k: build['input'][k] for k in ('language', 'settings', 'sources')}
assert compiler_raw == canonical(compiler_input)
assert forge_raw == canonical(forge_input)
assert sha(compiler_raw) == release['exactRun']['compilerInputSha256']
assert sha(forge_raw) == release['exactRun']['forgeInputSha256']
assert {k: forge_input[k] for k in compiler_input} == compiler_input
assert fresh_input == compiler_input
assert release['sourceRevision'] == SOURCE and release['sourceTree'] == SOURCE_TREE
assert release['dependencyPins'] == PINS
assert release['compilerVersion'] == '0.8.30+commit.73712a01'
settings = compiler_input['settings']
assert settings == release['compilerSettings']
assert settings['evmVersion'] == 'prague' and settings['viaIR'] is True
assert settings['optimizer'] == {'enabled': True, 'runs': 200}
assert (ROOT / 'foundry.toml').read_bytes() == run(['git', 'show', SOURCE + ':foundry.toml'])
assert run(['git', 'diff', '--name-only', SOURCE, AUDIT, '--', '*.sol', 'foundry.toml', '.gitmodules', 'script/market/release_evidence.py']) == b''

tracked = set(git('ls-tree', '-r', '--name-only', SOURCE).splitlines())
required = {p for p in tracked if p.endswith('.sol') and p.split('/')[0] in {'contracts', 'script', 'test'}}
assert required <= set(compiler_input['sources'])
assert set(compiler_input['sources']) == set(release['sources'])
assert build['source_edits'] == release['sourceEdits']
generated = []
preprocessed = []
repository_count = 0
source_hashes = {}
for path, entry in compiler_input['sources'].items():
    parsed = PurePosixPath(path)
    assert str(parsed) == path and not parsed.is_absolute() and '..' not in parsed.parts and '\\' not in path
    content = entry['content'].encode()
    recorded = release['sources'][path]
    source_hashes[path] = sha(content)
    assert recorded['compilerInputSha256'] == sha(content)
    if path.startswith('foundry-pp/'):
        assert recorded['generatedByFoundry'] is True and not (ROOT / path).exists()
        generated.append(path)
        continue
    repository_count += 1
    dependency = next((d for d in PINS if path.startswith(d + '/')), None)
    if dependency:
        frozen = run(['git', 'show', PINS[dependency] + ':' + path[len(dependency) + 1:]], ROOT / dependency)
    else:
        frozen = run(['git', 'show', SOURCE + ':' + path])
    assert (ROOT / path).read_bytes() == frozen
    assert recorded['repositorySha256'] == sha(frozen)
    changed = frozen != content
    assert recorded['preprocessed'] is changed
    if changed:
        assert path.startswith('test/')
        source_id = str(build['output']['sources'][path]['id'])
        assert recorded['sourceEdits'] == build['source_edits'][source_id]
        preprocessed.append(path)
assert repository_count == release['repositorySourceCount'] == 184
assert len(source_hashes) == release['compilerSourceCount'] == 189
assert len(generated) == 5 and len(preprocessed) == 3
portable = {'format': 'market-compiler-input-1', 'compilerVersion': release['compilerVersion'],
            'language': compiler_input['language'], 'settings': settings, 'sources': source_hashes}
portable_sha = sha(canonical(portable))
assert portable_sha == release['portableCompilerInputSha256']

artifacts = {}
for (source, name), arguments in COMPONENTS.items():
    artifact = build['output']['contracts'][source][name]
    metadata = json.loads(artifact['metadata'])
    assert metadata['settings']['compilationTarget'] == {source: name}
    creation = bytes.fromhex(artifact['evm']['bytecode']['object'].removeprefix('0x'))
    runtime = bytes.fromhex(artifact['evm']['deployedBytecode']['object'].removeprefix('0x'))
    observed = {'source': source, 'creationBytes': len(creation), 'runtimeTemplateBytes': len(runtime),
                'initcodeBytesIncludingArguments': len(creation) + arguments,
                'creationBytecodeSha256': sha(creation), 'runtimeTemplateSha256': sha(runtime),
                'abiSha256': sha(canonical(sorted(artifact['abi'], key=canonical)))}
    assert observed == release['contracts'][name]
    assert len(runtime) <= 24576 and len(creation) + arguments <= 49152
    artifacts[source + ':' + name] = observed

account_artifact = build['output']['contracts']['contracts/ActionAccount.sol']['ActionAccount']
code = bytes.fromhex(account_artifact['evm']['deployedBytecode']['object'].removeprefix('0x'))
metadata_len = int.from_bytes(code[-2:], 'big')
assert 0 < metadata_len < len(code) - 2
code = code[:-metadata_len-2]
opcodes = []
offset = 0
while offset < len(code):
    opcode = code[offset]
    opcodes.append(opcode)
    offset += 1 + (opcode - 0x5f if 0x60 <= opcode <= 0x7f else 0)
assert opcodes.count(0xf4) == 0 and opcodes.count(0xff) == 0

interfaces = {}
for source, name, field in [('contracts/IMarket.sol', 'IMarket', 'coreInterfaceId'),
                             ('contracts/IActionModule.sol', 'IActionModule', 'moduleInterfaceId'),
                             ('contracts/IActionModule.sol', 'IActionRoyalty', 'royaltyInterfaceId')]:
    selectors = build['output']['contracts'][source][name]['evm']['methodIdentifiers']
    value = 0
    for signature, selector in selectors.items():
        digest = run([TOOLS / 'cast', 'keccak', signature]).decode().strip()
        assert digest[2:10] == selector
        value ^= int(selector, 16)
    interface_id = '0x' + format(value, '08x')
    assert interface_id == manifest[field]
    interfaces[name] = interface_id
schemas = {}
for text, field in [('market.nft-delivery.config.1', 'deliverySchema'),
                    ('market.nft-bid.config.1', 'bidSchema'),
                    ('market.reserved-operation.config.1', 'reservedSchema')]:
    value = run([TOOLS / 'cast', 'keccak', text]).decode().strip()
    assert value == manifest[field]
    schemas[text] = value
assert manifest['version'] == manifest['accountInterfaceVersion'] == manifest['moduleInterfaceVersion'] == '1.0.0'
assert manifest['artworkVersion'] == 'reprise-neutral-solidity-v1'
assert manifest['sourceRevision'] == SOURCE and manifest['nftFeeBps'] == 100
compiler_binary_sha = sha((TOOLS / 'solc-0.8.30').read_bytes())
assert compiler_binary_sha == release['exactRun']['compilerBinarySha256']
assert '0.8.30+commit.73712a01' in run([TOOLS / 'solc-0.8.30', '--version']).decode()
assert '1.10.1' in run([TOOLS / 'forge', '--version']).decode()

result = {
    'result': 'passed', 'checkedUtc': datetime.now(timezone.utc).isoformat(),
    'reviewer': 'independent contracts source review',
    'compilationPerformedBy': 'coordinated validation lane',
    'auditCommit': AUDIT, 'auditTree': AUDIT_TREE, 'sourceCommit': SOURCE, 'sourceTree': SOURCE_TREE,
    'workingTreeClean': True, 'dependencyPins': PINS, 'dependencyWorkingTreesClean': True,
    'compilerBinarySha256': compiler_binary_sha,
    'compilerArchiveCanonicalSha256': sha(compiler_raw), 'forgeArchiveCanonicalSha256': sha(forge_raw),
    'freshBuildInfoPath': str(BUILD), 'freshBuildInfoSha256': sha(build_raw), 'freshBuildId': build['id'],
    'freshStandardInputMatchesArchive': True,
    'freshCompilerInputSha256': sha(canonical(fresh_input)),
    'freshForgeInputSha256': sha(canonical(build['input'])),
    'portableCompilerInputSha256': portable_sha,
    'repositorySourceCount': repository_count, 'compilerSourceCount': len(source_hashes),
    'generatedSources': sorted(generated), 'preprocessedRepositorySources': sorted(preprocessed),
    'canonicalInputChangesBetweenSourceAndAudit': [],
    'artifacts': artifacts, 'interfaceIds': interfaces, 'schemaIds': schemas,
    'kernelOpcodeCounts': {'delegatecall': opcodes.count(0xf4), 'selfdestruct': opcodes.count(0xff)},
    'limit': 'No compiler run, Solidity test execution, deployment, runtime state read or public chain verification was performed by this checker.',
}
OUTPUT.write_text(json.dumps(result, indent=2) + '\n')
print(json.dumps({k: v for k, v in result.items() if k not in {'artifacts', 'generatedSources', 'schemaIds'}}, indent=2))
print('Result file SHA256:', sha(OUTPUT.read_bytes()))
