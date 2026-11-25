#!/bin/sh
# Rendered manifests on stdin -> stdout: drop crond's debug flags of the cvmfs-prefetcher container
exec sed -E 's@(command: \["/usr/sbin/crond", "-n", "-s")(, "-x", "[^"]*")\]@\1]@'
