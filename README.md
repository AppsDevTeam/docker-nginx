# docker-nginx

## appsdevteam/nginx

Webovy server projektu (recept `basic` adt/recipes), platformy `linux/amd64` a `linux/arm64`: oficialni image
`nginx` (Debian) s bezpecnostnimi opravami Debianu (`apt-get upgrade`), ktery se prestavuje kazdy tyden.

Tagy:

- `<verze>-<revize>-<YYYYMMDD>`, napr. `1.31.10-1-20261209` - neprepisuje se, obsah je jednoznacne dany datem
  buildu. Projekty pinuji tenhle (`NGINX_IMAGE` v `config/.env.skeleton` receptu), bezpecnostni oprava = vedomy
  bump data. V jeden den vznika nejvys jeden build.
- `<verze>-<revize>` a `<minor>` (`1.31`) - plovouci, vzdy posledni build.

Revize se zvysuje pri zmene image, ktera muze rozbit projekt - tydenni rebuild s opravami ji nemeni.

### Proc ne nginx-unprivileged

`nginxinc/nginx-unprivileged` vystavuje jen port 8080. nginx-proxy u kontejneru s jedinym vystavenym portem jde
na nej a `VIRTUAL_PORT` ignoruje, projekty ale posloucha na 80 - kazdy by musel mit `expose: 80`. Oficialni
`nginx` vystavuje jen 80. Bez roota bezi stejne: uzivatele nastavuje compose projektu (`user`), pid a docasne
soubory ma `nginx.conf` receptu v `/tmp`, port 80 jde v Dockeru otevrit i s `cap_drop: ALL`.

Startovaci skripty image (`/docker-entrypoint.d`) bezi jen s prikazem `nginx`, recept pousti vlastni start
(`/bin/bash -c ...`).

### Brotli

Edge proxy (nginx-proxy) odpovedi nekomprimuje, kompresi dela nginx projektu. Image ma navic moduly brotli
(`/etc/nginx/modules/ngx_http_brotli_filter_module.so`, `ngx_http_brotli_static_module.so`) z balicku
`nginx-module-brotli`, ktery se stavi z [pkg-oss](https://github.com/nginx/pkg-oss) pro presne tuhle verzi nginx -
stejne jako oficialni [nginx/docker-nginx modules](https://github.com/nginx/docker-nginx/tree/master/modules)
(`ENABLED_MODULES=brotli`). Nacita je az konfigurace projektu (`load_module` v `nginx.conf` receptu), bez ni se
image chova jako driv - proto zmena nezvysuje revizi. Recept, ktery `load_module` pouziva, musi pripnout datovy
tag s moduly; na starsim image nginx nenastartuje (`dlopen() ... ngx_http_brotli_filter_module.so failed`).

Produkcni build webu z receptu nette (91 souboru JS a CSS, 17. 12. 2026): gzip 1 (vychozi nginx) 464 710 B, gzip 5 402 466 B,
brotli 5 378 914 B, brotli 11 (predkomprimovane) 341 131 B. Build arm64 stavi modul pod emulaci (QEMU), workflow
proto bezi dele.

## Vydani

Bump nginx = `nginx` a `minor` v matrixu `.github/workflows/build.yml`, push do `main` image postavi. Workflow
potrebuje secrets `DOCKERHUB_USERNAME` a `DOCKERHUB_TOKEN` s pravem push do `appsdevteam/nginx`.
