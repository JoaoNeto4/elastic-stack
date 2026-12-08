ARG NGINX_VERSION=1.30.8-trixie
FROM nginx:${NGINX_VERSION}

ARG STACK_VERSION=8.19.26
ENV FILEBEAT_VERSION=${STACK_VERSION}

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

RUN set -eu; \
    cd /tmp; \
    package="filebeat-${FILEBEAT_VERSION}-$(dpkg --print-architecture).deb"; \
    url="https://artifacts.elastic.co/downloads/beats/filebeat/${package}"; \
    curl -fsSL --retry 3 "${url}" -o "${package}"; \
    curl -fsSL --retry 3 "${url}.sha512" -o "${package}.sha512"; \
    sha512sum --check "${package}.sha512"; \
    dpkg -i "${package}"; \
    rm -f "${package}" "${package}.sha512"; \
    rm -f /var/log/nginx/access.log /var/log/nginx/error.log

COPY filebeat.yml /etc/filebeat/filebeat.yml
COPY entrypoint.sh /entrypoint.sh
RUN chown root:root /etc/filebeat/filebeat.yml \
    && chmod 644 /etc/filebeat/filebeat.yml \
    && chmod +x /entrypoint.sh

STOPSIGNAL SIGTERM
ENTRYPOINT ["/entrypoint.sh"]
