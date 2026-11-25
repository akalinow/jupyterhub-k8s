# jupyterhub-k8s
K8S configuration of jupyterhub for Faculty of Physics, University of Warsaw. 
Setup includes: 

* authentication via Google OAuth, with allowed users listed in a secret
* user directories are persisted on a volume [mounted](deploy.sh#L13) from the bare-metal  directory mounted as `scratch`
* access to cvmfs repositories, listed in [cvmfs/config.yaml](cvmfs/config.yaml)
* cvmfs cache on bare metal directory mounted as `scratch`
* custom spawn page

## Prerequisites

* [Docker](https://docs.docker.com/engine/install/ubuntu/)
* [minikube](https://minikube.sigs.k8s.io/docs/start/)
* [helm](https://helm.sh/docs/intro/install/)
* [kubectl](https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/)
* [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/install-guide.html#docker) (optional, for GPU support)

Add admin user to Docker group to allow running docker commands without sudo:
```bash
sudo usermod -aG docker $USER
```


## Installation

```bash
git clone https://github.com/akalinow/jupyterhub-k8s.git
cd jupyterhub-k8s
```

Enable the repository git hooks. The pre-commit hook blocks commits of the
secret templates `scripts/oauth_secret.sh` and `assets/users.json`:
```bash
git config core.hooksPath .githooks
```

Tell git to ignore your local edits of the secret templates, so real credentials
and user lists never show up in `git status` or get committed by accident:
```bash
git update-index --skip-worktree scripts/oauth_secret.sh assets/users.json
```
To change the templates on purpose, run `git update-index --no-skip-worktree <file>` first.

Set the TLS certificate and key for the server if you do not have them already.
Note selfsigned certificate will generate a warning in the browser.
Use the pkcs1 format for the key, as the pkcs8 format is not supported by jupyterhub.
Use your server's hostname in the certificate's common name (CN) field 

```bash
openssl req -x509 -nodes -newkey rsa:2048 -keyout jupyterhub_CA.key \
        -out jupyterhub_CA.crt -subj "/CN=hostname" -days 99999
openssl pkcs8 -topk8 -inform PEM -outform PEM -in jupyterhub_CA.key -out jupyterhub_CA_pkcs1.pem -nocrypt
```
Fill OAuth values in `scripts/oauth_secret.sh` and add users to `assets/users.json`, then run the deployment script:
```bash
./deploy.sh
```
The script can be re-run safely: existing secrets and configmaps are updated in place
and the helm releases are upgraded. Container images used by the spawn profiles are
pre-pulled into the minikube node; keep the `PREFETCH_IMAGES` list in `deploy.sh`
in sync with the images in `config.yaml`.

The `WarsawTPC` profile uses `image_pull_policy: Never`, so its image has to be loaded
into minikube by hand from a local archive:
```bash
minikube image load elitpc_tpcreco-with_tf_latest.tar
```

Access the JupyterHub instance at https://localhost:32443 and log in with Google accounts listed in `users.json`.

## Restart after full stop (i.e bare metal reboot)
```bash
minikube start 
```