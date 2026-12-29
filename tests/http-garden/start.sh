#!/bin/bash

# The target listens on 0.0.0.0:80 in the clear, as most of the Garden's do.
# GARDEN_TLS=1 moves it to 443, with the certificate pair the soil image
# generated at /app/garden.crt.

set -euo pipefail

exec /app/target/HermodGarden
