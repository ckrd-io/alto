#!/bin/sh
set -eu
. /etc/alto/env
systemctl daemon-reload
systemctl enable --now alto-swap.service
if [ "$ALTO_MOUNT" = "1" ]; then
  systemctl enable --now alto-mount.service
fi
systemctl enable --now alto-config.service
systemctl enable --now prometheus-node-exporter.service || true
case "$ALTO_ROLE" in
  validator) systemctl enable --now alto-validator.service ;;
  indexer) systemctl enable --now alto-indexer.service ;;
  monitoring)
    systemctl enable --now prometheus.service
    systemctl enable --now grafana-server.service
    ;;
  *)
    echo "alto-boot: unknown role $ALTO_ROLE" >&2
    exit 1
    ;;
esac
