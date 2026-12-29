#!/bin/sh
set -eu

image=$1
name=sojubox-test-$$
volume=$name
runtime=/run/soju:rw,noexec,nosuid,nodev,uid=99,gid=100,mode=0700,size=1m
cleanup() {
    docker logs "$name" 2>&1 || :
    docker rm -f "$name" >/dev/null 2>&1 || :
    docker volume rm "$volume" >/dev/null 2>&1 || :
}
trap cleanup EXIT
docker volume create "$volume"
start() {
    docker run -d --name "$name" --tmpfs "$runtime" -v "$volume:/config" \
        -p 127.0.0.1::6667 "$@" "$image"
}
ready() {
    for _ in $(seq 1 30); do
        if docker exec "$name" sojuctl -config /config/config server status; then
            return
        fi
        sleep 1
    done
    return 1
}
if docker run --rm --tmpfs "$runtime" -v "$volume:/config" -e SOJU_IRC_PORT=broken "$image"; then
    echo 'Invalid port was accepted' >&2
    exit 1
fi
start -e 'SOJU_TITLE=Smoke Test' -e SOJU_LISTEN_ADDRESS=0.0.0.0 -e TZ=Asia/Kolkata
ready
test "$(docker exec "$name" id -u)" = 99
test "$(docker exec "$name" id -g)" = 100
test "$(docker exec "$name" stat -c '%a' /config/config)" = 600
test "$(docker exec "$name" date +%z)" = +0530
docker exec "$name" grep -Fx 'listen irc+insecure://0.0.0.0:6667' /config/config
docker exec "$name" sh -ec 'grep -Fx "message-store db" /config/config; test -s /config/soju.db; test -S /run/soju/admin'
original=$(docker exec "$name" sha256sum /config/config)
docker stop "$name"
test "$(docker inspect --format '{{.State.ExitCode}}' "$name")" = 0
printf '%s\n' smoke-test-only | docker run --rm -i -v "$volume:/config" \
    "$image" sojudb create-user smoke -admin
docker start "$name"
ready
docker kill "$name"
docker start "$name"
ready
docker rm -f "$name"
start -e SOJU_TITLE=Ignored -e SOJU_IRC_PORT=broken -e SOJU_LISTEN_ADDRESS=127.0.0.1
ready
test "$(docker exec "$name" sha256sum /config/config)" = "$original"
docker exec "$name" sojuctl -config /config/config user status smoke | grep -i smoke
address=$(docker port "$name" 6667/tcp)
python3 tests/irc-login.py "${address##*:}"
