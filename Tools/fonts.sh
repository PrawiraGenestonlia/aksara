#!/bin/sh
set -eu
cd "$(dirname "$0")/../Apps/Type"
url=https://raw.githubusercontent.com/google/fonts/main/ofl/manrope
curl -fsSL "$url/OFL.txt" -o Manrope-OFL.txt
curl -fsSL "$url/Manrope%5Bwght%5D.ttf" -o Manrope.ttf
