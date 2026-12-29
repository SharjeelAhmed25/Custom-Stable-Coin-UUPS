// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title ERC1967Proxy
/// @notice Minimal, self-contained ERC-1967 proxy used for the UUPS pattern.
/// @dev The implementation address is stored in the standard EIP-1967 slot:
///      bytes32(uint256(keccak256("eip1967.proxy.implementation")) - 1)
///      All calls are forwarded to the implementation with `delegatecall`, so
///      the logic contract reads and writes this proxy's storage. Upgrading is
///      handled by the logic contract itself (UUPS), not by this proxy.
contract ERC1967Proxy {
    /// @dev EIP-1967 implementation storage slot.
    bytes32 internal constant IMPLEMENTATION_SLOT =
        0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    event Upgraded(address indexed implementation);

    error InvalidImplementation();
    error InitializationFailed();

    /// @param implementation_ Address of the first logic (implementation) contract.
    /// @param data_ Optional initialization call, executed via delegatecall
    ///              (e.g. abi.encodeCall(CustomStableCoin.initialize, (...))).
    constructor(address implementation_, bytes memory data_) payable {
        if (implementation_ == address(0) || implementation_.code.length == 0) {
            revert InvalidImplementation();
        }
        assembly {
            sstore(IMPLEMENTATION_SLOT, implementation_)
        }
        emit Upgraded(implementation_);

        if (data_.length > 0) {
            (bool success, bytes memory returndata) = implementation_.delegatecall(data_);
            if (!success) {
                if (returndata.length > 0) {
                    assembly {
                        revert(add(returndata, 0x20), mload(returndata))
                    }
                }
                revert InitializationFailed();
            }
        }
    }

    /// @notice Returns the current implementation address (EIP-1967 slot).
    function implementation() external view returns (address impl) {
        assembly {
            impl := sload(IMPLEMENTATION_SLOT)
        }
    }

    /// @dev Forwards every call to the implementation via delegatecall and
    ///      bubbles up return data / reverts unchanged.
    fallback() external payable {
        assembly {
            let impl := sload(IMPLEMENTATION_SLOT)
            calldatacopy(0, 0, calldatasize())
            let result := delegatecall(gas(), impl, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch result
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }

    receive() external payable {}
}
