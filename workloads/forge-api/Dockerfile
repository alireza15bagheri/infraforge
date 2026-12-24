# InfraForge forge-api hardened image (Step 2.1).
#
# Base images are pinned by digest and kept in sync with scripts/versions.env.
# scripts/verify-tools.sh --strict and scripts/build-image.sh fail if these
# defaults drift from the pinned GO_BUILDER_IMAGE / RUNTIME_BASE_IMAGE values.
# Never replace these with floating tags such as "latest".
ARG GO_BUILDER_IMAGE=golang:1.27.5@sha256:3e9fdd830830e9c6005d172aefd8a14aa1fd193c9975c6cb244b7810173f6d1a
ARG RUNTIME_BASE_IMAGE=gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5

FROM ${GO_BUILDER_IMAGE} AS build

WORKDIR /src

# Build a static Linux binary with no toolchain auto-download and a read-only
# module graph. The binary is statically linked (CGO_ENABLED=0) for distroless.
ENV CGO_ENABLED=0 \
    GOOS=linux \
    GOTOOLCHAIN=local \
    GOFLAGS=-mod=readonly

COPY go.mod go.sum ./
RUN go mod download && go mod verify

COPY . .

ARG VERSION=0.1.0
ARG COMMIT=unknown
ARG BUILD_DATE=unknown

RUN go build \
    -trimpath \
    -buildvcs=false \
    -ldflags="-s -w -buildid= -X main.version=${VERSION} -X main.commit=${COMMIT} -X main.buildDate=${BUILD_DATE}" \
    -o /out/forge-api ./cmd/server

FROM ${RUNTIME_BASE_IMAGE}

ARG VERSION=0.1.0
ARG COMMIT=unknown
ARG BUILD_DATE=unknown

LABEL org.opencontainers.image.title="forge-api" \
      org.opencontainers.image.description="Minimal InfraForge reference HTTP workload" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${COMMIT}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.source="https://github.com/alireza15bagheri/infraforge"

COPY --from=build /out/forge-api /usr/local/bin/forge-api

# UID/GID 65532 is the distroless nonroot user. The runtime image has no shell
# or package manager; debug with Kubernetes ephemeral containers instead.
# CMD (not ENTRYPOINT) lets probes and debug commands replace the process
# directly, so "docker run forge-api:0.2.0 /bin/sh ..." fails as expected when
# no shell is present. The binary takes no CLI arguments.
USER 65532:65532
EXPOSE 8080
CMD ["/usr/local/bin/forge-api"]
