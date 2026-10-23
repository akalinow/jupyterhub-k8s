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

minikube ssh "sudo apt-get update && sudo apt-get install -y cuda-toolkit && sudo ln -sf /usr/local/cuda/bin/nvidia-cuda-mps-control /usr/bin/nvidia-cuda-mps-control && sudo systemctl restart containerd"

# Add the NVIDIA Helm repository
helm repo add nvidia https://nvidia.github.io/gpu-operator
helm repo update

# Install the GPU Operator
helm install gpu-operator nvidia/gpu-operator \
  --namespace gpu-operator \
  --create-namespace \
  --set mps.enabled=true

## Setup storage class and volumes
kubectl apply -f scratch/volumes.yaml

## Setup network forwarding for external access
#./scripts/setup_network.sh

## Create TLS secret
kubectl create secret tls tls-secret --cert=jupyterhub_CA.crt --key=jupyterhub_CA_pkcs1.pem 

## Add OAuth secret
./scripts/oauth_secret.sh

## Add allowed users secret
./scripts/users_secret.sh assets/users.json

## Add custom spawn page
kubectl create configmap jupyterhub-templates --from-file=assets/spawn.html 

#Set LCG versions to be used
export LCG_VERSION=LCG_105
export LCG_ARCH=x86_64-el9-gcc12-opt
kubectl create configmap configs --from-literal=LCG_VERSION=$LCG_VERSION --from-literal=LCG_ARCH=$LCG_ARCH

# Prefetch container images
kubectl run busybox --rm -it --image=gitlab-registry.cern.ch/akalinow/cmssw-docker/el9-cms:latest -- /bin/sh
kubectl run busybox --rm -it --image=kalinow/tensorflow-gpu:TF2.20 -- /bin/sh
kubectl run busybox --rm -it --image=busybox:latest -- /bin/sh

## Add cvmfs 
helm repo add sciencebox https://registry.cern.ch/chartrepo/sciencebox
helm repo update
kubectl apply -f cvmfs/volumes.yaml
helm upgrade --cleanup-on-fail \
      --install sciencebox sciencebox/cvmfs \
      --namespace default \
      --create-namespace \
      --values cvmfs/config.yaml 

printf "\033[1;36mWaiting for sciencebox-cvmfs daemonset rollout...\033[0m\n"
kubectl rollout status daemonset/sciencebox-cvmfs --timeout=300s
printf "\033[1;36mWaiting for sciencebox-cvmfs pod initialization...\033[0m\n"
kubectl wait --for=condition=ready pod -l app.kubernetes.io/instance=sciencebox,app.kubernetes.io/name=cvmfs --timeout=300s

# Add DESY ILC repository configuration
kubectl patch configmap sciencebox-cvmfs-cfgmap-config-d --patch-file cvmfs/ilc.desy.de.yaml

# Prefetch some cvmfs directories
kubectl apply -f cvmfs/test-pod.yaml
printf "\033[1;36mWaiting for cvmfs-test pod to be ready...\033[0m\n"
kubectl wait --for=condition=ready pod/cvmfs-test --timeout=300s
kubectl cp cvmfs/fetch_cvmfs.sh cvmfs-test:/tmp/fetch_cvmfs.sh
kubectl exec cvmfs-test -- sh /tmp/fetch_cvmfs.sh

## Add JupyterHub
helm repo add jupyterhub https://hub.jupyter.org/helm-chart/
helm repo update
helm upgrade --cleanup-on-fail \
  --install jupyterhub jupyterhub/jupyterhub \
  --namespace default \
  --create-namespace \
  --version=4.3.2 \
  --timeout=600s \
  --values config.yaml

