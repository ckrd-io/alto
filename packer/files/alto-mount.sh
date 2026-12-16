#!/bin/sh
# Mount the indexer EBS volume. Nitro presents /dev/xvdf as /dev/nvme1n1.
set -eu
mkdir -p /var/lib/alto-indexer
dev=""
for candidate in /dev/nvme1n1 /dev/xvdf /dev/sdf; do
  if [ -b "$candidate" ]; then
    dev=$candidate
    break
  fi
done
if [ -z "$dev" ]; then
  echo "alto-mount: data volume is not attached" >&2
  exit 1
fi
if ! blkid "$dev" >/dev/null 2>&1; then
  mkfs.ext4 -L alto-indexer "$dev"
fi
grep -q '/var/lib/alto-indexer' /etc/fstab || echo "$dev /var/lib/alto-indexer ext4 defaults,nofail 0 2" >> /etc/fstab
mountpoint -q /var/lib/alto-indexer || mount /var/lib/alto-indexer
