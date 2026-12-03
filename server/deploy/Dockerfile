# Build from the repository root; compose.yaml does this.
FROM dart:3.14 AS build
WORKDIR /src
COPY packages/airpatch_protocol packages/airpatch_protocol
COPY packages/airpatch_cli packages/airpatch_cli
COPY server server
WORKDIR /src/server
RUN dart pub get
# `build cli`, not `compile exe`: sqlite3 ships its library through a build hook.
RUN dart build cli --target bin/server.dart --output /out

FROM debian:trixie-slim
COPY --from=build /out/bundle /app
RUN useradd --system --uid 10001 airpatch \
    && mkdir /data && chown airpatch /data
USER airpatch
ENV AIRPATCH_DATA=/data
CMD ["/app/bin/server"]
