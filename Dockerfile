# appsdevteam/nginx - webovy server projektu (recept basic adt/recipes): oficialni nginx (Debian) s tydne
# aplikovanymi bezpecnostnimi opravami. Oficialni image, ne nginx-unprivileged: ten vystavuje jen 8080
# a nginx-proxy by u kontejneru s jedinym vystavenym portem sel na nej - projekty posloucha na 80. Neroot
# zajisti projekt (user v compose, pid a *_temp_path v /tmp v nginx.conf receptu), port 80 jde v Dockeru
# otevrit i bez capabilities.
#
# Verze nginx se predava z workflow (.github/workflows/build.yml). Lokalne:
#   docker build --build-arg NGINX_VERSION=1.31.10 .
ARG NGINX_VERSION
FROM nginx:${NGINX_VERSION}

# Bezpecnostni aktualizace vsech balicku - upstream image se prestavuje pomaleji nez vychazi opravy Debianu
# (nginx-unprivileged 1.31.3 mel po 4 mesicich 4 kriticke a 144 vysokych opravitelnych CVE)
RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*
