# Secrets stay out of argv: curl reads headers and bodies from files or
# stdin, and jq reads them from the environment.
for key in sonarr_api_key radarr_api_key prowlarr_api_key sabnzbd_api_key qbittorrent_username qbittorrent_password; do
  value=$(<"$CREDENTIALS_DIRECTORY/$key")
  export "${key^^}=$value"
done

# The container names resolve only inside the arr network, so curl is told
# their addresses. The URLs keep the names because Sonarr rejects requests
# whose Host is a bare IP.
resolve=()
for app in sonarr:8989 radarr:7878 prowlarr:9696; do
  address=$(podman inspect --format '{{(index .NetworkSettings.Networks "arr").IPAddress}}' "${app%:*}")
  resolve+=(--resolve "$app:$address")
done

# api URL KEY_VAR METHOD PATH [curl args...]
api() {
  local url=$1 key=$2 method=$3 path=$4
  shift 4
  curl -fsS "${resolve[@]}" -X "$method" -H @<(printf 'X-Api-Key: %s\n' "${!key}") \
    -H 'Content-Type: application/json' "$url$path" "$@"
}

wait_up() {
  curl -fsS "${resolve[@]}" -o /dev/null --retry 60 --retry-delay 2 --retry-all-errors "$1"
}

# Set the named fields of the first resource with this implementation, or of
# a new one made from the schema, leaving every other field as it is.
# upsert URL KEY_VAR PATH IMPLEMENTATION NAME FIELDS_JQ
upsert() {
  local url=$1 key=$2 path=$3 impl=$4 name=$5 fields=$6 current method target
  current=$(api "$url" "$key" GET "$path" | jq --arg impl "$impl" 'map(select(.implementation == $impl)) | first // empty')
  if [ -z "$current" ]; then
    current=$(api "$url" "$key" GET "$path/schema" |
      jq --arg impl "$impl" --arg name "$name" 'map(select(.implementation == $impl)) | first | .name = $name | .enable = true')
    method=POST target=$path
    echo "$url: adding $impl $path"
  else
    method=PUT target="$path/$(jq .id <<<"$current")"
    echo "$url: updating $impl $path"
  fi
  # forceSave skips the connection test, which fails while the other end starts
  jq "($fields) as \$set | .fields |= map(.name as \$n | if \$set | has(\$n) then .value = \$set[\$n] else . end)" <<<"$current" |
    api "$url" "$key" "$method" "$target?forceSave=true" --data @- >/dev/null
}

sonarr=http://sonarr:8989
radarr=http://radarr:7878
prowlarr=http://prowlarr:9696

qbittorrent='{host: "gluetun", port: 8080, useSsl: false, username: $ENV.QBITTORRENT_USERNAME, password: $ENV.QBITTORRENT_PASSWORD}'
sabnzbd='{host: "sabnzbd", port: 8080, useSsl: false, apiKey: $ENV.SABNZBD_API_KEY}'

for url in "$sonarr" "$radarr"; do
  wait_up "$url/ping"
done
for app in sonarr radarr; do
  url=${!app}
  key=${app^^}_API_KEY
  upsert "$url" "$key" /api/v3/downloadclient QBittorrent qBittorrent "$qbittorrent"
  upsert "$url" "$key" /api/v3/downloadclient Sabnzbd SABnzbd "$sabnzbd"
done

wait_up "$prowlarr/ping"
upsert "$prowlarr" PROWLARR_API_KEY /api/v1/applications Sonarr Sonarr \
  '{prowlarrUrl: "http://prowlarr:9696", baseUrl: "http://sonarr:8989", apiKey: $ENV.SONARR_API_KEY}'
upsert "$prowlarr" PROWLARR_API_KEY /api/v1/applications Radarr Radarr \
  '{prowlarrUrl: "http://prowlarr:9696", baseUrl: "http://radarr:7878", apiKey: $ENV.RADARR_API_KEY}'
# pushes Prowlarr's own key into the indexers it manages in Sonarr and Radarr
jq -n '{name: "ApplicationIndexerSync"}' | api "$prowlarr" PROWLARR_API_KEY POST /api/v1/command --data @- >/dev/null
