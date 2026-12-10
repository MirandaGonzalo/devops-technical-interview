#!/usr/bin/env bash
# Borra el cluster de kind con todo lo que tiene adentro (incluido el volumen de Postgres).
set -euo pipefail
kind delete cluster --name craftech
