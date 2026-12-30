# One local image for every Odometrix process. Build it with "docker compose build". Never push it.

# The bundle runs in the browser, so it is the same for every server architecture. Flutter
# publishes this archive only for x86-64.
FROM --platform=linux/amd64 debian:trixie-slim AS flutter
ARG FLUTTER_VERSION=3.50.2
ARG FLUTTER_SHA256=7a625ddf6a3370342e36e9a8b81092150f02455457ba81a17286e1ad0fd71462
RUN apt-get update && apt-get install --yes --no-install-recommends ca-certificates curl git unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*
RUN curl --fail --silent --show-error --location --output /tmp/flutter.tar.xz \
      "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
    && echo "${FLUTTER_SHA256}  /tmp/flutter.tar.xz" | sha256sum --check \
    && tar --extract --xz --file /tmp/flutter.tar.xz --directory /opt --no-same-owner \
    && rm /tmp/flutter.tar.xz
ENV PATH="/opt/flutter/bin:${PATH}"
RUN flutter --disable-analytics && flutter precache --web --no-android --no-ios --no-linux

FROM flutter AS web
WORKDIR /src/frontend
COPY frontend/pubspec.yaml frontend/pubspec.lock ./
RUN flutter pub get --enforce-lockfile
COPY --chmod=755 tools/build-web.sh tools/web-assets.sh /src/tools/
# Checked against pinned checksums. The layer is kept until those change.
COPY frontend/web-assets.sha256 ./
RUN /src/tools/web-assets.sh
# Normalize modes, because a checkout made under a private umask is unreadable to the app user.
COPY --chmod=u=rwX,go=rX frontend ./
RUN /src/tools/build-web.sh

FROM python:3.13-slim-trixie AS python
COPY --from=ghcr.io/astral-sh/uv:0.13.8 /uv /bin/uv
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never UV_PROJECT_ENVIRONMENT=/opt/venv
WORKDIR /src
COPY backend/pyproject.toml backend/uv.lock ./
RUN uv sync --locked --no-default-groups
COPY --from=web /src/frontend/build/web /srv/web
RUN /opt/venv/bin/python -m whitenoise.compress --quiet /srv/web

FROM python:3.13-slim-trixie
# Debian trixie ships the client for PostgreSQL 17, the version in compose.yaml. Backups need it.
RUN apt-get update && apt-get install --yes --no-install-recommends postgresql-client-17 \
    && rm -rf /var/lib/apt/lists/*
# A new volume mounted on /backups or /media takes its owner and mode from that directory.
RUN useradd --system --uid 10001 --no-create-home odometrix \
    && install --directory --owner odometrix --group odometrix --mode 700 /backups /media
COPY --from=python /opt/venv /opt/venv
COPY --from=python /srv/web /srv/web
COPY --chmod=u=rwX,go=rX backend /app
COPY --chmod=755 deploy/entrypoint.sh /usr/local/bin/odometrix
ENV PATH="/opt/venv/bin:${PATH}" PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 ODX_WEB_ROOT=/srv/web \
    ODX_MEDIA_ROOT=/media ODX_BACKUP_ROOT=/backups
WORKDIR /app
USER odometrix
EXPOSE 8000
ENTRYPOINT ["odometrix"]
CMD ["web"]
