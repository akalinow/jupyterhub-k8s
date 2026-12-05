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

### Spawn page

The spawn page template is `assets/spawn.html` (ConfigMap `jupyterhub-templates`). The image left of
the selection menu is `assets/images/ZCiOF_logo_600.png` by default (cropped and scaled
copy of `ZCiOF_logo.png`); choose another one with the
`SPAWN_LOGO` variable of `deploy.sh` (PNG, JPEG or SVG under 1 MB, the ConfigMap size limit;
`SPAWN_LOGO=` with an empty value shows no image). The image links to `SPAWN_LOGO_LINK`
(default `https://hep.fuw.edu.pl`, opened in a new tab; empty: no link). To change only the
image or the link:
```bash
kubectl create configmap jupyterhub-spawn-logo --from-file=<image file> --from-literal=link=<URL> \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl rollout restart deploy/hub     # the image and the link are read at hub start
```

The right column shows the server status, read at every page view (`hub.extraConfig`
`07-spawn-stats.py` in `config.yaml`): running user servers, CPU load (5 min average) and memory
of the machine.

### Named servers

Users listed in the optional `namedServerUsers` key of `assets/users.json` (same format as `users`)
may run up to 2 named servers besides the default one ("Add New Server" on the hub home page).
Named servers are never stopped by the idle culler; default servers are culled after
`cull.timeout` (1 h) as before (`hub.extraConfig` `08-named-servers.py`). After changing the list:
```bash
./scripts/users_secret.sh assets/users.json
kubectl rollout restart deploy/hub
```

### Spawn page profiles

The images offered on the spawn page are defined one per file in `profiles/`:

```
profiles/
├── 01-generic-hep.yaml      # one KubeSpawner profile each; offered in file name order
├── 02-ai-ml.yaml
├── 03-warsawtpc.yaml
├── openmc.yaml.disabled     # hidden: only *.yaml files are offered
└── scripts/                 # start/postStart scripts, in the notebook pods at /opt/profile-scripts
    ├── hep-start.sh
    ├── warsawtpc-start.sh
    ├── openmc-poststart.sh
    └── remove-kernels.sh
```

`deploy.sh` stores them in the ConfigMaps `jupyterhub-profiles` and `jupyterhub-profile-scripts`.
The hub reads the profile files at every spawn page (`hub.extraConfig` `04-profiles.py` in
`config.yaml`), so after editing a profile or a script only the ConfigMaps need updating, no
`helm upgrade` (the change reaches the hub pod within about a minute):

```bash
kubectl create configmap jupyterhub-profiles --from-file=profiles/ --dry-run=client -o yaml | kubectl apply -f -
kubectl create configmap jupyterhub-profile-scripts --from-file=profiles/scripts/ --dry-run=client -o yaml | kubectl apply -f -
```

To hide a profile, rename it so it does not end in `.yaml`; to show it again, rename it back.
A profile file that cannot be parsed is skipped (see `kubectl logs deploy/hub`).

### TPC GUI in the WarsawTPC profile

The `WarsawTPC` profile has a **TPC GUI** entry in the JupyterLab launcher: the TPCReco event
display `tpcWebGUI`, started and proxied by `jupyter-server-proxy` (installed in the image, see
TPCReco `docker/Dockerfile`) at `https://<hub>/user/<name>/tpcgui/`. It runs inside the user's
server, so it is protected by the JupyterHub login, and every user has their own GUI instance.

* `tpcgui/`: launcher configuration (`jupyter_server_config.json`), start script (`tpcgui.sh`),
  default GUI configuration (`tpcwebgui.json`), all in the ConfigMap `tpcgui`,
* TPCReco is compiled by the Job `build-tpcreco` (`tpcgui/build-job.yaml`, started by `deploy.sh`)
  from the working copy `/scratch0/WarsawTPC/TPCReco`, as it is (uncommitted changes included).
  The working copy is the PersistentVolume `tpcreco-src-pv` (`tpcgui/volumes.yaml`), mounted
  read-only at `/scratch/WarsawTPC/TPCReco` in the Job and in the notebooks: the same path, because
  source paths (e.g. `resources/`) are compiled into the binaries. The build directory and the
  installation are in `/scratch0/jupyterhub/tpcreco`, mounted read-only at `/opt/TPCReco`; nothing
  is written into the working copy. After changing the source, rebuild (incremental):
  ```bash
  kubectl delete job build-tpcreco --ignore-not-found && kubectl apply -f tpcgui/build-job.yaml
  kubectl logs -f job/build-tpcreco
  ```
  Do not rebuild while people use the GUI: running GUIs keep the old libraries until reopened.
* data: `/scratch0/WarsawTPC/HIgS_2022` and `HIgS_2026` (CIFS shares) as `/data/HIgS_2022`,
  `/data/HIgS_2026`; the shares must be mounted on the host before minikube starts,
* GUI configuration, first found of: `~/tpcgui/tpcwebgui.json` (personal), the shared
  `/scratch0/WarsawTPC/config/webGUI.json` (mounted at `/opt/tpcgui-config`; point the
  `webGUI.json` symlink to another file to switch), the built-in `tpcgui/tpcwebgui.json`.
  Paths of other machines in it are replaced by the pod paths listed in `tpcgui/path-map.txt`
  (e.g. `/home/akalinow/scratch/ELITPC/data/HIgS_2026` → `/data/HIgS_2026`); `/scratch_cmsse`
  paths work unchanged. The configuration actually used is `~/tpcgui/run-config.json`,
* data sets of the Open dialog (`web.dataSetDirs`): the `*.json` files in
  `/scratch0/WarsawTPC/config` and its subdirectories (e.g. `HIgS_2022_runs/`, `HIgS_2026_runs/`),
  copied with the same path replacement to `~/tpcgui/datasets/` at every GUI start (symlinks such
  as `webGUI.json` are skipped; a configuration that sets `web.dataSetDirs` itself is used as is),
* per user: `~/tpcgui/output/` output ROOT files, `~/tpcgui/tpcgui.log` log.

If the image is reloaded from an archive made before this change, add the proxy again:
`pip3 install 'jupyter-server-proxy==4.*'` in the image (TPCReco `docker/Dockerfile` has it).

Access the JupyterHub instance at https://localhost:32443 and log in with Google accounts listed in `users.json`.

## Restart after full stop (i.e bare metal reboot)
Mount the CIFS data shares on the host first (`/scratch0/WarsawTPC/HIgS_2022`, `HIgS_2026`):
the node sees only the mounts that exist under `/scratch0` when minikube starts.
```bash
minikube start 
```
The node's DNS configuration is reset by the restart; set it again as `deploy.sh` does:
```bash
minikube ssh -- "printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\noptions timeout:2 attempts:2\n' | sudo tee /etc/resolv.conf >/dev/null"
```