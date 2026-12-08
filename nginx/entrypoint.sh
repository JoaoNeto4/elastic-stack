#!/bin/bash
set -Eeuo pipefail

nginx_pid=""
filebeat_pid=""
setup_pid=""

cleanup() {
    trap - EXIT TERM INT
    if [[ -n "$setup_pid" ]]; then
        kill -TERM "$setup_pid" 2>/dev/null || true
    fi
    if [[ -n "$nginx_pid" ]]; then
        kill -QUIT "$nginx_pid" 2>/dev/null || true
    fi
    if [[ -n "$filebeat_pid" ]]; then
        kill -TERM "$filebeat_pid" 2>/dev/null || true
    fi
    if [[ -n "$nginx_pid" ]]; then
        wait "$nginx_pid" 2>/dev/null || true
    fi
    if [[ -n "$filebeat_pid" ]]; then
        wait "$filebeat_pid" 2>/dev/null || true
    fi
    if [[ -n "$setup_pid" ]]; then
        wait "$setup_pid" 2>/dev/null || true
    fi
}

trap cleanup EXIT
trap 'exit 0' TERM INT

wait_for_url() {
    local name="$1" url="$2" attempt
    for attempt in {1..60}; do
        if curl -fsS --connect-timeout 3 --max-time 10 "$url" >/dev/null; then
            return 0
        fi
        echo "Aguardando ${name} (${attempt}/60)..."
        sleep 5
    done
    echo "${name} nao ficou disponivel dentro do prazo." >&2
    return 1
}

# A espera tambem protege docker compose restart, que nao reaplica depends_on.
wait_for_url Elasticsearch 'http://es01:9200/_cluster/health?wait_for_status=yellow&timeout=5s'
wait_for_url Kibana 'http://kibana:5601/api/status'

cluster_uuid="$(curl -fsS --connect-timeout 3 --max-time 10 http://es01:9200/ \
    | sed -n 's/.*"cluster_uuid"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
if [[ -z "$cluster_uuid" || "$cluster_uuid" == "_na_" ]]; then
    echo "Nao foi possivel identificar o cluster Elasticsearch." >&2
    exit 1
fi

mkdir -p /var/lib/filebeat
config_hash="$(sha256sum /etc/filebeat/filebeat.yml | cut -d ' ' -f 1)"
setup_id="${FILEBEAT_VERSION:?FILEBEAT_VERSION nao definida}:${cluster_uuid}:${config_hash}"
setup_marker=/var/lib/filebeat/.setup-complete

filebeat test config -e
if [[ "${FILEBEAT_FORCE_SETUP:-0}" == "1" ]] \
    || [[ ! -f "$setup_marker" ]] \
    || [[ "$(cat "$setup_marker")" != "$setup_id" ]]; then
    echo "Executando filebeat setup..."
    # Qualquer falha interrompe o inicio; o marcador so e salvo apos sucesso.
    filebeat setup -e &
    setup_pid=$!
    wait "$setup_pid"
    setup_pid=""
    printf '%s\n' "$setup_id" > "${setup_marker}.tmp"
    mv "${setup_marker}.tmp" "$setup_marker"
    echo "Filebeat setup concluido e registrado."
else
    echo "Filebeat setup ja concluido para esta versao, cluster e configuracao; ignorando."
fi

filebeat -e &
filebeat_pid=$!
/docker-entrypoint.sh nginx -g 'daemon off;' &
nginx_pid=$!

# Se qualquer processo encerrar, encerra tambem o outro. Evita um Nginx ativo
# com o coletor morto; o Docker pode reiniciar o container conforme sua politica.
while kill -0 "$filebeat_pid" 2>/dev/null && kill -0 "$nginx_pid" 2>/dev/null; do
    sleep 1
done
set +e
if ! kill -0 "$filebeat_pid" 2>/dev/null; then
    wait "$filebeat_pid"
else
    wait "$nginx_pid"
fi
exit_code=$?
set -e
exit "$exit_code"
