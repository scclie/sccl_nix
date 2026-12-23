set -euo pipefail

# empty mountpoints make for very small, very successful backups
for dir in /tank/{db,forgejo,mail,vw,matrix,minecraft,silverbullet,macc}; do
  mountpoint -q "$dir" || { echo "missing mount: $dir" >&2; exit 1; }
done

dump="$RUNTIME_DIRECTORY/postgres.sql"
runuser -u postgres -- pg_dumpall --no-password > "$dump"

declare -A snapshots
paths=("$dump")
for dir in /tank/{forgejo,mail,vw,matrix,minecraft,silverbullet,macc,gifs,murmur,discord-bridge} /var/lib/kanidm; do
  read -r dataset base < <(findmnt -rn -t zfs -T "$dir" -o SOURCE,TARGET)
  snapshots[$dataset]="$dataset@sccl-restic"
  base=${base%/}
  paths+=("$base/.zfs/snapshot/sccl-restic${dir#"$base"}")
done

# one atomic snapshot across the pool. never delete a pre-existing snapshot.
zfs snapshot "${snapshots[@]}"
cleanup() {
  for snap in "${snapshots[@]}"; do zfs destroy "$snap"; done
}
trap cleanup EXIT
for path in "${paths[@]}"; do
  [[ -e "$path" ]] || { echo "missing backup source: $path" >&2; exit 1; }
done

restic-laeradr backup "${paths[@]}" \
  --exclude /tank/forgejo/.zfs/snapshot/sccl-restic/repositories \
  --exclude /tank/forgejo/.zfs/snapshot/sccl-restic/data/repo-archive
trap - EXIT
cleanup
restic-laeradr check
restic-laeradr forget --keep-daily 7 --keep-weekly 4 --keep-monthly 3 --prune
