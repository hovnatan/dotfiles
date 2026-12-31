#!/usr/bin/env bash

set -euo pipefail

SSH_DIR="$HOME/.ssh_current_user"
mkdir -p "$SSH_DIR"
HOST_KEY="$SSH_DIR/host_key"
AUTHORIZED_KEYS="$SSH_DIR/authorized_keys"
SSHD_PORT=2222

if [ ! -f "$HOST_KEY" ]; then
  echo "Generating host key..."
  ssh-keygen -t ed25519 -f "$HOST_KEY" -N ""
else
  echo "Host key already exists at $HOST_KEY"
fi

echo "Generate a key pair on the host you will connect FROM, keep the private key there,"
echo "and copy only the public (.pub) part into: $AUTHORIZED_KEYS"
echo "  ssh-keygen -t ed25519 -f \"\$HOME/.ssh/id_ed25519\" -C \"your_comment\""
echo "Hovnatan's pub key: https://raw.githubusercontent.com/hovnatan/dotfiles/refs/heads/main/home/.ssh/id_ed25519.pub"

pkill -f "sshd -p $SSHD_PORT" 2>/dev/null || true

echo "Starting sshd on port $SSHD_PORT..."
/usr/sbin/sshd -p "$SSHD_PORT" -h "$HOST_KEY" \
  -o "AuthorizedKeysFile=$AUTHORIZED_KEYS" \
  -o PubkeyAuthentication=yes \
  -o StrictModes=no

echo "sshd running on port $SSHD_PORT"
