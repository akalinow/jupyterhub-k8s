#!/bin/bash
cat << EOF > $HOME/.bash_profile
export PS1='[\t] \[\e[91m\]hepuser\[\e[0m\] '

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

alias rm='rm -i'
alias ls='ls --color=auto'                          
EOF

mkdir -p  /home/jovyan/.jupyter/lab/user-settings/@jupyterlab/filebrowser-extension/
cat << EOF > /home/jovyan/.jupyter/lab/user-settings/@jupyterlab/notebook-extension/tracker.jupyterlab-settings
{
    "codeCellConfig": {
        "lineNumbers": true
    }
}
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
# Remove kennels installed by LCG
KERNEL_DIR=$HOME/.local/share/jupyter/kernels
rm -rf $KERNEL_DIR/* 
