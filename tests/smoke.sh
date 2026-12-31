#!/bin/sh
set -eu
test "$#" = 1
image=$1
client='golang@sha256:d545147393d9f53226bb60624f0f53a6173493c9d3eb456ec800e15b9152036e'
test "$(docker image inspect --format '{{.Config.User}}' "$image")" = '10001:10001'
docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges "$image" version | grep -E '^Version:[[:space:]]+3\.8\.3$'
id= backend= helper= volume=
clean(){
  for x in "$backend" "$id" "$helper"; do
    if [ -n "$x" ]; then docker rm -fv "$x" >/dev/null; fi
  done
  if [ -n "$volume" ]; then docker volume rm "$volume" >/dev/null; fi
}
trap clean EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
query(){
  docker run --rm --network "container:$id" --read-only --cap-drop ALL --security-opt no-new-privileges --user 1000:1000 --entrypoint curl "$client" --noproxy '*' --silent --show-error --max-time 5 "$@"
}
status(){
  query --output /dev/null --write-out '%{http_code}' "http://127.0.0.1:8080$1"
}
ready(){
  for attempt in 1 2 3 4 5; do
    if response=$(status /ping 2>/dev/null) && [ "$response" = 200 ]; then return 0; fi
    sleep 1
  done
  return 1
}
id=$(docker run -d --network none --read-only --cap-drop ALL --security-opt no-new-privileges "$image")
ready
test "$(status /)" = 404
test "$(status /api/rawdata)" = 404
test "$(status /dashboard/)" = 404
echo 'PASS: local default ping, no catchall, no dashboard/API route'
docker rm -fv "$id" >/dev/null; id=
suffix=$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')
name="hhf-traefik-smoke-$suffix"
if docker volume inspect "$name" >/dev/null 2>&1; then echo 'fixture volume collision' >&2; exit 1; fi
volume=$(docker volume create "$name")
helper=$(docker run -d --network none --user 0 --cap-drop ALL --security-opt no-new-privileges --entrypoint /bin/sh -v "$volume:/fixture" "$client" -c 'sleep 120')
docker cp tests/private-dynamic.yaml "$helper:/fixture/synthetic.yaml"
id=$(docker run -d --network none --read-only --cap-drop ALL --security-opt no-new-privileges -v "$volume:/etc/traefik/dynamic:ro" "$image")
ready
backend=$(docker run -d --network "container:$id" --read-only --cap-drop ALL --security-opt no-new-privileges --user 1000:1000 --tmpfs /tmp:rw,nosuid,nodev,noexec,mode=1777 --entrypoint /bin/sh "$client" -ec 'printf "hhf-synthetic-backend-marker\n" >/tmp/probe.txt; exec python3 -B -m http.server 18080 --bind 127.0.0.1 --directory /tmp')
ok=false
for attempt in 1 2 3 4 5; do
  if response=$(query -i "http://127.0.0.1:8080/demo/probe.txt" 2>/dev/null) && printf '%s\n' "$response" | grep -Eq '^HTTP/1\.[01] 200' && printf '%s\n' "$response" | grep -qi '^X-Hhf-Smoke: private-routing-pass' && printf '%s\n' "$response" | grep -Fq 'hhf-synthetic-backend-marker'; then ok=true; break; fi
  sleep 1
done
test "$ok" = true
test "$(status /probe.txt)" = 404
echo 'PASS: real upstream HTTP marker, stripPrefix, response middleware, route miss'
docker rm -fv "$backend" >/dev/null; backend=
test "$(status /demo/probe.txt)" = 502
test "$(status /ping)" = 200
echo 'PASS: upstream outage 502 while health endpoint stays ready'
docker stop -t 10 "$id" >/dev/null
test "$(docker inspect --format '{{.State.ExitCode}}' "$id")" = 0
