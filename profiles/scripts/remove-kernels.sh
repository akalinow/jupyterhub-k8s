#!/bin/bash
# postStart of the AI/ML, WarsawTPC and OpenMC profiles: remove the Jupyter kernels that the
# Generic HEP profile installs from LCG into the (shared) home directory; they do not work here
KERNEL_DIR=$HOME/.local/share/jupyter/kernels
rm -rf $KERNEL_DIR/*
