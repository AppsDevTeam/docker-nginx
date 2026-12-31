# docker-nginx

## appsdevteam/nginx

Webovy server projektu (recept `basic` adt/recipes), platformy `linux/amd64` a `linux/arm64`: oficialni image
`nginx` (Debian) s bezpecnostnimi opravami Debianu (`apt-get upgrade`). Nova verze vznika jen pri zmene obsahu
(oprava v Debianu, novy oficialni image, zmena Dockerfile nebo `rootfs/`) - viz Vydani.

Tagy:

- `<verze>-<revize>-<YYYYMMDD>`, napr. `1.31.10-1-20261209` - neprepisuje se, obsah je jednoznacne dany datem
  vydani. Projekty pinuji tenhle (`NGINX_IMAGE` v `config/.env.skeleton` receptu). Novy datovy tag = zmeneny
  obsah, nikdy jen rebuild beze zmeny. Druhe vydani tehoz dne ma `-2`
  (`1.31.10-1-20261209-2`).
- `<verze>-<revize>` a `<minor>` (`1.31`) - plovouci, vzdy posledni vydani.
- `<minor>-<revize>` (`1.31-1`) - plovouci rada: opravy vcetne novych patch verzi nginx, na jiny minor ani
  revizi sama neprejde.

Revize se zvysuje pri zmene image, ktera muze rozbit projekt - vydani s opravami ji nemeni.

### Konfigurace

Image ma celou konfiguraci webu (`rootfs/etc/nginx/`), projekt mountuje jen svoje soubory do `/etc/nginx/conf.d`:

| V image | |
|---|---|
| `nginx.conf` | uroven `http`: hlavicky od edge proxy, mapy, docasne soubory v `/tmp` |
| `start.sh <stage> [--test]` | start: vygeneruje `/etc/nginx/generated` (tmpfs) z promennych `NGINX_*` a pusti nginx, s `--test` jen `nginx -t` |
| `stage/tls.conf`, `stage/server.conf` | server pro `local` a `ci` (TLS s `conf.d/nginx-selfsigned.{crt,key}`, porty 443 a 1420), pro ostatni stage |
| `include/common`, `include/root`, `include/gzip` | casti serveru, vklada je i vlastni server projektu |
| `include/php` | volani PHP s parametry od proxy, i pro location projektu (napr. vetsi `client_max_body_size` jedne cesty) |

| V projektu (`conf.d/`, vse nepovinne) | |
|---|---|
| `include/app` | locations a direktivy projektu, pred obecnou location statickych souboru |
| `http/*.conf` | uroven `http` (mapy, dalsi servery) |
| `stage/<stage>.app.conf` | dalsi servery stage, `${NGINX_*}` se dosadi |
| `stage/<stage>.conf` | vlastni server misto toho z image |

Promenne: `NGINX_PORT` (80), `NGINX_MAX_BODY` (100M), `NGINX_RELEASE` (`current` / `release`), `NGINX_PHP` (`php:9000`, i IP),
`NGINX_REAL_IP_FROM` (IP nebo CIDR edge proxy,
vic carkou; prazdna = hlavickam proxy se neveri), `NGINX_LIMIT_REQ_RATE`, `_BURST`, `_LOG_LEVEL`. Spusteni:

```yaml
command: ["/bin/bash", "/etc/nginx/start.sh", "${STAGE}"]
read_only: true
tmpfs: ["/tmp", "/etc/nginx/generated:size=1m,mode=1777"]
volumes: ["./nginx/etc/nginx/conf.d:/etc/nginx/conf.d:ro"]
```

Projekt, ktery si mountuje vlastni `/etc/nginx/nginx.conf` a `start.sh`, konfiguraci z image nepouzije. Test
konfigurace: `tests/config.sh <image>`, workflow ho pousti pred vydanim.

Zmena se dostane do vsech projektu na dane rade. Nova `location` muze kolidovat s `include/app` projektu (nginx
nenastartuje) - zvysuje proto revizi, stejne jako prejmenovani promenne nebo souboru vyse.

### Proc ne nginx-unprivileged

`nginxinc/nginx-unprivileged` vystavuje jen port 8080. nginx-proxy u kontejneru s jedinym vystavenym portem jde
na nej a `VIRTUAL_PORT` ignoruje, projekty ale posloucha na 80 - kazdy by musel mit `expose: 80`. Oficialni
`nginx` vystavuje jen 80. Bez roota bezi stejne: uzivatele nastavuje compose projektu (`user`), pid a docasne
soubory ma `nginx.conf` v `/tmp`, port 80 jde v Dockeru otevrit i s `cap_drop: ALL`.

Startovaci skripty image (`/docker-entrypoint.d`) bezi jen s prikazem `nginx`, projekt pousti `start.sh`.

### Brotli

Edge proxy (nginx-proxy) odpovedi nekomprimuje, kompresi dela nginx projektu. Image ma navic moduly brotli
(`/etc/nginx/modules/ngx_http_brotli_filter_module.so`, `ngx_http_brotli_static_module.so`) z balicku
`nginx-module-brotli`, ktery se stavi z [pkg-oss](https://github.com/nginx/pkg-oss) pro presne tuhle verzi nginx -
stejne jako oficialni [nginx/docker-nginx modules](https://github.com/nginx/docker-nginx/tree/master/modules)
(`ENABLED_MODULES=brotli`). Nacita je `nginx.conf`.

Produkcni build webu z receptu nette (91 souboru JS a CSS, 17. 12. 2026): gzip 1 (vychozi nginx) 464 710 B, gzip 5 402 466 B,
brotli 5 378 914 B, brotli 11 (predkomprimovane) 341 131 B. Build arm64 stavi modul pod emulaci (QEMU), workflow
proto bezi dele.

## Vydani

Bump nginx = `nginx` a `minor` v matrixu `.github/workflows/build.yml`, push do `main` image postavi a vyda. Workflow
potrebuje secrets `DOCKERHUB_USERNAME` a `DOCKERHUB_TOKEN` s pravem push do `appsdevteam/nginx`.

Denni beh (04:30 UTC) vyda novou verzi jen pri zmene obsahu:

1. Kontrola bez buildu: novy digest oficialniho `nginx:<verze>` proti kandidatovi, balicky k aktualizaci ve vydanem
   image (`apt-get -s upgrade`), nebo commit `Dockerfile` ci `rootfs/`, ktery jeste nevysel. Kdyz nic, konec.
2. Build kandidata; pri selhani druhy pokus za 30 min (vypadek Debianu, pkg-oss, GitHubu).
3. Porovnani s vydanym: verze balicku (`dpkg-query`), `nginx -V` a commit `Dockerfile` a `rootfs/`; kandidat musi projit `tests/config.sh`. Rozdil jde do souhrnu behu na
   GitHubu, vydani = tagy na kandidata (stejny digest). Beze zmeny se nic nevyda.

Kandidat a kopie vydaneho image jsou v `ghcr.io/appsdevteam/nginx-build` (`candidate-*`, `released-*`), ne na Docker
Hubu - ten ma limit stahovani na ucet, spolecny s `appsdevteam/php`. Dotazy v `.github/hub.sh` se do nej nepocitaji.
Rucni spusteni s `force` vyda i beze zmeny.
