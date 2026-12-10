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

The spawn page template is `assets/spawn.html` (ConfigMap `jupyterhub-templates`). Left of the
announcement banner are two logos on a white plate, each a link opened in a new tab: the
Faculty of Physics logo `assets/images/FUW_symbol.png` (`INSTITUTE_LOGO` in `deploy.sh`, link
`INSTITUTE_LOGO_LINK`, default `https://www.fuw.edu.pl`) and the group logo
`assets/images/ZCiOF_logo_600.png` (cropped and scaled copy of `ZCiOF_logo.png`; `SPAWN_LOGO`, link
`SPAWN_LOGO_LINK`, default `https://hep.fuw.edu.pl`). PNG, JPEG or SVG, under 1 MB together (the
ConfigMap size limit); an empty value (`SPAWN_LOGO=`) leaves a logo or link out. Below the banner:
the animated event display of a random experiment (one of the eight `assets/*-event.html`, chosen at
every page view), the selection menu and the server status.
To change only the logos or the links:
```bash
kubectl create configmap jupyterhub-spawn-logo --from-file=<group logo> --from-literal=link=<URL> \
  --from-file=institute-logo.png=<institute logo> --from-literal=institute-link=<URL> \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl rollout restart deploy/hub     # the logos and the links are read at hub start
```

The right column shows the server status, read at every page view (`hub.extraConfig`
`07-spawn-stats.py` in `config.yaml`): running user servers, CPU load (5 min average) and memory
of the machine.

### Login page

The login page (`assets/login.html`, extending the stock JupyterHub `login.html`) shows the title,
the sign-in button and an animated CMS event display (`assets/cms-event.html`, also on the spawn
page): a transverse view of the detector at true scale with a new simulated, illustrative event
every ~2.5 s (Z → μμ/ee, W → eν/μν, H → γγ, H → 4μ, dijet, tt̄), drawn on a canvas with inline
JavaScript, no external files. It follows the hub's light/dark theme and shows still pictures
(a new one every 4 s) for `prefers-reduced-motion`.

Next to it (below it on narrow screens) is the Super-Kamiokande display (`assets/sk-event.html`):
the inner detector (33.8 m × 36.2 m) cut through along a vertical plane and seen in perspective
(back half of the wall, floor and ceiling with PMTs). A neutrino comes from above or below and
the Cherenkov light (42°) of the outgoing particles is traced to the cylinder, so the rings have
their true projected shape: ν_μ CC (muon: sharp ring, filled as the muon slows down), ν_e CC
(electron shower: fuzzy ring), NC π⁰ (two fuzzy rings from photon conversions). Hit PMTs are
coloured by charge.

Third in that row is the DUNE display (`assets/dune-event.html`), in the style of the
ProtoDUNE-SP event pictures: collection-plane view, wires along the beam against drift time,
charge as a heat map on deep blue, with the true chamber proportions of ProtoDUNE-SP (the DUNE
prototype at CERN: 3 anode planes, 6.9 m, by 3.6 m drift). Simulated test-beam events: π⁺ and
proton hadronic interactions (Bragg peaks, secondary interactions, π → μ → e decays, π⁰ showers
detached from the vertex, neutron blips), e⁺ electromagnetic shower, π⁺ charge exchange; cosmic
muons with δ-rays and ³⁹Ar blips in every event. The image is revealed in drift-time order.

Under them is the AMBER display (`assets/amber-event.html`, CERN SPS M2 beam line): top view of
the two-stage spectrometer at approximate COMPASS/AMBER positions (target/TPC, SM1 1.0 T·m,
RICH-1, ECAL1, HCAL1, MF1, MW1, SM2 4.4 T·m, ECAL2, HCAL2, MF2, MW2, tracking stations), transverse
scale ×3.5. Events: μp elastic scattering with the recoil proton in the TPC (proton radius),
Drell–Yan μ⁺μ⁻, antiproton production p + He → p̄ X, Primakoff π⁻γ. Tracks bend in the dipoles,
stop in the magnet yokes, calorimeters and muon filters; RICH-1 Cherenkov light, ECAL/HCAL
deposits and muon wall hits as in the CMS display.

Next to it (below it on narrow screens) is the NA61/SHINE display (`assets/na61-event.html`,
CERN SPS H2 beam line): top view at true scale, approximate positions, layout after the LS2
upgrade (since 2022): target with the Vertex Detector, VTX-1 1.5 T and VTX-2 1.1 T with VTPC-1/2,
GTPC and FTPCs on the beam line, MTPC-L/R, Geometry Reference Chambers GRC-1/2, MRPC ToF-L/R
walls and the forward F-ToF, Projectile Spectator Detector in two parts (MPSD with a central hole,
FPSD behind it). Events: central and peripheral Pb+Pb at 150A GeV/c, Ar+Sc (system-size scan),
p + C at 31 GeV/c (T2K neutrino flux); charged tracks coloured by charge with TPC clusters,
ToF hits, neutral spectators through the MPSD hole and their energy in the MPSD/FPSD. Each event is drawn once and revealed
along the beam, so hundreds of tracks animate smoothly.

Under them is the WarsawTPC display (`assets/warsawtpc-event.html`, formerly ELITPC): active-target
TPC for photonuclear reactions in a γ beam. Top view of the active volume at true scale
(33.2 cm × 20 cm, 19.6 cm drift) with the U, V, W strip directions at 60° (1.5 mm pitch), and
the three projections UZ, VZ, WZ (drift time horizontal, strips vertical), filled in drift-time order in the ROOT parula palette.
Events in CO₂: ¹⁶O(γ,α)¹²C at 250 mbar (long α, short ¹²C, back to back), ¹²C(γ,3α) through
⁸Be + α and direct breakup at 130 mbar, with Bragg peaks at the track ends.

Next to it is the LUXE display (`assets/luxe-event.html`, DESY, electron-laser mode): top view,
approximate layout, transverse scale ×2. The 16.5 GeV European XFEL bunch and the laser pulse
(crossing angle 17.2°) meet at the interaction point; a dipole (≈ 1 T) bends positrons to the
4-layer pixel tracker and ECAL-P, electrons to the scintillation screen and the Cherenkov
detector; photons go on to the photon detectors about 10 m downstream. Trident events
e⁻ + nω_L → e⁻ e⁺ e⁻ with the flood of Compton photons and electrons, at three laser intensities.

At the bottom is the DMStack display (`assets/dmstack-event.html`; STACK, Search plaTform for
Astroparticles at PlanCK scale), a simplified, schematic version of the
`STACK_dark_matter_event_v13.gif` animation: oblique view of the six detector layers L0–L5 at
0.00, 0.39, 1.04, 1.43, 2.08 and 2.47 m, strips measuring X and Y alternately. A slow heavy dark
matter candidate (heavy gravitino, M ~ M_P, β ≈ 10⁻³, v ≈ 300 km/s) crosses the stack; the
fired strips light up, the hits are marked, and counters show the hits and the time of flight
(8.2 µs over 2.47 m).

The files are in the ConfigMap `jupyterhub-templates`; after changing them:
```bash
kubectl create configmap jupyterhub-templates --from-file=assets/spawn.html --from-file=assets/login.html \
  --from-file=assets/cms-event.html --from-file=assets/sk-event.html --from-file=assets/dune-event.html \
  --from-file=assets/amber-event.html --from-file=assets/na61-event.html --from-file=assets/warsawtpc-event.html \
  --from-file=assets/luxe-event.html --from-file=assets/dmstack-event.html \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl rollout restart deploy/hub     # the hub caches the templates it has loaded
```

### Event displays on other web pages (WordPress)

`scripts/build_standalone.py` turns each animation (`assets/<name>-event.html`) into a standalone
page `standalone/<name>.html` for an `<iframe>`: no files from elsewhere, transparent
background, light theme by default (`?theme=dark`, or `?theme=auto` for the visitor's own
setting). Each page is laid out at its design width and scaled down as a whole in a narrower
frame, so the iframe keeps a fixed aspect ratio. `standalone/index.html` shows all of them with
their iframe code. Re-run after changing an animation:
```bash
python3 scripts/build_standalone.py
```
Put the `standalone/` files on any web server, e.g. the one of the WordPress site (by SFTP, in a
folder such as `wp-content/uploads/event-displays/`; the WordPress media library refuses `.html`
uploads by default), and paste the iframe code into a Custom HTML block, with `BASE_URL`
replaced by the address of that folder, e.g.:
```html
<iframe src="https://example.org/wp-content/uploads/event-displays/cms.html" title="CMS event display"
        loading="lazy" style="width:100%;max-width:320px;aspect-ratio:320/412;border:0;"></iframe>
```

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