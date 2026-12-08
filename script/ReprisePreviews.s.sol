// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {RepriseRenderer} from "../periphery/RepriseRenderer.sol";

/// Writes what RepriseRenderer returns, for review and for the offchain parity and visual checks
/// in reprise/tools. Local simulation only: the renderer is deployed in the script's own EVM and
/// nothing is broadcast.
///
///   forge script script/ReprisePreviews.s.sol                                  # all cohorts
///   forge script script/ReprisePreviews.s.sol --sig "render(address[])" "[0x…,0x…]"
///
/// reprise/previews/contract/{A001..A100,B001..B100,ZERO,MAX}.svg   the handoff cohorts
/// reprise/previews/contract/stress.tsv                             S0001..S1000: label, address, SVG
/// reprise/previews/custom/<address>.svg                            `render` output
contract ReprisePreviews is Script {
    string constant DIR = "reprise/previews/";

    function run() external {
        RepriseRenderer r = new RepriseRenderer();
        for (uint256 i; i < 200; ++i) {
            string memory label = string.concat(i < 100 ? "A" : "B", _pad(i % 100 + 1, 3));
            address a = address(bytes20(sha256(abi.encodePacked("reprise-02-fresh:", vm.toString(i)))));
            vm.writeFile(string.concat(DIR, "contract/", label, ".svg"), r.svg(a));
        }
        vm.writeFile(string.concat(DIR, "contract/ZERO.svg"), r.svg(address(0)));
        vm.writeFile(string.concat(DIR, "contract/MAX.svg"), r.svg(address(type(uint160).max)));
        string memory tsv = string.concat(DIR, "contract/stress.tsv");
        vm.writeFile(tsv, "");
        for (uint256 i; i < 1000; ++i) {
            address a = address(
                bytes20(sha256(abi.encodePacked("reprise-neutral-solidity-v1-stress:", vm.toString(i))))
            );
            vm.writeLine(tsv, string.concat("S", _pad(i + 1, 4), "\t", _lower(a), "\t", r.svg(a)));
        }
        console.log("wrote 202 cohort SVGs and 1000 stress SVGs");
    }

    function render(address[] calldata subjects) external {
        RepriseRenderer r = new RepriseRenderer();
        for (uint256 i; i < subjects.length; ++i) {
            string memory path = string.concat(DIR, "custom/", _lower(subjects[i]), ".svg");
            vm.writeFile(path, r.svg(subjects[i]));
            console.log(path);
        }
    }

    function _pad(uint256 v, uint256 width) internal pure returns (string memory s) {
        s = vm.toString(v);
        while (bytes(s).length < width) s = string.concat("0", s);
    }

    function _lower(address a) internal pure returns (string memory) {
        return vm.toLowercase(vm.toString(a));
    }
}
