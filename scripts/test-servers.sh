#!/usr/bin/env bash
# Starts and stops throwaway SSH servers for the integration tests. Both listen on
# 127.0.0.1 only, use keys generated into DIR, and are stopped by their own PIDs.
#
#   scripts/test-servers.sh start DIR    writes DIR/env with the settings for the tests
#   scripts/test-servers.sh stop DIR
#
# TOTOMINAL_AUTHNONE_BIN may point at a built tailscale.com/cmd/ssh-auth-none-demo. When
# unset, that server is not started. TOTOMINAL_PASSWORD_BIN may point at a built
# scripts/password-server, which tests password sign-in with a random password.
set -euo pipefail

action=${1:?usage: test-servers.sh start|stop DIR}
dir=${2:?usage: test-servers.sh start|stop DIR}

free_port() {
    python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'
}

stop() {
    for pidfile in "$dir/sshd.pid" "$dir/authnone.pid" "$dir/password.pid"; do
        [ -f "$pidfile" ] || continue
        kill "$(cat "$pidfile")" 2>/dev/null || true
        rm -f "$pidfile"
    done
}

if [ "$action" = stop ]; then
    stop
    exit 0
fi

mkdir -p "$dir/home"
chmod 700 "$dir"
dir=$(cd "$dir" && pwd)
ssh-keygen -q -t ed25519 -N '' -C totominal-test-host -f "$dir/host_key"
ssh-keygen -q -t ed25519 -N '' -C totominal-test -f "$dir/client_ed25519"
ssh-keygen -q -t ecdsa -b 256 -N '' -C totominal-test -f "$dir/client_ecdsa"
cat "$dir/client_ed25519.pub" "$dir/client_ecdsa.pub" > "$dir/authorized_keys"
port=$(free_port)
cat > "$dir/sshd_config" <<CONF
Port $port
ListenAddress 127.0.0.1
HostKey $dir/host_key
AuthorizedKeysFile $dir/authorized_keys
PasswordAuthentication no
KbdInteractiveAuthentication no
UsePAM no
StrictModes no
# The tests open many connections at once.
# Given in full: OpenSSH 10 keeps the default start of 10 for a single number.
MaxStartups 100:30:200
PidFile $dir/sshd.pid
# Keeps test sessions out of the user's shell history.
SetEnv HISTFILE=/dev/null
CONF
sshd=$(command -v sshd || echo /usr/sbin/sshd)
# OpenSSH 9.8 and later can shut out an address after failed sign-ins, which the tests
# make on purpose, so this is turned off here. Older versions don't know the option.
if "$sshd" -t -o PerSourcePenalties=no -f "$dir/sshd_config" 2>/dev/null; then
    echo "PerSourcePenalties no" >> "$dir/sshd_config"
fi
"$sshd" -f "$dir/sshd_config" -E "$dir/sshd.log"

{
    echo "export TOTOMINAL_SSHD_PORT=$port"
    echo "export TOTOMINAL_SSHD_DIR=$dir"
    echo "export TOTOMINAL_SSHD_USER=$(id -un)"
    echo "export TOTOMINAL_SSHD_BIN=$sshd"
    echo "export TOTOMINAL_REQUIRE_SERVERS=1"
} > "$dir/env"

if [ -n "${TOTOMINAL_AUTHNONE_BIN:-}" ]; then
    none_port=$(free_port)
    HOME="$dir/home" XDG_CACHE_HOME="$dir/home/cache" \
        nohup "$TOTOMINAL_AUTHNONE_BIN" -addr "127.0.0.1:$none_port" > "$dir/authnone.log" 2>&1 &
    echo $! > "$dir/authnone.pid"
    echo "export TOTOMINAL_NONE_PORT=$none_port" >> "$dir/env"
    port="$port $none_port"
fi

if [ -n "${TOTOMINAL_PASSWORD_BIN:-}" ]; then
    password_port=$(free_port)
    password=$(python3 -I -c 'import secrets; print("test" + secrets.token_hex(8))')
    TOTOMINAL_TEST_PASSWORD="$password" \
        nohup "$TOTOMINAL_PASSWORD_BIN" -addr "127.0.0.1:$password_port" > "$dir/password.log" 2>&1 &
    echo $! > "$dir/password.pid"
    echo "export TOTOMINAL_PASSWORD_PORT=$password_port" >> "$dir/env"
    echo "export TOTOMINAL_PASSWORD=$password" >> "$dir/env"
    port="$port $password_port"
fi

for p in $port; do
    for _ in $(seq 1 100); do
        if python3 -I -c "import socket; socket.create_connection(('127.0.0.1', $p), 1)" 2>/dev/null; then break; fi
        sleep 0.1
    done
done
