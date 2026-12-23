# syntax=docker/dockerfile:1.7
#
# Custom Prowlarr image built from this fork's source.
# Conventions match lscr.io/linuxserver/prowlarr so it's a drop-in
# image swap in existing docker-compose stacks:
#   - /config volume for app data
#   - PUID/PGID/TZ/UMASK env vars
#   - port 9696
#
# Build:
#   docker build -t krz-w/prowlarr:dev .
# Run:
#   docker run -d --name prowlarr -p 9696:9696 \
#       -e PUID=1000 -e PGID=1000 -e TZ=Europe/Paris \
#       -v /opt/stacks/prowlarr/config:/config krz-w/prowlarr:dev

# ----- frontend stage -----
FROM node:24-bookworm-slim AS frontend
WORKDIR /src

COPY package.json yarn.lock .yarnrc tsconfig.json ./
RUN yarn install --frozen-lockfile --network-timeout 600000

COPY frontend ./frontend
RUN yarn build --env production

# ----- backend stage -----
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS backend
WORKDIR /src

# Override the strict SDK pin in global.json so the build uses whatever
# 10.x SDK ships in the base image. The pin in source targets the dev
# machine's exact SDK and is not load-bearing for a container build.
RUN printf '{"sdk":{"version":"10.0.100","rollForward":"latestMajor"}}\n' > global.json
COPY src ./src
COPY Logo ./Logo

# Stamp the upstream version this fork is based on, the way upstream's own CI does (build.sh).
# The source default is 10.0.0.*, and a major version of 10 or more makes Prowlarr run as an
# unofficial development build: container logs are not cleansed of secrets, HTTP redirects
# are not followed by default, and error reporting is forced on. Release builds pass
# APP_VERSION from the git tag; the default covers branch and local builds and is bumped
# with every move to a newer upstream (docs/releasing.md).
ARG APP_VERSION=3.2.1.5871
RUN sed -i \
        -e "s|<AssemblyVersion>[0-9.*]*</AssemblyVersion>|<AssemblyVersion>${APP_VERSION}</AssemblyVersion>|" \
        -e "s|<AssemblyConfiguration>[^<]*</AssemblyConfiguration>|<AssemblyConfiguration>master</AssemblyConfiguration>|" \
        src/Directory.Build.props \
    && grep -q "<AssemblyVersion>${APP_VERSION}</AssemblyVersion>" src/Directory.Build.props \
    && grep -q "<AssemblyConfiguration>master</AssemblyConfiguration>" src/Directory.Build.props

RUN dotnet msbuild -restore src/Prowlarr.sln \
        -p:SelfContained=true \
        -p:Configuration=Release \
        -p:Platform=Posix \
        -p:RuntimeIdentifiers=linux-x64 \
        -p:NuGetAudit=false \
        -p:RunAnalyzersDuringBuild=false \
        -p:TreatWarningsAsErrors=false \
        -t:PublishAllRids

# ----- runtime stage -----
FROM mcr.microsoft.com/dotnet/runtime-deps:10.0-noble AS runtime

ENV PUID=1000 \
    PGID=1000 \
    TZ=Etc/UTC \
    UMASK=002 \
    XDG_CONFIG_HOME=/config \
    DOTNET_RUNNING_IN_CONTAINER=true \
    DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=false \
    PROWLARR__LOG__ANALYTICSENABLED=false

# PROWLARR__LOG__ANALYTICSENABLED=false: a fork build must not send analytics or error reports to
# the upstream project's servers. It overrides config.xml; set it to true in the container
# environment to hand control back to Settings > General > Analytics.

# Prowlarr is an indexer manager — no media probing, so (unlike Radarr/Sonarr)
# ffmpeg/ffprobe are intentionally omitted.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        gosu \
        tzdata \
        curl \
        ca-certificates \
        sqlite3 \
        libsqlite3-0 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=backend /src/_output/net10.0/linux-x64/publish/ /app/bin/
COPY --from=backend /src/_output/Prowlarr.Update/net10.0/linux-x64/publish/ /app/bin/Prowlarr.Update/
COPY --from=frontend /src/_output/UI/ /app/bin/UI/

RUN rm -f /app/bin/ServiceInstall.* /app/bin/ServiceUninstall.* /app/bin/Prowlarr.Windows.*

# package_info sits one level above the binaries (/app/bin), the only place it is read from. It tells Prowlarr that updates come from the image
# (the built-in updater would otherwise be able to install an upstream build over the fork) and
# shows the fork version in System > Status.
ARG PACKAGE_VERSION=3.2.1.5871-dev
RUN printf 'PackageVersion=%s\nPackageAuthor=KrZ-W\nUpdateMethod=docker\nUpdateMethodMessage=Fork image: update by pulling a newer ghcr.io/krz-w/prowlarr tag\nBranch=master\n' "${PACKAGE_VERSION}" > /app/package_info

COPY docker/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh /app/bin/Prowlarr

VOLUME ["/config"]
EXPOSE 9696

HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD curl -fsS http://localhost:9696/ping || exit 1

ENTRYPOINT ["/entrypoint.sh"]
