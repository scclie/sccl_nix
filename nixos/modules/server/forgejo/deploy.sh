set -euo pipefail

[[ ! -L "$REQUEST" ]] || exit 2
[[ -e "$REQUEST" ]] || exit 0
[[ -f "$REQUEST" ]] || exit 2
digest=$(dd if="$REQUEST" iflag=nofollow,nonblock,count_bytes count=73 status=none) || exit 2
[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 2
cd "$STATE_DIRECTORY"
[[ ! -e blocked ]] || { echo "$APP: check migrations and clear $STATE_DIRECTORY/blocked before retrying" >&2; exit 2; }
last=$(cat digest 2>/dev/null || true)
failed=$(cat failed 2>/dev/null || true)
[[ "$digest" != "$failed" ]] || { echo "blocked failed digest $digest" >&2; exit 2; }

image_id() {
  docker image inspect -f '{{.Id}}' "$1" 2>/dev/null
}

# a saved digest doesn't mean :main survived a docker restore
if [[ "$digest" == "$last" && -z "$failed" ]] &&
   accepted=$(image_id "$IMAGE@$digest") && main=$(image_id "$IMAGE:main") &&
   [[ "$accepted" == "$main" ]]; then
  exit 0
fi

ensure_image() {
  image_id "$1" >/dev/null || timeout -k 10s 5m docker pull "$1"
}

save() {
  printf '%s\n' "$digest" >"$1.tmp"
  mv -f "$1.tmp" "$1"
}

start_and_check() {
  local expected=$1 deadline status
  systemctl restart "docker-$APP.service" || return 1
  deadline=$((SECONDS + HEALTH_TIMEOUT))
  while (( SECONDS < deadline )); do
    if status=$(curl -s --max-time 2 -o /dev/null -w '%{http_code}' "$HEALTH_URL") &&
       [[ $status == 200 ]] &&
       [[ $(docker inspect --type container -f '{{.State.Running}} {{.Image}}' "$APP") == "true $expected" ]]; then
      return 0
    fi
    sleep 2
  done
  echo "$APP: $expected failed readiness at $HEALTH_URL" >&2
  return 1
}

ensure_image "$IMAGE@$digest"
candidate=$(image_id "$IMAGE@$digest")
previous=
if [[ -n "$last" && "$last" != "$digest" ]]; then
  # pin the accepted image before :main moves, even on a manual recovery
  ensure_image "$IMAGE@$last"
  docker tag "$IMAGE@$last" "$IMAGE:previous"
  previous=$(image_id "$IMAGE:previous")
fi

docker tag "$IMAGE@$digest" "$IMAGE:main"
if { [[ -z "$MIGRATION" ]] || systemctl restart "$MIGRATION"; } && start_and_check "$candidate"; then
  save digest
  rm -f failed
  exit 0
fi

# don't let reboot or restart=on-failure keep deploying the same broken image
save failed
if [[ "$AUTO_ROLLBACK" == yes && -n "$previous" ]]; then
  echo "$APP: rolling back to $last" >&2
  if docker tag "$IMAGE:previous" "$IMAGE:main" && start_and_check "$previous"; then
    exit 2
  fi
  echo "$APP: rollback failed, manual recovery required" >&2
else
  echo "$APP: automatic rollback unavailable; check migrations and recover manually" >&2
fi
save blocked
systemctl stop "docker-$APP.service" || true
exit 2
