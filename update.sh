#!/bin/bash

# Reset PATH to minimal safe defaults
PATH=/usr/bin:/bin:/usr/sbin:/sbin

echo "❌ In-place updates are disabled in this CLI-only build."
echo "   Pull the desired revision locally and rerun ./setup.sh from that checkout."
exit 1
