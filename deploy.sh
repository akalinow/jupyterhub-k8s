#!/usr/bin/env bash
set -euo pipefail

MINIKUBE_DRIVER='docker'

#   - k8s releases: https://github.com/kubernetes/kubernetes/releases
KUBERNETES_VERSION='v1.34.0'

# Directory for persisten user data and cvmfs cache on the host, mounted as `scratch` in the cluster
LOCAL_SCRATCH_DIR='/scratch0'


## Start minikube
minikube start --mount --mount-string=$LOCAL_SCRATCH_DIR:/scratch --mount-type=virtiofs \
--driver=$MINIKUBE_DRIVER --kubernetes-version=$KUBERNETES_VERSION \
--container-runtime=docker --gpus all \
--docker-opt dns=1.1.1.1 --docker-opt dns=8.8.8.8

minikube ssh -- "cat <<'EOF' | sudo tee /etc/resolv.conf >/dev/null
nameserver 1.1.1.1
nameserver 8.8.8.8
options timeout:2 attempts:2
EOF"

## Setup storage class and volumes
kubectl apply -f scratch/volumes.yaml

## Setup network forwarding for external access
#./scripts/setup_network.sh

# Create-or-update helper: renders the object client-side and applies it,
# so re-running this script does not fail on already existing objects.
kube_create_or_update() {
  kubectl create "$@" --dry-run=client -o yaml | kubectl apply -f -
}

## Create TLS secret
kube_create_or_update secret tls tls-secret --cert=jupyterhub_CA.crt --key=jupyterhub_CA_pkcs1.pem

## Add OAuth secret (the script uses plain `kubectl create`, so remove any old secret first)
kubectl delete secret google-oauth-secret --ignore-not-found
bash ./scripts/oauth_secret.sh

## Add allowed users secret
./scripts/users_secret.sh assets/users.json

## Custom spawn page and login page (animated CMS, Super-Kamiokande, DUNE, AMBER, NA61/SHINE,
## WarsawTPC, LUXE and DMStack events)
kube_create_or_update configmap jupyterhub-templates --from-file=assets/spawn.html \
  --from-file=assets/login.html --from-file=assets/cms-event.html --from-file=assets/sk-event.html \
  --from-file=assets/dune-event.html --from-file=assets/amber-event.html --from-file=assets/na61-event.html \
  --from-file=assets/warsawtpc-event.html --from-file=assets/luxe-event.html \
  --from-file=assets/dmstack-event.html

## Logos left of the announcement banner on the spawn page (PNG, JPEG or SVG; all files under
## 1 MB together: ConfigMap limit): the institute logo INSTITUTE_LOGO (stored as institute-logo.<ext>)
## and, right of it, the group logo SPAWN_LOGO. Each is a link: INSTITUTE_LOGO_LINK, SPAWN_LOGO_LINK.
## Override with e.g. SPAWN_LOGO=<file> ./deploy.sh; an empty value (SPAWN_LOGO=) leaves the logo
## (or the link) out.
SPAWN_LOGO="${SPAWN_LOGO-assets/images/ZCiOF_logo_600.png}"
SPAWN_LOGO_LINK="${SPAWN_LOGO_LINK-https://hep.fuw.edu.pl}"
INSTITUTE_LOGO="${INSTITUTE_LOGO-assets/images/FUW_symbol.png}"
INSTITUTE_LOGO_LINK="${INSTITUTE_LOGO_LINK-https://www.fuw.edu.pl}"
kube_create_or_update configmap jupyterhub-spawn-logo ${SPAWN_LOGO:+--from-file="$SPAWN_LOGO"} \
  ${SPAWN_LOGO_LINK:+--from-literal=link="$SPAWN_LOGO_LINK"} \
  ${INSTITUTE_LOGO:+--from-file=institute-logo."${INSTITUTE_LOGO##*.}"="$INSTITUTE_LOGO"} \
  ${INSTITUTE_LOGO_LINK:+--from-literal=institute-link="$INSTITUTE_LOGO_LINK"}

## Spawn page profiles (profiles/*.yaml, read by the hub at every spawn page) and their scripts
## (profiles/scripts/, mounted at /opt/profile-scripts in the notebook pods).
## After editing them, re-running these two lines is enough: no helm upgrade needed.
kube_create_or_update configmap jupyterhub-profiles --from-file=profiles/
kube_create_or_update configmap jupyterhub-profile-scripts --from-file=profiles/scripts/

#Set LCG versions to be used
export LCG_VERSION=LCG_105
export LCG_ARCH=x86_64-el9-gcc12-opt
kube_create_or_update configmap configs --from-literal=LCG_VERSION=$LCG_VERSION --from-literal=LCG_ARCH=$LCG_ARCH

## TPC GUI (tpcWebGUI) in the WarsawTPC profile: jupyter-server-proxy launcher + TPCReco build
## from the working copy /scratch0/WarsawTPC/TPCReco (PersistentVolume tpcreco-src-pv)
kubectl apply -f tpcgui/volumes.yaml
kube_create_or_update configmap tpcgui \
  --from-file=tpcgui/jupyter_server_config.json --from-file=tpcgui/tpcgui.sh \
  --from-file=tpcgui/tpcwebgui.json --from-file=tpcgui/build-tpcreco.sh \
  --from-file=tpcgui/path-map.txt
# (re)build TPCReco: incremental (fast when the source is unchanged); the first build takes 10-20 min and runs
# in the background (kubectl logs -f job/build-tpcreco)
kubectl delete job build-tpcreco --ignore-not-found
kubectl apply -f tpcgui/build-job.yaml

# Prefetch container images into the minikube node (non-interactive).
# Keep this list in sync with the profile images in config.yaml.
PREFETCH_IMAGES=(
  gitlab-registry.cern.ch/akalinow/cmssw-docker/el9-cms:latest
  akalinow/tensorflow-gpu:TF2.20
  busybox:latest
)
for image in "${PREFETCH_IMAGES[@]}"; do
  printf "\033[1;36mPulling %s...\033[0m\n" "$image"
  minikube ssh -- docker pull "$image"
done

## Add cvmfs 
helm repo add sciencebox https://registry.cern.ch/chartrepo/sciencebox
helm repo update
kubectl apply -f cvmfs/volumes.yaml
# post-renderer plugin: prefetcher crond without the debug output hard-coded in the chart
helm plugin list | grep -q '^cvmfs-quiet-prefetcher' || helm plugin install cvmfs/quiet-prefetcher
helm upgrade --cleanup-on-fail \
      --install sciencebox sciencebox/cvmfs \
      --namespace default \
      --create-namespace \
      --values cvmfs/config.yaml \
      --post-renderer cvmfs-quiet-prefetcher

printf "\033[1;36mWaiting for sciencebox-cvmfs daemonset rollout...\033[0m\n"
kubectl rollout status daemonset/sciencebox-cvmfs --timeout=300s
printf "\033[1;36mWaiting for sciencebox-cvmfs pod initialization...\033[0m\n"
kubectl wait --for=condition=ready pod -l app.kubernetes.io/instance=sciencebox,app.kubernetes.io/name=cvmfs --timeout=300s

# Configuration of the repositories outside the cern.ch, egi.eu and opensciencegrid.org domains
# (ilc.desy.de, sw.hsf.org); the helm upgrade resets the ConfigMap
kubectl patch configmap sciencebox-cvmfs-cfgmap-config-d --patch-file cvmfs/config.d.yaml

# Prefetch some cvmfs directories
kubectl apply -f cvmfs/test-pod.yaml
printf "\033[1;36mWaiting for cvmfs-test pod to be ready...\033[0m\n"
kubectl wait --for=condition=ready pod/cvmfs-test --timeout=300s
kubectl cp cvmfs/fetch_cvmfs.sh cvmfs-test:/tmp/fetch_cvmfs.sh
kubectl exec cvmfs-test -- sh /tmp/fetch_cvmfs.sh || printf "\033[1;33mcvmfs prefetch failed (non-fatal), continuing\033[0m\n"

## Add JupyterHub
helm repo add jupyterhub https://hub.jupyter.org/helm-chart/
helm repo update
helm upgrade --cleanup-on-fail \
  --install jupyterhub jupyterhub/jupyterhub \
  --namespace default \
  --create-namespace \
  --version=4.4.4 \
  --timeout=600s \
  --values config.yaml

