# appsdevteam/nginx - webovy server projektu (recept basic adt/recipes): oficialni nginx (Debian) s tydne
# aplikovanymi bezpecnostnimi opravami. Oficialni image, ne nginx-unprivileged: ten vystavuje jen 8080
# a nginx-proxy by u kontejneru s jedinym vystavenym portem sel na nej - projekty posloucha na 80. Neroot
# zajisti projekt (user v compose; pid a *_temp_path v /tmp ma nginx.conf), port 80 jde v Dockeru
# otevrit i bez capabilities.
#
# Verze nginx se predava z workflow (.github/workflows/build.yml). Lokalne:
#   docker build --build-arg NGINX_VERSION=1.31.10 .
ARG NGINX_VERSION

# Moduly brotli (ngx_http_brotli_filter_module a ngx_http_brotli_static_module): edge proxy nekomprimuje, kompresi
# dela nginx projektu a brotli je proti gzipu o dalsi procenta mensi. Oficialni image je nema - balicek
# nginx-module-brotli se stavi z pkg-oss pro presne tuto verzi nginx stejne jako v oficialnim
# nginx/docker-nginx modules/Dockerfile (ENABLED_MODULES=brotli). Nacita je load_module v nginx.conf.
FROM nginx:${NGINX_VERSION} AS brotli
SHELL ["/bin/bash", "-exo", "pipefail", "-c"]
RUN apt-get update \
    && apt-get install -y --no-install-suggests --no-install-recommends \
                patch make wget git devscripts debhelper dpkg-dev \
                quilt lsb-release build-essential libxml2-utils xsltproc \
                equivs git g++ libparse-recdescent-perl \
    && XSLSCRIPT_SHA512="f7194c5198daeab9b3b0c3aebf006922c7df1d345d454bd8474489ff2eb6b4bf8e2ffe442489a45d1aab80da6ecebe0097759a1e12cc26b5f0613d05b7c09ffa *stdin" \
    && wget -O /tmp/xslscript.pl https://raw.githubusercontent.com/nginx/xslscript/9204424259c343ca08a18a78915f40f28025e093/xslscript.pl \
    && [ "$(openssl sha512 -r < /tmp/xslscript.pl)" = "$XSLSCRIPT_SHA512" ] \
    && chmod +x /tmp/xslscript.pl && mv /tmp/xslscript.pl /usr/local/bin/ \
    && git clone --depth 1 -b ${NGINX_VERSION}-${PKG_RELEASE%%~*} https://github.com/nginx/pkg-oss/ /pkg-oss \
    && cd /pkg-oss/debian \
    && make rules-module-brotli BASE_VERSION=$NGINX_VERSION NGINX_VERSION=$NGINX_VERSION \
    && mk-build-deps --install --tool="apt-get -o Debug::pkgProblemResolver=yes --no-install-recommends --yes" debuild-module-brotli/nginx-$NGINX_VERSION/debian/control \
    && make module-brotli BASE_VERSION=$NGINX_VERSION NGINX_VERSION=$NGINX_VERSION \
    && mkdir /tmp/packages \
    && find / -maxdepth 1 -name 'nginx-module-brotli_*.deb' -exec mv -v {} /tmp/packages/ \; \
    && ls /tmp/packages/nginx-module-brotli_${NGINX_VERSION}*.deb

FROM nginx:${NGINX_VERSION}

# Bezpecnostni aktualizace vsech balicku - upstream image se prestavuje pomaleji nez vychazi opravy Debianu
# (nginx-unprivileged 1.31.3 mel po 4 mesicich 4 kriticke a 144 vysokych opravitelnych CVE)
RUN --mount=type=bind,target=/tmp/packages/,source=/tmp/packages/,from=brotli \
    apt-get update \
    && apt-get install -y --no-install-suggests --no-install-recommends /tmp/packages/nginx-module-brotli_${NGINX_VERSION}*.deb \
    && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*

# Konfigurace webu projektu a jeji start (README, Konfigurace)
COPY rootfs/ /
