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
# Data sets of the Open dialog (web.dataSetDirs, unless the configuration sets it): the *.json files
# in /opt/tpcgui-config and its subdirectories (host /scratch0/WarsawTPC/config, e.g. HIgS_2022_runs/),
# copied with the same path replacement to ~/tpcgui/datasets/ at every start (symlinks such as
# webGUI.json, the start-up configuration, are skipped).
# Output files: ~/tpcgui/output/TPCReco_<start time>_<input>.root, log: ~/tpcgui/tpcgui.log
#
# Exit button of the GUI, on a server started with "Start with: TPC GUI" (default URL /tpcgui/):
# the user's server is stopped too, so the next visit of the hub shows the spawn page. This uses
# the server's JupyterHub API token; the hub grants it the scope to stop its own server only for
# that choice (hub.extraConfig 05-server-token-scopes.py in config.yaml).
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
FROM=() TO=()
while read -r from to; do
  [[ -z "$from" || "$from" == \#* ]] && continue
  FROM+=("$from") TO+=("$to")
done < /opt/tpcgui/path-map.txt
map_paths() {  # map_paths IN OUT
  local content i
  content=$(<"$1")
  for i in "${!FROM[@]}"; do content=${content//"${FROM[i]}"/"${TO[i]}"}; done
  printf '%s\n' "$content" > "$2"
}
RUN_CONFIG="$USER_DIR/run-config.json"
map_paths "$CONFIG" "$RUN_CONFIG"
echo "$(date -u +%FT%TZ) tpcgui: configuration $CONFIG -> $RUN_CONFIG" >> "$USER_DIR/tpcgui.log"

# data sets of the Open dialog
DATASET_OPTION=()
DATASET_SRC=/opt/tpcgui-config
if ! grep -q '"dataSetDirs"' "$RUN_CONFIG" && [[ -d "$DATASET_SRC" ]]; then
  DATASETS="$USER_DIR/datasets"
  rm -rf "$DATASETS"
  dirs=()
  for src in "$DATASET_SRC" "$DATASET_SRC"/*/; do
    src=${src%/}
    [[ -d "$src" ]] || continue
    dst="$DATASETS${src#"$DATASET_SRC"}"
    n=0
    for f in "$src"/*.json; do
      [[ -f "$f" && ! -L "$f" ]] || continue
      mkdir -p "$dst"
      map_paths "$f" "$dst/${f##*/}"
      n=$((n + 1))
    done
    (( n )) && dirs+=("$dst")
  done
  if (( ${#dirs[@]} )); then
    DATASET_OPTION=(--web.dataSetDirs "$(IFS=,; echo "${dirs[*]}")")
    echo "$(date -u +%FT%TZ) tpcgui: data sets ${DATASET_SRC}/ -> ${dirs[*]}" >> "$USER_DIR/tpcgui.log"
  fi
fi

# allowedOptions.json of the installed version, in a private HOME: does not touch ~/.tpcreco
# of the user's own TPCReco builds
cp -f /opt/TPCReco/home/.tpcreco/config/allowedOptions.json "$USER_DIR/home/.tpcreco/config/"
export HOME="$USER_DIR/home"

# the profile removes TensorFlow from LD_LIBRARY_PATH for the notebooks; tpcWebGUI needs it
export LD_LIBRARY_PATH="$INSTALL/lib:${TENSORFLOW_ROOT}/lib:${LD_LIBRARY_PATH:-}"
# geometry files etc. (the compiled-in resource directory is the build path)
export TPCRECO_RESOURCES="$INSTALL/resources"

cd "$USER_DIR/output"
LOG="$USER_DIR/tpcgui.log"
LOG_START=$(stat -c %s "$LOG")
status=0
"$INSTALL/bin/tpcWebGUI" "$RUN_CONFIG" \
  --web.port "$PORT" --web.bindAddress 127.0.0.1 "${DATASET_OPTION[@]}" \
  --output.fileName "TPCReco_$(date -u +%Y%m%dT%H%M%SZ)" \
  >> "$LOG" 2>&1 || status=$?

# stopped with the Exit button (not by a signal or a crash) on a "TPC GUI" server: stop the server
if [[ $status -eq 0 && "${JUPYTERHUB_DEFAULT_URL:-}" == /tpcgui* ]] \
   && tail -c +$((LOG_START + 1)) "$LOG" | grep -q "Exit requested from the browser"; then
  echo "$(date -u +%FT%TZ) tpcgui: Exit in the GUI, stopping the JupyterHub server" >> "$LOG"
  python3 - >> "$LOG" 2>&1 <<'EOF' || true
import json, os, urllib.parse, urllib.request
api = os.environ["JUPYTERHUB_API_URL"]
headers = {"Authorization": "token " + os.environ["JUPYTERHUB_API_TOKEN"]}
try:
    # the hub user name from the hub: JUPYTERHUB_USER is overridden in config.yaml (02-user-env.py)
    # with the escaped name used for the home directories
    with urllib.request.urlopen(urllib.request.Request(api + "/user", headers=headers), timeout=30) as response:
        user = urllib.parse.quote(json.load(response)["name"], safe="")
    name = os.environ.get("JUPYTERHUB_SERVER_NAME", "")
    url = api + f"/users/{user}/" + (f"servers/{urllib.parse.quote(name, safe='')}" if name else "server")
    with urllib.request.urlopen(urllib.request.Request(url, method="DELETE", headers=headers), timeout=30) as response:
        print("tpcgui: server stop requested, HTTP", response.status)
except Exception as error:
    print("tpcgui: could not stop the server:", error)
EOF
fi
exit $status
