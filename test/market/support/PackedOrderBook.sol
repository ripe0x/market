// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Order} from "../../../contracts/OrderBook.sol";

// Research only. This version adds an explicit uint128 price cap.
struct PackedOrder {
    uint256 quantity;
    uint128 price;
    uint128 minNetPerUnit;
    uint256 orderId;
}

/// @notice Independent orders, indexed heap. No expiry and no external calls.
/// @dev Root is best gross price, not a promise of receiver acceptance or execution readiness.
library PackedOrderBook {
    struct Book {
        address[] heap;
        mapping(address => uint256) index; // one based
        mapping(address => PackedOrder) orders;
    }
    error PriceOutOfRange();
    error MissingOrder();
    error InvalidPage();
    function get(Book storage b, address who) internal view returns (Order memory) {
        PackedOrder storage o=b.orders[who];
        return Order(o.quantity,o.price,o.minNetPerUnit,o.orderId);
    }
    function best(Book storage b) internal view returns (address who, Order memory order) {
        if (b.heap.length != 0) { who = b.heap[0]; order = get(b, who); }
    }
    function page(Book storage b, uint256 cursor, uint256 limit) internal view returns (address[] memory out, uint256 next) {
        if (limit == 0 || limit > 64 || cursor > b.heap.length) revert InvalidPage();
        uint256 count = b.heap.length - cursor;
        if (count > limit) count = limit;
        out = new address[](count);
        for (uint256 i; i < count; ++i) out[i] = b.heap[cursor+i];
        next = cursor+count == b.heap.length ? 0 : cursor+count;
    }
    function put(Book storage b, address who, Order memory o, bool high) internal {
        remove(b, who, high);
        if(o.price>type(uint128).max||o.minNetPerUnit>type(uint128).max) revert PriceOutOfRange();
        b.orders[who] = PackedOrder(o.quantity,uint128(o.price),uint128(o.minNetPerUnit),o.orderId);
        b.heap.push(who);
        b.index[who] = b.heap.length;
        _up(b, b.heap.length-1, high);
    }
    function fill(Book storage b, address who, uint256 q, bool high) internal {
        PackedOrder storage o = b.orders[who];
        if (q == 0 || q > o.quantity) revert MissingOrder();
        if (q == o.quantity) remove(b, who, high);
        else o.quantity -= q;
    }
    function remove(Book storage b, address who, bool high) internal {
        uint256 p = b.index[who];
        if (p == 0) return;
        uint256 i = p-1;
        uint256 last = b.heap.length-1;
        if (i != last) _swap(b, i, last);
        b.heap.pop();
        delete b.index[who];
        delete b.orders[who];
        if (i != last) {
            if (i != 0 && _better(b, i, (i-1)/2, high)) _up(b, i, high);
            else _down(b, i, high);
        }
    }
    function _better(Book storage b, uint256 i, uint256 j, bool high) private view returns (bool) {
        PackedOrder storage a = b.orders[b.heap[i]];
        PackedOrder storage z = b.orders[b.heap[j]];
        return a.price == z.price ? a.orderId < z.orderId : (high ? a.price > z.price : a.price < z.price);
    }
    function _swap(Book storage b, uint256 i, uint256 j) private {
        address x = b.heap[i];
        address y = b.heap[j];
        b.heap[i] = y; b.heap[j] = x;
        b.index[y] = i+1; b.index[x] = j+1;
    }
    function _up(Book storage b, uint256 i, bool high) private {
        while (i != 0) {
            uint256 p = (i-1)/2;
            if (!_better(b, i, p, high)) break;
            _swap(b, i, p); i = p;
        }
    }
    function _down(Book storage b, uint256 i, bool high) private {
        uint256 n = b.heap.length;
        while (true) {
            uint256 child = i*2+1;
            if (child >= n) break;
            if (child+1 < n && _better(b, child+1, child, high)) ++child;
            if (!_better(b, child, i, high)) break;
            _swap(b, child, i); i = child;
        }
    }
}
