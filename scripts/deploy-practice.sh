#!/usr/bin/env bash
# Practice deployment: NOT Azure. Same servers as in Azure, but in the local Docker.
# Usage: scripts/deploy-practice.sh <image>
exec bash "$(dirname "$0")/deploy-servers.sh" "$@"
