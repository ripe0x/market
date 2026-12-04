# Implementation sources

Reviewed December 4, 2026. These are primary sources for implementation requirements. The approved artwork is defined by the pinned local reference, not by external examples or historical generative studies.

1. ERC721 defines the NFT ownership and metadata interfaces. Use the target repository's established implementation and supported interfaces. https://eips.ethereum.org/EIPS/eip-721
2. ERC1271 defines contract signature validation, including its success return value and state reading behavior. Verify signatures at claim time. https://eips.ethereum.org/EIPS/eip-1271
3. EIP712 defines typed data encoding and domain separation. It explicitly leaves replay protection to the application, so claim uniqueness, nonce handling, recipient binding and purpose separation remain implementation requirements. https://eips.ethereum.org/EIPS/eip-712
4. ERC4906 describes metadata update events. It is an optional extension and does not automatically generate events when time passes. Integrate with the target protocol's actual metadata lifecycle. https://eips.ethereum.org/EIPS/eip-4906
5. OpenSea metadata standards describe token URI JSON and its fields. https://docs.opensea.io/docs/metadata-standards
6. OpenSea metadata storage documents Base64 JSON data URIs for onchain metadata. https://docs.opensea.io/docs/metadata-storage
7. OpenSea media documentation lists SVG support and explains that SVG images are cached as PNG. Test real ingestion separately from local browser rendering. https://docs.opensea.io/docs/media-and-traits

Use the target repository's current dependency versions and official documentation for concrete implementation APIs. Do not upgrade core dependencies or change signing conventions merely to match an example.
