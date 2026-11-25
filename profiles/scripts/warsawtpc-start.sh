#!/bin/bash
#Remove tensorflow from LD_LIBRARY_PATH to avoid conflicts with the version installed in the image
export LD_LIBRARY_PATH=$(echo $LD_LIBRARY_PATH | tr ':' '\n' | grep -v 'tensorflow' | tr '\n' ':')
#Start JupyterHub singleuser process
exec jupyterhub-singleuser
