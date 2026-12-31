#!/usr/bin/env bash
# tests/config.sh <image> - konfigurace image (rootfs/) s projektem i bez nej, spustena jako v compose projektu:
# neroot, bez capabilities, read-only.
set -euo pipefail
image=$1
dir=$(mktemp -d)
name=nginx-config-test-$$
trap 'docker rm -f "$name" > /dev/null 2>&1; rm -rf "$dir"' EXIT
failed=

run() { # <docker argumenty> -- <prikaz>
	local args=()
	while [ "$1" != -- ]; do args+=("$1"); shift; done; shift
	docker run --rm --network none --user 65534:65534 --cap-drop ALL --security-opt no-new-privileges --read-only \
		--tmpfs /tmp --tmpfs /etc/nginx/generated:mode=1777 -v "$dir/conf.d:/etc/nginx/conf.d:ro" \
		${args[@]+"${args[@]}"} "$image" "$@"
}
check() { # <nazev> <ok|chyba> <docker argumenty> -- <prikaz>
	local title=$1 expected=$2 result=ok out; shift 2
	out=$(run "$@" 2>&1) || result=chyba
	if [ "$result" = "$expected" ]; then echo "OK   $title"; else echo "FAIL $title: $out"; failed=1; fi
}
start=/etc/nginx/start.sh

mkdir -p "$dir/conf.d/include" "$dir/conf.d/stage" "$dir/conf.d/http"
chmod -R a+rX "$dir"
check 'bez souboru projektu' ok -- bash $start main --test
check 'jina stage' ok -- bash $start zakaznik-dev --test
check 'edge proxy a limit pozadavku' ok -e NGINX_REAL_IP_FROM=10.0.0.1,10.1.0.0/16 -e NGINX_LIMIT_REQ_RATE=10r/s \
	-e NGINX_LIMIT_REQ_BURST=20 -e NGINX_LIMIT_REQ_LOG_LEVEL=warn -- bash $start main --test
check 'neplatny limit' chyba -e NGINX_LIMIT_REQ_RATE=hodne -- bash $start main --test
check 'bez stage' chyba -- bash $start

openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=test -keyout "$dir/conf.d/nginx-selfsigned.key" \
	-out "$dir/conf.d/nginx-selfsigned.crt" 2> /dev/null
chmod a+r "$dir"/conf.d/nginx-selfsigned.*
check 'local' ok -- bash $start local --test
check 'ci' ok -- bash $start ci --test

echo 'location = /projekt { include fastcgi_params; return 204; }' > "$dir/conf.d/include/app"
echo 'map $host $projekt { default 1; }' > "$dir/conf.d/http/projekt.conf"
echo 'server { listen 80; server_name ${NGINX_DALSI}; return 204; }' > "$dir/conf.d/stage/main.app.conf"
check 'include/app, http/*.conf a <stage>.app.conf' ok -- bash $start main --test
echo 'server { listen 80; return 204; }' > "$dir/conf.d/stage/vlastni.conf"
check 'vlastni stage projektu' ok -- bash $start vlastni --test
echo 'location = /index.php { return 204; }' > "$dir/conf.d/include/app"
check 'duplicitni location v include/app' chyba -- bash $start main --test

# Bezici nginx: vyrizuje pozadavky a prednost ma include/app pred obecnymi soubory
echo 'location = /projekt.js { return 204; }' > "$dir/conf.d/include/app"
docker run -d --name "$name" --user 65534:65534 --cap-drop ALL --security-opt no-new-privileges --read-only --tmpfs /tmp \
	--tmpfs /etc/nginx/generated:mode=1777 -e NGINX_DALSI=dalsi.invalid -v "$dir/conf.d:/etc/nginx/conf.d:ro" \
	"$image" bash $start main > /dev/null
request() { # <cesta> <ocekavany stav>
	local code
	code=$(docker exec "$name" curl -s -o /dev/null -w '%{http_code}' --retry 5 --retry-connrefused --retry-delay 1 "http://127.0.0.1$1")
	if [ "$code" = "$2" ]; then echo "OK   $1 $code"; else echo "FAIL $1: $code, ma byt $2"; failed=1; fi
}
request /projekt.js 204
request /chybi.js 404
request /.env 404
request /jiny.php 404
[ -z "$failed" ]
