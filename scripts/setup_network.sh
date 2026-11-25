#!/usr/bin/env bash
set -euo pipefail

# Setup persistent network forwarding for external access to the minikube cluster:
#   32443   JupyterHub (proxy-public NodePort)
#   80/443  ingress-nginx controller (minikube ingress addon), e.g. tpcWebGUI
# Run this script after minikube is started. It can be re-run safely: existing rules are
# not added again. If the minikube IP changes, remove the old rules first
# (sudo iptables -t nat -S | grep <old ip>).

PORTS=(32443 80 443)

MINIKUBE_IP=$(minikube ip)
echo "Setting up port forwarding for minikube IP: ${MINIKUBE_IP}, ports: ${PORTS[*]}"

# add an iptables rule only if it is not there yet
ensure_rule() {
  local table=$1 chain=$2 position=$3; shift 3
  if ! sudo iptables -t "$table" -C "$chain" "$@" 2>/dev/null; then
    sudo iptables -t "$table" "$position" "$chain" "$@"
  fi
}

# Enable IP forwarding
sudo sysctl -w net.ipv4.ip_forward=1

for port in "${PORTS[@]}"; do
  # NAT rules for external access
  ensure_rule nat PREROUTING -A -p tcp --dport "$port" -j DNAT --to-destination "${MINIKUBE_IP}:${port}"
  ensure_rule nat POSTROUTING -A -d "${MINIKUBE_IP}" -p tcp --dport "$port" -j MASQUERADE
  # Allow forwarding
  ensure_rule filter FORWARD -I -p tcp -d "${MINIKUBE_IP}" --dport "$port" -j ACCEPT
done

# Make IP forwarding persistent
echo "net.ipv4.ip_forward=1" | sudo tee /etc/sysctl.d/99-jupyterhub-forwarding.conf

# Save iptables rules
if command -v netfilter-persistent &> /dev/null; then
  sudo netfilter-persistent save
  echo "Rules saved via netfilter-persistent"
elif [ -d /etc/iptables ]; then
  sudo iptables-save | sudo tee /etc/iptables/rules.v4 >/dev/null
  echo "Rules saved to /etc/iptables/rules.v4"
else
  echo "Warning: iptables-persistent not installed. Install with:"
  echo "  sudo apt install iptables-persistent"
fi

echo "Network forwarding setup complete!"
sudo iptables -t nat -L PREROUTING -n -v | grep -E "dpt:($(IFS='|'; echo "${PORTS[*]}"))\b" || true
