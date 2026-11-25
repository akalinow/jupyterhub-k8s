#!/bin/bash
# Start tpcWebGUI for jupyter-server-proxy (WarsawTPC profile): https://<hub>/user/<name>/tpcgui/
# Usage: tpcgui.sh PORT
#
# The Jupyter server removes /user/<name>/tpcgui before forwarding (absolute_url: false), so the
# GUI runs without web.urlPrefix (its page uses relative URLs). It listens on localhost only and
# has no access token: JupyterHub authenticates every request to the user's server.
#
# TPCReco installation: /opt/TPCReco (read-only, built by the build-tpcreco Job).
# Configuration, first found of:
#   ~/tpcgui/tpcwebgui.json                  personal configuration
#   /opt/tpcgui-config/webGUI.json           shared one: host /scratch0/WarsawTPC/config/webGUI.json
#   /opt/tpcgui/tpcwebgui.json               built-in default (HIgS 2022)
# Path prefixes of other machines are replaced by the pod paths (/opt/tpcgui/path-map.txt); the
# configuration used is written to ~/tpcgui/run-config.json.
# Output files: ~/tpcgui/output/TPCReco_<start time>_<input>.root, log: ~/tpcgui/tpcgui.log
set -euo pipefail

PORT="$1"
INSTALL=/opt/TPCReco/install
USER_DIR="$HOME/tpcgui"

if [[ ! -x "$INSTALL/bin/tpcWebGUI" ]]; then
  echo "tpcgui: no TPCReco installation in $INSTALL (run the build-tpcreco Job, see jupyterhub-k8s README)" >&2
  exit 1
fi

mkdir -p "$USER_DIR/output" "$USER_DIR/home/.tpcreco/config"
for CONFIG in "$USER_DIR/tpcwebgui.json" /opt/tpcgui-config/webGUI.json /opt/tpcgui/tpcwebgui.json; do
  [[ -f "$CONFIG" ]] && break
done
# exact-text prefix replacement (no regular expressions: paths contain dots)
RUN_CONFIG="$USER_DIR/run-config.json"
content=$(<"$CONFIG")
while read -r from to; do
  [[ -z "$from" || "$from" == \#* ]] && continue
  content=${content//"$from"/"$to"}
done < /opt/tpcgui/path-map.txt
printf '%s\n' "$content" > "$RUN_CONFIG"
echo "$(date -u +%FT%TZ) tpcgui: configuration $CONFIG -> $RUN_CONFIG" >> "$USER_DIR/tpcgui.log"

# allowedOptions.json of the installed version, in a private HOME: does not touch ~/.tpcreco
# of the user's own TPCReco builds
cp -f /opt/TPCReco/home/.tpcreco/config/allowedOptions.json "$USER_DIR/home/.tpcreco/config/"
export HOME="$USER_DIR/home"

# the profile removes TensorFlow from LD_LIBRARY_PATH for the notebooks; tpcWebGUI needs it
export LD_LIBRARY_PATH="$INSTALL/lib:${TENSORFLOW_ROOT}/lib:${LD_LIBRARY_PATH:-}"
# geometry files etc. (the compiled-in resource directory is the build path)
export TPCRECO_RESOURCES="$INSTALL/resources"

cd "$USER_DIR/output"
exec "$INSTALL/bin/tpcWebGUI" "$RUN_CONFIG" \
  --web.port "$PORT" --web.bindAddress 127.0.0.1 \
  --output.fileName "TPCReco_$(date -u +%Y%m%dT%H%M%SZ)" \
  >> "$USER_DIR/tpcgui.log" 2>&1
