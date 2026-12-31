#!/usr/bin/env bash
# Start nginx projektu: soubory, které nginx.conf načítá z /etc/nginx/generated, a server stage s dosazenými
# ${NGINX_*} - conf.d/stage/<stage>.conf projektu, bez něj stage/tls.conf (local, ci) nebo stage/server.conf,
# za ním conf.d/stage/<stage>.app.conf projektu.
# `start.sh <stage> --test` místo startu jen nginx -t - projekt tak konfiguraci každé stage zkouší stejně, jako
# startuje kontejner (duplicitní location z include/app projektu jinak skončí restart smyčkou až po nasazení).
set -e
stage=${1:?stage chybi (start.sh <stage> [--test])}
test=$2

release=${NGINX_RELEASE:-current}
php=${NGINX_PHP:-php:9000}
if ! printf '%s' "$release" | grep -Eq '^(current|release)$' || ! printf '%s' "$php" | grep -Eq '^[a-z0-9_.-]+:[0-9]+$'; then
	echo "NGINX_RELEASE=$release (current nebo release) nebo NGINX_PHP=$php (<sluzba nebo IP>:<port>) neplati" >&2
	exit 1
fi
# mapa s konstantou = promenna: fastcgi_pass s ni preklada jmeno az pri pozadavku (nginx.conf)
printf 'map $host $app_release { default %s; }\nmap $host $fpm { default %s; }\n' "$release" "$php" > /etc/nginx/generated/app.conf

port=${NGINX_PORT:-80}
# Vychozi strop stejny jako post_max_size a upload_max_filesize v php.ini base image appsdevteam/php
max_body=${NGINX_MAX_BODY:-100M}
if ! printf '%s' "$port" | grep -Eq '^[0-9]+$' || ! printf '%s' "$max_body" | grep -Eq '^[0-9]+[kKmMgG]?$'; then
	echo "NGINX_PORT=$port (cislo) nebo NGINX_MAX_BODY=$max_body (napr. 100M) neplati" >&2
	exit 1
fi
printf 'listen %s default_server;\nclient_max_body_size %s;\n' "$port" "$max_body" > /etc/nginx/generated/server.conf

: > /etc/nginx/generated/real-ip.conf
: > /etc/nginx/generated/edge-proxy.geo
for ip in ${NGINX_REAL_IP_FROM//,/ }; do
	printf 'set_real_ip_from %s;\n' "$ip" >> /etc/nginx/generated/real-ip.conf
	printf '%s 1;\n' "$ip" >> /etc/nginx/generated/edge-proxy.geo
done
: > /etc/nginx/generated/limit-req-zone.conf
: > /etc/nginx/generated/limit-req.conf
if [ -n "$NGINX_LIMIT_REQ_RATE" ]; then
	if ! printf '%s' "$NGINX_LIMIT_REQ_RATE" | grep -Eq '^[0-9]+r/[sm]$' \
		|| ! printf '%s' "$NGINX_LIMIT_REQ_BURST" | grep -Eq '^[0-9]+$' \
		|| ! printf '%s' "$NGINX_LIMIT_REQ_LOG_LEVEL" | grep -Eq '^(info|notice|warn|error)$'; then
		echo "NGINX_LIMIT_REQ_*: neplatna hodnota (RATE napr. 10r/s nebo 60r/m, BURST cislo, LOG_LEVEL info|notice|warn|error)" >&2
		exit 1
	fi
	printf 'limit_req_zone $binary_remote_addr zone=app_ip:10m rate=%s;\nlimit_req_status 429;\nlimit_req_log_level %s;\n' "$NGINX_LIMIT_REQ_RATE" "$NGINX_LIMIT_REQ_LOG_LEVEL" > /etc/nginx/generated/limit-req-zone.conf
	printf 'limit_req zone=app_ip burst=%s nodelay;\n' "$NGINX_LIMIT_REQ_BURST" > /etc/nginx/generated/limit-req.conf
fi

conf=/etc/nginx/conf.d/stage/$stage.conf
app=/etc/nginx/conf.d/stage/$stage.app.conf
if [ ! -f "$conf" ]; then
	case $stage in
		local|ci) conf=/etc/nginx/stage/tls.conf ;;
		*) conf=/etc/nginx/stage/server.conf ;;
	esac
fi
files=("$conf")
[ ! -f "$app" ] || files+=("$app")

if [ "$test" = --test ]; then
	# Hodnoty ${NGINX_*} dává stage compose, kontrola je nemá - zástupná hodnota platí v server_name, return i set
	for var in $(grep -ohE '\$\{NGINX_[A-Za-z0-9_]+\}' "${files[@]}" | tr -d '${}' | sort -u); do
		[ -n "${!var+x}" ] || export "$var=nginx-check.invalid"
	done
fi

cat "${files[@]}" | envsubst "$(printf '${%s} ' ${!NGINX*})" > /etc/nginx/generated/default.conf

if [ "$test" = --test ]; then
	exec nginx -t -q
fi
exec nginx -g 'daemon off;'
