#!/usr/bin/env bash
set -euo pipefail

# BaseLocker mainnet deploy (Base, chain ID 8453). Beta / unaudited.
# Usage: PRIVATE_KEY=0x... ./script/DeployMainnet.sh
# The private key is read from the environment only; never commit it.

: "${PRIVATE_KEY:?Set PRIVATE_KEY in the environment}"

# Official Base USDC
USDC=0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913
# Krono wallet (fee recipient)
FEE_RECIPIENT=0xC52A58dd1b94c5d66347ab57760B493bE8598310
RPC_URL="${RPC_URL:-https://mainnet.base.org}"

forge create src/BaseLocker.sol:BaseLocker \
--rpc-url "$RPC_URL" \
--private-key "$PRIVATE_KEY" \
--constructor-args "$USDC" "$FEE_RECIPIENT"
