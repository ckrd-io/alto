#!/bin/sh
# Inside the compose container. Local generate artifacts use 127.0.0.1.
set -eu
install -d /var/lib/alto-indexer /etc/alto
cp /opt/alto/artifacts/indexer.yaml /etc/alto/indexer.yaml
indexer --config /etc/alto/indexer.yaml >/tmp/indexer.log 2>&1 &
echo $! >/tmp/indexer.pid
for config in /opt/alto/artifacts/*.yaml; do
  base=$(basename "$config")
  case "$base" in
    indexer.yaml|config.yaml|peers.yaml) continue ;;
  esac
  validator --peers /opt/alto/artifacts/peers.yaml --config "$config" >/tmp/"$base".log 2>&1 &
done
wait
