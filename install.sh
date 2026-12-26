#!/usr/bin/env bash
# Inkadium 0.6 – Erstinstallation auf einem Linux-AMD64-VPS
set -euo pipefail
umask 077
fail(){ printf '%s\n' "$*" >&2; exit 1; }
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || fail "Linux auf x86_64 erforderlich."
[[ $EUID == 0 ]] || fail "Bitte als root auf dem VPS ausführen."
for command in curl docker sha256sum ss; do
  command -v "$command" >/dev/null || fail "$command fehlt. Bitte zuerst installieren."
done
docker info >/dev/null || fail "Docker ist nicht erreichbar."
docker compose version >/dev/null || fail "Docker Compose fehlt."
help=$(docker compose up --help)
[[ $help == *--wait-timeout* ]] || fail "Docker Compose mit --wait-timeout erforderlich."
directory=/opt/inkadium
for d in "$directory" /opt/notizwerk; do
  [[ ! -e "$d" ]] || fail "Vorhandene Installation unter $d bleibt unverändert."
done
active=$(docker ps -aq --filter label=com.docker.compose.project=inkadium)
volumes=$(docker volume ls -q --filter label=com.docker.compose.project=inkadium)
[[ -z "$active$volumes" ]] || fail "Inkadium-Container oder Datenvolume vorhanden. Abbruch zum Schutz der Daten."
mode=${1:-standalone}
case "$mode" in
  standalone)
    ports=$(ss -Hltn '( sport = :80 or sport = :443 )')
    [[ -z "$ports" ]] || fail "Port 80 oder 443 belegt. Für vorhandenes Traefik mit web, websecure und letsencrypt die Option --traefik verwenden."
    ;;
  --traefik)
    [[ -z "$(ss -Hltn 'sport = :18746')" ]] || fail "Lokaler Port 18746 bereits belegt."
    traefik=$(docker ps --format '{{.Names}} {{.Image}}' | awk '$2 ~ /(^|\/)traefik(:|@|$)/ {print $1}')
    [[ -n "$traefik" && "$traefik" != *$'\n'* ]] || fail "Genau ein laufender Traefik-Container erforderlich."
    [[ $(docker inspect --format '{{.HostConfig.NetworkMode}}' "$traefik") == host ]] || fail "Dieser Modus erwartet Traefik im Host-Netzwerk."
    args=$(docker inspect --format '{{range .Args}}{{println .}}{{end}}' "$traefik")
    for flag in '--providers.docker=true' '--entrypoints.web.address=:80' '--entrypoints.websecure.address=:443' '--certificatesresolvers.letsencrypt.acme.storage='; do
      grep -iFq -- "$flag" <<<"$args" || fail "Traefik-Einstellung nicht gefunden: $flag"
    done
    echo "Traefik erkannt. Inkadium nutzt 127.0.0.1:18746. Die Ports 80 und 443 bleiben bei Traefik."
    ;;
  *) fail "Aufruf: bash install.sh [--traefik]" ;;
esac
domain=${2:-}
if [[ -z "$domain" ]]; then read -rp "Subdomain ohne https:// (z. B. kurse.meineschule.de) › " domain; fi
domain=${domain,,}
[[ ${#domain} -le 253 && $domain =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$ ]] || fail "Ungültige Subdomain."
if [[ $mode == --traefik ]]; then
  getent ahosts "$domain" >/dev/null || fail "Subdomain noch nicht auflösbar. Zuerst DNS auf den VPS richten."
  rules=$(docker ps -q | xargs -r docker inspect --format '{{range $k,$v := .Config.Labels}}{{println $k $v}}{{end}}' | awk 'tolower($1) ~ /^traefik[.]http[.]routers[.].*[.]rule$/')
  if grep -Fiq -- "\`$domain\`" <<<"$rules"; then fail "Diese Subdomain hat bereits eine Traefik-Route."; fi
fi
read -rsp "Neues Passwort für admin (12–128 Zeichen) › " secret
printf '\n'
read -rsp "Passwort wiederholen › " repeat
printf '\n'
[[ "$secret" == "$repeat" && ${#secret} -ge 12 && ${#secret} -le 128 && $secret != *CHANGE_ME* ]] || fail "Passwörter prüfen."
unset repeat
release=https://github.com/makro5652/inkadium/releases/download/server-e08a3dce9f16
mkdir -p /opt
tmp=$(mktemp -d /opt/.inkadium.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
for f in Caddyfile compose.yaml inkadium-amd64.tar.gz; do
  printf 'Lade %s …\n' "$f"
  curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 "$release/$f" -o "$f"
done
sha256sum -c - <<'CHECK'
4711ec172f6d4a86efbd77e076f4d6a9f09f27c715bad4f88c44d7bfe3e0175e  inkadium-amd64.tar.gz
828867bde5d67c00b22b381333bfff87cf28b32ce83a81d6021a28c32ab939cd  Caddyfile
53b74382260cc1db535441b244d1e777d798c17d1855cb2e062c9828d125c603  compose.yaml
CHECK
unset COMPOSE_PROJECT_NAME COMPOSE_FILE ADMIN_PASSWORD ADMIN_LOGIN INKADIUM_TAG DOMAIN
printf 'DOMAIN=%s\nADMIN_LOGIN=admin\n' "$domain" > .env
if [[ $mode == --traefik ]]; then
  # Nur den verifizierten App-Dienst übernehmen. Kein zweiter Webserver.
  sed '/^  proxy:/,$d' compose.yaml > traefik.yaml
  cat >> traefik.yaml <<'COMPOSE'
    ports:
      - "127.0.0.1:18746:8080"
    labels:
      traefik.enable: "true"
      traefik.docker.network: inkadium_default
      traefik.http.services.inkadium-app.loadbalancer.server.port: "8080"
      traefik.http.routers.inkadium-https.rule: 'Host(`${DOMAIN}`)'
      traefik.http.routers.inkadium-https.entrypoints: websecure
      traefik.http.routers.inkadium-https.service: inkadium-app
      traefik.http.routers.inkadium-https.tls: "true"
      traefik.http.routers.inkadium-https.tls.certresolver: letsencrypt
      traefik.http.routers.inkadium-http.rule: 'Host(`${DOMAIN}`)'
      traefik.http.routers.inkadium-http.entrypoints: web
      traefik.http.routers.inkadium-http.service: inkadium-app
      traefik.http.routers.inkadium-http.middlewares: inkadium-redirect
      traefik.http.middlewares.inkadium-redirect.redirectscheme.scheme: https
volumes:
  kurse: {}
COMPOSE
  mv traefik.yaml compose.yaml
  rm Caddyfile
fi
docker compose config --quiet
if [[ $mode == standalone ]]; then docker compose pull proxy; fi
docker load -i inkadium-amd64.tar.gz
rm inkadium-amd64.tar.gz
mv -Tn "$tmp" "$directory"
[[ ! -e "$tmp" ]] || fail "Zielordner bereits belegt."
trap - EXIT
cd "$directory"
ADMIN_PASSWORD="$secret" docker compose up -d --pull never --wait --wait-timeout 150 app
unset secret
# Nach Erstanlage den Container ohne Passwort in der Umgebung neu erstellen.
docker compose up -d --force-recreate --pull never --wait --wait-timeout 180
docker compose ps
printf '\nInkadium gestartet · https://%s · Konto admin\n' "$domain"
if [[ $mode == --traefik ]]; then
  curl -fsS --max-time 8 http://127.0.0.1:18746/health | grep -q '"ok":true' || fail "Lokaler Inkadium-Test fehlgeschlagen. Bitte docker compose logs app prüfen."
fi
if curl -fsS --max-time 8 --retry 3 --retry-all-errors "https://$domain/health" | grep -q '"ok":true'; then
  echo "HTTPS geprüft."
else
  echo "HTTPS noch nicht bestätigt. DNS, Firewall und Zertifikat prüfen."
  if [[ $mode == --traefik ]]; then echo "Proxy-Protokoll: docker logs --tail 50 $traefik"; else echo "Proxy-Protokoll: cd /opt/inkadium && docker compose logs proxy"; fi
fi
