#!/bin/bash
#Create Jupyter kernel for PyROOT with LCG environment
KERNEL_DIR=$HOME/.local/share/jupyter/kernels
mkdir -p $KERNEL_DIR
#Copy kernels
cp -rL /cvmfs/sft.cern.ch/lcg/views/${LCG_VERSION}/${LCG_ARCH}/share/jupyter/kernels/* $KERNEL_DIR/
cp -rL /cvmfs/sft.cern.ch/lcg/views/${LCG_VERSION}/${LCG_ARCH}/etc/notebook/kernels/* $KERNEL_DIR/

# Copy tutorials to user home (link does not work in this setup)
cp -r /cvmfs/sft.cern.ch/lcg/views/${LCG_VERSION}/${LCG_ARCH}/share/jupyter/tutorials $HOME/ROOT_tutorials

#Remove R kernel which does not work in this setup
rm -rf $KERNEL_DIR/ir

#Fix the PyROOT kernel to source the LCG environment before starting the kernel
rm -rf $KERNEL_DIR/root_cpp
mv $KERNEL_DIR/root $KERNEL_DIR/root_cpp

cat > $KERNEL_DIR/python3/kernel.json << EOF
{
  "argv": [
    "/bin/bash",
    "-l",
    "-c",
    "source /cvmfs/sft.cern.ch/lcg/views/${LCG_VERSION}/${LCG_ARCH}/setup.sh && exec python -m ipykernel_launcher -f {connection_file}"
  ],
  "display_name": "Python (${LCG_VERSION})",
  "language": "python",
  "env": {
    "PYTHONNOUSERSITE": "1",
    "LC_ALL": "C",
    "LANG": "C"
  },
  "metadata": {
    "debugger": true
  }
}
EOF

#Fix ROOT C++ kernel to source the LCG environment before starting the kernel
cat > $KERNEL_DIR/root_cpp/kernel.json << EOF
{
  "argv": [
    "/bin/bash",
    "-l",
    "-c",
    "source /cvmfs/sft.cern.ch/lcg/views/${LCG_VERSION}/${LCG_ARCH}/setup.sh && exec python3 -m JupyROOT.kernel.rootkernel -f {connection_file}"
  ],
  "display_name": "C++ (${LCG_VERSION})",
  "language": "cpp"
} 
EOF

mkdir -p  /home/jovyan/.jupyter/lab/user-settings/@jupyterlab/filebrowser-extension/
cat << EOF > /home/jovyan/.jupyter/lab/user-settings/@jupyterlab/notebook-extension/tracker.jupyterlab-settings
{
    "codeCellConfig": {
        "lineNumbers": true
    }
}
EOF

cat << EOF > $HOME/.bash_profile
export PS1='[\t] \[\e[91m\]hepuser\[\e[0m\] '
# environment setup functions
lcg() { source /cvmfs/sft.cern.ch/lcg/views/${LCG_VERSION}/${LCG_ARCH}/setup.sh; unset PYTHONHOME;}
ilc() { source /cvmfs/ilc.desy.de/initILCSOFT.sh v01-10; }
key4hep() { source /cvmfs/sw.hsf.org/key4hep/setup.sh "\$@"; }
dune() { echo "DUNE software environment is not available in this image."; }
sk() { echo "SK software environment is not available in this image."; }

echo -e "\e[31m      ▗▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▖"
echo -e "     ▟██████████████████████████████████████▙"
echo -e "    ▟█▀▀                                ▀▀█▙"
echo -e "   ▟█    \e[30m███████╗ ██████╗██╗ ██████╗ ███████╗\e[31m   █▙"
echo -e "  ▟█     \e[30m╚══███╔╝██╔════╝██║██╔═══██╗██╔════╝\e[31m    █▙"
echo -e " ▟█        \e[30m███╔╝ ██║     ██║██║   ██║█████╗\e[31m       █▙"
echo -e " ▜█       \e[30m███╔╝  ██║     ██║██║   ██║██╔══╝\e[31m       ▛█"
echo -e "  ▜█     \e[30m███████╗╚██████╗██║╚██████╔╝██║\e[31m         ▛█"
echo -e "   ▜█    \e[30m╚══════╝ ╚═════╝╚═╝ ╚═════╝ ╚═╝\e[31m        ▛█"
echo -e "    ▜█▄▄                                ▄▄█▛"
echo -e "     ▜██████████████████████████████████████▛"
echo -e "      ▝▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▘\e[0m"
echo ""

echo -e "\e[94mAvailable environment setup functions:\e[0m"
[ -f /cvmfs/sft.cern.ch/lcg/views/${LCG_VERSION}/${LCG_ARCH}/setup.sh ] && \
  echo -e "\e[94m  lcg     - \e[0m cvmfs setup of the LCG software environment (ROOT, Pythia, G4, etc.)"
[ -f /cvmfs/ilc.desy.de/initILCSOFT.sh ] && \
  echo -e "\e[94m  ilc     - \e[0m cvmfs setup of the ILC software environment"
[ -f /cvmfs/sw.hsf.org/key4hep/setup.sh ] && \
  echo -e "\e[94m  key4hep - \e[0m cvmfs setup of the Key4hep software stack (FCC, CEPC, CLIC, ILC), latest release;\n             key4hep -r <release>: a given release, key4hep --list-releases: the releases"
echo -e "\e[94m  Usage: \e[0m type the function name to activate the environment; use one per shell"
echo ""

alias rm='rm -i'
alias ls='ls --color=auto'   
        
EOF

cat << EOF > $HOME/.jupyter/jupyter_server_config.py
c.ServerApp.terminado_settings = {
  "shell_command": ["/bin/bash","-l","-i"]
}
c.LabApp.page_config_data = {
"defaultViewers": {
    "json": "Editor"
  }
}
EOF

#Start JupyterHub singleuser process
exec jupyterhub-singleuser
